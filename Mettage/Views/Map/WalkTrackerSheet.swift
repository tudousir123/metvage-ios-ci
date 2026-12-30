import SwiftUI
import MapKit
import PhotosUI

/// Live pet-walk tracking sheet: multi-pet selection, real-time olive route polyline,
/// snap photos along the walk, public 300m home-privacy trim switch, and one-tap journal post.
struct WalkTrackerSheet: View {
    @Bindable var walkManager: WalkSessionManager
    let session: AppSession
    let repo: DataRepository
    let fallbackCoordinate: CLLocationCoordinate2D

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isUploadingPhoto: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var completedWalk: WalkSessionDto? = nil
    @State private var showPublishGuideSheet: Bool = false

    var body: some View {
        let myPets = session.myPets(in: repo)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    if let savedWalk = completedWalk {
                        walkCompletedCard(savedWalk)
                    } else {
                    // Multi-pet selection
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(session.t("一起出门的毛孩子", "Pets Joining This Walk"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Theme.Spacing.sm) {
                                ForEach(myPets, id: \.id) { pet in
                                    let selected = walkManager.selectedPetIds.contains(pet.id)
                                    Button {
                                        if selected {
                                            if walkManager.selectedPetIds.count > 1 {
                                                walkManager.selectedPetIds.remove(pet.id)
                                            }
                                        } else {
                                            walkManager.selectedPetIds.insert(pet.id)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            PetAvatarView(pet: pet, size: 26)
                                            Text(pet.nickname)
                                                .font(Theme.Typography.label)
                                                .foregroundStyle(selected ? .white : Theme.inkPrimary)
                                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 14))
                                                .foregroundStyle(selected ? .white : Theme.inkTertiary)
                                        }
                                        .padding(.leading, 6)
                                        .padding(.trailing, 12)
                                        .padding(.vertical, 6)
                                        .background(selected ? Theme.action : Theme.card, in: Capsule())
                                        .mettageCardShadow()
                                    }
                                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                                }
                            }
                        }
                    }

                    // Live Route Stats Card
                    HStack(spacing: 0) {
                        metricColumn(
                            value: walkManager.formattedDistanceKm,
                            unit: "km",
                            label: session.t("里程", "Distance")
                        )
                        Rectangle().fill(Theme.hairline).frame(width: 0.5, height: 36)
                        WalkDurationLabel(
                            walkManager: walkManager,
                            label: session.t("时长", "Duration")
                        )
                        Rectangle().fill(Theme.hairline).frame(width: 0.5, height: 36)
                        metricColumn(
                            value: "\(walkManager.photoSpots.count)",
                            unit: "",
                            label: session.t("沿途照片", "Photos")
                        )
                    }
                    .padding(.vertical, Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    // Mini Live Route Preview
                    let displayPoints = previewDisplayCoordinates()
                    Map {
                        if displayPoints.count >= 2 {
                            MapPolyline(coordinates: displayPoints)
                                .stroke(Theme.action, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        } else if let first = displayPoints.first {
                            Annotation("", coordinate: first) {
                                Circle()
                                    .fill(Theme.action)
                                    .frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                            }
                        }
                    }
                    .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))

                    // Recording Controls + Snap Photo along the way
                    HStack(spacing: Theme.Spacing.md) {
                        if !walkManager.isRecording {
                            Button {
                                let ids = walkManager.selectedPetIds.isEmpty
                                    ? Set(myPets.prefix(1).map(\.id))
                                    : walkManager.selectedPetIds
                                walkManager.startWalk(petIds: ids, fallbackCoordinate: fallbackCoordinate)
                            } label: {
                                Label(session.t("开始记录轨迹", "Start Tracking"), systemImage: "play.fill")
                                    .font(Theme.Typography.label)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Theme.action, in: Capsule())
                            }
                            .buttonStyle(ScaleButtonStyle())
                        } else {
                            Button {
                                walkManager.togglePause()
                            } label: {
                                Label(
                                    walkManager.isPaused ? session.t("继续", "Resume") : session.t("暂停", "Pause"),
                                    systemImage: walkManager.isPaused ? "play.fill" : "pause.fill"
                                )
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Theme.surfaceMuted, in: Capsule())
                            }
                            .buttonStyle(ScaleButtonStyle())

                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                HStack(spacing: 6) {
                                    if isUploadingPhoto {
                                        ProgressView().tint(Theme.action)
                                    } else {
                                        Image(systemName: "camera.fill")
                                    }
                                    Text(session.t("边遛边拍", "Add Photo"))
                                        .font(Theme.Typography.label)
                                }
                                .foregroundStyle(Theme.action)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Theme.tint, in: Capsule())
                            }
                            .disabled(isUploadingPhoto)
                        }
                    }

                    // Privacy & Journal Post Options (ADR-001)
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        Text(session.t("可见范围与隐私保护", "Visibility & Privacy"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)

                        Picker("", selection: $walkManager.visibility) {
                            Text(session.t("公开", "Public")).tag(PostVisibility.public)
                            Text(session.t("仅自己可见", "Private")).tag(PostVisibility.private)
                        }
                        .pickerStyle(.segmented)

                        if walkManager.visibility == .public {
                            Toggle(isOn: $walkManager.trimHomePrivacy) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.t("自动隐藏起终点各 300 米", "Hide Start & End 300m"))
                                        .font(Theme.Typography.labelMedium)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(session.t("公开发布时默认裁切家附近轨迹，自己仍可看完整路线", "Protects home address when sharing publicly"))
                                        .font(Theme.Typography.meta)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                            }
                            .tint(Theme.action)
                        }

                        Toggle(isOn: $walkManager.createPost) {
                            Text(session.t("结束时一键生成手账动态", "Create Journal Post on Finish"))
                                .font(Theme.Typography.labelMedium)
                                .foregroundStyle(Theme.inkPrimary)
                        }
                        .tint(Theme.action)

                        TextField(
                            session.t("写一句今天的散步心情（选填）...", "Add a note about today's walk (optional)..."),
                            text: $walkManager.caption,
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .font(Theme.Typography.body)
                        .padding(Theme.Spacing.md)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }
                    .padding(Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    if walkManager.isRecording {
                        Button {
                            finishAndSubmitWalk()
                        } label: {
                            HStack(spacing: 8) {
                                if isSubmitting {
                                    ProgressView().tint(.white)
                                }
                                Text(session.t("结束遛宠并保存", "Finish & Save Walk"))
                                    .font(Theme.Typography.label)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.action, in: Capsule())
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .disabled(isSubmitting || walkManager.selectedPetIds.isEmpty)
                    }
                    }
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("实时遛宠", "Live Walk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("收起", "Close")) { dismiss() }
                }
            }
            .onAppear {
                if walkManager.selectedPetIds.isEmpty, let active = session.activePet(in: repo) {
                    walkManager.selectedPetIds = [active.id]
                }
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    await uploadWalkPhoto(newItem)
                }
            }
            .sheet(isPresented: $showPublishGuideSheet) {
                if let savedWalk = completedWalk {
                    let points = savedWalk.publicRoutePoints ?? savedWalk.routePoints ?? []
                    let startCoord = points.first.map {
                        CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
                    } ?? fallbackCoordinate
                    let defaultTitle: String = {
                        if let caption = savedWalk.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
                            return caption
                        }
                        return session.t(
                            String(format: "遛宠实测 %.1f km 路线", max(0.1, savedWalk.distanceMeters / 1000.0)),
                            String(format: "Pet Walk %.1f km Route", max(0.1, savedWalk.distanceMeters / 1000.0))
                        )
                    }()
                    PublishWalkAsGuideSheet(
                        walkId: savedWalk.id.hasPrefix("local-") ? nil : savedWalk.id,
                        distanceMeters: savedWalk.distanceMeters,
                        durationSeconds: savedWalk.durationSeconds,
                        routePointCount: points.count,
                        startCoordinate: startCoord,
                        defaultTitle: defaultTitle,
                        session: session,
                        repo: repo
                    ) { _ in
                        dismiss()
                    }
                    .presentationDetents([.large])
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
                }
            }
        }
    }

    // MARK: - Walk Completion Summary Card

    private func walkCompletedCard(_ walk: WalkSessionDto) -> some View {
        let publicPointCount = (walk.publicRoutePoints ?? walk.routePoints ?? []).count
        let durationMinutes = max(1, walk.durationSeconds / 60)

        return VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(0.22))
                            .frame(width: 40, height: 40)
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.t("本次遛宠已保存", "Walk Saved!"))
                            .font(Theme.Typography.title)
                            .foregroundStyle(.white)
                        Text(session.t("已自动为你保留脱敏轨迹，可一键投稿分享给更多毛孩子家庭", "Your privacy-trimmed route is ready to share as a public guide"))
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.white.opacity(0.86))
                    }
                }

                HStack(spacing: 0) {
                    VStack(spacing: 3) {
                        Text(String(format: "%.2f km", walk.distanceMeters / 1000.0))
                            .font(Theme.Typography.label)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(session.t("本次里程", "Distance"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle().fill(.white.opacity(0.22)).frame(width: 0.8, height: 30)

                    VStack(spacing: 3) {
                        Text(session.t("\(durationMinutes) 分钟", "\(durationMinutes) min"))
                            .font(Theme.Typography.label)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(session.t("遛宠时长", "Duration"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle().fill(.white.opacity(0.22)).frame(width: 0.8, height: 30)

                    VStack(spacing: 3) {
                        Text("\(max(publicPointCount, 2))")
                            .font(Theme.Typography.label)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(session.t("公开轨迹点", "Points"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 10)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            }
            .padding(Theme.Spacing.base)
            .background(Theme.heroBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
            .mettageCardShadow()

            Button {
                session.hapticSelectionCount &+= 1
                showPublishGuideSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text(session.t("一键投稿为公开路书", "Publish as Public Travel Guide"))
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Theme.action, in: Capsule())
                .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))

            Button {
                dismiss()
            } label: {
                Text(session.t("完成并返回地图", "Done & Back to Map"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.surfaceMuted, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
        }
    }

    private func previewDisplayCoordinates() -> [CLLocationCoordinate2D] {
        let privacyRequired = walkManager.visibility == .public && walkManager.trimHomePrivacy
        let source = WalkPrivacyDisplayRoute.source(
            trimmed: walkManager.cachedTrimmedDisplayCoordinates,
            original: walkManager.cachedDisplayCoordinates,
            privacyRequired: privacyRequired
        )
        return WalkRouteDisplaySimplify.simplified(source)
    }

    private func metricColumn(value: String, unit: String, label: String) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(Theme.Typography.display)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkPrimary)
                if !unit.isEmpty {
                    Text(unit)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            Text(label)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func uploadWalkPhoto(_ item: PhotosPickerItem) async {
        isUploadingPhoto = true
        defer {
            isUploadingPhoto = false
            selectedPhotoItem = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        do {
            let uploaded = try await session.mediaUploader.uploadImageData(data)
            walkManager.appendPhotoSpot(
                mediaUrl: uploaded.value,
                objectKey: uploaded.key,
                fallbackCoordinate: fallbackCoordinate
            )
            session.showToast(
                icon: "camera.fill",
                text: session.t("已添加沿途照片", "Walk photo added"),
                tint: Theme.action
            )
        } catch {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t("照片上传失败", "Photo upload failed"),
                tint: Theme.accentHeart
            )
        }
    }

    private func finishAndSubmitWalk() {
        guard !isSubmitting else { return }
        let payload = walkManager.buildSubmissionPayload(fallbackCoordinate: fallbackCoordinate)
        guard let remote = repo as? RemoteDataRepository else {
            let localSaved = WalkSessionDto(
                id: "local-\(UUID().uuidString.lowercased())",
                petIds: Array(walkManager.selectedPetIds),
                startedAt: Date().addingTimeInterval(-Double(payload.durationSeconds)),
                endedAt: Date(),
                distanceMeters: payload.distanceMeters,
                durationSeconds: payload.durationSeconds,
                visibility: payload.visibility,
                trimHomePrivacy: payload.trimHomePrivacy,
                routePoints: payload.routePoints,
                publicRoutePoints: payload.trimHomePrivacy
                    ? WalkSessionManager.trimRoutePoints(payload.routePoints)
                    : payload.routePoints,
                photoSpots: payload.photoSpots,
                caption: payload.caption,
                postId: nil,
                createdAt: Date()
            )
            walkManager.resetWalk()
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.circle.fill",
                text: session.t("遛宠记录已保存", "Walk saved"),
                tint: Theme.action
            )
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                completedWalk = localSaved
            }
            return
        }
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                let saved = try await remote.createWalkRemotely(payload)
                walkManager.resetWalk()
                session.hapticSuccessCount &+= 1
                session.showToast(
                    icon: "pawprint.fill",
                    text: payload.createPost
                        ? session.t("遛宠已保存并生成手账动态！", "Walk saved & journal post created!")
                        : session.t("遛宠轨迹已保存", "Walk saved"),
                    tint: Theme.action
                )
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    completedWalk = saved
                }
            } catch {
                let msg = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("保存失败：\(msg)", "Save failed: \(msg)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

/// Dedicated 1Hz duration readout leaf subview so `elapsedSeconds` updates
/// only invalidate this label instead of the entire `WalkTrackerSheet` body.
private struct WalkDurationLabel: View {
    let walkManager: WalkSessionManager
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(walkManager.formattedDuration)
                .font(Theme.Typography.display)
                .monospacedDigit()
                .foregroundStyle(Theme.inkPrimary)
            Text(label)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}
