import SwiftUI
import PhotosUI

struct ComposerView: View {
    let session: AppSession
    let repo: DataRepository
    let communityId: String?
    let communityName: String?
    let onPublished: (() -> Void)?

    init(
        session: AppSession,
        repo: DataRepository,
        communityId: String? = nil,
        communityName: String? = nil,
        onPublished: (() -> Void)? = nil
    ) {
        self.session = session
        self.repo = repo
        self.communityId = communityId
        self.communityName = communityName
        self.onPublished = onPublished
    }

    @Environment(\.dismiss) private var dismiss

    @State private var authorPetId: UUID?
    @State private var linkedPetIds: Set<UUID> = []
    @State private var content: String = ""
    @State private var locationTag: String = ""
    @State private var visibility: PostVisibility = .public
    @State private var mediaItems: [PostMediaItem] = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showPresetPicker: Bool = false
    @State private var showLocationPicker: Bool = false
    @State private var isPublishing: Bool = false
    @State private var publishGate = ComposerPublishGate()
    @State private var publishIdempotency = PostPublishIdempotency()
    @State private var isUploadingPhotos: Bool = false
    @State private var failedUploadPayloads: [Data] = []
    @State private var uploadErrorMessage: String?
    @State private var publishErrorMessage: String?
    @State private var pendingPublishConfirmation: PostPublishConfirmation?
    @State private var showingPublishConfirmation = false

