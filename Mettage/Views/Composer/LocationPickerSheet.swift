import SwiftUI
import MapKit
import CoreLocation
import Observation

/// Interactive MapKit + nearby pet-friendly spot picker for ComposerView.
struct LocationPickerSheet: View {
    @Binding var selectedLocation: String
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss

    private static let defaultCenterWGS84 = CLLocationCoordinate2D(latitude: 31.1930, longitude: 121.4580)

    @State private var locator = LocationPickerLocator()
    @State private var searchText: String = ""
    @State private var nearbySpots: [PetSpotDto] = []
    @State private var searchResults: [LocationSearchCandidate] = []
    @State private var isLoadingSpots: Bool = false
    @State private var isSearchingPlaces: Bool = false
    @State private var searchTask: Task<Void, Never>?
    @State private var spotsGate = LocationPickerSpotsGate()
    @State private var spotsLoadTask: Task<Void, Never>?
    @State private var activeCenterWGS84: CLLocationCoordinate2D = LocationPickerSheet.defaultCenterWGS84
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CoordinateTransform.displayCoordinate(fromWGS84: LocationPickerSheet.defaultCenterWGS84),
            span: MKCoordinateSpan(latitudeDelta: 0.045, longitudeDelta: 0.045)
        )
    )
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredNearbySpots = filterNearbySpots(query: trimmedQuery)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    mapPreviewCard
                    searchBarCard

                    if !trimmedQuery.isEmpty {
                        manualLocationCard(query: trimmedQuery)
                    }

                    if !searchResults.isEmpty {
                        searchResultsSection
                    }

                    nearbySpotsSection(spots: filteredNearbySpots, hasQuery: !trimmedQuery.isEmpty)

                    if trimmedQuery.isEmpty {
                        customInputPromptCard
                    }
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.lg)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(session.t("选择地点", "Choose Location"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(session.t("不显示地点", "No Location")) {
                        selectedLocation = ""
                        dismiss()
                    }
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.action)
                }
            }
            .task {
                startNearbySpotsLoad(near: activeCenterWGS84)
            }
            .onChange(of: locator.latestLocationTimestamp) { _, _ in
                guard let coord = locator.currentWGS84 else { return }
                activeCenterWGS84 = coord
                moveCamera(toWGS84: coord, spanDelta: 0.03)
                startNearbySpotsLoad(near: coord)
            }
            .onChange(of: searchText) { _, newValue in
                scheduleLocalSearch(query: newValue)
            }
            .onDisappear {
                searchTask?.cancel()
                spotsLoadTask?.cancel()
                spotsLoadTask = nil
                spotsGate.cancel()
            }
        }
    }

    // MARK: - Map Preview

    private var mapPreviewCard: some View {
        ZStack(alignment: .bottomTrailing) {
            Map(position: $cameraPosition) {
                UserAnnotation()

                ForEach(nearbySpots.prefix(12)) { spot in
                    let displayCoord = CoordinateTransform.displayCoordinate(
                        fromWGS84: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
                    )
                    Annotation(spot.name, coordinate: displayCoord, anchor: .bottom) {
                        Button {
                            selectLocation(spot.name)
                        } label: {
                            Image(systemName: spot.spotCategory.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Theme.action, in: Circle())
                                .shadow(color: Color.black.opacity(0.16), radius: 4, x: 0, y: 2)
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.92))
                        .accessibilityLabel(spot.name)
                    }
                    .annotationTitles(.hidden)
                }

                ForEach(searchResults.prefix(8)) { result in
                    Annotation(result.name, coordinate: result.displayCoordinate, anchor: .bottom) {
                        Button {
                            selectLocation(result.name)
                        } label: {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Theme.hero, .white)
                                .shadow(color: Color.black.opacity(0.16), radius: 4, x: 0, y: 2)
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.92))
                        .accessibilityLabel(result.name)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .onMapCameraChange(frequency: .onEnd) { context in
                activeCenterWGS84 = CoordinateTransform.wgs84Coordinate(fromDisplay: context.region.center)
            }
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))

            Button {
                session.hapticSelectionCount &+= 1
                locateNearby()
            } label: {
                HStack(spacing: 6) {
                    if locator.isLocating {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(Theme.action)
                    } else {
                        Image(systemName: "location.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.action)
                    }
                    Text(session.t("定位附近", "Locate Nearby"))
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkPrimary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.card, in: Capsule())
                .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
            .accessibilityLabel(session.t("定位附近", "Locate nearby"))
            .padding(Theme.Spacing.md)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Search Bar

    private var searchBarCard: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .accessibilityHidden(true)

            TextField(
                session.t("搜索附近地点或输入位置", "Search nearby places or enter location"),
                text: $searchText
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .focused($isSearchFocused)
            .submitLabel(.search)
            .onSubmit {
                scheduleLocalSearch(query: searchText, immediate: true)
            }

            if isSearchingPlaces {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.action)
            } else if !searchText.isEmpty {
                Button {
                    searchText = ""
                    searchResults = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.t("清除搜索内容", "Clear search text"))
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.vertical, 13)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Manual Fallback Card

    private func manualLocationCard(query: String) -> some View {
        Button {
            selectLocation(query)
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 36, height: 36)
                    .background(Theme.tint, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.t("手动使用「\(query)」", "Use \"\(query)\""))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)
                    Text(session.t("自定义位置名称，离线也可用", "Custom location name, works offline"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            .padding(Theme.Spacing.md)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .accessibilityLabel(session.t("手动使用\(query)", "Use custom location \(query)"))
    }

    private var customInputPromptCard: some View {
        Button {
            isSearchFocused = true
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "pencil.line")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 34, height: 34)
                    .background(Theme.tint, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.t("没找到想去的地点？", "Can't find your spot?"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                    Text(session.t("在上方输入任意位置名称即可手动添加", "Type any place name above to add it manually"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }

                Spacer()
            }
            .padding(Theme.Spacing.md)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .accessibilityLabel(session.t("手动输入自定义地点", "Enter custom location"))
    }

    // MARK: - Search Results List

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(session.t("地图搜索结果", "Map Search Results"))
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, Theme.Spacing.xs)

            LazyVStack(spacing: 0) {
                ForEach(Array(searchResults.enumerated()), id: \.element.id) { index, item in
                    locationRow(
                        icon: "mappin.and.ellipse",
                        title: item.name,
                        subtitle: item.subtitle,
                        distanceMeters: item.distanceMeters,
                        isSelected: selectedLocation == item.name
                    ) {
                        selectLocation(item.name)
                    }

                    if index < searchResults.count - 1 {
                        Divider()
                            .overlay(Theme.hairline)
                            .padding(.leading, 56)
                    }
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        }
    }

    // MARK: - Nearby Pet-Friendly Spots List

    private func nearbySpotsSection(spots: [PetSpotDto], hasQuery: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(session.t("附近宠物友好地点", "Nearby Pet-Friendly Spots"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                if isLoadingSpots {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.action)
                }
            }
            .padding(.horizontal, Theme.Spacing.xs)

            if spots.isEmpty && !isLoadingSpots {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "pawprint")
                        .foregroundStyle(Theme.inkTertiary)
                    Text(
                        hasQuery
                            ? session.t("暂无匹配的宠物友好地点，可直接手动使用上方输入", "No matching pet spots — use the manual option above")
                            : session.t("附近暂无已收录地点，可搜索或手动输入", "No curated spots nearby — search or type a custom location")
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                }
                .padding(Theme.Spacing.base)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .mettageCardShadow()
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(spots.enumerated()), id: \.element.id) { index, spot in
                        let subtitleParts = [
                            spot.spotCategory.displayName(isChinese: session.isChinese),
                            spot.address
                        ].compactMap { $0 }.filter { !$0.isEmpty }
                        let distance = spot.distanceMeters ?? WalkSessionManager.haversineMeters(
                            lat1: activeCenterWGS84.latitude,
                            lon1: activeCenterWGS84.longitude,
                            lat2: spot.latitude,
                            lon2: spot.longitude
                        )

                        locationRow(
                            icon: spot.spotCategory.symbolName,
                            title: spot.name,
                            subtitle: subtitleParts.joined(separator: " · "),
                            distanceMeters: distance,
                            isSelected: selectedLocation == spot.name
                        ) {
                            selectLocation(spot.name)
                        }

                        if index < spots.count - 1 {
                            Divider()
                                .overlay(Theme.hairline)
                                .padding(.leading, 56)
                        }
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .mettageCardShadow()
            }
        }
    }

    private func locationRow(
        icon: String,
        title: String,
        subtitle: String,
        distanceMeters: Double?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : Theme.action)
                    .frame(width: 34, height: 34)
                    .background(isSelected ? Theme.action : Theme.tint, in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)

                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: Theme.Spacing.sm)

                if let distanceMeters {
                    Text(formatDistance(distanceMeters))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkTertiary)
                }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.action)
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Actions & Data Loading

    private func selectLocation(_ name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        session.hapticSelectionCount &+= 1
        selectedLocation = cleaned
        dismiss()
    }

    private func locateNearby() {
        locator.requestCurrentLocation { fallbackToDefault in
            if fallbackToDefault {
                activeCenterWGS84 = Self.defaultCenterWGS84
                moveCamera(toWGS84: Self.defaultCenterWGS84, spanDelta: 0.045)
                startNearbySpotsLoad(near: Self.defaultCenterWGS84)
            }
        }
    }

    private func moveCamera(toWGS84 coordinate: CLLocationCoordinate2D, spanDelta: Double) {
        let displayCoord = CoordinateTransform.displayCoordinate(fromWGS84: coordinate)
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: displayCoord,
                    span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
                )
            )
        }
    }

    private func startNearbySpotsLoad(near center: CLLocationCoordinate2D) {
        spotsLoadTask?.cancel()
        let token = spotsGate.beginLoad()
        spotsLoadTask = Task { @MainActor in
            await loadNearbySpots(near: center, token: token)
        }
    }

    private func loadNearbySpots(near center: CLLocationCoordinate2D, token: UInt64) async {
        isLoadingSpots = true
        defer {
            if spotsGate.isCurrent(token) {
                isLoadingSpots = false
            }
        }

        if let remote = repo as? RemoteDataRepository {
            do {
                let fetched = try await remote.fetchMapSpots(
                    lat: center.latitude,
                    lng: center.longitude,
                    radiusMeters: 10000,
                    category: nil,
                    source: nil,
                    limit: 20
                )
                if !fetched.isEmpty {
                    guard !Task.isCancelled, spotsGate.isCurrent(token) else { return }
                    nearbySpots = fetched
                    return
                }
            } catch {
                // Fall back to curated offline spots below so the picker stays usable offline
            }
        }

        if nearbySpots.isEmpty {
            guard !Task.isCancelled, spotsGate.isCurrent(token) else { return }
            nearbySpots = Self.offlineFallbackSpots
        }
    }

    private func scheduleLocalSearch(query: String, immediate: Bool = false) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            isSearchingPlaces = false
            return
        }

        let centerWGS84 = activeCenterWGS84
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }

            await MainActor.run {
                isSearchingPlaces = true
            }

            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = trimmed
            request.region = MKCoordinateRegion(
                center: CoordinateTransform.displayCoordinate(fromWGS84: centerWGS84),
                span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
            )

            do {
                let response = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled else { return }

                let candidates: [LocationSearchCandidate] = response.mapItems.prefix(10).compactMap { item in
                    guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !name.isEmpty else { return nil }
                    let displayCoord = item.placemark.coordinate
                    let wgs84 = CoordinateTransform.wgs84Coordinate(fromDisplay: displayCoord)
                    let distance = WalkSessionManager.haversineMeters(
                        lat1: centerWGS84.latitude,
                        lon1: centerWGS84.longitude,
                        lat2: wgs84.latitude,
                        lon2: wgs84.longitude
                    )
                    let addressParts = [
                        item.placemark.subLocality,
                        item.placemark.thoroughfare,
                        item.placemark.subThoroughfare
                    ].compactMap { $0 }.filter { !$0.isEmpty }
                    let subtitle = addressParts.isEmpty
                        ? (item.placemark.title ?? "")
                        : addressParts.joined(separator: " ")

                    return LocationSearchCandidate(
                        id: "\(name)-\(displayCoord.latitude)-\(displayCoord.longitude)",
                        name: name,
                        subtitle: subtitle,
                        displayCoordinate: displayCoord,
                        distanceMeters: distance
                    )
                }

                await MainActor.run {
                    searchResults = candidates
                    isSearchingPlaces = false
                    if let first = candidates.first {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            cameraPosition = .region(
                                MKCoordinateRegion(
                                    center: first.displayCoordinate,
                                    span: MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035)
                                )
                            )
                        }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    searchResults = []
                    isSearchingPlaces = false
                }
            }
        }
    }

    private func filterNearbySpots(query: String) -> [PetSpotDto] {
        guard !query.isEmpty else { return nearbySpots }
        let lowered = query.lowercased()
        return nearbySpots.filter { spot in
            spot.name.lowercased().contains(lowered)
                || (spot.address?.lowercased().contains(lowered) ?? false)
                || (spot.city?.lowercased().contains(lowered) ?? false)
        }
    }

    private func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000)
        }
        return "\(Int(meters)) m"
    }

    private static let offlineFallbackSpots: [PetSpotDto] = [
        PetSpotDto(
            id: "picker-fallback-park-1",
            name: "西岸滨江宠物草坪",
            category: "park",
            source: "curated",
            latitude: 31.1865,
            longitude: 121.4622,
            address: "上海市徐汇区龙腾大道",
            city: "Shanghai",
            petFriendlyNotes: "大片开阔草坪与饮水点，适合狗狗社交奔跑",
            tags: ["草坪", "饮水点"],
            attribution: nil,
            distanceMeters: 620,
            averageRating: 4.8,
            reviewCount: 16
        ),
        PetSpotDto(
            id: "picker-fallback-cafe-1",
            name: "小院咖啡 · 宠物友好",
            category: "cafe",
            source: "curated",
            latitude: 31.2089,
            longitude: 121.4480,
            address: "上海市静安区安福路",
            city: "Shanghai",
            petFriendlyNotes: "室内外均欢迎牵绳毛孩子，提供免费爪爪水碗",
            tags: ["宠物水碗", "露台"],
            attribution: nil,
            distanceMeters: 1280,
            averageRating: 4.7,
            reviewCount: 11
        ),
        PetSpotDto(
            id: "picker-fallback-park-2",
            name: "世纪公园宠物友好步道",
            category: "park",
            source: "curated",
            latitude: 31.2165,
            longitude: 121.5515,
            address: "上海市浦东新区锦绣路",
            city: "Shanghai",
            petFriendlyNotes: "林荫步道宽敞舒适，适合晨间与傍晚遛宠",
            tags: ["林荫道", "草坪"],
            attribution: nil,
            distanceMeters: 2450,
            averageRating: 4.6,
            reviewCount: 9
        ),
    ]
}

