import SwiftUI
import PhotosUI

/// Lightweight pet profile creation sheet.
/// Follows V1 review rule: Pet creation is not forced; only `nickname` is mandatory.
struct QuickPetCreateSheet: View {
    let session: AppSession
    let repo: DataRepository
    var onCreated: ((Pet) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var nickname: String = ""
    @State private var species: PetSpecies = .cat
    @State private var breed: String = ""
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

    @State private var isSaving: Bool = false
    @State private var saveError: String?
    @State private var showSpeciesRequestSheet: Bool = false
    @State private var speciesRequestBanner: String?

    private var canSubmitPet: Bool {
        !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving && !isUploadingAvatar
    }

    private var hasUploadedPhoto: Bool {
        if let avatarUrl, !avatarUrl.isEmpty { return true }
        if let avatarPhotoFilename, !avatarPhotoFilename.isEmpty { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    if let speciesRequestBanner {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.action)
                            Text(speciesRequestBanner)
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(Theme.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(Theme.Spacing.md)
                        .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }

                    // Avatar & Basic Identity Card
                    VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                        avatarUploaderHeader

                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(session.t("以宠物身份发帖与互动", "Speak & Share as Your Pet"))
                                .font(Theme.Typography.title)
                                .foregroundStyle(Theme.inkPrimary)
                            Text(session.t("仅昵称为必填项，其他信息随时可以补充完善。", "Only nickname is required. You can complete details anytime."))
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                        }

                        // Nickname Input
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(session.t("宠物昵称 *", "Pet Nickname *"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkSecondary)

                            TextField(
                                session.t("输入宠物昵称（必填）", "Enter pet nickname (required)"),
                                text: $nickname
                            )
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                            .padding(.horizontal, Theme.Spacing.base)
                            .padding(.vertical, 12)
                            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                        }

                        // Species Selector + Request New Species CTA
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            Text(session.t("物种", "Species"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkSecondary)

                            HStack(spacing: Theme.Spacing.sm) {
                                ForEach(PetSpecies.allCases) { item in
                                    let isSelected = species == item
                                    Button {
                                        session.hapticSelectionCount &+= 1
                                        species = item
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: item.symbolName)
                                                .font(.system(size: 14, weight: .semibold))
                                            Text(item.displayName(isChinese: session.isChinese))
                                                .font(Theme.Typography.label)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                        }
                                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.horizontal, Theme.Spacing.md)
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

                            Button {
                                showSpeciesRequestSheet = true
                            } label: {
                                HStack(spacing: Theme.Spacing.sm) {
                                    Image(systemName: "plus.bubble.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Theme.action)
                                    Text(session.t("申请新增其他小宠", "Request Another Pet Species"))
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(Theme.action)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                                .padding(.horizontal, Theme.Spacing.base)
                                .padding(.vertical, 11)
                                .background(Theme.tint, in: Capsule())
                            }
                            .buttonStyle(ScaleButtonStyle(scale: 0.98))
                            .padding(.top, 2)
                        }
                    }
                    .padding(Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    // Breed Quick-Select Card
                    breedSelectionCard

                    // Personalized Tags & Personality Card
                    tagsAndPersonalityCard

                    // Social Status (4-choose-1) & Today's Mood Card
                    socialAndMoodCard

                    if let saveError {
                        Text(saveError)
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.accentHeart)
                            .padding(.horizontal, Theme.Spacing.xs)
                    }

                    // Primary Deep Olive Capsule CTA
                    Button {
                        savePet()
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            if isSaving {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(session.t("完成创建", "Create Profile"))
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            canSubmitPet ? Theme.action : Theme.action.opacity(0.45),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .disabled(!canSubmitPet)
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.lg)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("创建宠物档案", "New Pet Profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        session.cancelPendingAuth()
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        savePet()
                    } label: {
                        if isSaving {
                            ProgressView()
                                .tint(Theme.action)
                        } else {
                            Text(session.t("完成", "Done"))
                                .fontWeight(.semibold)
                                .foregroundStyle(canSubmitPet ? Theme.action : Theme.inkTertiary)
                        }
                    }
                    .disabled(!canSubmitPet)
                }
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
            .sheet(isPresented: $showSpeciesRequestSheet) {
                SpeciesRequestSheet(session: session, repo: repo) { message in
                    speciesRequestBanner = message
                }
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
        }
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    // MARK: - Subsections

    private var avatarUploaderHeader: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                if let avatarSource = resolvedAvatarSource {
                    Color.clear
                        .overlay(
                            MettageRemoteImage(
                                source: avatarSource,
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
            .disabled(isUploadingAvatar || isSaving)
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
        .padding(.top, Theme.Spacing.xs)
    }

    private var resolvedAvatarSource: String? {
        if let avatarUrl = avatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !avatarUrl.isEmpty {
            return MediaURLResolver.resolve(avatarUrl)?.absoluteString ?? avatarUrl
        }
        if let filename = avatarPhotoFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
           !filename.isEmpty {
            return filename
        }
        return nil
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

    private var breedSelectionCard: some View {
        let presets = PetProfilePresets.breeds(for: species, isChinese: session.isChinese)

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(session.t("品种（选填）", "Breed (Optional)"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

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

            TextField(
                session.t("其他品种（可选输入）", "Other breed (optional)"),
                text: $breed
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.vertical, 12)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var tagsAndPersonalityCard: some View {
        let presetTags = PetProfilePresets.tags(isChinese: session.isChinese)
        let customTags = selectedTags.filter { !presetTags.contains($0) }
        let presetPersonalities = PetProfilePresets.personalities(isChinese: session.isChinese)

        return VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            // Personalized Tags
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(session.t("个性标签", "Personality Tags"))
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)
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
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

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

            // Personality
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

                TextField(
                    session.t("自定义性格（选填）", "Custom personality (optional)"),
                    text: $personality
                )
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            }

            // Optional bio (kept for compatibility)
            TextField(
                session.t("一句话简介（选填）", "Short bio (optional)"),
                text: $bio
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.vertical, 11)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var socialAndMoodCard: some View {
        let presetMoods = PetProfilePresets.moods(isChinese: session.isChinese)

        return VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(session.t("社交状态", "Social Status"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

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
        .mettageCardShadow()
    }

    // MARK: - Tag & Upload Helpers

    private var canAddCustomTag: Bool {
        let trimmed = customTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && selectedTags.count < 10
    }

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

    private func savePet() {
        guard let userId = session.currentUserId else { return }
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNickname.isEmpty else { return }
        let normalizedTags = Pet.normalizedTags(selectedTags)
        let trimmedPersonality = personality.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMood = todayMood.trimmingCharacters(in: .whitespacesAndNewlines)

        func finish(with pet: Pet) {
            if let onCreated {
                onCreated(pet)
                dismiss()
            } else {
                session.finishQuickPetCreation(with: pet)
            }
        }

        if let remote = repo as? RemoteDataRepository {
            isSaving = true
            saveError = nil
            Task {
                do {
                    let pet = try await remote.createPetRemotely(
                        ownerId: userId,
                        nickname: trimmedNickname,
                        species: species,
                        breed: breed,
                        gender: .unspecified,
                        birthday: nil,
                        bio: bio,
                        avatarColorHex: Theme.avatarPalette[0],
                        avatarPhotoFilename: avatarPhotoFilename,
                        avatarUrl: avatarUrl,
                        tags: normalizedTags,
                        personality: trimmedPersonality,
                        socialStatus: socialStatus,
                        todayMood: trimmedMood
                    )
                    isSaving = false
                    finish(with: pet)
                } catch {
                    isSaving = false
                    saveError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    session.showToast(
                        icon: "wifi.exclamationmark",
                        text: session.t("创建失败：\(saveError ?? "")", "Failed: \(saveError ?? "")"),
                        tint: Theme.accentHeart
                    )
                }
            }
        } else {
            let pet = repo.createPet(
                ownerId: userId,
                nickname: trimmedNickname,
                species: species,
                breed: breed,
                gender: .unspecified,
                birthday: nil,
                bio: bio,
                avatarColorHex: Theme.avatarPalette[0],
                avatarPhotoFilename: avatarPhotoFilename,
                avatarUrl: avatarUrl,
                tags: normalizedTags,
                personality: trimmedPersonality,
                socialStatus: socialStatus,
                todayMood: trimmedMood
            )
            finish(with: pet)
        }
    }
}

// MARK: - Shared Pet Onboarding Layouts & Components

struct PetChipFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + lineSpacing
                lineHeight = 0
            }
            maxUsedWidth = max(maxUsedWidth, currentX + size.width)
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(
            width: maxWidth.isFinite ? maxWidth : maxUsedWidth,
            height: currentY + lineHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

struct PetSocialStatusGrid: View {
    @Binding var selectedStatus: PetSocialStatus?
    let isChinese: Bool
    var onToggle: (() -> Void)? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(PetSocialStatus.allCases) { status in
                let isSelected = selectedStatus == status
                Button {
                    onToggle?()
                    selectedStatus = isSelected ? nil : status
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: status.symbolName)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isSelected ? Theme.action : Theme.inkSecondary)
                            Spacer(minLength: 0)
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Theme.action)
                            }
                        }

                        Text(status.title(isChinese: isChinese))
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(isSelected ? Theme.action : Theme.inkPrimary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                    .background(
                        isSelected ? Theme.tint : Theme.surfaceMuted,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                            .strokeBorder(isSelected ? Theme.action.opacity(0.55) : Color.clear, lineWidth: 1.2)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.97))
                .accessibilityLabel(status.title(isChinese: isChinese))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

private struct SpeciesRequestSheet: View {
    let session: AppSession
    let repo: DataRepository
    var onSubmitted: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var speciesName: String = ""
    @State private var note: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        !speciesName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Theme.action)
                            Text(session.t("告诉我们你的小宠物种", "Tell Us About Your Pet Species"))
                                .font(Theme.Typography.title)
                                .foregroundStyle(Theme.inkPrimary)
                        }

                        Text(session.t(
                            "Mettage 正在持续扩充支持的小宠品类，提交后我们会尽快评估并上线。",
                            "We're expanding supported pet species on Mettage. Submit yours and we'll review it soon."
                        ))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineSpacing(3)

                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(session.t("物种名称 *", "Species Name *"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkSecondary)

                            TextField(
                                session.t("例如：刺猬 / 水豚 / 守宫", "e.g. Hedgehog / Capybara / Gecko"),
                                text: $speciesName
                            )
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                            .padding(.horizontal, Theme.Spacing.base)
                            .padding(.vertical, 12)
                            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(session.t("补充说明（选填）", "Note (Optional)"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkSecondary)

                            TextField(
                                session.t("品种特点或希望支持的记录功能...", "Care details or features you'd like..."),
                                text: $note,
                                axis: .vertical
                            )
                            .lineLimit(3...5)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                            .padding(Theme.Spacing.base)
                            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                        }
                    }
                    .padding(Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    if let errorMessage {
                        Text(errorMessage)
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.accentHeart)
                            .padding(.horizontal, Theme.Spacing.xs)
                    }

                    Button {
                        submitSpeciesRequest()
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(session.t("提交申请", "Submit Request"))
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            canSubmit ? Theme.action : Theme.action.opacity(0.45),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .disabled(!canSubmit)
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("申请新增其他小宠", "Request New Species"))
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
        .presentationDetents([.medium, .large])
    }

    private func submitSpeciesRequest() {
        let trimmedName = speciesName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !isSubmitting else { return }

        if let remote = repo as? RemoteDataRepository {
            isSubmitting = true
            errorMessage = nil
            Task {
                defer { isSubmitting = false }
                do {
                    _ = try await remote.requestSpeciesRemotely(speciesName: trimmedName, note: note)
                    let successText = session.t("已提交申请，审核通过后将第一时间上线", "Request submitted! We'll notify you as soon as it launches.")
                    session.showToast(
                        icon: "checkmark.circle.fill",
                        text: successText,
                        tint: Theme.action
                    )
                    onSubmitted(successText)
                    dismiss()
                } catch {
                    errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        } else {
            let localMessage = session.t(
                "当前为离线演示模式，已本地记录「\(trimmedName)」申请，联网登录后可正式提交审核。",
                "Offline demo mode: noted your request for \"\(trimmedName)\" locally. Sign in online to submit for review."
            )
            session.showToast(
                icon: "checkmark.circle.fill",
                text: localMessage,
                tint: Theme.hero
            )
            onSubmitted(localMessage)
            dismiss()
        }
    }
}
