import Foundation
import CoreLocation
import Observation
#if canImport(UIKit)
import UIKit
#endif

/// Manages live pet-walk tracking using modern iOS 17+ `CLLocationUpdate.liveUpdates(.fitness)`
/// and `CLBackgroundActivitySession()` (When-In-Use permission only) with local draft persistence.
@MainActor
@Observable
final class WalkSessionManager: NSObject, CLLocationManagerDelegate {
    var isRecording: Bool = false
    var isPaused: Bool = false
    var startedAt: Date?
    var elapsedSeconds: Int = 0
    var distanceMeters: Double = 0
    var routePoints: [WalkRoutePointDto] = []
    private(set) var cachedDisplayCoordinates: [CLLocationCoordinate2D] = []
    private(set) var cachedTrimmedDisplayCoordinates: [CLLocationCoordinate2D] = []
    var photoSpots: [WalkPhotoSpotDto] = []
    var selectedPetIds: Set<UUID> = []
    var visibility: PostVisibility = .public
    var trimHomePrivacy: Bool = true
    var createPost: Bool = true
    var caption: String = ""

    var currentCoordinate: CLLocationCoordinate2D?
    var authorizationStatus: CLAuthorizationStatus = .notDetermined

    @ObservationIgnored private lazy var locationManager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        authorizationStatus = manager.authorizationStatus
        return manager
    }()
    private var locationTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var backgroundSession: CLBackgroundActivitySession?
    private var cumulativeDistances: [Double] = []
    private var lastDraftPersistDate: Date?
    private var draftPersistTask: Task<Void, Never>?
    private var trailingDraftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var draftRestoreToken: UInt64 = 0
    @ObservationIgnored nonisolated(unsafe) private var lifecycleObservers: [NSObjectProtocol] = []

    private(set) var hasPendingDraftChanges: Bool = false
    var draftPersistThrottleInterval: TimeInterval = 20
    var hasScheduledTrailingDraftPersist: Bool { trailingDraftPersistTask != nil }

    private static let privacyTrimMeters: Double = 300

    /// Returns the remaining throttle delay (in seconds) before the next non-forced draft persist.
    /// Returns `0` when persistence can execute immediately.
    nonisolated static func remainingDraftThrottleDelay(
        now: Date,
        lastPersistedAt: Date?,
        throttleInterval: TimeInterval = 20
    ) -> TimeInterval {
        guard throttleInterval > 0, let lastPersistedAt else { return 0 }
        return max(0, throttleInterval - now.timeIntervalSince(lastPersistedAt))
    }

    /// Pure-math Haversine distance in meters between two WGS-84 coordinates (zero `CLLocation` allocations).
    nonisolated static func haversineMeters(
        lat1: Double,
        lon1: Double,
        lat2: Double,
        lon2: Double
    ) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let sinHalfLat = sin(dLat * 0.5)
        let sinHalfLon = sin(dLon * 0.5)
        let a = sinHalfLat * sinHalfLat + cos(rLat1) * cos(rLat2) * sinHalfLon * sinHalfLon
        let c = 2.0 * atan2(sqrt(a), sqrt(max(0.0, 1.0 - a)))
        return earthRadius * c
    }

    /// Privacy-trims `trimMeters` from start and end of a route using pure-math Haversine (single-pass).
    nonisolated static func trimRoutePoints(
        _ points: [WalkRoutePointDto],
        trimMeters: Double = 300
    ) -> [WalkRoutePointDto] {
        guard points.count >= 2 else { return [] }
        var cumulative: [Double] = []
        cumulative.reserveCapacity(points.count)
        cumulative.append(0)
        for idx in 1..<points.count {
            let seg = haversineMeters(
                lat1: points[idx - 1].lat,
                lon1: points[idx - 1].lng,
                lat2: points[idx].lat,
                lon2: points[idx].lng
            )
            cumulative.append(cumulative[idx - 1] + seg)
        }
        let total = cumulative[points.count - 1]
        guard total > trimMeters * 2 else { return [] }

        let startThreshold = trimMeters
        let endThreshold = total - trimMeters
        var trimmed: [WalkRoutePointDto] = []
        trimmed.reserveCapacity(points.count)
        for idx in 0..<points.count {
            if cumulative[idx] >= startThreshold && cumulative[idx] <= endThreshold {
                trimmed.append(points[idx])
            }
        }
        return trimmed
    }

    private struct WalkDraftSnapshot: Codable {
        let startedAt: Date
        let elapsedSeconds: Int
        let distanceMeters: Double
        let routePoints: [WalkRoutePointDto]
        let photoSpots: [WalkPhotoSpotDto]
        let selectedPetIds: [UUID]
    }

    private static var draftFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("active_walk_draft.json")
    }

    override init() {
        super.init()
        restoreDraftIfPresent()
        registerLifecycleObservers()
    }

    deinit {
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func registerLifecycleObservers() {
        #if canImport(UIKit)
        let center = NotificationCenter.default
        let resignObserver = center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAppWillBackground()
            }
        }
        let backgroundObserver = center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAppWillBackground()
            }
        }
        lifecycleObservers = [resignObserver, backgroundObserver]
        #endif
    }

    func requestLocationPermission() {
        let manager = locationManager
        let status = manager.authorizationStatus
        authorizationStatus = status
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse || status == .authorizedAlways,
                  WalkGPSWakeGate.shouldRequestOneShotLocation(
                    isRecording: isRecording, isPaused: isPaused
                  ) {
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways,
               WalkGPSWakeGate.shouldRequestOneShotLocation(
                isRecording: self.isRecording, isPaused: self.isPaused
               ) {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.currentCoordinate = latest.coordinate
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Non-fatal in simulator when no custom location is configured.
    }

    func startWalk(petIds: Set<UUID>, fallbackCoordinate: CLLocationCoordinate2D) {
        draftRestoreToken &+= 1
        selectedPetIds = petIds
        startedAt = Date()
        elapsedSeconds = 0
        distanceMeters = 0
        routePoints = []
        cumulativeDistances = []
        cachedDisplayCoordinates = []
        cachedTrimmedDisplayCoordinates = []
        cancelTrailingDraftPersist()
        hasPendingDraftChanges = false
        lastDraftPersistDate = nil
        photoSpots = []
        caption = ""
        visibility = .public
        trimHomePrivacy = true
        createPost = true
        isRecording = true
        isPaused = false
        requestLocationPermission()

        let initialCoord = currentCoordinate ?? fallbackCoordinate
        appendPoint(lat: initialCoord.latitude, lng: initialCoord.longitude)

        backgroundSession = CLBackgroundActivitySession()
        startTimer()
        startLiveUpdates()
    }

    func togglePause() {
        guard isRecording else { return }
        isPaused.toggle()
        persistDraft(force: true)
        if WalkPauseLiveGate.shouldKeepLiveUpdates(
            isRecording: isRecording, isPaused: isPaused
        ) {
            if backgroundSession == nil {
                backgroundSession = CLBackgroundActivitySession()
            }
            startLiveUpdates()
        } else {
            locationTask?.cancel()
            locationTask = nil
            backgroundSession?.invalidate()
            backgroundSession = nil
        }
    }

    func appendPhotoSpot(mediaUrl: String, objectKey: String?, fallbackCoordinate: CLLocationCoordinate2D) {
        let coord = currentCoordinate ?? routePoints.last.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) } ?? fallbackCoordinate
        photoSpots.append(
            WalkPhotoSpotDto(
                lat: coord.latitude,
                lng: coord.longitude,
                mediaUrl: mediaUrl,
                objectKey: objectKey
            )
        )
        persistDraft(force: true)
    }

    func buildSubmissionPayload(fallbackCoordinate: CLLocationCoordinate2D) -> CreateWalkRequestDto {
        persistDraft(force: true)
        let start = startedAt ?? Date().addingTimeInterval(-Double(max(60, elapsedSeconds)))
        let end = Date()
        var points = routePoints
        if points.isEmpty {
            let coord = currentCoordinate ?? fallbackCoordinate
            points = [
                WalkRoutePointDto(
                    lat: coord.latitude,
                    lng: coord.longitude,
                    timestamp: ISO8601DateFormatter.withFractional.string(from: start)
                )
            ]
        }
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return CreateWalkRequestDto(
            petIds: Array(selectedPetIds),
            startedAt: start,
            endedAt: end,
            distanceMeters: distanceMeters,
            durationSeconds: max(1, elapsedSeconds),
            visibility: visibility.rawValue,
            trimHomePrivacy: visibility == .public ? trimHomePrivacy : false,
            routePoints: points,
            photoSpots: photoSpots.isEmpty ? nil : photoSpots,
            caption: trimmedCaption.isEmpty ? nil : trimmedCaption,
            createPost: createPost
        )
    }

    func resetWalk() {
        draftRestoreToken &+= 1
        locationTask?.cancel()
        locationTask = nil
        timerTask?.cancel()
        timerTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil

        isRecording = false
        isPaused = false
        startedAt = nil
        elapsedSeconds = 0
        distanceMeters = 0
        routePoints = []
        cumulativeDistances = []
        cachedDisplayCoordinates = []
        cachedTrimmedDisplayCoordinates = []
        cancelTrailingDraftPersist()
        hasPendingDraftChanges = false
        lastDraftPersistDate = nil
        photoSpots = []
        caption = ""
        clearDraft()
    }

    var formattedDuration: String {
        let mins = elapsedSeconds / 60
        let secs = elapsedSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var formattedDistanceKm: String {
        String(format: "%.2f", distanceMeters / 1000.0)
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isRecording else { break }
                if !self.isPaused {
                    self.elapsedSeconds += 1
                }
            }
        }
    }

    private func startLiveUpdates() {
        locationTask?.cancel()
        locationTask = Task { [weak self] in
            do {
                let updates = CLLocationUpdate.liveUpdates(.fitness)
                for try await update in updates {
                    guard let self, self.isRecording else { break }
                    guard !self.isPaused, let loc = update.location else { continue }
                    guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 65 else { continue }
                    self.currentCoordinate = loc.coordinate
                    self.appendPoint(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude)
                }
            } catch {
                // Gracefully stop if location updates are unavailable or denied.
            }
        }
    }

    private func appendPoint(lat: Double, lng: Double) {
        var delta: Double = 0
        if let last = routePoints.last {
            delta = Self.haversineMeters(lat1: last.lat, lon1: last.lng, lat2: lat, lon2: lng)
            guard delta >= 5 else { return }
            distanceMeters += delta
        }
        routePoints.append(
            WalkRoutePointDto(
                lat: lat,
                lng: lng,
                timestamp: ISO8601DateFormatter.withFractional.string(from: Date())
            )
        )
        let previousCumulative = cumulativeDistances.last ?? 0
        cumulativeDistances.append(previousCumulative + delta)
        cachedDisplayCoordinates.append(
            CoordinateTransform.displayCoordinate(fromWGS84: CLLocationCoordinate2D(latitude: lat, longitude: lng))
        )
        refreshTrimmedDisplayCoordinates()
        persistDraft(force: false)
    }

    private func rebuildCoordinateCaches() {
        cumulativeDistances = []
        cachedDisplayCoordinates = []
        guard !routePoints.isEmpty else {
            if !cachedTrimmedDisplayCoordinates.isEmpty {
                cachedTrimmedDisplayCoordinates = []
            }
            return
        }
        cumulativeDistances.reserveCapacity(routePoints.count)
        cachedDisplayCoordinates.reserveCapacity(routePoints.count)
        var runningTotal: Double = 0
        for idx in 0..<routePoints.count {
            if idx > 0 {
                runningTotal += Self.haversineMeters(
                    lat1: routePoints[idx - 1].lat,
                    lon1: routePoints[idx - 1].lng,
                    lat2: routePoints[idx].lat,
                    lon2: routePoints[idx].lng
                )
            }
            cumulativeDistances.append(runningTotal)
            let pt = routePoints[idx]
            cachedDisplayCoordinates.append(
                CoordinateTransform.displayCoordinate(fromWGS84: CLLocationCoordinate2D(latitude: pt.lat, longitude: pt.lng))
            )
        }
        refreshTrimmedDisplayCoordinates()
    }

    private func refreshTrimmedDisplayCoordinates() {
        guard let range = WalkRouteDisplaySimplify.privacyTrimRange(
            cumulative: cumulativeDistances,
            trimMeters: Self.privacyTrimMeters
        ), cachedDisplayCoordinates.count == cumulativeDistances.count else {
            if !cachedTrimmedDisplayCoordinates.isEmpty {
                cachedTrimmedDisplayCoordinates = []
            }
            return
        }
        let trimmed = Array(cachedDisplayCoordinates[range])
        cachedTrimmedDisplayCoordinates = WalkRouteDisplaySimplify.simplified(trimmed)
    }

    func persistDraft(force: Bool = false, now: Date = Date()) {
        guard let startedAt else { return }
        if !force {
            let remaining = Self.remainingDraftThrottleDelay(
                now: now,
                lastPersistedAt: lastDraftPersistDate,
                throttleInterval: draftPersistThrottleInterval
            )
            if remaining > 0 {
                hasPendingDraftChanges = true
                scheduleTrailingDraftPersist(after: remaining)
                return
            }
        }

        cancelTrailingDraftPersist()
        hasPendingDraftChanges = false
        lastDraftPersistDate = now

        let snapshot = WalkDraftSnapshot(
            startedAt: startedAt,
            elapsedSeconds: elapsedSeconds,
            distanceMeters: distanceMeters,
            routePoints: routePoints,
            photoSpots: photoSpots,
            selectedPetIds: Array(selectedPetIds)
        )
        let url = Self.draftFileURL
        let previousTask = draftPersistTask
        draftPersistTask = Task.detached(priority: .utility) {
            _ = await previousTask?.value
            guard !Task.isCancelled else { return }
            if let data = try? JSONEncoder().encode(snapshot) {
                guard !Task.isCancelled else { return }
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func handleAppWillBackground() {
        guard isRecording, hasPendingDraftChanges else { return }
        persistDraft(force: true)
    }

    private func scheduleTrailingDraftPersist(after delay: TimeInterval) {
        guard trailingDraftPersistTask == nil else { return }
        let delayNanoseconds = UInt64(max(1, ceil(delay * 1_000_000_000)))
        trailingDraftPersistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.trailingDraftPersistTask = nil
            guard self.startedAt != nil, self.hasPendingDraftChanges else { return }
            self.persistDraft(force: true)
        }
    }

    private func cancelTrailingDraftPersist() {
        trailingDraftPersistTask?.cancel()
        trailingDraftPersistTask = nil
    }

    private func restoreDraftIfPresent() {
        let url = Self.draftFileURL
        let token = draftRestoreToken
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) {
                guard let data = try? Data(contentsOf: url) else {
                    return Optional<WalkDraftSnapshot>.none
                }
                return try? JSONDecoder().decode(WalkDraftSnapshot.self, from: data)
            }.value
            guard let self, let snapshot else { return }
            guard self.draftRestoreToken == token, self.startedAt == nil, !self.isRecording else { return }
            self.applyRestoredDraft(snapshot)
        }
    }

    private func applyRestoredDraft(_ snapshot: WalkDraftSnapshot) {
        startedAt = snapshot.startedAt
        elapsedSeconds = snapshot.elapsedSeconds
        distanceMeters = snapshot.distanceMeters
        routePoints = snapshot.routePoints
        photoSpots = snapshot.photoSpots
        selectedPetIds = Set(snapshot.selectedPetIds)
        rebuildCoordinateCaches()
    }

    private func clearDraft() {
        cancelTrailingDraftPersist()
        hasPendingDraftChanges = false
        let previousTask = draftPersistTask
        previousTask?.cancel()
        let url = Self.draftFileURL
        draftPersistTask = Task.detached(priority: .utility) {
            _ = await previousTask?.value
            try? FileManager.default.removeItem(at: url)
        }
    }
}
