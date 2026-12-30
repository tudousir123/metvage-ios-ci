import SwiftUI
import MapKit
import CoreLocation
import PhotosUI

/// Lightweight location helper for auto-centering the map and "回到当前位置".
private final class MapLocationHelper: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    @Published var currentCoordinate: CLLocationCoordinate2D?
    @Published var locationUpdateCounter: Int = 0
    @Published var authorizationStatus: CLAuthorizationStatus
    private var latestLocationTimestamp: Date?

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestCurrentLocation() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            let now = Date()
            if currentCoordinate != nil,
               MapLocationFixReuse.shouldReuse(
                existingTimestamp: latestLocationTimestamp, now: now
               ) {
                return
            }
            if let existing = manager.location {
                if MapLocationFixReuse.shouldReuse(
                    existingTimestamp: existing.timestamp, now: now
                ) {
                    currentCoordinate = existing.coordinate
                    latestLocationTimestamp = existing.timestamp
                    locationUpdateCounter &+= 1
                    return
                }
                if currentCoordinate == nil {
                    currentCoordinate = existing.coordinate
                    locationUpdateCounter &+= 1
                }
            }
            manager.requestLocation()
        default:
            break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        DispatchQueue.main.async { [weak self] in
            self?.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                manager.requestLocation()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = location.coordinate
        let timestamp = location.timestamp
        DispatchQueue.main.async { [weak self] in
            self?.currentCoordinate = coordinate
            self?.latestLocationTimestamp = timestamp
            self?.locationUpdateCounter &+= 1
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Gracefully ignore transient simulator / GPS errors; fallback center remains usable.
    }
}

/// 3rd Tab: Explore Pet-Friendly Map (A) + Live Pet Walk Launcher (B), matching Design 11.
/// Uses Apple MapKit iOS 17+ muted style with custom olive pin + floating white name capsules
/// and WGS-84 -> GCJ-02 display adaptation inside Mainland China.
struct ExploreMapView: View {
    let session: AppSession
    let repo: DataRepository

    @Environment(WalkSessionManager.self) private var walkManager
    @Environment(\.isTabActive) private var isTabActive
    @Environment(\.scenePhase) private var scenePhase
    @State private var mapAppeared = false

    private var mapActivity: ExploreMapActivity {
        ExploreMapActivity(
            tabActive: isTabActive,
            sceneActive: scenePhase == .active,
            appeared: mapAppeared
        )
    }

    @StateObject private var locationHelper = MapLocationHelper()
    @State private var spots: [PetSpotDto] = []
    @State private var selectedCategory: PetSpotCategory? = nil
    @State private var selectedPolicyTags: Set<PetSpotPolicyTag> = []
    @State private var verificationFilter = SpotVerificationFilter()
    @State private var appliedSearchQuery: String = ""
    @State private var selectedSpot: PetSpotDto?
    @State private var focusedGuideTarget: MapFocusTarget? = nil
    @State private var showWalkSheet: Bool = false
    @State private var showAddSpotSheet: Bool = false
    @State private var showWalkHistorySheet: Bool = false
    private struct PublishWalkGuideLaunchPayload: Identifiable {
        let id = UUID()
        let walkId: String?
        let distanceMeters: Double
        let durationSeconds: Int
        let routePointCount: Int
        let startCoordinate: CLLocationCoordinate2D?
        let defaultTitle: String
    }

    @State private var isLoadingSpots: Bool = false
    @State private var spotsLoadTask: Task<Void, Never>? = nil
    @State private var spotsLoadGeneration: UInt64 = 0
    @State private var hasCenteredOnUserLocation: Bool = false
    @State private var pendingManualRecenter: Bool = false
    @State private var publishGuidePayload: PublishWalkGuideLaunchPayload? = nil
    #if DEBUG
    @State private var didApplyOpenFirstSpotHook: Bool = false
    @State private var didApplyPolicyFilterHook: Bool = false
    @State private var didApplyGuidePolylineHook: Bool = false
    @State private var didApplyOpenPublishWalkHook: Bool = false
    #endif