    var body: some View {
        let myPets = session.myPets(in: repo)

        NavigationStack {
            composerScrollContent(myPets: myPets)
            .background(Theme.canvas)
            .navigationTitle(session.t("发布记录", "New Post"))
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
                        requestPublishConfirmation()
                    } label: {
                        if isPublishing {
                            ProgressView()
                                .tint(Theme.action)
                        } else {
                            Text(session.t("发布", "Publish"))
                                .fontWeight(.bold)
                                .foregroundStyle(
                                    (content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && mediaItems.isEmpty) || isPublishing
                                        ? Theme.inkTertiary
                                        : Theme.action
                                )
                        }
                    }
                    .disabled(
                        (content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && mediaItems.isEmpty)
                            || isPublishing
                            || isUploadingPhotos
                    )
                }
            }
            .onAppear {
                if let active = session.activePet(in: repo) {
                    authorPetId = active.id
                    linkedPetIds = [active.id]
                }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-mettageOpenComposerLocation") {
                    showLocationPicker = true
                }
                #endif
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task {
                    await uploadPickedPhotos(newItems)
                }
            }
            .sheet(isPresented: $showPresetPicker) {
                presetPickerSheet
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .sheet(isPresented: $showLocationPicker) {
                LocationPickerSheet(selectedLocation: $locationTag, session: session, repo: repo)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .alert(
                session.t("确认发布", "Confirm publish"),
                isPresented: $showingPublishConfirmation,
                presenting: pendingPublishConfirmation
            ) { snapshot in
                Button(session.t("发布", "Publish")) {
                    confirmPublishFromAlert(snapshot)
                }
                Button(session.t("取消", "Cancel"), role: .cancel) {
                    pendingPublishConfirmation = nil
                }
            } message: { snapshot in
                Text(snapshot.confirmationSummary(isChinese: session.isChinese))
            }
        }
    }

    private func composerScrollContent(myPets: [Pet]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                composerHeaderCards(myPets: myPets)
                composerPhotosCard
                composerVisibilityAndPetsCards(myPets: myPets)
                composerLocationAndSubmitCards
            }
            .padding(Theme.Spacing.base)
            .padding(.bottom, Theme.Spacing.lg)
        }
    }

    @ViewBuilder
    private func composerHeaderCards(myPets: [Pet]) -> some View {
        if let communityName = communityName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !communityName.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "globe.asia.australia.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(session.t("发布至 · \(communityName)", "Posting to · \(communityName)"))
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.action)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, 7)
            .background(Theme.tint, in: Capsule())
        }

        if !myPets.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(session.t("发布身份", "Post As"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(myPets, id: \.id) { pet in
                            let isSelected = authorPetId == pet.id
                            Button {
                                authorPetId = pet.id
                                linkedPetIds.insert(pet.id)
                            } label: {
                                HStack(spacing: 6) {
                                    PetAvatarView(pet: pet, size: 28)
                                    Text(pet.nickname)
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                        .lineLimit(1)
                                }
                                .padding(.leading, 6)
                                .padding(.trailing, Theme.Spacing.md)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Theme.action : Theme.card,
                                    in: Capsule()
                                )
                                .mettageCardShadow()
                            }
                            .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }

        ZStack(alignment: .topLeading) {
            TextEditor(text: $content)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .frame(minHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(Theme.Spacing.md)

            if content.isEmpty {
                Text(session.t("记录今天的可爱瞬间或成长日记...", "Share a moment or private pet note..."))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkTertiary)
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.vertical, 20)
                    .allowsHitTesting(false)
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var composerPhotosCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text(session.t("照片", "Photos"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                Button {
                    showPresetPicker = true
                } label: {
                    Label(session.t("示例图片", "Samples"), systemImage: "sparkles.rectangle.stack")
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.action)
                        .lineLimit(1)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 6)
                        .background(Theme.tint, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.sm) {
                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: max(1, 6 - mediaItems.count),
                        matching: .images
                    ) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus")
                                .font(.title2)
                            Text(session.t("相册", "Library"))
                                .font(Theme.Typography.metaSemibold)
                        }
                        .foregroundStyle(Theme.action)
                        .frame(width: 96, height: 96)
                        .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }

                    ForEach(mediaItems) { item in
                        ZStack(alignment: .topTrailing) {
                            mediaThumb(item)
                                .frame(width: 96, height: 96)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

                            Button {
                                mediaItems.removeAll(where: { $0.id == item.id })
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white, .black.opacity(0.6))
                            }
                            .accessibilityLabel(session.t("移除照片", "Remove photo"))
                            .padding(6)
                        }
                    }

                    if isUploadingPhotos {
                        VStack(spacing: 6) {
                            ProgressView()
                                .tint(Theme.action)
                            Text(session.t("上传中...", "Uploading..."))
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(width: 96, height: 96)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }
                }
            }

            if !failedUploadPayloads.isEmpty {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accentHeart)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            session.t(
                                "\(failedUploadPayloads.count) 张照片上传失败",
                                "\(failedUploadPayloads.count) photo(s) failed to upload"
                            )
                        )
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.accentHeart)

                        if let uploadErrorMessage, !uploadErrorMessage.isEmpty {
                            Text(uploadErrorMessage)
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: Theme.Spacing.xs)

                    Button {
                        retryFailedUploads()
                    } label: {
                        Text(
                            session.t(
                                "重试上传 (\(failedUploadPayloads.count))",
                                "Retry (\(failedUploadPayloads.count))"
                            )
                        )
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.accentHeart, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    .disabled(isUploadingPhotos)
                    .accessibilityLabel(session.t("重试上传失败的照片", "Retry failed photo uploads"))
                }
                .padding(Theme.Spacing.md)
                .background(
                    Theme.accentHeart.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                )
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    @ViewBuilder
    private func composerVisibilityAndPetsCards(myPets: [Pet]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(session.t("可见范围", "Visibility"))
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkSecondary)

            HStack(spacing: Theme.Spacing.xs) {
                ForEach(PostVisibility.allCases) { vis in
                    let isSelected = visibility == vis
                    Button {
                        visibility = vis
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: vis.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                            Text(vis.displayName(isChinese: session.isChinese))
                                .font(Theme.Typography.label)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 10)
                        .background(
                            isSelected ? (vis == .private ? Theme.hero : Theme.action) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))
                }
            }
            .padding(4)
            .background(Theme.surfaceMuted, in: Capsule())

            Text(
                visibility == .public
                    ? session.t("公开动态会出现在首页，并自动收录到宠物时间线。", "Public posts appear in Feed and linked pet timelines.")
                    : session.t("私密记录仅你自己可见，保存在宠物时间线中。", "Private records are visible only to you.")
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()

        if myPets.count > 1 {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text(session.t("同步到宠物时间线", "Include in Timelines"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkSecondary)

                ForEach(myPets, id: \.id) { pet in
                    let isLinked = linkedPetIds.contains(pet.id)
                    Button {
                        if isLinked && linkedPetIds.count > 1 {
                            linkedPetIds.remove(pet.id)
                        } else {
                            linkedPetIds.insert(pet.id)
                        }
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            PetAvatarView(pet: pet, size: 32)
                            Text(pet.nickname)
                                .font(Theme.Typography.body)
                                .foregroundStyle(Theme.inkPrimary)
                            Spacer()
                            Image(systemName: isLinked ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundStyle(isLinked ? Theme.action : Theme.inkTertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.base)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        }
    }

    @ViewBuilder
    private var composerLocationAndSubmitCards: some View {
        let trimmedLocation = locationTag.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack(spacing: Theme.Spacing.sm) {
            Button {
                session.hapticSelectionCount &+= 1
                showLocationPicker = true
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.action)

                    Text(
                        trimmedLocation.isEmpty
                            ? session.t("添加地点（选填）", "Add location (optional)")
                            : trimmedLocation
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(trimmedLocation.isEmpty ? Theme.inkTertiary : Theme.inkPrimary)
                    .lineLimit(1)

                    Spacer()

                    if trimmedLocation.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.inkTertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                trimmedLocation.isEmpty
                    ? session.t("添加地点", "Add location")
                    : session.t("已选择地点：\(trimmedLocation)", "Selected location: \(trimmedLocation)")
            )

            if !trimmedLocation.isEmpty {
                Button {
                    session.hapticSelectionCount &+= 1
                    locationTag = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.t("清除地点", "Clear location"))
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()

        if let publishErrorMessage, !publishErrorMessage.isEmpty {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentHeart)

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.t("发布未能完成，内容与照片已保留", "Publish failed — your text & photos are safe"))
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.accentHeart)
                    Text(publishErrorMessage)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: Theme.Spacing.xs)

                if hasInvalidOwnedPetSelection {
                    Button {
                        resetSelectionToActiveOwnedPet()
                    } label: {
                        Text(session.t("重新选择", "Re-select"))
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.action, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    .disabled(isPublishing || isUploadingPhotos)
                    .accessibilityLabel(session.t("重新选择当前账号下的宠物", "Re-select pets under current account"))
                } else {
                    Button {
                        requestPublishConfirmation()
                    } label: {
                        Text(session.t("重试发布", "Retry Publish"))
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.accentHeart, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    .disabled(isPublishing || isUploadingPhotos)
                    .accessibilityLabel(session.t("重试发布记录", "Retry publishing post"))
                }
            }
            .padding(Theme.Spacing.md)
            .background(
                Theme.accentHeart.opacity(0.10),
                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            )
        }

        let canPublish = !(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && mediaItems.isEmpty) && !isPublishing && !isUploadingPhotos
        Button {
            requestPublishConfirmation()
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                if isPublishing {
                    ProgressView()
                        .tint(.white)
                }
                Text(session.t("发布记录", "Publish Post"))
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                canPublish ? Theme.action : Theme.action.opacity(0.45),
                in: Capsule()
            )
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!canPublish)
    }

    private var hasInvalidOwnedPetSelection: Bool {
        let ownedPetIds = Set(session.myPets(in: repo).map(\.id))
        return !PostPublishConfirmation.hasValidOwnedPets(
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            ownedPetIds: ownedPetIds
        )
    }

    private func resetSelectionToActiveOwnedPet() {
        pendingPublishConfirmation = nil
        showingPublishConfirmation = false
        publishErrorMessage = nil
        if let active = session.activePet(in: repo) ?? session.myPets(in: repo).first {
            authorPetId = active.id
            linkedPetIds = [active.id]
        } else {
            authorPetId = nil
            linkedPetIds = []
        }
    }

    private func handleInvalidOwnedPetsSelection() {
        pendingPublishConfirmation = nil
        showingPublishConfirmation = false
        let message = session.t(
            "所选发言宠物或同框关联宠物已不在当前账号可选范围内，请重新选择后再发布",
            "The selected pet or one of the linked pets is no longer in your account. Please re-select before publishing."
        )
        publishErrorMessage = message
        session.showToast(
            icon: "exclamationmark.triangle.fill",
            text: message,
            tint: Theme.accentHeart
        )
    }

    private func currentDraftFingerprint(
        authorUserId: UUID?,
        authorPetId: UUID?,
        linkedPetIds: [UUID],
        visibilityRawValue: String
    ) -> PostPublishIdempotency.DraftFingerprint {
        PostPublishIdempotency.DraftFingerprint(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            content: content,
            mediaValues: mediaItems.map { item in
                "\(item.id)|\(item.kind.rawValue)|\(item.value)|\(item.key ?? "")|\(item.width.map(String.init) ?? "")|\(item.height.map(String.init) ?? "")"
            },
            visibilityRawValue: visibilityRawValue,
            linkedPetIds: linkedPetIds,
            locationTag: locationTag,
            communityId: communityId
        )
    }

    private func confirmPublishFromAlert(_ snapshot: PostPublishConfirmation) {
        let ownedPetIds = Set(session.myPets(in: repo).map(\.id))
        guard snapshot.matchesOwnedPets(ownedPetIds),
              PostPublishConfirmation.hasValidOwnedPets(
                authorPetId: authorPetId,
                linkedPetIds: linkedPetIds,
                ownedPetIds: ownedPetIds
              ) else {
            handleInvalidOwnedPetsSelection()
            return
        }
        guard pendingPublishConfirmation?.id == snapshot.id,
              snapshot.matchesForm(
                authorPetId: authorPetId,
                visibilityRawValue: visibility.rawValue,
                linkedPetIds: linkedPetIds,
                photoCount: mediaItems.count
              ) else {
            pendingPublishConfirmation = nil
            return
        }
        publish(confirmed: snapshot)
    }

    private func requestPublishConfirmation() {
        let myPets = session.myPets(in: repo)
        let ownedPetIds = Set(myPets.map(\.id))
        guard PostPublishConfirmation.hasValidOwnedPets(
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            ownedPetIds: ownedPetIds
        ),
              let authorPetId,
              let author = myPets.first(where: { $0.id == authorPetId }),
              let snapshot = PostPublishConfirmation.make(
                authorPetId: authorPetId,
                visibilityRawValue: visibility.rawValue,
                linkedPetIds: linkedPetIds,
                authorNickname: author.nickname,
                visibilityDisplay: visibility.displayName(isChinese: session.isChinese),
                petNames: Dictionary(uniqueKeysWithValues: myPets.map { ($0.id, $0.nickname) }),
                ownedPetIds: ownedPetIds,
                photoCount: mediaItems.count
              ) else {
            handleInvalidOwnedPetsSelection()
            return
        }
        pendingPublishConfirmation = snapshot
        showingPublishConfirmation = true
    }

    @ViewBuilder
    private func mediaThumb(_ item: PostMediaItem) -> some View {
        switch item.kind {
        case .localFile, .remoteURL:
            Color.clear
                .overlay {
                    MettageRemoteImage(
                        source: item.value,
                        role: .thumbnail,
                        contentMode: .fill,
                        placeholder: {
                            Color.secondary.opacity(0.15)
                        },
                        failure: {
                            Color.secondary.opacity(0.2)
                        }
                    )
                }
                .clipped()
        case .preset:
            if UIImage(named: item.value) != nil {
                Image(item.value)
                    .resizable()
                    .scaledToFill()
            } else {
                let theme = PresetPhotoTheme.find(item.value)
                ZStack {
                    LinearGradient(
                        colors: theme.gradientHex.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    VStack(spacing: 4) {
                        Image(systemName: theme.symbol)
                            .font(.title3)
                        Text(session.isChinese ? theme.titleZh : theme.titleEn)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }

    private var presetPickerSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    ForEach(PresetPhotoTheme.all) { theme in
                        Button {
                            mediaItems.append(.preset(theme.id))
                            showPresetPicker = false
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                if UIImage(named: theme.id) != nil {
                                    Image(theme.id)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 54, height: 54)
                                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                                } else {
                                    RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: theme.gradientHex.map { Color(hex: $0) },
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 54, height: 54)
                                        .overlay(
                                            Image(systemName: theme.symbol)
                                                .foregroundStyle(.white)
                                        )
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(session.isChinese ? theme.titleZh : theme.titleEn)
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(session.isChinese ? theme.subtitleZh : theme.subtitleEn)
                                        .font(Theme.Typography.meta)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Theme.action)
                            }
                            .padding(Theme.Spacing.md)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                            .mettageCardShadow()
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.98))
                    }
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("选择示例配图", "Choose Sample Card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("关闭", "Close")) {
                        showPresetPicker = false
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }

    private func uploadPayloadsConcurrently(
        _ payloads: [Data],
        maxConcurrent: Int = 3
    ) async -> (uploaded: [PostMediaItem], failed: [Data], lastError: String?) {
        guard !payloads.isEmpty else { return ([], [], nil) }
        let uploader = session.mediaUploader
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

        var uploaded: [PostMediaItem] = []
        var failed: [Data] = []
        var lastError: String?
        for (index, outcome) in results.enumerated() {
            switch outcome {
            case .success(let item):
                uploaded.append(item)
            case .failure(let error):
                failed.append(payloads[index])
                lastError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            case .none:
                failed.append(payloads[index])
            }
        }
        return (uploaded, failed, lastError)
    }

    private func uploadPickedPhotos(_ items: [PhotosPickerItem]) async {
        isUploadingPhotos = true
        uploadErrorMessage = nil

        var payloads: [Data] = []
        payloads.reserveCapacity(items.count)
        for item in items {
            if let original = try? await item.loadTransferable(type: Data.self),
               let jpeg = PetPhotoUploadPrep.jpeg(original) {
                payloads.append(jpeg)
            }
        }

        let outcome = await uploadPayloadsConcurrently(payloads, maxConcurrent: 3)
        if !outcome.uploaded.isEmpty {
            mediaItems.append(contentsOf: outcome.uploaded)
        }
        if !outcome.failed.isEmpty {
            failedUploadPayloads.append(contentsOf: outcome.failed)
            uploadErrorMessage = outcome.lastError
        }
        selectedPhotoItems = []
        isUploadingPhotos = false
    }

    private func retryFailedUploads() {
        let pending = failedUploadPayloads
        guard !pending.isEmpty, !isUploadingPhotos else { return }

        failedUploadPayloads = []
        uploadErrorMessage = nil
        isUploadingPhotos = true

        Task {
            let outcome = await uploadPayloadsConcurrently(pending, maxConcurrent: 3)
            if !outcome.uploaded.isEmpty {
                mediaItems.append(contentsOf: outcome.uploaded)
            }
            failedUploadPayloads = outcome.failed
            uploadErrorMessage = outcome.lastError
            isUploadingPhotos = false
        }
    }

    private func publish(confirmed: PostPublishConfirmation) {
        guard publishGate.tryBegin() else { return }
        let initialOwnedPetIds = Set(session.myPets(in: repo).map(\.id))
        guard confirmed.matchesOwnedPets(initialOwnedPetIds),
              PostPublishConfirmation.hasValidOwnedPets(
                authorPetId: authorPetId,
                linkedPetIds: linkedPetIds,
                ownedPetIds: initialOwnedPetIds
              ) else {
            publishGate.finish()
            handleInvalidOwnedPetsSelection()
            return
        }
        guard pendingPublishConfirmation?.id == confirmed.id,
              let userId = session.currentUserId,
              let chosenAuthorPetId = authorPetId,
              confirmed.matchesForm(
                authorPetId: authorPetId,
                visibilityRawValue: visibility.rawValue,
                linkedPetIds: linkedPetIds,
                photoCount: mediaItems.count
              ),
              let confirmedVisibility = PostVisibility(rawValue: confirmed.visibilityRawValue) else {
            publishGate.finish()
            return
        }
        let linked = confirmed.linkedPetIds
        pendingPublishConfirmation = nil

        publishErrorMessage = nil

        let fingerprint = currentDraftFingerprint(
            authorUserId: userId,
            authorPetId: chosenAuthorPetId,
            linkedPetIds: linked,
            visibilityRawValue: confirmedVisibility.rawValue
        )
        let idempotencyKey = publishIdempotency.key(for: fingerprint)

        func payloadStillMatches() -> Bool {
            let currentOwnedPetIds = Set(session.myPets(in: repo).map(\.id))
            guard confirmed.matchesOwnedPets(currentOwnedPetIds),
                  PostPublishConfirmation.hasValidOwnedPets(
                    authorPetId: authorPetId,
                    linkedPetIds: linkedPetIds,
                    ownedPetIds: currentOwnedPetIds
                  ) else {
                handleInvalidOwnedPetsSelection()
                return false
            }
            return confirmed.matchesForm(
                authorPetId: authorPetId,
                visibilityRawValue: visibility.rawValue,
                linkedPetIds: linkedPetIds,
                photoCount: mediaItems.count
            )
                && confirmed.matchesPayload(
                    authorPetId: chosenAuthorPetId,
                    visibilityRawValue: confirmedVisibility.rawValue,
                    linkedPetIds: linked
                )
                && session.currentUserId == userId
        }

        func celebrateAndDismiss() {
            onPublished?()
            session.showToast(
                icon: confirmedVisibility == .private ? "lock.fill" : "sparkles",
                text: confirmedVisibility == .private
                    ? session.t("私密记录已收录至时间线", "Private note saved to timeline")
                    : session.t("发布成功！已同步至宠物时间线", "Published & added to timeline"),
                tint: confirmedVisibility == .private ? Theme.sage : Theme.accent
            )
            dismiss()
        }

        if let remote = repo as? RemoteDataRepository {
            isPublishing = true
            Task {
                defer {
                    isPublishing = false
                    publishGate.finish()
                }
                guard payloadStillMatches() else { return }
                do {
                    _ = try await remote.createPostRemotely(
                        authorUserId: userId,
                        authorPetId: chosenAuthorPetId,
                        linkedPetIds: linked,
                        content: content,
                        mediaItems: mediaItems,
                        visibility: confirmedVisibility,
                        locationTag: locationTag,
                        communityId: communityId,
                        idempotencyKey: idempotencyKey
                    )
                    publishIdempotency.markPublished()
                    publishErrorMessage = nil
                    session.notifyPostsChanged()
                    celebrateAndDismiss()
                } catch {
                    let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    publishErrorMessage = message
                    session.showToast(
                        icon: "wifi.exclamationmark",
                        text: session.t("发布失败：\(message)", "Publish failed: \(message)"),
                        tint: Theme.accentHeart
                    )
                }
            }
        } else {
            defer { publishGate.finish() }
            guard payloadStillMatches() else { return }
            _ = repo.createPost(
                authorUserId: userId,
                authorPetId: chosenAuthorPetId,
                linkedPetIds: linked,
                content: content,
                mediaItems: mediaItems,
                visibility: confirmedVisibility,
                locationTag: locationTag,
                idempotencyKey: idempotencyKey
            )
            publishIdempotency.markPublished()
            session.notifyPostsChanged()
            celebrateAndDismiss()
        }
    }
}