// MARK: - Supporting Models & Locator

private struct LocationSearchCandidate: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let displayCoordinate: CLLocationCoordinate2D
    let distanceMeters: Double?
}

@MainActor
@Observable
private final class LocationPickerLocator: NSObject, CLLocationManagerDelegate {
    var currentWGS84: CLLocationCoordinate2D?
    var latestLocationTimestamp: Date?
    var isLocating: Bool = false

    private let manager = CLLocationManager()
    private var pendingLocate: Bool = false
    private var fallbackHandler: ((Bool) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestCurrentLocation(onFallback: @escaping (Bool) -> Void) {
        fallbackHandler = onFallback
        switch manager.authorizationStatus {
        case .notDetermined:
            pendingLocate = true
            isLocating = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            let now = Date()
            if let existing = manager.location {
                let reusable = MapLocationFixReuse.shouldReuse(
                    existingTimestamp: latestLocationTimestamp, now: now
                ) || MapLocationFixReuse.shouldReuse(
                    existingTimestamp: existing.timestamp, now: now
                )
                if reusable {
                    currentWGS84 = existing.coordinate
                    latestLocationTimestamp = now
                    isLocating = false
                    return
                }
            }
            isLocating = true
            manager.requestLocation()
        case .denied, .restricted:
            isLocating = false
            onFallback(true)
        @unknown default:
            isLocating = false
            onFallback(true)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard pendingLocate else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                pendingLocate = false
                self.manager.requestLocation()
            case .denied, .restricted:
                pendingLocate = false
                isLocating = false
                fallbackHandler?(true)
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            currentWGS84 = coordinate
            latestLocationTimestamp = Date()
            isLocating = false
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            isLocating = false
            fallbackHandler?(true)
        }
    }
}