    // Default to Shanghai Xuhui waterfront (WGS-84) so seeded spots appear cleanly even without custom GPS
    private static let defaultCenterWGS84 = CLLocationCoordinate2D(latitude: 31.1930, longitude: 121.4580)

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CoordinateTransform.displayCoordinate(fromWGS84: ExploreMapView.defaultCenterWGS84),
            span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
        )
    )
    @State private var visibleCenterWGS84: CLLocationCoordinate2D = ExploreMapView.defaultCenterWGS84
    @State private var visibleMapRegion = MKCoordinateRegion(
        center: CoordinateTransform.displayCoordinate(fromWGS84: ExploreMapView.defaultCenterWGS84),
        span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
    )

    var body: some View {
        let filteredSpots = visibleSpots()
        // Read live walk state only for a visible map. Recording never depends on this view.
        let activity = mapActivity
        let liveDisplaySource = WalkPrivacyDisplayRoute.source(
            trimmed: walkManager.cachedTrimmedDisplayCoordinates,
            original: walkManager.cachedDisplayCoordinates,
            privacyRequired: walkManager.visibility == .public && walkManager.trimHomePrivacy
        )
        let route = activity.liveValue(
            WalkRouteDisplaySimplify.simplified(liveDisplaySource),
            fallback: []
        )
        let recording = activity.liveValue(
            walkManager.isRecording,
            fallback: false
        )

        NavigationStack {
            GeometryReader { geo in
                let sheetHeight = max(248, min(geo.size.height * 0.38, 336))

                ZStack(alignment: .bottom) {
                    // Full-bleed muted Apple MapKit canvas extending behind status bar & bottom sheet
                    Map(position: $cameraPosition) {
                        if activity.isLive {
                            UserAnnotation()
                        }

                        ForEach(filteredSpots) { spot in
                            let displayCoord = CoordinateTransform.displayCoordinate(
                                fromWGS84: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
                            )
                            Annotation(spot.name, coordinate: displayCoord, anchor: .bottomLeading) {
                                Button {
                                    focusOnSpot(spot)
                                } label: {
                                    SpotMapPinView(
                                        spot: spot,
                                        isSelected: selectedSpot?.id == spot.id
                                    )
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                                .accessibilityLabel(spot.name)
                            }
                            .annotationTitles(.hidden)
                        }

                        if let target = focusedGuideTarget {
                            if target.routePoints.count >= 2 {
                                let coords = target.routePoints.map {
                                    CoordinateTransform.displayCoordinate(
                                        fromWGS84: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
                                    )
                                }
                                MapPolyline(coordinates: coords)
                                    .stroke(
                                        Theme.action.opacity(0.65),
                                        style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                                    )

                                if let startCoord = coords.first {
                                    Annotation(session.t("起点", "Start"), coordinate: startCoord, anchor: .bottom) {
                                        VStack(spacing: 2) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "flag.fill")
                                                    .font(.system(size: 10.5, weight: .bold))
                                                Text(session.t("起点", "Start"))
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .lineLimit(1)
                                                    .fixedSize(horizontal: true, vertical: false)
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Theme.hero, in: Capsule())
                                            .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1.2))
                                            .mettageCardShadow()

                                            Circle()
                                                .fill(Theme.hero)
                                                .frame(width: 8, height: 8)
                                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                                        }
                                    }
                                    .annotationTitles(.hidden)
                                }

                                if let endCoord = coords.last {
                                    Annotation(session.t("终点", "Finish"), coordinate: endCoord, anchor: .bottom) {
                                        VStack(spacing: 2) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "flag.checkered")
                                                    .font(.system(size: 10.5, weight: .bold))
                                                Text(session.t("终点", "Finish"))
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .lineLimit(1)
                                                    .fixedSize(horizontal: true, vertical: false)
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Theme.action, in: Capsule())
                                            .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1.2))
                                            .mettageCardShadow()

                                            Circle()
                                                .fill(Theme.action)
                                                .frame(width: 8, height: 8)
                                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                                        }
                                    }
                                    .annotationTitles(.hidden)
                                }
                            } else {
                                let targetCoord = CoordinateTransform.displayCoordinate(
                                    fromWGS84: CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
                                )
                                Annotation(target.title, coordinate: targetCoord, anchor: .bottom) {
                                    VStack(spacing: 2) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "flag.fill")
                                                .font(.system(size: 11, weight: .bold))
                                            Text(target.title)
                                                .font(Theme.Typography.metaSemibold)
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Theme.action, in: Capsule())
                                        .mettageCardShadow()

                                        Circle()
                                            .fill(Theme.action)
                                            .frame(width: 7, height: 7)
                                    }
                                }
                                .annotationTitles(.hidden)
                            }
                        }

                        if route.count >= 2 {
                            MapPolyline(coordinates: route)
                                .stroke(Theme.action, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }
                    }
                    .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                    .onMapCameraChange(frequency: .onEnd) { context in
                        visibleCenterWGS84 = CoordinateTransform.wgs84Coordinate(fromDisplay: context.region.center)
                        visibleMapRegion = context.region
                    }
                    .ignoresSafeArea()

                    // Top Floating Search & Category Controls (strictly respects top safe area / Dynamic Island)
                    topFilterOverlay

                    // Floating "回到当前位置" Button + Reference Route Bar + Bottom Cream Sheet
                    VStack(alignment: .trailing, spacing: 10) {
                        Button {
                            recenterOnUserLocation()
                        } label: {
                            Image(systemName: "location.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.action)
                                .frame(width: 44, height: 44)
                                .background(Theme.card, in: Circle())
                                .mettageCardShadow()
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.94))
                        .accessibilityLabel(session.t("回到当前位置", "Center on my location"))
                        .padding(.trailing, 16)

                        if let target = focusedGuideTarget {
                            TrailheadFocusBanner(
                                target: target,
                                isChinese: session.isChinese,
                                onStartWalk: {
                                    session.hapticSelectionCount &+= 1
                                    session.requirePetIdentity(in: repo) {
                                        showWalkSheet = true
                                    }
                                },
                                onDismiss: {
                                    session.hapticSelectionCount &+= 1
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        focusedGuideTarget = nil
                                    }
                                }
                            )
                            .padding(.horizontal, 12)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }

                        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                            Capsule()
                                .fill(Theme.inkTertiary.opacity(0.32))
                                .frame(width: 36, height: 4)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 10)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .center, spacing: Theme.Spacing.sm) {
                                    HStack(alignment: .top, spacing: 5) {
                                        Text(session.t("一起去散步", "Let's Go Walk"))
                                            .font(.system(size: 22, weight: .bold))
                                            .foregroundStyle(Theme.action)
                                        Image(systemName: "pawprint.fill")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Theme.action)
                                            .offset(y: -1)
                                            .accessibilityHidden(true)
                                    }

                                    Spacer(minLength: 8)

                                    Button {
                                        session.hapticSelectionCount &+= 1
                                        session.requirePetIdentity(in: repo) {
                                            showWalkSheet = true
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: recording ? "figure.walk.motion" : "figure.walk")
                                                .font(.system(size: 14, weight: .semibold))
                                            Text(
                                                recording
                                                    ? "\(walkManager.formattedDistanceKm) km"
                                                    : session.t("开始遛宠", "Start Walk")
                                            )
                                            .font(Theme.Typography.label)
                                            .lineLimit(1)
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(Theme.action, in: Capsule())
                                        .mettageCardShadow()
                                    }
                                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                                    .accessibilityLabel(
                                        recording
                                            ? session.t("正在遛宠，查看进度", "Walking in progress, view tracker")
                                            : session.t("开始遛宠", "Start walk")
                                    )
                                }

                                HStack(alignment: .center, spacing: Theme.Spacing.sm) {
                                    Text(session.t("附近的宠物友好去处", "Pet-friendly spots nearby"))
                                        .font(.system(size: 13.5, weight: .regular))
                                        .foregroundStyle(Theme.inkSecondary)
                                        .lineLimit(1)

                                    Spacer(minLength: 8)

                                    Button {
                                        session.hapticSelectionCount &+= 1
                                        session.requireLogin {
                                            showAddSpotSheet = true
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "plus")
                                                .font(.system(size: 11.5, weight: .bold))
                                            Text(session.t("上传地点", "Add Spot"))
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(Theme.action)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(Theme.tint, in: Capsule())
                                    }
                                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                                    .accessibilityLabel(session.t("上传宠物友好地点", "Upload pet-friendly spot"))
                                }
                            }
                            .padding(.horizontal, Theme.Spacing.base)

                            if isLoadingSpots && filteredSpots.isEmpty {
                                HStack {
                                    Spacer()
                                    ProgressView().tint(Theme.action)
                                    Spacer()
                                }
                                .padding(.vertical, Theme.Spacing.lg)
                            } else if filteredSpots.isEmpty {
                                VStack(spacing: Theme.Spacing.sm) {
                                    Text(session.t("附近暂无匹配的宠物友好地点", "No matching pet-friendly spots nearby"))
                                        .font(Theme.Typography.body)
                                        .foregroundStyle(Theme.inkSecondary)
                                    Button {
                                        triggerLoadSpots(near: locationHelper.currentCoordinate)
                                    } label: {
                                        Text(session.t("刷新地点", "Refresh Spots"))
                                            .font(Theme.Typography.label)
                                            .foregroundStyle(Theme.action)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 8)
                                            .background(Theme.tint, in: Capsule())
                                    }
                                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, Theme.Spacing.lg)
                            } else {
                                ScrollView(showsIndicators: false) {
                                    LazyVStack(spacing: 10) {
                                        ForEach(filteredSpots) { spot in
                                            NearbySpotCard(
                                                spot: spot,
                                                distanceText: spot.distanceMeters.map(formatDistance),
                                                isChinese: session.isChinese
                                            ) {
                                                focusOnSpot(spot)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, Theme.Spacing.base)
                                    .padding(.bottom, Theme.Spacing.base)
                                }
                            }
                        }
                        .frame(height: sheetHeight)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .fill(Theme.canvas)
                                .mettageCardShadow()
                        )
                        .padding(.horizontal, 12)
                    }
                    .padding(.bottom, 82)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                mapAppeared = true
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-mettageMapCategoryHotel") {
                    selectedCategory = .hotel
                }
                if !didApplyPolicyFilterHook,
                   ProcessInfo.processInfo.arguments.contains("-mettageMapPolicyFilter"),
                   selectedPolicyTags.isEmpty {
                    didApplyPolicyFilterHook = true
                    selectedPolicyTags = selectedCategory == .hotel ? [.indoorOk] : [.largeDogOk]
                }
                #endif
                consumePendingMapFocusTargetIfNeeded()
                locationHelper.requestCurrentLocation()
            }
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-mettageMapCategoryHotel"),
                   selectedCategory == nil {
                    selectedCategory = .hotel
                }
                if !didApplyPolicyFilterHook,
                   ProcessInfo.processInfo.arguments.contains("-mettageMapPolicyFilter"),
                   selectedPolicyTags.isEmpty {
                    didApplyPolicyFilterHook = true
                    selectedPolicyTags = selectedCategory == .hotel ? [.indoorOk] : [.largeDogOk]
                }
                #endif
                consumePendingMapFocusTargetIfNeeded()
                walkManager.requestLocationPermission()
                locationHelper.requestCurrentLocation()
                let initialTask = startSpotsLoad(near: locationHelper.currentCoordinate)
                await initialTask.value
                #if DEBUG
                await applyBatch4DebugHooksIfNeeded()
                #endif
            }
            .onChange(of: selectedCategory) { _, _ in
                triggerLoadSpots(near: locationHelper.currentCoordinate)
            }
            .onChange(of: selectedPolicyTags) { _, _ in
                triggerLoadSpots(near: locationHelper.currentCoordinate)
            }
            .onChange(of: verificationFilter) { _, _ in
                triggerLoadSpots(near: locationHelper.currentCoordinate)
            }
            .onChange(of: session.pendingMapFocusTarget) { _, _ in
                consumePendingMapFocusTargetIfNeeded()
            }
            .onChange(of: locationHelper.locationUpdateCounter) { _, _ in
                guard let coord = locationHelper.currentCoordinate else { return }
                if !hasCenteredOnUserLocation || pendingManualRecenter {
                    hasCenteredOnUserLocation = true
                    pendingManualRecenter = false
                    centerMap(onWGS84: coord, spanDelta: 0.04)
                    triggerLoadSpots(near: coord, keepCamera: true)
                }
            }
            .onDisappear {
                mapAppeared = false
                spotsLoadTask?.cancel()
            }
            .sheet(item: $selectedSpot) { spot in
                spotDetailSheetContent(for: spot)
            }
            .sheet(isPresented: $showWalkSheet) {
                WalkTrackerSheet(
                    walkManager: walkManager,
                    session: session,
                    repo: repo,
                    fallbackCoordinate: locationHelper.currentCoordinate ?? visibleCenterWGS84
                )
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
            .sheet(isPresented: $showAddSpotSheet) {
                AddSpotSheet(
                    session: session,
                    repo: repo,
                    defaultCoordinateWGS84: locationHelper.currentCoordinate ?? walkManager.currentCoordinate ?? visibleCenterWGS84
                ) { created in
                    spots.removeAll { $0.id == created.id }
                    spots.insert(created, at: 0)
                    focusOnSpot(created)
                    triggerLoadSpots(near: locationHelper.currentCoordinate, keepCamera: true, ensureIncluded: created)
                }
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
            .sheet(isPresented: $showWalkHistorySheet) {
                WalkHistorySheet(session: session, repo: repo)
                    .presentationDetents([.large])
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .sheet(item: $publishGuidePayload) { payload in
                PublishWalkAsGuideSheet(
                    walkId: payload.walkId,
                    distanceMeters: payload.distanceMeters,
                    durationSeconds: payload.durationSeconds,
                    routePointCount: payload.routePointCount,
                    startCoordinate: payload.startCoordinate,
                    defaultTitle: payload.defaultTitle,
                    session: session,
                    repo: repo
                )
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
        }
    }

    @ViewBuilder
    private var topFilterOverlay: some View {
        VStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: 10) {
                MapSearchCapsule(
                    isChinese: session.isChinese,
                    searchText: appliedSearchQuery
                ) { query in
                    if appliedSearchQuery != query {
                        appliedSearchQuery = query
                    }
                }

                Button {
                    session.hapticSelectionCount &+= 1
                    session.requireLogin {
                        showWalkHistorySheet = true
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.inkPrimary)
                        .frame(width: 44, height: 44)
                        .background(Theme.card, in: Circle())
                        .mettageCardShadow()
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .accessibilityLabel(session.t("遛宠记录", "Walk history"))

                Button {
                    session.hapticSelectionCount &+= 1
                    session.requireLogin {
                        showAddSpotSheet = true
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.action)
                        .frame(width: 44, height: 44)
                        .background(Theme.card, in: Circle())
                        .mettageCardShadow()
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .accessibilityLabel(session.t("推荐新地点", "Recommend a spot"))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    MapCategoryPill(
                        title: session.t("全部", "All"),
                        icon: "map.fill",
                        isSelected: selectedCategory == nil
                    ) {
                        selectCategory(nil)
                    }

                    ForEach(PetSpotCategory.allCases) { cat in
                        MapCategoryPill(
                            title: cat.displayName(isChinese: session.isChinese),
                            icon: cat.symbolName,
                            isSelected: selectedCategory == cat
                        ) {
                            selectCategory(cat)
                        }
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 4)
            }

            MapPolicyAndVerificationBar(
                isChinese: session.isChinese,
                verificationFilter: verificationFilter,
                selectedPolicyTags: selectedPolicyTags,
                onToggleVerifiedOnly: toggleVerifiedOnly,
                onToggleAcceptedSize: toggleAcceptedPetSize,
                onTogglePolicyTag: togglePolicyTag
            )

            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.top, Theme.Spacing.sm)
    }

    @ViewBuilder
    private func spotDetailSheetContent(for selected: PetSpotDto) -> some View {
        let latestSpot = Self.resolvedSpot(for: selected, in: spots)
        SpotDetailSheet(
            spot: latestSpot,
            session: session,
            repo: repo
        ) { spotId, updatedSummary in
            updateSpotSummary(spotId: spotId, summary: updatedSummary)
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    nonisolated static func resolvedSpot(for selected: PetSpotDto, in spots: [PetSpotDto]) -> PetSpotDto {
        spots.first(where: { $0.id == selected.id }) ?? selected
    }

    private func recenterOnUserLocation() {
        session.hapticSelectionCount &+= 1
        if let coord = locationHelper.currentCoordinate ?? walkManager.currentCoordinate {
            hasCenteredOnUserLocation = true
            pendingManualRecenter = false
            centerMap(onWGS84: coord, spanDelta: 0.04)
            triggerLoadSpots(near: coord, keepCamera: true)
            locationHelper.requestCurrentLocation()
        } else {
            pendingManualRecenter = true
            locationHelper.requestCurrentLocation()
            if locationHelper.authorizationStatus == .denied || locationHelper.authorizationStatus == .restricted {
                session.showToast(
                    icon: "location.slash.fill",
                    text: session.t("请在系统设置中开启定位权限", "Please enable Location access in Settings"),
                    tint: Theme.accentHeart
                )
            }
        }
    }

    private func centerMap(onWGS84 coord: CLLocationCoordinate2D, spanDelta: Double) {
        visibleCenterWGS84 = coord
        let displayCoord = CoordinateTransform.displayCoordinate(fromWGS84: coord)
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: displayCoord,
                    span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
                )
            )
        }
    }

    private func updateSpotSummary(spotId: String, summary: SpotReviewSummaryDto) {
        if let idx = spots.firstIndex(where: { $0.id == spotId }) {
            let updated = spots[idx].updatingSummary(summary)
            spots[idx] = updated
            if selectedSpot?.id == spotId {
                selectedSpot = updated
            }
        }
    }

    private func selectCategory(_ cat: PetSpotCategory?) {
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            selectedCategory = cat
        }
    }

    private func togglePolicyTag(_ tag: PetSpotPolicyTag) {
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            if selectedPolicyTags.contains(tag) {
                selectedPolicyTags.remove(tag)
            } else {
                selectedPolicyTags.insert(tag)
            }
        }
    }

    private func toggleVerifiedOnly() {
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            verificationFilter.verifiedOnly.toggle()
        }
    }

    private func toggleAcceptedPetSize(_ size: SpotAcceptedPetSize) {
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            if verificationFilter.acceptedPetSize == size {
                verificationFilter.acceptedPetSize = nil
            } else {
                verificationFilter.acceptedPetSize = size
            }
        }
    }

    private func consumePendingMapFocusTargetIfNeeded() {
        guard let target = session.pendingMapFocusTarget else { return }
        session.pendingMapFocusTarget = nil
        activateGuideFocusTarget(target)
    }

    private func activateGuideFocusTarget(_ target: MapFocusTarget) {
        hasCenteredOnUserLocation = true
        let wgsCoord = CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            focusedGuideTarget = target
        }

        if target.routePoints.count >= 2 {
            let displayCoords = target.routePoints.map {
                CoordinateTransform.displayCoordinate(
                    fromWGS84: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
                )
            }
            let lats = displayCoords.map(\.latitude)
            let lngs = displayCoords.map(\.longitude)
            let minLat = lats.min() ?? wgsCoord.latitude
            let maxLat = lats.max() ?? wgsCoord.latitude
            let minLng = lngs.min() ?? wgsCoord.longitude
            let maxLng = lngs.max() ?? wgsCoord.longitude
            let latDelta = max(0.012, (maxLat - minLat) * 1.45)
            let lngDelta = max(0.012, (maxLng - minLng) * 1.45)
            // Shift center slightly south so the polyline frames cleanly above the bottom sheet + guide bar
            let center = CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2 - latDelta * 0.14,
                longitude: (minLng + maxLng) / 2
            )
            visibleCenterWGS84 = CoordinateTransform.wgs84Coordinate(fromDisplay: center)
            withAnimation(.easeInOut(duration: 0.4)) {
                cameraPosition = .region(
                    MKCoordinateRegion(
                        center: center,
                        span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lngDelta)
                    )
                )
            }
        } else {
            centerMap(onWGS84: wgsCoord, spanDelta: 0.025)
        }

        triggerLoadSpots(near: wgsCoord, keepCamera: true)
    }

    #if DEBUG
    private func applyBatch4DebugHooksIfNeeded() async {
        let args = ProcessInfo.processInfo.arguments

        if !didApplyGuidePolylineHook, args.contains("-mettageGuidePolylinePreview") {
            didApplyGuidePolylineHook = true
            var chosenGuide: TravelGuideDto?
            if let remote = repo as? RemoteDataRepository,
               let response = try? await remote.fetchTravelGuides(category: nil, query: nil, limit: 5, cursor: nil) {
                chosenGuide = response.data.first(where: { $0.routePoints.count >= 2 })
            }
            if chosenGuide == nil {
                chosenGuide = ExploreFallbackData.travelGuides.first(where: { $0.routePoints.count >= 2 })
                    ?? ExploreFallbackData.travelGuides.first
            }
            if let guide = chosenGuide {
                let startLat = guide.startLat ?? guide.routePoints.first?.lat ?? Self.defaultCenterWGS84.latitude
                let startLng = guide.startLng ?? guide.routePoints.first?.lng ?? Self.defaultCenterWGS84.longitude
                let target = MapFocusTarget(
                    latitude: startLat,
                    longitude: startLng,
                    title: guide.title,
                    destination: guide.destination.isEmpty ? nil : guide.destination,
                    distanceKm: guide.distanceKm,
                    routePoints: guide.routePoints
                )
                activateGuideFocusTarget(target)
            }
        }

        if !didApplyOpenPublishWalkHook, args.contains("-mettageOpenPublishWalkGuide") {
            didApplyOpenPublishWalkHook = true
            var chosenWalk: WalkSessionDto?
            if let remote = repo as? RemoteDataRepository {
                chosenWalk = (try? await remote.fetchWalksRemotely(petId: nil))?.first
            }
            if let walk = chosenWalk {
                let points = walk.publicRoutePoints ?? walk.routePoints ?? []
                let startCoord = points.first.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                let defaultTitle: String
                if let caption = walk.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
                    defaultTitle = caption
                } else {
                    defaultTitle = session.t(
                        String(format: "城市遛宠 %.1f km 实测路线", max(0.1, walk.distanceMeters / 1000.0)),
                        String(format: "City Pet Walk %.1f km", max(0.1, walk.distanceMeters / 1000.0))
                    )
                }
                publishGuidePayload = PublishWalkGuideLaunchPayload(
                    walkId: walk.id,
                    distanceMeters: walk.distanceMeters,
                    durationSeconds: walk.durationSeconds,
                    routePointCount: max(points.count, 2),
                    startCoordinate: startCoord,
                    defaultTitle: defaultTitle
                )
            } else {
                publishGuidePayload = PublishWalkGuideLaunchPayload(
                    walkId: nil,
                    distanceMeters: 3200,
                    durationSeconds: 42 * 60,
                    routePointCount: 12,
                    startCoordinate: CLLocationCoordinate2D(latitude: 31.1829, longitude: 121.4596),
                    defaultTitle: session.t("徐汇滨江日落 3.2 km 遛宠环线", "Xuhui Riverside 3.2 km Sunset Walk")
                )
            }
        }
    }
    #endif

    private func focusOnSpot(_ spot: PetSpotDto) {
        selectedSpot = spot
        let displayCoord = CoordinateTransform.displayCoordinate(
            fromWGS84: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
        )
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: displayCoord,
                    span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                )
            )
        }
    }

    private func visibleSpots() -> [PetSpotDto] {
        let verifiedMatches = verificationFilter.filter(spots)
        let q = appliedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let searchMatches: [PetSpotDto]
        if q.isEmpty {
            searchMatches = verifiedMatches
        } else {
            searchMatches = verifiedMatches.filter { spot in
                spot.name.lowercased().contains(q)
                    || (spot.address?.lowercased().contains(q) ?? false)
                    || (spot.city?.lowercased().contains(q) ?? false)
                    || (spot.petFriendlyNotes?.lowercased().contains(q) ?? false)
            }
        }
        let region = visibleMapRegion
        return searchMatches.filter { spot in
            let display = CoordinateTransform.displayCoordinate(
                fromWGS84: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
            )
            return MapAnnotationViewport.contains(
                latitude: display.latitude,
                longitude: display.longitude,
                centerLatitude: region.center.latitude,
                centerLongitude: region.center.longitude,
                spanLatitude: region.span.latitudeDelta,
                spanLongitude: region.span.longitudeDelta
            )
        }
    }

    private func filteredFallbackSpots(
        category: PetSpotCategory?,
        policyTags: Set<PetSpotPolicyTag>,
        verificationFilter activeVerification: SpotVerificationFilter
    ) -> [PetSpotDto] {
        Self.offlineFallbackSpots.filter { spot in
            let matchesCategory = category == nil || spot.spotCategory == category
            let matchesPolicy = policyTags.isEmpty || policyTags.isSubset(of: Set(spot.policyTags))
            let matchesVerification = activeVerification.matches(spot)
            return matchesCategory && matchesPolicy && matchesVerification
        }
    }

    @discardableResult
    private func startSpotsLoad(
        near coord: CLLocationCoordinate2D? = nil,
        keepCamera: Bool = false,
        ensureIncluded: PetSpotDto? = nil
    ) -> Task<Void, Never> {
        spotsLoadTask?.cancel()
        spotsLoadGeneration &+= 1
        let generation = spotsLoadGeneration
        let task = Task {
            await loadSpots(
                near: coord,
                keepCamera: keepCamera,
                ensureIncluded: ensureIncluded,
                generation: generation
            )
        }
        spotsLoadTask = task
        return task
    }

    private func triggerLoadSpots(
        near coord: CLLocationCoordinate2D? = nil,
        keepCamera: Bool = false,
        ensureIncluded: PetSpotDto? = nil
    ) {
        _ = startSpotsLoad(near: coord, keepCamera: keepCamera, ensureIncluded: ensureIncluded)
    }

    private func loadSpots(
        near coord: CLLocationCoordinate2D? = nil,
        keepCamera: Bool = false,
        ensureIncluded: PetSpotDto? = nil,
        generation: UInt64
    ) async {
        let categorySnapshot = selectedCategory
        let policyTagsSetSnapshot = selectedPolicyTags
        let activePolicyTags = PetSpotPolicyTag.allCases.filter { policyTagsSetSnapshot.contains($0) }
        let verificationSnapshot = verificationFilter
        let verifiedOnlyParam: Bool? = verificationSnapshot.verifiedOnly ? true : nil

        guard let remote = repo as? RemoteDataRepository else {
            guard !Task.isCancelled, generation == spotsLoadGeneration else { return }
            spots = filteredFallbackSpots(
                category: categorySnapshot,
                policyTags: policyTagsSetSnapshot,
                verificationFilter: verificationSnapshot
            )
            if let currentSelected = selectedSpot {
                let refreshed = Self.resolvedSpot(for: currentSelected, in: spots)
                if refreshed != currentSelected {
                    selectedSpot = refreshed
                }
            }
            applyOpenFirstSpotHookIfNeeded()
            return
        }
        isLoadingSpots = true
        do {
            var fetched = try await remote.fetchMapSpots(
                lat: coord?.latitude,
                lng: coord?.longitude,
                radiusMeters: 50000,
                category: categorySnapshot,
                source: nil,
                policyTags: activePolicyTags,
                verifiedOnly: verifiedOnlyParam,
                acceptedPetSize: verificationSnapshot.acceptedPetSize,
                openArea: verificationSnapshot.openArea,
                limit: 50
            )
            guard !Task.isCancelled, generation == spotsLoadGeneration else { return }
            // If GPS coordinate is far from seeded regions (e.g. simulator default), retry without lat/lng filter
            if fetched.isEmpty, coord != nil {
                fetched = try await remote.fetchMapSpots(
                    lat: nil,
                    lng: nil,
                    radiusMeters: 50000,
                    category: categorySnapshot,
                    source: nil,
                    policyTags: activePolicyTags,
                    verifiedOnly: verifiedOnlyParam,
                    acceptedPetSize: verificationSnapshot.acceptedPetSize,
                    openArea: verificationSnapshot.openArea,
                    limit: 50
                )
                guard !Task.isCancelled, generation == spotsLoadGeneration else { return }
            }
            if let ensureIncluded,
               (categorySnapshot == nil || ensureIncluded.spotCategory == categorySnapshot),
               (policyTagsSetSnapshot.isEmpty || policyTagsSetSnapshot.isSubset(of: Set(ensureIncluded.policyTags))),
               verificationSnapshot.matches(ensureIncluded),
               !fetched.contains(where: { $0.id == ensureIncluded.id }) {
                fetched.insert(ensureIncluded, at: 0)
            }
            spots = fetched
            if let currentSelected = selectedSpot {
                let refreshed = Self.resolvedSpot(for: currentSelected, in: fetched)
                if refreshed != currentSelected {
                    selectedSpot = refreshed
                }
            }
            isLoadingSpots = false
            if !keepCamera, !hasCenteredOnUserLocation, let first = fetched.first, selectedSpot == nil {
                let firstCoord = CoordinateTransform.displayCoordinate(
                    fromWGS84: CLLocationCoordinate2D(latitude: first.latitude, longitude: first.longitude)
                )
                cameraPosition = .region(
                    MKCoordinateRegion(
                        center: firstCoord,
                        span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
                    )
                )
            }
            applyOpenFirstSpotHookIfNeeded()
        } catch {
            if Task.isCancelled || error is CancellationError || generation != spotsLoadGeneration {
                return
            }
            isLoadingSpots = false
            if spots.isEmpty {
                spots = filteredFallbackSpots(
                    category: categorySnapshot,
                    policyTags: policyTagsSetSnapshot,
                    verificationFilter: verificationSnapshot
                )
            }
            applyOpenFirstSpotHookIfNeeded()
        }
    }

    private func applyOpenFirstSpotHookIfNeeded() {
        #if DEBUG
        if !didApplyOpenFirstSpotHook,
           ProcessInfo.processInfo.arguments.contains("-mettageOpenFirstSpot"),
           let first = visibleSpots().first ?? spots.first {
            didApplyOpenFirstSpotHook = true
            selectedSpot = first
        }
        #endif
    }

    private func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000)
        }
        return "\(Int(meters)) m"
    }

    nonisolated static let offlineFallbackSpots: [PetSpotDto] = [
        PetSpotDto(
            id: "demo-park-1",
            name: "西岸滨江宠物草坪",
            category: "park",
            source: "curated",
            latitude: 31.1865,
            longitude: 121.4622,
            address: "上海市徐汇区龙腾大道",
            city: "Shanghai",
            petFriendlyNotes: "大片开阔草坪与饮水点，适合狗狗社交奔跑",
            tags: ["large_dog_ok", "fenced", "off_leash", "water_bowls"],
            attribution: nil,
            distanceMeters: 620,
            averageRating: 4.8,
            reviewCount: 3
        ),
        PetSpotDto(
            id: "demo-cafe-1",
            name: "小院咖啡 · 宠物友好",
            category: "cafe",
            source: "curated",
            latitude: 31.2089,
            longitude: 121.4480,
            address: "上海市静安区安福路",
            city: "Shanghai",
            petFriendlyNotes: "室内外均欢迎牵绳毛孩子，提供免费爪爪水碗",
            tags: ["indoor_ok", "water_bowls", "stroller_ok", "no_pet_fee"],
            attribution: nil,
            distanceMeters: 1280,
            averageRating: 4.7,
            reviewCount: 2
        ),
        PetSpotDto(
            id: "demo-hotel-1",
            name: "森屿宠物友好酒店",
            category: "hotel",
            source: "curated",
            latitude: 31.1982,
            longitude: 121.4510,
            address: "上海市徐汇区衡山路",
            city: "Shanghai",
            petFriendlyNotes: "提供专属宠物窝垫、食盆与草坪散步区，欢迎猫狗同行入住",
            tags: ["indoor_ok", "cat_friendly", "large_dog_ok", "no_pet_fee"],
            attribution: nil,
            distanceMeters: 940,
            averageRating: 4.9,
            reviewCount: 4
        ),
    ]
}

