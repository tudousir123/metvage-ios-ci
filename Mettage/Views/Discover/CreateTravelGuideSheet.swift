import SwiftUI

/// Large light-themed sheet for sharing a new Pet Travel Guide ("分享出游路书").
struct CreateTravelGuideSheet: View {
    let session: AppSession
    let repo: DataRepository
    let onCreated: (TravelGuideDto) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var destination: String = ""
    @State private var category: TravelGuideCategory = .hiking
    @State private var difficulty: TravelGuideDifficulty = .easy
    @State private var leashPolicy: TravelGuideLeashPolicy = .onLeash
    @State private var suitablePetSize: TravelGuidePetSize = .all
    @State private var distanceText: String = ""
    @State private var durationText: String = ""
    @State private var startLatText: String = ""
    @State private var startLngText: String = ""
    @State private var petTips: String = ""
    @State private var summary: String = ""
    @State private var selectedPresetTags: Set<String> = []
    @State private var customHighlightsText: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String? = nil

    private var presetHighlightTags: [String] {
        session.isChinese
            ? ["可撒欢草坪", "溪水清凉", "宠物可进营地", "停车方便", "全程树荫"]
            : ["Open Lawn", "Cool Stream", "Pet-Friendly Camp", "Easy Parking", "Shaded Trail"]
    }

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSubmitting
    }

    var body: some View {
        let activePet = session.activePet(in: repo)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    if let activePet {
                        HStack(spacing: Theme.Spacing.sm) {
                            PetAvatarView(pet: activePet, size: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(session.t("以 \(activePet.nickname) 身份分享路线", "Sharing as \(activePet.nickname)"))
                                    .font(Theme.Typography.label)
                                    .foregroundStyle(Theme.inkPrimary)
                                Text(session.t("分享给全球毛孩子家庭参考", "Help other pet parents explore safely"))
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                        }
                        .padding(Theme.Spacing.md)
                        .background(Theme.tint.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }

                    if let errorMessage, !errorMessage.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text(errorMessage)
                                .font(Theme.Typography.meta)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .foregroundStyle(Theme.accentHeart)
                        .padding(Theme.Spacing.md)
                        .background(Theme.accentHeart.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                    }

                    basicInfoSection
                    categoryAndDifficultySection
                    petPolicySection
                    metricsSection
                    startCoordinatesSection
                    highlightsSection
                    petTipsSection
                    summarySection

                    Button {
                        Task {
                            await submitGuide()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            Text(isSubmitting
                                 ? session.t("正在发布…", "Publishing…")
                                 : session.t("发布出游路书", "Publish Travel Guide"))
                                .font(Theme.Typography.label)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(canSubmit ? Theme.action : Theme.inkTertiary.opacity(0.45), in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                    .disabled(!canSubmit)
                    .padding(.top, 4)
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(session.t("分享出游路书", "Share Travel Guide"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            await submitGuide()
                        }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                                .tint(Theme.action)
                        } else {
                            Text(session.t("发布", "Post"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(canSubmit ? Theme.action : Theme.inkTertiary)
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    // MARK: - Form Sections

    private var basicInfoSection: some View {
        formCard(title: session.t("基本信息", "Basic Info")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel(session.t("路线标题 *", "Route Title *"))
                    TextField(
                        session.t("如：安吉竹海溪谷轻徒步环线", "e.g. Anji Bamboo Valley Creek Loop"),
                        text: $title
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel(session.t("目的地 *", "Destination *"))
                    TextField(
                        session.t("如：浙江 · 安吉竹海", "e.g. Anji, Zhejiang"),
                        text: $destination
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }
            }
        }
    }

    private var categoryAndDifficultySection: some View {
        formCard(title: session.t("类型与难度", "Category & Difficulty")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel(session.t("出游类型", "Category"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(TravelGuideCategory.allCases) { item in
                                let isSelected = category == item
                                Button {
                                    session.hapticSelectionCount &+= 1
                                    category = item
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: item.iconName)
                                            .font(.system(size: 12, weight: .semibold))
                                        Text(item.label(isChinese: session.isChinese))
                                            .font(Theme.Typography.label)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Theme.action : Theme.pillUnselected, in: Capsule())
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel(session.t("路线难度", "Difficulty"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(TravelGuideDifficulty.allCases) { item in
                                let isSelected = difficulty == item
                                Button {
                                    session.hapticSelectionCount &+= 1
                                    difficulty = item
                                } label: {
                                    Text(item.label(isChinese: session.isChinese))
                                        .font(Theme.Typography.label)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(isSelected ? Theme.hero : Theme.pillUnselected, in: Capsule())
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }
            }
        }
    }

    private var petPolicySection: some View {
        formCard(title: session.t("牵绳与体型要求", "Leash & Pet Size")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel(session.t("牵绳政策", "Leash Policy"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(TravelGuideLeashPolicy.allCases) { item in
                                let isSelected = leashPolicy == item
                                Button {
                                    session.hapticSelectionCount &+= 1
                                    leashPolicy = item
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: item.iconName)
                                            .font(.system(size: 11, weight: .semibold))
                                        Text(item.label(isChinese: session.isChinese))
                                            .font(Theme.Typography.label)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Theme.action : Theme.pillUnselected, in: Capsule())
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel(session.t("适合体型", "Suitable Pet Size"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(TravelGuidePetSize.allCases) { item in
                                let isSelected = suitablePetSize == item
                                Button {
                                    session.hapticSelectionCount &+= 1
                                    suitablePetSize = item
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: item.iconName)
                                            .font(.system(size: 11, weight: .semibold))
                                        Text(item.label(isChinese: session.isChinese))
                                            .font(Theme.Typography.label)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Theme.hero : Theme.pillUnselected, in: Capsule())
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }
            }
        }
    }

    private var metricsSection: some View {
        formCard(title: session.t("参考数据（选填）", "Route Metrics (Optional)")) {
            HStack(spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel(session.t("里程 (km)", "Distance (km)"))
                    TextField("5.2", text: $distanceText)
                        .keyboardType(.decimalPad)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel(session.t("耗时 (h)", "Duration (h)"))
                    TextField("2.5", text: $durationText)
                        .keyboardType(.decimalPad)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }
            }
        }
    }

    private var startCoordinatesSection: some View {
        formCard(title: session.t("路线起点坐标（选填）", "Trailhead Coordinates (Optional)")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.md) {
                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel(session.t("起点纬度", "Start Lat"))
                        TextField("30.6380", text: $startLatText)
                            .keyboardType(.numbersAndPunctuation)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel(session.t("起点经度", "Start Lng"))
                        TextField("119.6800", text: $startLngText)
                            .keyboardType(.numbersAndPunctuation)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                    }
                }

                Text(session.t("填写 WGS-84 坐标后，路书详情页将展示起点地图并支持一键导航与跟着去遛宠", "Provide WGS-84 coordinates to display a trailhead mini map and one-tap navigation."))
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var highlightsSection: some View {
        formCard(title: session.t("路线亮点（选填）", "Highlights (Optional)")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presetHighlightTags, id: \.self) { tag in
                            let isSelected = selectedPresetTags.contains(tag)
                            Button {
                                session.hapticSelectionCount &+= 1
                                if isSelected {
                                    selectedPresetTags.remove(tag)
                                } else {
                                    selectedPresetTags.insert(tag)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                    }
                                    Text(tag)
                                        .font(Theme.Typography.metaSemibold)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundStyle(isSelected ? .white : Theme.action)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(isSelected ? Theme.action : Theme.tint, in: Capsule())
                            }
                            .buttonStyle(ScaleButtonStyle(scale: 0.96))
                        }
                    }
                    .padding(.vertical, 2)
                }

                TextField(
                    session.t("更多标签，用逗号或空格分隔（如：草坪 露营地）", "More tags separated by comma or space"),
                    text: $customHighlightsText
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            }
        }
    }

    private var petTipsSection: some View {
        formCard(title: session.t("宠物友好贴士", "Pet-Friendly Tips")) {
            ZStack(alignment: .topLeading) {
                if petTips.isEmpty {
                    Text(session.t("牵绳要求、体型限制、补水点、过夜提示等…", "Leash policy, size notes, water stops, overnight tips…"))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkTertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $petTips)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 88)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .background(Theme.hero.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        }
    }

    private var summarySection: some View {
        formCard(title: session.t("路线攻略 *", "Route Summary *")) {
            ZStack(alignment: .topLeading) {
                if summary.isEmpty {
                    Text(session.t("分享路线起点、沿途风景、停车与避坑建议…", "Describe trailhead, scenery, parking, and tips…"))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkTertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $summary)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 112)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        }
    }

    private func formCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

            content()
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
        )
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(Theme.inkSecondary)
    }

    // MARK: - Submission

    private func parseOptionalPositiveDouble(_ raw: String) -> Double? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value > 0 else { return nil }
        return value
    }

    private func parseOptionalCoordinate(_ raw: String, range: ClosedRange<Double>) -> Double? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), range.contains(value) else { return nil }
        return value
    }

    private func mergedHighlights() -> [String] {
        var result: [String] = []
        for tag in presetHighlightTags where selectedPresetTags.contains(tag) {
            result.append(tag)
        }
        let separators = CharacterSet(charactersIn: ",，、;； \n\t")
        let customTokens = customHighlightsText
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for token in customTokens where !result.contains(token) {
            result.append(token)
        }
        return Array(result.prefix(8))
    }

    private func submitGuide() async {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDest = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPetTips = petTips.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedTitle.isEmpty, !trimmedDest.isEmpty, !trimmedSummary.isEmpty else {
            errorMessage = session.t("请填写路线标题、目的地和路线攻略", "Please fill in the title, destination, and route summary.")
            return
        }

        if !distanceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           parseOptionalPositiveDouble(distanceText) == nil {
            errorMessage = session.t("请输入有效的参考里程数字", "Please enter a valid distance number.")
            return
        }

        if !durationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           parseOptionalPositiveDouble(durationText) == nil {
            errorMessage = session.t("请输入有效的预计耗时数字", "Please enter a valid duration number.")
            return
        }

        let trimmedLat = startLatText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLng = startLngText.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedStartLat: Double? = nil
        var parsedStartLng: Double? = nil
        if !trimmedLat.isEmpty || !trimmedLng.isEmpty {
            guard let lat = parseOptionalCoordinate(trimmedLat, range: -90...90),
                  let lng = parseOptionalCoordinate(trimmedLng, range: -180...180) else {
                errorMessage = session.t("请同时填写有效的起点纬度(-90~90)与经度(-180~180)", "Please enter valid latitude (-90 to 90) and longitude (-180 to 180).")
                return
            }
            parsedStartLat = lat
            parsedStartLng = lng
        }

        guard let remote = repo as? RemoteDataRepository else {
            errorMessage = session.t("当前处于离线模式，暂无法发布路书", "Offline mode: unable to publish travel guide right now.")
            return
        }

        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        let highlights = mergedHighlights()
        let dto = CreateTravelGuideRequestDto(
            title: trimmedTitle,
            destination: trimmedDest,
            category: category.rawValue,
            difficulty: difficulty.rawValue,
            distanceKm: parseOptionalPositiveDouble(distanceText),
            durationHours: parseOptionalPositiveDouble(durationText),
            petTips: trimmedPetTips.isEmpty ? nil : trimmedPetTips,
            summary: trimmedSummary,
            highlights: highlights.isEmpty ? nil : highlights,
            coverImageUrl: nil,
            startLat: parsedStartLat,
            startLng: parsedStartLng,
            leashPolicy: leashPolicy.rawValue,
            suitablePetSize: suitablePetSize.rawValue,
            authorPetId: session.activePet(in: repo)?.id.uuidString
        )

        do {
            let created = try await remote.createTravelGuideRemotely(dto)
            session.hapticSelectionCount &+= 1
            session.showToast(
                icon: "map.fill",
                text: session.t("出游路书已发布", "Travel guide published"),
                tint: Theme.action
            )
            onCreated(created)
            dismiss()
        } catch {
            errorMessage = session.t("发布失败，请检查网络后重试", "Failed to publish guide. Please check your connection and try again.")
        }
    }
}
