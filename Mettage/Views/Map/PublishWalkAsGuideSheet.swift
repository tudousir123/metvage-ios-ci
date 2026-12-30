import SwiftUI
import CoreLocation

/// Full-expanded sheet to publish a recorded pet walk as a public Pet Travel Guide.
/// Automatically inherits the walk's privacy-trimmed route polyline, distance, and duration.
struct PublishWalkAsGuideSheet: View {
    let walkId: String?
    let distanceMeters: Double
    let durationSeconds: Int
    let routePointCount: Int
    let startCoordinate: CLLocationCoordinate2D?
    let defaultTitle: String
    let session: AppSession
    let repo: DataRepository
    var onPublished: ((TravelGuideDto) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var destination: String
    @State private var category: TravelGuideCategory = .citywalk
    @State private var difficulty: TravelGuideDifficulty = .easy
    @State private var leashPolicy: TravelGuideLeashPolicy = .onLeash
    @State private var suitablePetSize: TravelGuidePetSize = .all
    @State private var petTips: String = ""
    @State private var summary: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String? = nil

    init(
        walkId: String?,
        distanceMeters: Double,
        durationSeconds: Int,
        routePointCount: Int,
        startCoordinate: CLLocationCoordinate2D?,
        defaultTitle: String,
        session: AppSession,
        repo: DataRepository,
        onPublished: ((TravelGuideDto) -> Void)? = nil
    ) {
        self.walkId = walkId
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.routePointCount = routePointCount
        self.startCoordinate = startCoordinate
        self.defaultTitle = defaultTitle
        self.session = session
        self.repo = repo
        self.onPublished = onPublished
        _title = State(initialValue: defaultTitle)
        _destination = State(initialValue: session.isChinese ? "上海 · 徐汇滨江" : "Shanghai · Xuhui Riverside")
    }

    private var distanceKm: Double {
        max(0.1, distanceMeters / 1000.0)
    }

    private var durationMinutes: Int {
        max(1, durationSeconds / 60)
    }

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    telemetrySummaryCard
                    basicInfoCard
                    tagsSelectionCard
                    notesCard

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accentHeart)
                                .padding(.top, 2)
                            Text(errorMessage)
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.accentHeart)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accentHeart.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }

                    submitButton
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.lg)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.t("投稿为公开路书", "Publish as Travel Guide"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    // MARK: - Top Telemetry & Privacy Summary Strip

    private var telemetrySummaryCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 8) {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.20), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.t("已自动关联本次遛宠轨迹", "Walk Route Automatically Attached"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                    Text(session.t("公开后其他毛孩子家长可沿你的参考线遛宠", "Fellow pet parents can follow your route on the map"))
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.84))
                }

                Spacer(minLength: 4)
            }

            HStack(spacing: 0) {
                telemetryMetricCell(
                    label: session.t("实测里程", "Distance"),
                    value: String(format: "%.2f km", distanceMeters / 1000.0)
                )

                Rectangle()
                    .fill(.white.opacity(0.22))
                    .frame(width: 0.8, height: 30)

                telemetryMetricCell(
                    label: session.t("遛宠时长", "Duration"),
                    value: session.t("\(durationMinutes) 分钟", "\(durationMinutes) min")
                )

                Rectangle()
                    .fill(.white.opacity(0.22))
                    .frame(width: 0.8, height: 30)

                telemetryMetricCell(
                    label: session.t("轨迹点", "Points"),
                    value: "\(max(routePointCount, 2))"
                )
            }
            .padding(.vertical, 10)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
            )

            // Privacy badge
            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 12, weight: .bold))
                Text(
                    session.t(
                        "已自动脱敏起终点 300m · \(max(routePointCount, 2)) 个轨迹点",
                        "Start & end 300m trimmed · \(max(routePointCount, 2)) route points"
                    )
                )
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(.white.opacity(0.94), in: Capsule())
        }
        .padding(Theme.Spacing.base)
        .background(Theme.heroBackground)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        .mettageCardShadow()
    }

    private func telemetryMetricCell(label: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(Theme.Typography.label)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.80))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Basic Info Card

    private var basicInfoCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            sectionHeader(icon: "map.fill", title: session.t("路书信息", "Guide Info"))

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel(session.t("路书标题 *", "Guide Title *"))
                TextField(
                    session.t("例如：徐汇滨江日落 3.2 km 遛狗环线", "e.g., Sunset 3.2 km Riverside Dog Walk"),
                    text: $title
                )
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel(session.t("目的地 / 区域 *", "Destination *"))
                TextField(
                    session.t("如：上海 · 徐汇滨江", "e.g., Shanghai · Xuhui Riverside"),
                    text: $destination
                )
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Category / Difficulty / Policy Chips Card

    private var tagsSelectionCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            sectionHeader(icon: "tag.fill", title: session.t("路线属性与携宠政策", "Route & Pet Policy"))

            // Category chips
            VStack(alignment: .leading, spacing: 8) {
                fieldLabel(session.t("路线类型", "Category"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TravelGuideCategory.allCases) { item in
                            selectableChip(
                                title: item.label(isChinese: session.isChinese),
                                icon: item.iconName,
                                isSelected: category == item
                            ) {
                                session.hapticSelectionCount &+= 1
                                category = item
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Difficulty chips
            VStack(alignment: .leading, spacing: 8) {
                fieldLabel(session.t("路线难度", "Difficulty"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TravelGuideDifficulty.allCases) { item in
                            selectableChip(
                                title: item.label(isChinese: session.isChinese),
                                icon: nil,
                                isSelected: difficulty == item
                            ) {
                                session.hapticSelectionCount &+= 1
                                difficulty = item
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Leash policy chips
            VStack(alignment: .leading, spacing: 8) {
                fieldLabel(session.t("牵绳要求", "Leash Policy"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TravelGuideLeashPolicy.allCases) { item in
                            selectableChip(
                                title: item.label(isChinese: session.isChinese),
                                icon: item.iconName,
                                isSelected: leashPolicy == item
                            ) {
                                session.hapticSelectionCount &+= 1
                                leashPolicy = item
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Suitable pet size chips
            VStack(alignment: .leading, spacing: 8) {
                fieldLabel(session.t("适合毛孩子体型", "Suitable Pet Size"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TravelGuidePetSize.allCases) { item in
                            selectableChip(
                                title: item.label(isChinese: session.isChinese),
                                icon: item.iconName,
                                isSelected: suitablePetSize == item
                            ) {
                                session.hapticSelectionCount &+= 1
                                suitablePetSize = item
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Pet Tips & Route Summary Card

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            sectionHeader(icon: "text.bubble.fill", title: session.t("携宠贴士与路线简介", "Pet Tips & Route Summary"))

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel(session.t("携宠贴士", "Pet-Friendly Tips"))
                TextField(
                    session.t("补水点、草坪情况、地面是否烫爪、沿途宠物友好店...", "Water bowls, shade, surface, pet-friendly stops..."),
                    text: $petTips,
                    axis: .vertical
                )
                .lineLimit(2...4)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel(session.t("路线简介", "Route Summary"))
                TextField(
                    session.t("分享这段散步路线的风景、人流和推荐时段...", "Describe the scenery, crowd level, and best time to walk..."),
                    text: $summary,
                    axis: .vertical
                )
                .lineLimit(3...5)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Submit Button

    private var submitButton: some View {
        Button {
            submitPublish()
        } label: {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 14, weight: .bold))
                }
                Text(session.t("一键投稿为公开路书", "Publish as Public Travel Guide"))
                    .font(Theme.Typography.label)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                canSubmit ? Theme.action : Theme.action.opacity(0.45),
                in: Capsule()
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(!canSubmit)
    }

    // MARK: - Helpers

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.action)
                .frame(width: 26, height: 26)
                .background(Theme.tint, in: Circle())
            Text(title)
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Spacer()
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(Theme.inkSecondary)
    }

    private func selectableChip(
        title: String,
        icon: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? Theme.action : Theme.surfaceMuted, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? Theme.action : Theme.hairline, lineWidth: 0.8)
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
    }

    private func submitPublish() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDest = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, !trimmedDest.isEmpty else {
            errorMessage = session.t("请填写路书标题和目的地", "Please enter a title and destination")
            return
        }

        let trimmedTips = petTips.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackSummary = session.t(
            "实测 \(String(format: "%.2f", distanceKm)) km 宠物友好散步路线，预计耗时约 \(durationMinutes) 分钟，已自动隐藏起终点 300m 保护隐私。",
            "Verified \(String(format: "%.2f", distanceKm)) km pet-friendly walk (\(durationMinutes) min) with 300m start/end privacy trimming."
        )
        let finalSummary = trimmedSummary.isEmpty ? fallbackSummary : trimmedSummary
        let activePetId = session.activePet(in: repo)?.id.uuidString.lowercased()

        guard let remote = repo as? RemoteDataRepository else {
            // Local/demo mode fallback
            let demoGuide = TravelGuideDto(
                id: UUID().uuidString.lowercased(),
                title: trimmedTitle,
                destination: trimmedDest,
                category: category.rawValue,
                difficulty: difficulty.rawValue,
                distanceKm: distanceKm,
                durationHours: Double(durationMinutes) / 60.0,
                petTips: trimmedTips,
                summary: finalSummary,
                startLat: startCoordinate?.latitude,
                startLng: startCoordinate?.longitude,
                leashPolicy: leashPolicy.rawValue,
                suitablePetSize: suitablePetSize.rawValue,
                sourceWalkId: walkId,
                createdAt: Date()
            )
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.seal.fill",
                text: session.t("已投稿为公开路书！", "Published as a public travel guide!"),
                tint: Theme.action
            )
            onPublished?(demoGuide)
            dismiss()
            return
        }

        isSubmitting = true
        errorMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                let published: TravelGuideDto
                if let walkId, !walkId.isEmpty {
                    let payload = PublishWalkAsGuideRequestDto(
                        title: trimmedTitle,
                        destination: trimmedDest,
                        category: category.rawValue,
                        difficulty: difficulty.rawValue,
                        leashPolicy: leashPolicy.rawValue,
                        suitablePetSize: suitablePetSize.rawValue,
                        petTips: trimmedTips.isEmpty ? nil : trimmedTips,
                        summary: finalSummary,
                        highlights: nil,
                        authorPetId: activePetId
                    )
                    published = try await remote.publishWalkAsGuide(walkId: walkId, dto: payload)
                } else {
                    let payload = CreateTravelGuideRequestDto(
                        title: trimmedTitle,
                        destination: trimmedDest,
                        category: category.rawValue,
                        difficulty: difficulty.rawValue,
                        distanceKm: distanceKm,
                        durationHours: max(0.2, Double(durationMinutes) / 60.0),
                        petTips: trimmedTips.isEmpty ? nil : trimmedTips,
                        summary: finalSummary,
                        highlights: nil,
                        coverImageUrl: nil,
                        startLat: startCoordinate?.latitude,
                        startLng: startCoordinate?.longitude,
                        leashPolicy: leashPolicy.rawValue,
                        suitablePetSize: suitablePetSize.rawValue,
                        photoUrls: nil,
                        authorPetId: activePetId
                    )
                    published = try await remote.createTravelGuideRemotely(payload)
                }

                session.hapticSuccessCount &+= 1
                session.showToast(
                    icon: "checkmark.seal.fill",
                    text: session.t("路书投稿成功！已公开到探索广场", "Published! Now live in Explore Guides"),
                    tint: Theme.action
                )
                onPublished?(published)
                dismiss()
            } catch {
                let msg = (error as? APIError)?.errorDescription ?? error.localizedDescription
                errorMessage = session.t("投稿失败：\(msg)", "Publish failed: \(msg)")
            }
        }
    }
}