// MARK: - Map Subviews

private struct MapSearchCapsule: View {
    let isChinese: Bool
    let searchText: String
    let onQueryChange: (String) -> Void

    @State private var draftText: String

    init(
        isChinese: Bool,
        searchText: String,
        onQueryChange: @escaping (String) -> Void
    ) {
        self.isChinese = isChinese
        self.searchText = searchText
        self.onQueryChange = onQueryChange
        _draftText = State(initialValue: searchText)
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .accessibilityHidden(true)

            TextField(
                isChinese ? "寻找宠物友好去处" : "Find pet-friendly places",
                text: $draftText
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit {
                onQueryChange(draftText)
            }

            if !draftText.isEmpty {
                Button {
                    draftText = ""
                    onQueryChange("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .accessibilityLabel(isChinese ? "清除搜索内容" : "Clear search")
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .frame(height: 44)
        .background(Theme.card, in: Capsule())
        .mettageCardShadow()
        .task(id: draftText) {
            guard draftText != searchText else { return }
            if draftText.isEmpty {
                onQueryChange("")
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, draftText != searchText else { return }
            onQueryChange(draftText)
        }
    }
}

private struct MapCategoryPill: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(isSelected ? Theme.action : Theme.card, in: Capsule())
                .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct MapPolicyAndVerificationBar: View {
    let isChinese: Bool
    let verificationFilter: SpotVerificationFilter
    let selectedPolicyTags: Set<PetSpotPolicyTag>
    let onToggleVerifiedOnly: () -> Void
    let onToggleAcceptedSize: (SpotAcceptedPetSize) -> Void
    let onTogglePolicyTag: (PetSpotPolicyTag) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                MapPolicyTagPill(
                    title: isChinese ? "已核实" : "Verified",
                    icon: "checkmark.seal.fill",
                    isSelected: verificationFilter.verifiedOnly,
                    action: onToggleVerifiedOnly
                )

                ForEach(SpotAcceptedPetSize.allCases) { size in
                    MapPolicyTagPill(
                        title: size.filterChipLabel(isChinese: isChinese),
                        icon: size.symbolName,
                        isSelected: verificationFilter.acceptedPetSize == size
                    ) {
                        onToggleAcceptedSize(size)
                    }
                }

                Capsule()
                    .fill(Theme.hairline)
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 2)
                    .accessibilityHidden(true)

                ForEach(PetSpotPolicyTag.allCases) { tag in
                    MapPolicyTagPill(
                        title: tag.label(isChinese: isChinese),
                        icon: tag.symbolName,
                        isSelected: selectedPolicyTags.contains(tag)
                    ) {
                        onTogglePolicyTag(tag)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }
}

private struct MapPolicyTagPill: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? .white : Theme.action)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? Theme.hero : Theme.canvas.opacity(0.96))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? Theme.action.opacity(0.4) : Theme.hero.opacity(0.28), lineWidth: 1)
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.95))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct TrailheadFocusBanner: View {
    let target: MapFocusTarget
    let isChinese: Bool
    let onStartWalk: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.tint)
                        .frame(width: 34, height: 34)
                    Image(systemName: target.routePoints.count >= 2 ? "point.topleft.down.curvedto.point.bottomright.up.fill" : "flag.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.action)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(target.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if let km = target.distanceKm, km > 0 {
                            Text(String(format: "%.1f km", km))
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.action)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.tint, in: Capsule())
                        }

                        if target.routePoints.count >= 2 {
                            Text(isChinese ? "参考路线 · \(target.routePoints.count)点" : "Route · \(target.routePoints.count) pts")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.hero)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.surfaceMuted, in: Capsule())
                        } else if let destination = target.destination, !destination.isEmpty {
                            Text(destination)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)
            }

            HStack(spacing: 8) {
                Button(action: onStartWalk) {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: 12, weight: .bold))
                        Text(isChinese ? "开始沿线遛宠" : "Walk This Route")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))

                Button(action: onDismiss) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isChinese ? "清除参考线" : "Clear Route")
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.surfaceMuted, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .accessibilityLabel(isChinese ? "清除参考线" : "Clear reference route")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.card.opacity(0.98), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.hero.opacity(0.26), lineWidth: 1)
        )
        .mettageCardShadow()
    }
}

