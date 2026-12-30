import SwiftUI
import PhotosUI

struct EditPetSheet: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository
    var onDeleted: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var nickname: String = ""
    @State private var species: PetSpecies = .cat
    @State private var breed: String = ""
    @State private var gender: PetGender = .unspecified
    @State private var hasBirthday: Bool = false
    @State private var birthday: Date = Date()
    @State private var selectedTags: [String] = []
    @State private var customTagInput: String = ""
    @State private var bio: String = ""
    @State private var personality: String = ""
    @State private var socialStatus: PetSocialStatus? = nil
    @State private var todayMood: String = ""

    @State private var avatarPhotoFilename: String?
    @State private var avatarUrl: String?
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var isUploadingAvatar: Bool = false
    @State private var failedAvatarData: Data?

    @State private var showAIInteractiveSheet: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false
    @State private var deleteErrorMessage: String?

    private var canSave: Bool {
        !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isDeleting && !isUploadingAvatar
    }

    private var hasUploadedPhoto: Bool {
        if let avatarUrl, !avatarUrl.isEmpty { return true }
        if let avatarPhotoFilename, !avatarPhotoFilename.isEmpty { return true }
        return false
    }

    private var canAddCustomTag: Bool {
        let trimmed = customTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && selectedTags.count < 10
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: Theme.Spacing.base) {
                    avatarCard
                    aiInteractivePetCard
                    basicInfoCard
                    breedAndBasicsCard
                    tagsAndPersonalityCard
                    socialAndMoodCard
                    saveButton
                    deleteButton
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.sm)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.t("编辑宠物档案", "Edit Pet Profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.canvas, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .disabled(isDeleting)
                }
            }
            .onAppear {
                nickname = pet.nickname
                species = pet.species
                breed = pet.breed
                gender = pet.gender
                hasBirthday = pet.birthday != nil
                birthday = pet.birthday ?? Date()
                selectedTags = pet.tags
                bio = pet.bio
                personality = pet.personality
                socialStatus = pet.socialStatus
                todayMood = pet.todayMood
                avatarPhotoFilename = pet.avatarPhotoFilename
                avatarUrl = pet.avatarUrl
            }
            .onChange(of: selectedAvatarItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    guard let data = try? await newItem.loadTransferable(type: Data.self) else { return }
                    if repo is RemoteDataRepository {
                        await uploadAvatarRemotely(data)
                    } else if let filename = await MediaStorage.saveImageDataAsync(data, maxPixelSize: 1024) {
                        await MainActor.run {
                            avatarPhotoFilename = filename
                            avatarUrl = nil
                            failedAvatarData = nil
                        }
                    }
                }
            }
            .confirmationDialog(
                session.t("确定删除「\(pet.nickname)」的档案吗？", "Delete \(pet.nickname)'s Profile?"),
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(session.t("确认删除档案", "Delete Profile"), role: .destructive) {
                    Task { await performDeletePet() }
                }
                Button(session.t("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(session.t(
                    "删除后将移除该宠物档案及时间线关联，操作无法撤销。",
                    "This removes the pet profile and its timeline links. This action cannot be undone."
                ))
            }
            .sheet(isPresented: $showAIInteractiveSheet) {
                PetAIInteractiveSheet(pet: pet, session: session, repo: repo)
                    .presentationDetents([.large])
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .alert(
                session.t("删除失败", "Delete Failed"),
                isPresented: Binding(
                    get: { deleteErrorMessage != nil },
                    set: { if !$0 { deleteErrorMessage = nil } }
                )
            ) {
                Button(session.t("知道了", "OK"), role: .cancel) {
                    deleteErrorMessage = nil
                }
            } message: {
                Text(deleteErrorMessage ?? "")
            }
        }
        .tint(Theme.action)
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    // MARK: - Sections

    private var avatarCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                if let avatarUrl = avatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !avatarUrl.isEmpty {
                    let resolvedAvatarSource = MediaURLResolver.resolve(avatarUrl)?.absoluteString ?? avatarUrl
                    Color.clear
                        .overlay(
                            MettageRemoteImage(
                                source: resolvedAvatarSource,
                                role: .avatarLarge,
                                contentMode: .fill
                            ) {
                                avatarFallbackView
                            }
                        )
                        .frame(width: 92, height: 92)
                        .clipShape(Circle())
                } else if let filename = avatarPhotoFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !filename.isEmpty {
                    Color.clear
                        .overlay(
                            MettageRemoteImage(
                                source: filename,
                                role: .avatarLarge,
                                contentMode: .fill
                            ) {
                                avatarPlaceholderCircle
                            }
                        )
                        .frame(width: 92, height: 92)
                        .clipShape(Circle())
                } else {
                    avatarPlaceholderCircle
                }

                if isUploadingAvatar {
                    ProgressView()
                        .tint(Theme.action)
                        .padding(12)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .overlay(
                Circle()
                    .strokeBorder(Theme.card, lineWidth: 3)
            )
            .mettageCardShadow()

            PhotosPicker(selection: $selectedAvatarItem, matching: .images) {
                HStack(spacing: 6) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(
                        hasUploadedPhoto
                            ? session.t("更换宠物照片", "Change Pet Photo")
                            : session.t("上传宠物真实照片", "Upload Pet Photo")
                    )
                    .font(Theme.Typography.label)
                }
                .foregroundStyle(Theme.action)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, 9)
                .background(Theme.tint, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
            .disabled(isUploadingAvatar || isDeleting)
            .accessibilityLabel(session.t("上传宠物真实照片", "Upload Pet Photo"))

            if let retryData = failedAvatarData {
                Button {
                    Task { await uploadAvatarRemotely(retryData) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                        Text(session.t("头像上传失败，点击重试", "Upload failed, tap to retry"))
                            .font(Theme.Typography.metaSemibold)
                    }
                    .foregroundStyle(Theme.accentHeart)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    @ViewBuilder
    private var avatarFallbackView: some View {
        if let filename = avatarPhotoFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
           !filename.isEmpty {
            MettageRemoteImage(
                source: filename,
                role: .avatarLarge,
                contentMode: .fill
            ) {
                avatarPlaceholderCircle
            }
        } else {
            avatarPlaceholderCircle
        }
    }

    private var avatarPlaceholderCircle: some View {
        Circle()
            .fill(Theme.tint)
            .frame(width: 92, height: 92)
            .overlay(
                VStack(spacing: 4) {
                    Image(systemName: species.symbolName)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Theme.action)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.action.opacity(0.75))
                }
            )
    }

    private var aiInteractivePetCard: some View {
        let isGenerated = pet.hasCompleteAIInteractiveFrames
        let heroURL = MediaURLResolver.resolve(pet.aiHeroImageUrl)

        return Button {
            session.hapticSelectionCount &+= 1
            showAIInteractiveSheet = true
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                ZStack {
                    if let heroURL {
                        Color.clear
                            .overlay(
                                MettageRemoteImage(
                                    url: heroURL,
                                    role: .thumbnail,
                                    contentMode: .fill
                                ) {
                                    aiInteractiveIconBadge
                                }
                            )
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    } else {
                        aiInteractiveIconBadge
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(Theme.hero.opacity(0.18), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(
                            session.t(
                                zh: "实拍互动宠",
                                en: "Photoreal Interactive Pet",
                                ja: "実写インタラクティブペット",
                                ko: "실사 인터랙티브 펫"
                            )
                        )
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)

                        Text(
                            isGenerated
                                ? session.t(
                                    zh: "已生成",
                                    en: "Ready",
                                    ja: "生成済み",
                                    ko: "생성됨"
                                )
                                : session.t(
                                    zh: "未生成",
                                    en: "Not Set",
                                    ja: "未作成",
                                    ko: "미생성"
                                )
                        )
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isGenerated ? Theme.action : Theme.inkSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            isGenerated ? Theme.tint : Theme.surfaceMuted,
                            in: Capsule()
                        )
                    }

                    Text(
                        isGenerated
                            ? session.t(
                                zh: "点击查看棚拍首页大片、体验互动或换照重拍",
                                en: "Preview hero portrait, test interactions, or regenerate",
                                ja: "ホーム写真プレビュー・動作テスト・再生成ができます",
                                ko: "홈 화보 미리보기, 인터랙션 체험 및 다시 생성하기"
                            )
                            : session.t(
                                zh: "上传 1 张宠物照片，一键生成首页大片与 4 格真五官互动宠",
                                en: "Pick 1 photo to create a studio hero portrait & 4 interactive frames",
                                ja: "写真 1 枚からスタジオ風ホーム写真と 4 種の表情を作成",
                                ko: "사진 1장으로 스튜디오 홈 화보와 4가지 실사 표정 만들기"
                            )
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            .padding(Theme.Spacing.base)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.5)
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(isDeleting)
    }

    private var aiInteractiveIconBadge: some View {
        ZStack {
            Theme.tint
            Image(systemName: "sparkles")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Theme.action)
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var basicInfoCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 4) {
                Text(session.t("昵称", "Nickname"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Text("*")
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.accentHeart)
            }

            TextField(session.t("宠物昵称（必填）", "Nickname (Required)"), text: $nickname)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(session.t("宠物种类", "Species"))
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.top, 4)

            HStack(spacing: Theme.Spacing.sm) {
                ForEach(PetSpecies.allCases) { item in
                    let isSelected = species == item
                    Button {
                        session.hapticSelectionCount &+= 1
                        species = item
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.symbolName)
                                .font(.system(size: 15, weight: .semibold))
                            Text(item.displayName(isChinese: session.isChinese))
                                .font(Theme.Typography.label)
                        }
                        .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            isSelected ? Theme.action : Theme.surfaceMuted,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    private var breedAndBasicsCard: some View {
        let presets = PetProfilePresets.breeds(for: species, isChinese: session.isChinese)

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(session.t("品种与基础资料", "Breed & Basics"))
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkSecondary)

            PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(presets, id: \.self) { item in
                    let isSelected = breed.trimmingCharacters(in: .whitespacesAndNewlines) == item
                    Button {
                        session.hapticSelectionCount &+= 1
                        breed = isSelected ? "" : item
                    } label: {
                        Text(item)
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isSelected ? Theme.action : Theme.surfaceMuted, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            TextField(session.t("其他品种（可选输入）", "Other breed (optional)"), text: $breed)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack {
                Text(session.t("性别", "Gender"))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                Spacer()
                Picker(session.t("性别", "Gender"), selection: $gender) {
                    ForEach(PetGender.allCases) { g in
                        Text(g.displayName(isChinese: session.isChinese)).tag(g)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.action)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(spacing: Theme.Spacing.sm) {
                Toggle(isOn: $hasBirthday) {
                    Text(session.t("记录生日", "Set Birthday"))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                }
                .tint(Theme.action)

                if hasBirthday {
                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                    DatePicker(
                        session.t("生日", "Birthday"),
                        selection: $birthday,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .font(Theme.Typography.body)
                    .tint(Theme.action)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    private var tagsAndPersonalityCard: some View {
        let presetTags = PetProfilePresets.tags(isChinese: session.isChinese)
        let customTags = selectedTags.filter { !presetTags.contains($0) }
        let presetPersonalities = PetProfilePresets.personalities(isChinese: session.isChinese)

        return VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(session.t("个性标签", "Personality Tags"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkSecondary)
                    Spacer()
                    Text("\(selectedTags.count)/10")
                        .font(Theme.Typography.metaSemibold)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)
                }

                PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(presetTags, id: \.self) { tag in
                        let isSelected = selectedTags.contains(tag)
                        Button {
                            toggleTag(tag)
                        } label: {
                            Text("#\(tag)")
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(isSelected ? Theme.action : Theme.surfaceMuted, in: Capsule())
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.96))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }

                    ForEach(customTags, id: \.self) { tag in
                        Button {
                            toggleTag(tag)
                        } label: {
                            HStack(spacing: 4) {
                                Text("#\(tag)")
                                    .font(Theme.Typography.metaSemibold)
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.action, in: Capsule())
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.96))
                        .accessibilityLabel(session.t("移除标签 \(tag)", "Remove tag \(tag)"))
                    }
                }

                HStack(spacing: Theme.Spacing.sm) {
                    TextField(
                        session.t("自定义标签 +", "Custom tag +"),
                        text: $customTagInput
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .submitLabel(.done)
                    .onSubmit { addCustomTag() }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 10)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Button {
                        addCustomTag()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(
                                canAddCustomTag ? Theme.action : Theme.action.opacity(0.35),
                                in: Circle()
                            )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.94))
                    .disabled(!canAddCustomTag)
                    .accessibilityLabel(session.t("添加自定义标签", "Add custom tag"))
                }
            }

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(session.t("性格", "Personality"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)

                PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(presetPersonalities, id: \.self) { item in
                        let isSelected = personality.trimmingCharacters(in: .whitespacesAndNewlines) == item
                        Button {
                            session.hapticSelectionCount &+= 1
                            personality = isSelected ? "" : item
                        } label: {
                            Text(item)
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(isSelected ? Theme.action : Theme.inkPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(isSelected ? Theme.tint : Theme.surfaceMuted, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? Theme.action.opacity(0.45) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.96))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }

                TextField(session.t("自定义性格（选填）", "Custom personality (optional)"), text: $personality)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            TextField(session.t("介绍一下它（选填）", "Short bio (Optional)"), text: $bio, axis: .vertical)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(2...4)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    private var socialAndMoodCard: some View {
        let presetMoods = PetProfilePresets.moods(isChinese: session.isChinese)

        return VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(session.t("社交状态", "Social Status"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)

                PetSocialStatusGrid(
                    selectedStatus: $socialStatus,
                    isChinese: session.isChinese,
                    onToggle: { session.hapticSelectionCount &+= 1 }
                )
            }

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(session.t("今日心情（选填）", "Today's Mood (Optional)"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)

                PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(presetMoods, id: \.self) { mood in
                        let isSelected = todayMood == mood
                        Button {
                            session.hapticSelectionCount &+= 1
                            todayMood = isSelected ? "" : mood
                        } label: {
                            Text(mood)
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(isSelected ? Theme.action : Theme.inkPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(isSelected ? Theme.tint : Theme.surfaceMuted, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? Theme.action.opacity(0.45) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.96))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    private var saveButton: some View {
        Button {
            repo.updatePet(
                pet,
                nickname: nickname,
                species: species,
                breed: breed,
                gender: gender,
                birthday: hasBirthday ? birthday : nil,
                bio: bio,
                avatarColorHex: pet.avatarColorHex,
                avatarPhotoFilename: avatarPhotoFilename,
                avatarUrl: avatarUrl,
                tags: Pet.normalizedTags(selectedTags),
                personality: personality.trimmingCharacters(in: .whitespacesAndNewlines),
                socialStatus: socialStatus,
                todayMood: todayMood.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            session.hapticSuccessCount &+= 1
            session.notifyPetsChanged()
            dismiss()
        } label: {
            Text(session.t("保存档案", "Save Profile"))
                .font(Theme.Typography.label)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(canSave ? Theme.action : Theme.inkTertiary.opacity(0.45), in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(!canSave)
        .padding(.top, Theme.Spacing.xs)
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            HStack(spacing: 6) {
                if isDeleting {
                    ProgressView()
                        .tint(Theme.accentHeart)
                } else {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(session.t("删除宠物档案", "Delete Pet Profile"))
                    .font(Theme.Typography.label)
            }
            .foregroundStyle(Theme.accentHeart)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.accentHeart.opacity(0.10), in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(isDeleting)
    }

    // MARK: - Actions

    private func toggleTag(_ tag: String) {
        session.hapticSelectionCount &+= 1
        if let idx = selectedTags.firstIndex(of: tag) {
            selectedTags.remove(at: idx)
        } else if selectedTags.count < 10 {
            selectedTags.append(tag)
        } else {
            session.showToast(
                icon: "tag.fill",
                text: session.t("最多可选择 10 个个性标签", "Up to 10 tags allowed"),
                tint: Theme.action
            )
        }
    }

    private func addCustomTag() {
        let trimmed = String(customTagInput.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        guard !trimmed.isEmpty else { return }
        if selectedTags.contains(trimmed) {
            customTagInput = ""
            return
        }
        guard selectedTags.count < 10 else {
            session.showToast(
                icon: "tag.fill",
                text: session.t("最多可选择 10 个个性标签", "Up to 10 tags allowed"),
                tint: Theme.action
            )
            return
        }
        session.hapticSelectionCount &+= 1
        selectedTags.append(trimmed)
        customTagInput = ""
    }

    private func performDeletePet() async {
        isDeleting = true
        defer { isDeleting = false }

        do {
            if let remote = repo as? RemoteDataRepository {
                try await remote.deletePetRemotely(pet)
            } else {
                let deletedId = pet.id
                repo.deletePet(pet)
                if session.activePetId == deletedId {
                    session.activePetId = session.myPets(in: repo).first?.id
                }
                session.notifyPetsChanged()
            }

            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "trash.fill",
                text: session.t("已删除「\(pet.nickname)」的档案", "Deleted \(pet.nickname)'s profile"),
                tint: Theme.sage
            )
            dismiss()
            onDeleted?()
        } catch {
            let message = error.localizedDescription.isEmpty
                ? session.t("请检查网络后重试", "Please check your connection and try again")
                : error.localizedDescription
            deleteErrorMessage = message
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t("删除宠物档案失败", "Failed to delete pet profile"),
                tint: Theme.accentHeart
            )
        }
    }

    private func uploadAvatarRemotely(_ data: Data) async {
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }
        do {
            var uploader = session.mediaUploader
            if var oss = uploader as? OSSMediaUploader {
                oss.scene = "avatar"
                uploader = oss
            }
            let item = try await uploader.uploadImageData(data)
            await MainActor.run {
                avatarUrl = item.value
                avatarPhotoFilename = nil
                failedAvatarData = nil
            }
        } catch {
            await MainActor.run {
                failedAvatarData = data
                session.showToast(
                    icon: "wifi.exclamationmark",
                    text: session.t("头像上传失败，请重试", "Avatar upload failed, please retry"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}