private struct SpotMapPinView: View {
    let spot: PetSpotDto
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(spacing: 2) {
                ZStack {
                    Circle()
                        .fill(isSelected ? Theme.action : Theme.hero)
                        .frame(width: isSelected ? 38 : 34, height: isSelected ? 38 : 34)
                    Image(systemName: spot.spotCategory.symbolName)
                        .font(.system(size: isSelected ? 15 : 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(2)
                .background(Theme.card, in: Circle())

                Circle()
                    .fill(isSelected ? Theme.action : Theme.hero)
                    .frame(width: 6, height: 6)
            }

            Text(spot.name)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Theme.card, in: Capsule())
        }
        .shadow(color: Color.black.opacity(0.10), radius: 3, x: 0, y: 1.5)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
    }
}

private struct NearbySpotCard: View {
    let spot: PetSpotDto
    let distanceText: String?
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: Theme.Spacing.md) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.tint)
                            .frame(width: 44, height: 44)
                        Image(systemName: spot.spotCategory.symbolName)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.action)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(spot.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.inkPrimary)
                                .lineLimit(1)

                            if spot.isOfficiallyVerified {
                                HStack(spacing: 3) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(isChinese ? "已核实" : "Verified")
                                        .font(.system(size: 10, weight: .semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.action, in: Capsule())
                            }
                        }

                        HStack(spacing: 6) {
                            if let count = spot.reviewCount, count > 0, let avg = spot.averageRating {
                                HStack(spacing: 2) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(Theme.honey)
                                    Text(String(format: "%.1f (%d)", avg, count))
                                        .font(Theme.Typography.metaSemibold)
                                        .foregroundStyle(Theme.inkPrimary)
                                }
                                .fixedSize(horizontal: true, vertical: false)

                                Text("·")
                                    .font(Theme.Typography.meta)
                                    .foregroundStyle(Theme.inkTertiary)
                            }

                            if let distanceText {
                                Text(distanceText)
                                    .font(Theme.Typography.metaSemibold)
                                    .foregroundStyle(Theme.hero)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text("·")
                                    .font(Theme.Typography.meta)
                                    .foregroundStyle(Theme.inkTertiary)
                            }

                            Text(
                                spot.petFriendlyNotes?.isEmpty == false
                                    ? (spot.petFriendlyNotes ?? "")
                                    : (spot.address ?? spot.spotCategory.displayName(isChinese: isChinese))
                            )
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 3) {
                        Text(isChinese ? "查看详情" : "Details")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Theme.action, in: Capsule())
                }

                if !spot.policyTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(spot.policyTags.prefix(4))) { tag in
                                HStack(spacing: 3) {
                                    Image(systemName: tag.symbolName)
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(tag.label(isChinese: isChinese))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundStyle(Theme.action)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Theme.tint, in: Capsule())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .mettageCardSurface(cornerRadius: 20, fill: Theme.card)
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .accessibilityLabel(spot.name)
    }
}

// MARK: - Spot Detail Sheet

private struct ReviewPhotoLightboxState: Identifiable {
    let id = UUID()
    let items: [PostMediaItem]
    let startIndex: Int
}

private struct SpotDetailSheet: View {
    let spot: PetSpotDto
    let session: AppSession
    let repo: DataRepository
    var onSummaryUpdated: ((String, SpotReviewSummaryDto) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var reviews: [PetSpotReviewDto] = []
    @State private var summary: SpotReviewSummaryDto
    @State private var isLoadingReviews: Bool = false
    @State private var showReviewForm: Bool = false
    @State private var draftRating: Int = 5
    @State private var reviewDraft = SpotReviewDraftBuffer()
    @State private var reviewComposerResetID = UUID()
    @State private var reviewTextIsSubmittable = false
    @State private var selectedQuickTags: Set<SpotReviewQuickTag> = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var uploadedReviewMedia: [PostMediaItem] = []
    @State private var isUploadingReviewPhotos: Bool = false
    @State private var isSubmittingReview: Bool = false
    @State private var reviewErrorMessage: String? = nil
    @State private var lightboxState: ReviewPhotoLightboxState? = nil

    init(
        spot: PetSpotDto,
        session: AppSession,
        repo: DataRepository,
        onSummaryUpdated: ((String, SpotReviewSummaryDto) -> Void)? = nil
    ) {
        self.spot = spot
        self.session = session
        self.repo = repo
        self.onSummaryUpdated = onSummaryUpdated
        _summary = State(
            initialValue: SpotReviewSummaryDto(
                averageRating: spot.averageRating,
                reviewCount: spot.reviewCount ?? 0
            )
        )
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-mettageOpenSpotReviewComposer") {
            _showReviewForm = State(initialValue: true)
        }
        #endif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    HStack(spacing: Theme.Spacing.md) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Theme.tint)
                                .frame(width: 56, height: 56)
                            Image(systemName: spot.spotCategory.symbolName)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(Theme.action)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(spot.name)
                                .font(Theme.Typography.display)
                                .foregroundStyle(Theme.inkPrimary)
                            Text(spot.spotCategory.displayName(isChinese: session.isChinese))
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(Theme.hero)
                        }
                    }

                    if let address = spot.address, !address.isEmpty {
                        Label(address, systemImage: "mappin.and.ellipse")
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkSecondary)
                    }

                    // Officially verified venue/clinic rules (strictly separate from user reviews below)
                    SpotVerifiedPolicyCardView(spot: spot, session: session)

                    if let notes = spot.petFriendlyNotes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(session.t("宠物友好说明", "Pet-Friendly Notes"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkPrimary)
                            Text(notes)
                                .font(Theme.Typography.body)
                                .foregroundStyle(Theme.inkSecondary)
                                .lineSpacing(4)
                        }
                        .padding(Theme.Spacing.base)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                        .mettageCardShadow()
                    }

                    if !spot.policyTags.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(session.t("宠物友好政策", "Pet-Friendly Policies"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkPrimary)

                            PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                                ForEach(spot.policyTags) { tag in
                                    HStack(spacing: 5) {
                                        Image(systemName: tag.symbolName)
                                            .font(.system(size: 11.5, weight: .semibold))
                                        Text(tag.label(isChinese: session.isChinese))
                                            .font(Theme.Typography.metaSemibold)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .foregroundStyle(Theme.action)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(Theme.tint, in: Capsule())
                                }
                            }
                        }
                    }

                    let customTags = (spot.tags ?? []).filter { PetSpotPolicyTag.matched(from: [$0]).isEmpty }
                    if !customTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Theme.Spacing.sm) {
                                ForEach(customTags, id: \.self) { tag in
                                    Text("#\(tag)")
                                        .font(Theme.Typography.metaSemibold)
                                        .foregroundStyle(Theme.hero)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(Theme.surfaceMuted, in: Capsule())
                                }
                            }
                        }
                    }

                    Divider()
                        .overlay(Theme.hairline)
                        .padding(.vertical, 2)

                    // Warm cream rating summary banner + "写评价" CTA
                    reviewSummaryBanner

                    if showReviewForm {
                        reviewComposerCard
                    }

                    // UGC Reviews List
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        HStack {
                            Text(session.t("毛孩子实测评价", "Pet Parent Reviews"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkPrimary)
                            Spacer()
                            if summary.reviewCount > 0 {
                                Text(session.t("共 \(summary.reviewCount) 条", "\(summary.reviewCount) total"))
                                    .font(Theme.Typography.meta)
                                    .foregroundStyle(Theme.inkTertiary)
                            }
                        }

                        if isLoadingReviews && reviews.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView().tint(Theme.action)
                                Spacer()
                            }
                            .padding(.vertical, Theme.Spacing.lg)
                        } else if reviews.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "text.bubble")
                                    .font(.system(size: 24, weight: .light))
                                    .foregroundStyle(Theme.hero)
                                Text(session.t("还没有评价，来分享你和毛孩子的体验吧", "No reviews yet. Share your visit with your pet!"))
                                    .font(Theme.Typography.meta)
                                    .foregroundStyle(Theme.inkSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Theme.Spacing.lg)
                            .padding(.horizontal, Theme.Spacing.base)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .mettageCardShadow()
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(reviews) { review in
                                    SpotReviewCard(
                                        review: review,
                                        isChinese: session.isChinese
                                    ) { photoUrls, index in
                                        let items = photoUrls.map { PostMediaItem.remoteURL($0) }
                                        lightboxState = ReviewPhotoLightboxState(items: items, startIndex: index)
                                    }
                                }
                            }
                        }
                    }

                    if let attribution = spot.attribution, !attribution.isEmpty {
                        Text(attribution)
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkTertiary)
                    }
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("地点详情", "Spot Details"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("完成", "Done")) { dismiss() }
                }
            }
            .task {
                await loadReviews()
            }
            .fullScreenCover(item: $lightboxState) { state in
                FullScreenMediaViewer(
                    items: state.items,
                    isChinese: session.isChinese,
                    currentIndex: state.startIndex
                )
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    private var reviewSummaryBanner: some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let avg = summary.averageRating, summary.reviewCount > 0 {
                        Text(String(format: "%.1f", avg))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.inkPrimary)
                    } else {
                        Text(session.t("暂无评分", "New"))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Theme.inkPrimary)
                    }

                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            let filled = (summary.averageRating ?? 0) >= Double(star) - 0.25 && summary.reviewCount > 0
                            Image(systemName: filled ? "star.fill" : "star")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(filled ? Theme.honey : Theme.inkTertiary.opacity(0.45))
                        }
                    }
                    .accessibilityHidden(true)
                }

                Text(
                    summary.reviewCount > 0
                        ? session.t("\(summary.reviewCount) 位宠友已评价", "\(summary.reviewCount) pet parent reviews")
                        : session.t("成为第一位评价的宠友", "Be the first to review this spot")
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
            }

            Spacer(minLength: 8)

            Button {
                session.hapticSelectionCount &+= 1
                if showReviewForm {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        showReviewForm = false
                    }
                } else {
                    session.requireLogin {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            showReviewForm = true
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: showReviewForm ? "xmark" : "square.and.pencil")
                        .font(.system(size: 13, weight: .semibold))
                    Text(
                        showReviewForm
                            ? session.t("收起", "Close")
                            : session.t("写评价", "Write a Review")
                    )
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
                }
                .foregroundStyle(showReviewForm ? Theme.inkPrimary : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(showReviewForm ? Theme.surfaceMuted : Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
            .disabled(isSubmittingReview)
            .accessibilityLabel(showReviewForm ? session.t("收起评价表单", "Close review form") : session.t("写评价", "Write a review"))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .mettageCardShadow()
    }

    private var reviewComposerCard: some View {
        let activePet = session.activePet(in: repo)
        let canSubmit = reviewTextIsSubmittable && !isUploadingReviewPhotos && !isSubmittingReview

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 8) {
                Text(session.t("总体评分", "Rating"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer()

                HStack(spacing: 6) {
                    ForEach(1...5, id: \.self) { star in
                        Button {
                            session.hapticSelectionCount &+= 1
                            draftRating = star
                        } label: {
                            Image(systemName: star <= draftRating ? "star.fill" : "star")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(star <= draftRating ? Theme.honey : Theme.inkTertiary.opacity(0.45))
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.9))
                        .disabled(isSubmittingReview)
                        .accessibilityLabel(session.t("\(star) 星", "\(star) stars"))
                    }
                }
            }

            // Quick tags multi-select (up to 6)
            VStack(alignment: .leading, spacing: 8) {
                Text(session.t("快捷标签（可多选）", "Quick Tags"))
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.inkSecondary)

                PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(SpotReviewQuickTag.allCases) { tag in
                        let isSelected = selectedQuickTags.contains(tag)
                        Button {
                            session.hapticSelectionCount &+= 1
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                if isSelected {
                                    selectedQuickTags.remove(tag)
                                } else if selectedQuickTags.count < 6 {
                                    selectedQuickTags.insert(tag)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                Text(tag.label(isChinese: session.isChinese))
                                    .font(Theme.Typography.metaSemibold)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Theme.action : Theme.surfaceMuted)
                            )
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.95))
                        .disabled(isSubmittingReview)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            SpotReviewComposerTextField(
                placeholder: session.t(
                    "分享带毛孩子来这里的真实感受（1-500字）...",
                    "Share your experience with your pet (1–500 chars)..."
                ),
                isSubmitting: isSubmittingReview,
                resetID: reviewComposerResetID,
                initialContent: reviewDraft.content,
                onContentChange: { content in
                    reviewDraft.content = content
                    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
                    let textOK = SpotReviewComposerGate.canSubmit(
                        trimmed: trimmed,
                        isUploadingPhotos: false,
                        isSubmitting: false
                    )
                    if reviewTextIsSubmittable != textOK {
                        reviewTextIsSubmittable = textOK
                    }
                    if reviewErrorMessage != nil {
                        reviewErrorMessage = nil
                    }
                }
            )

            // Real-photo uploader (max 3)
            VStack(alignment: .leading, spacing: 8) {
                let remaining = max(0, 3 - uploadedReviewMedia.count)
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: max(1, remaining),
                    matching: .images
                ) {
                    HStack(spacing: 6) {
                        if isUploadingReviewPhotos {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Theme.action)
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        Text(
                            isUploadingReviewPhotos
                                ? session.t("正在上传实拍图...", "Uploading photos...")
                                : session.t("添加实拍图 (最多3张)", "Add Photos (max 3)")
                        )
                        .font(Theme.Typography.metaSemibold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(remaining == 0 ? Theme.inkTertiary : Theme.action)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(remaining == 0 ? Theme.surfaceMuted : Theme.tint)
                    )
                }
                .disabled(remaining == 0 || isUploadingReviewPhotos || isSubmittingReview)
                .onChange(of: selectedPhotoItems) { _, newItems in
                    guard !newItems.isEmpty else { return }
                    Task { await uploadReviewPhotos(newItems) }
                }

                if !uploadedReviewMedia.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(uploadedReviewMedia) { item in
                                ZStack(alignment: .topTrailing) {
                                    reviewDraftThumbnail(for: item)
                                        .frame(width: 68, height: 68)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    Button {
                                        session.hapticSelectionCount &+= 1
                                        uploadedReviewMedia.removeAll { $0.id == item.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(.white, Theme.inkPrimary.opacity(0.72))
                                    }
                                    .offset(x: 4, y: -4)
                                    .disabled(isSubmittingReview)
                                    .accessibilityLabel(session.t("移除图片", "Remove photo"))
                                }
                                .padding(.top, 4)
                                .padding(.trailing, 4)
                            }
                        }
                    }
                }
            }

            if let reviewErrorMessage {
                Text(reviewErrorMessage)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
            }

            HStack(spacing: Theme.Spacing.sm) {
                if let activePet {
                    HStack(spacing: 6) {
                        PetAvatarView(pet: activePet, size: 22)
                        Text(session.t("以 \(activePet.nickname) 的身份评价", "Reviewing as \(activePet.nickname)"))
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    submitReview()
                } label: {
                    HStack(spacing: 6) {
                        if isSubmittingReview {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }
                        Text(
                            isSubmittingReview
                                ? session.t("发布中...", "Posting...")
                                : session.t("发布评价", "Post Review")
                        )
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(canSubmit ? Theme.action : Theme.inkTertiary.opacity(0.4), in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .disabled(!canSubmit)
                .accessibilityLabel(session.t("发布评价", "Post review"))
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .mettageCardShadow()
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func reviewDraftThumbnail(for item: PostMediaItem) -> some View {
        switch item.kind {
        case .remoteURL, .localFile:
            Color.clear
                .overlay {
                    MettageRemoteImage(
                        source: item.value,
                        role: .thumbnail,
                        contentMode: .fill,
                        placeholder: {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.surfaceMuted)
                                .overlay(ProgressView().controlSize(.small).tint(Theme.action))
                        },
                        failure: {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.surfaceMuted)
                        }
                    )
                }
                .clipped()
        case .preset:
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.tint)
        }
    }

    private func uploadReviewPhotos(_ items: [PhotosPickerItem]) async {
        isUploadingReviewPhotos = true
        reviewErrorMessage = nil
        defer {
            selectedPhotoItems = []
            isUploadingReviewPhotos = false
        }

        let remainingSlots = max(0, 3 - uploadedReviewMedia.count)
        let candidateItems = Array(items.prefix(remainingSlots))
        var payloads: [Data] = []
        payloads.reserveCapacity(candidateItems.count)
        for item in candidateItems {
            if let original = try? await item.loadTransferable(type: Data.self),
               let jpeg = PetPhotoUploadPrep.jpeg(original) {
                payloads.append(jpeg)
            }
        }
        guard !payloads.isEmpty else { return }

        let uploader = session.mediaUploader
        let maxConcurrent = 3
        var results = Array<Result<PostMediaItem, Error>?>(repeating: nil, count: payloads.count)

        _ = try? await withThrowingTaskGroup(of: (Int, Result<PostMediaItem, Error>).self) { group in
            var nextIndex = 0
            let initialCount = min(maxConcurrent, payloads.count)

            for _ in 0..<initialCount {
                let index = nextIndex
                let data = payloads[index]
                nextIndex += 1
                group.addTask {
                    do {
                        let uploaded = try await uploader.uploadImageData(data)
                        return (index, .success(uploaded))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }

            while let (index, outcome) = try await group.next() {
                results[index] = outcome
                if nextIndex < payloads.count {
                    let indexToStart = nextIndex
                    let data = payloads[indexToStart]
                    nextIndex += 1
                    group.addTask {
                        do {
                            let uploaded = try await uploader.uploadImageData(data)
                            return (indexToStart, .success(uploaded))
                        } catch {
                            return (indexToStart, .failure(error))
                        }
                    }
                }
            }
        }

        var uploadedInOrder: [PostMediaItem] = []
        var lastErrorMsg: String?
        for outcome in results {
            switch outcome {
            case .success(let item):
                uploadedInOrder.append(item)
            case .failure(let error):
                lastErrorMsg = (error as? APIError)?.errorDescription ?? error.localizedDescription
            case .none:
                break
            }
        }

        if !uploadedInOrder.isEmpty {
            uploadedReviewMedia.append(contentsOf: uploadedInOrder)
        }
        if let lastErrorMsg {
            reviewErrorMessage = session.t("图片上传失败：\(lastErrorMsg)", "Photo upload failed: \(lastErrorMsg)")
        }
    }

    private func loadReviews() async {
        guard let remote = repo as? RemoteDataRepository else { return }
        isLoadingReviews = true
        defer { isLoadingReviews = false }
        do {
            let response = try await remote.fetchSpotReviews(spotId: spot.id)
            reviews = response.data
            summary = response.summary
            onSummaryUpdated?(spot.id, response.summary)
        } catch {
            // Gracefully stay in offline/fallback state without disrupting spot details.
        }
    }

    private func submitReview() {
        let trimmed = reviewDraft.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SpotReviewComposerGate.canSubmit(
            trimmed: trimmed,
            isUploadingPhotos: isUploadingReviewPhotos,
            isSubmitting: isSubmittingReview
        ) else { return }
        guard let remote = repo as? RemoteDataRepository else {
            reviewErrorMessage = session.t("当前为离线模式，无法提交评价", "Offline mode cannot submit reviews")
            return
        }

        let rating = draftRating
        let selectedTagsSnapshot = selectedQuickTags
        let mediaSnapshot = uploadedReviewMedia
        let photoUrls = mediaSnapshot.map(\.value)
        let quickTags = SpotReviewQuickTag.allCases
            .filter { selectedTagsSnapshot.contains($0) }
            .map(\.rawValue)

        isSubmittingReview = true
        reviewErrorMessage = nil

        let spotId = spot.id
        let activePet = session.activePet(in: repo)
        let authorPetId = activePet?.id ?? session.activePetId

        Task {
            defer { isSubmittingReview = false }
            do {
                let response = try await remote.createSpotReviewRemotely(
                    spotId: spotId,
                    rating: rating,
                    content: trimmed,
                    authorPetId: authorPetId,
                    photoUrls: photoUrls,
                    quickTags: quickTags
                )

                let nextSummary: SpotReviewSummaryDto
                if let updatedSummary = response.summary {
                    nextSummary = updatedSummary
                } else {
                    let nextCount = summary.reviewCount + 1
                    let previousTotal = (summary.averageRating ?? 0) * Double(summary.reviewCount)
                    let nextAvg = (previousTotal + Double(rating)) / Double(nextCount)
                    nextSummary = SpotReviewSummaryDto(averageRating: nextAvg, reviewCount: nextCount)
                }

                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    if let created = response.resolvedReview {
                        reviews.removeAll { $0.id == created.id }
                        reviews.insert(created, at: 0)
                    }
                    summary = nextSummary
                    reviewDraft.content = ""
                    reviewComposerResetID = UUID()
                    reviewTextIsSubmittable = false
                    draftRating = 5
                    selectedQuickTags = []
                    uploadedReviewMedia = []
                    selectedPhotoItems = []
                    showReviewForm = false
                }

                onSummaryUpdated?(spotId, nextSummary)
                session.hapticSuccessCount &+= 1
                session.showToast(
                    icon: "star.circle.fill",
                    text: session.t("评价已发布", "Review posted"),
                    tint: Theme.action
                )
            } catch {
                let msg = (error as? APIError)?.errorDescription ?? error.localizedDescription
                let errorText = session.t("发布失败：\(msg)", "Failed to post: \(msg)")
                reviewErrorMessage = errorText
                session.showToast(
                    icon: "wifi.exclamationmark",
                    text: errorText,
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

private struct SpotReviewComposerTextField: View {
    let placeholder: String
    let isSubmitting: Bool
    let resetID: UUID
    let onContentChange: (String) -> Void

    @State private var draftContent: String

    init(
        placeholder: String,
        isSubmitting: Bool,
        resetID: UUID,
        initialContent: String,
        onContentChange: @escaping (String) -> Void
    ) {
        self.placeholder = placeholder
        self.isSubmitting = isSubmitting
        self.resetID = resetID
        self.onContentChange = onContentChange
        _draftContent = State(initialValue: SpotReviewComposerGate.clampedContent(initialContent))
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextField(placeholder, text: $draftContent, axis: .vertical)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(3...6)
                .disabled(isSubmitting)
                .padding(12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: draftContent) { _, content in
                    let clamped = SpotReviewComposerGate.clampedContent(content)
                    if draftContent != clamped {
                        draftContent = clamped
                    }
                    onContentChange(clamped)
                }

            Text("\(draftContent.count)/500")
                .font(Theme.Typography.meta)
                .foregroundStyle(draftContent.count >= 500 ? Theme.accentHeart : Theme.inkTertiary)
        }
        .onChange(of: resetID) { _, _ in
            draftContent = ""
            onContentChange("")
        }
    }
}

private struct SpotReviewCard: View {
    let review: PetSpotReviewDto
    let isChinese: Bool
    var onTapPhoto: (([String], Int) -> Void)? = nil

    private var petSpeciesBreedBadge: String? {
        guard let pet = review.authorPet else { return nil }
        let normalizedSpecies = pet.species?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let emoji: String
        switch normalizedSpecies {
        case "dog": emoji = "🐶"
        case "cat": emoji = "🐱"
        default: emoji = ""
        }
        let breed = pet.breed?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !emoji.isEmpty && !breed.isEmpty {
            return "\(emoji) \(breed)"
        } else if !breed.isEmpty {
            return breed
        } else if !emoji.isEmpty {
            let label = normalizedSpecies == "cat"
                ? (isChinese ? "猫咪" : "Cat")
                : (isChinese ? "狗狗" : "Dog")
            return "\(emoji) \(label)"
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                SpotReviewAvatarView(authorPet: review.authorPet)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(review.authorPet?.nickname ?? (isChinese ? "毛孩子家长" : "Pet Parent"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(1)

                        if let badge = petSpeciesBreedBadge {
                            Text(badge)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.action)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Theme.tint, in: Capsule())
                        }
                    }

                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= review.rating ? "star.fill" : "star")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(star <= review.rating ? Theme.honey : Theme.inkTertiary.opacity(0.4))
                        }
                    }
                    .accessibilityLabel(isChinese ? "\(review.rating) 星评价" : "\(review.rating) out of 5 stars")
                }

                Spacer(minLength: 6)

                if let createdAt = review.createdAt {
                    Text(createdAt.relativeLabel(isChinese: isChinese))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkTertiary)
                }
            }

            if !review.quickTags.isEmpty {
                PetChipFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(review.quickTags, id: \.self) { rawTag in
                        Text(SpotReviewQuickTag.label(for: rawTag, isChinese: isChinese))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.action)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.tint, in: Capsule())
                    }
                }
            }

            Text(review.content)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if !review.photoUrls.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(review.photoUrls.enumerated()), id: \.offset) { idx, rawUrl in
                            Button {
                                onTapPhoto?(review.photoUrls, idx)
                            } label: {
                                let trimmedUrl = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                                Color.clear
                                    .frame(width: 72, height: 72)
                                    .overlay {
                                        if !trimmedUrl.isEmpty {
                                            MettageRemoteImage(
                                                source: trimmedUrl,
                                                role: .thumbnail,
                                                contentMode: .fill
                                            ) {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(Theme.surfaceMuted)
                                                    .overlay(
                                                        Image(systemName: "photo")
                                                            .font(.system(size: 18, weight: .light))
                                                            .foregroundStyle(Theme.inkTertiary)
                                                    )
                                            }
                                        } else {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(Theme.surfaceMuted)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            .accessibilityLabel(isChinese ? "查看第 \(idx + 1) 张实拍图" : "View photo \(idx + 1)")
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: 18, fill: Theme.card)
    }
}

private struct SpotReviewAvatarView: View {
    let authorPet: SpotReviewAuthorPetDto?

    var body: some View {
        ZStack {
            if let avatarUrl = authorPet?.avatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               !avatarUrl.isEmpty,
               let url = URL(string: avatarUrl),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" || scheme == "file" {
                MettageRemoteImage(
                    url: url,
                    role: .avatarSmall,
                    contentMode: .fill
                ) {
                    monogramFallback
                }
            } else {
                monogramFallback
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(Circle())
    }

    private var monogramFallback: some View {
        let baseColor = Color(hex: authorPet?.avatarColorHex ?? "#65734E")
        let initial = authorPet?.nickname.trimmingCharacters(in: .whitespacesAndNewlines).first.map(String.init)
        return ZStack {
            Circle().fill(baseColor.opacity(0.88))
            if let initial, !initial.isEmpty {
                Text(initial)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }
}

private extension PetSpotDto {
    func updatingSummary(_ summary: SpotReviewSummaryDto) -> PetSpotDto {
        PetSpotDto(
            id: id,
            name: name,
            category: category,
            source: source,
            latitude: latitude,
            longitude: longitude,
            address: address,
            city: city,
            petFriendlyNotes: petFriendlyNotes,
            tags: tags,
            attribution: attribution,
            distanceMeters: distanceMeters,
            averageRating: summary.averageRating,
            reviewCount: summary.reviewCount,
            verifiedPolicy: verifiedPolicy,
            verifiedAt: verifiedAt,
            verifiedBy: verifiedBy
        )
    }
}

// MARK: - Recommend New Spot Sheet

private struct AddSpotSheet: View {
    let session: AppSession
    let repo: DataRepository
    let defaultCoordinateWGS84: CLLocationCoordinate2D
    var onCreated: (PetSpotDto) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var category: PetSpotCategory = .park
    @State private var city: String = ""
    @State private var address: String = ""
    @State private var notes: String = ""
    @State private var selectedPolicyTags: Set<PetSpotPolicyTag> = []
    @State private var isSubmitting: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section(session.t("推荐宠物友好地点", "Recommend a Pet-Friendly Spot")) {
                    TextField(session.t("地点名称（必填）", "Place Name (Required)"), text: $name)
                    Picker(session.t("分类", "Category"), selection: $category) {
                        ForEach(PetSpotCategory.allCases) { cat in
                            Label(cat.displayName(isChinese: session.isChinese), systemImage: cat.symbolName)
                                .tag(cat)
                        }
                    }
                    TextField(session.t("城市（选填）", "City (Optional)"), text: $city)
                    TextField(session.t("地址（选填）", "Address (Optional)"), text: $address)
                    TextField(session.t("宠物友好说明（如：可入室、有水碗）", "Pet-friendly notes"), text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section(session.t("宠物友好政策（可多选）", "Pet-Friendly Policies")) {
                    PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(PetSpotPolicyTag.allCases) { tag in
                            let isSelected = selectedPolicyTags.contains(tag)
                            Button {
                                session.hapticSelectionCount &+= 1
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                    if isSelected {
                                        selectedPolicyTags.remove(tag)
                                    } else {
                                        selectedPolicyTags.insert(tag)
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: tag.symbolName)
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(tag.label(isChinese: session.isChinese))
                                        .font(Theme.Typography.metaSemibold)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? Theme.action : Theme.surfaceMuted)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(session.t("坐标（WGS-84）", "Coordinates (WGS-84)")) {
                    Text(String(format: "%.5f, %.5f", defaultCoordinateWGS84.latitude, defaultCoordinateWGS84.longitude))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .navigationTitle(session.t("推荐新地点", "Add Spot"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submit()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text(session.t("提交", "Submit")).fontWeight(.semibold)
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                }
            }
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    private func submit() {
        guard let remote = repo as? RemoteDataRepository else {
            dismiss()
            return
        }
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                let structuredTags = PetSpotPolicyTag.allCases
                    .filter { selectedPolicyTags.contains($0) }
                    .map(\.rawValue)
                let finalTags = structuredTags.isEmpty
                    ? [category.displayName(isChinese: session.isChinese)]
                    : structuredTags
                let dto = CreateMapSpotRequestDto(
                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                    category: category.rawValue,
                    latitude: defaultCoordinateWGS84.latitude,
                    longitude: defaultCoordinateWGS84.longitude,
                    address: address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : address.trimmingCharacters(in: .whitespacesAndNewlines),
                    city: city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : city.trimmingCharacters(in: .whitespacesAndNewlines),
                    petFriendlyNotes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
                    tags: finalTags
                )
                let created = try await remote.createMapSpotRemotely(dto)
                session.showToast(
                    icon: "mappin.circle.fill",
                    text: session.t("已提交推荐地点", "Spot submitted"),
                    tint: Theme.action
                )
                onCreated(created)
                dismiss()
            } catch {
                let msg = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("提交失败：\(msg)", "Submit failed: \(msg)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

// MARK: - Walk History Sheet

private struct WalkHistorySheet: View {
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss
    @State private var walks: [WalkSessionDto] = []
    @State private var isLoading: Bool = true
    @State private var publishingWalk: WalkSessionDto? = nil

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView().tint(Theme.action)
                } else if walks.isEmpty {
                    VStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(Theme.hero)
                        Text(session.t("还没有遛宠记录", "No walks recorded yet"))
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.inkPrimary)
                    }
                } else {
                    List {
                        ForEach(walks) { walk in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(String(format: "%.2f km · %d %@", walk.distanceMeters / 1000.0, max(1, walk.durationSeconds / 60), session.t("分钟", "min")))
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(Theme.inkPrimary)
                                    if let caption = walk.caption, !caption.isEmpty {
                                        Text(caption)
                                            .font(Theme.Typography.meta)
                                            .foregroundStyle(Theme.inkSecondary)
                                            .lineLimit(1)
                                    }
                                    if let date = walk.createdAt {
                                        Text(date.timelineDateLabel(isChinese: session.isChinese))
                                            .font(Theme.Typography.meta)
                                            .foregroundStyle(Theme.inkTertiary)
                                    }
                                }
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 6) {
                                    Button {
                                        session.hapticSelectionCount &+= 1
                                        publishingWalk = walk
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "paperplane.fill")
                                                .font(.system(size: 10, weight: .bold))
                                            Text(session.t("投稿路书", "Publish Guide"))
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Theme.action, in: Capsule())
                                    }
                                    .buttonStyle(.plain)

                                    Label(
                                        walk.visibility == "private" ? session.t("私密", "Private") : session.t("公开", "Public"),
                                        systemImage: walk.visibility == "private" ? "lock.fill" : "globe"
                                    )
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Theme.hero)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    deleteWalk(walk)
                                } label: {
                                    Label(session.t("删除", "Delete"), systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas)
            .navigationTitle(session.t("遛宠记录", "Walk History"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("完成", "Done")) { dismiss() }
                }
            }
            .task {
                await loadWalks()
            }
            .sheet(item: $publishingWalk) { walk in
                let points = walk.publicRoutePoints ?? walk.routePoints ?? []
                let startCoord = points.first.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                let defaultTitle: String = {
                    if let caption = walk.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
                        return caption
                    }
                    return session.t(
                        String(format: "遛宠实测 %.1f km 路线", max(0.1, walk.distanceMeters / 1000.0)),
                        String(format: "Pet Walk %.1f km Route", max(0.1, walk.distanceMeters / 1000.0))
                    )
                }()
                PublishWalkAsGuideSheet(
                    walkId: walk.id,
                    distanceMeters: walk.distanceMeters,
                    durationSeconds: walk.durationSeconds,
                    routePointCount: points.count,
                    startCoordinate: startCoord,
                    defaultTitle: defaultTitle,
                    session: session,
                    repo: repo
                )
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    private func loadWalks() async {
        guard let remote = repo as? RemoteDataRepository else {
            isLoading = false
            return
        }
        isLoading = true
        defer { isLoading = false }
        walks = (try? await remote.fetchWalksRemotely(petId: nil)) ?? []
    }

    private func deleteWalk(_ walk: WalkSessionDto) {
        guard let remote = repo as? RemoteDataRepository else { return }
        Task {
            do {
                try await remote.deleteWalkRemotely(id: walk.id)
                walks.removeAll { $0.id == walk.id }
            } catch {
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("删除失败", "Delete failed"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}
