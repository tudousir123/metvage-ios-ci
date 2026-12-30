import SwiftUI
import PhotosUI
import UIKit

extension PetAIInteractiveFrames {
    /// Resolves all 4 sprite paths into concrete URLs, returning `nil` if any frame is missing or invalid.
    func resolvedFrameURLs(apiBaseURL: URL = AppConfig.apiBaseURL) -> InteractivePetFrameURLs? {
        guard isComplete else { return nil }
        return InteractivePetFrameURLs(
            idleOpen: MediaURLResolver.resolve(idleOpen, apiBaseURL: apiBaseURL),
            idleBlink: MediaURLResolver.resolve(idleBlink, apiBaseURL: apiBaseURL),
            pettingHappy: MediaURLResolver.resolve(pettingHappy, apiBaseURL: apiBaseURL),
            eatingTreat: MediaURLResolver.resolve(eatingTreat, apiBaseURL: apiBaseURL)
        )
    }
}

// MARK: - AI Photoreal Interactive Pet Studio Sheet

struct PetAIInteractiveSheet: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var selectedImage: UIImage? = nil
    @State private var isLoadingPhoto: Bool = false
    @State private var photoLoadGate = PetPhotoLoadGate()
    @State private var photoLoadTask: Task<Void, Never>?

    @State private var heroImageUrl: String?
    @State private var interactiveFrames: PetAIInteractiveFrames?
    @State private var interactiveVideos: PetAIInteractiveVideos?
    @State private var generatedAt: Date?

    @State private var isGenerating: Bool = false
    @State private var errorMessage: String? = nil
    @State private var previewTrigger: HeroPetInteractionTrigger? = nil

    init(pet: Pet, session: AppSession, repo: DataRepository) {
        self.pet = pet
        self.session = session
        self.repo = repo
        _heroImageUrl = State(initialValue: pet.aiHeroImageUrl)
        _interactiveFrames = State(initialValue: pet.aiInteractiveFrames)
        _interactiveVideos = State(initialValue: pet.aiInteractiveVideos)
        _generatedAt = State(initialValue: pet.aiInteractiveVideos?.generatedAt ?? pet.aiInteractiveGeneratedAt)
    }

    private var trimmedAvatarUrl: String? {
        guard let raw = pet.avatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var hasReusableAvatar: Bool {
        trimmedAvatarUrl != nil
    }

    private var hasPhotoSource: Bool {
        selectedImage != nil || hasReusableAvatar
    }

    private var resolvedHeroURL: URL? {
        MediaURLResolver.resolve(heroImageUrl)
    }

    private var resolvedVideoURLs: InteractiveCartoonVideoURLs? {
        interactiveVideos?.resolvedVideoURLs()
    }

    private var resolvedFrameURLs: InteractivePetFrameURLs? {
        interactiveFrames?.resolvedFrameURLs()
    }

    private var hasGeneratedCartoonVideos: Bool {
        resolvedVideoURLs != nil
    }

    private var hasGeneratedAssets: Bool {
        resolvedVideoURLs != nil || resolvedFrameURLs != nil || resolvedHeroURL != nil
    }

    private var canTriggerGeneration: Bool {
        session.isLoggedIn && hasPhotoSource && !isGenerating && !isLoadingPhoto
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    headerCard

                    if !session.isLoggedIn {
                        signInPromptCard
                    }

                    photoSourceCard

                    if isGenerating {
                        generatingProgressCard
                    }

                    if let errorMessage {
                        errorBanner(errorMessage)
                    }

                    generateCTAButton

                    if hasGeneratedAssets {
                        previewSection
                    }
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.lg)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(
                session.t(
                    zh: "3D 卡通互动宠工坊",
                    en: "3D Cartoon Pet Studio",
                    ja: "3D アニメペット工房",
                    ko: "3D 카툰 펫 스튜디오"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        session.t(
                            zh: "完成",
                            en: "Done",
                            ja: "完了",
                            ko: "완료"
                        )
                    ) {
                        cancelPhotoLoad()
                        dismiss()
                    }
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.action)
                }
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else {
                    cancelPhotoLoad()
                    return
                }
                loadPickedPhoto(from: newItem)
            }
            .onDisappear {
                cancelPhotoLoad()
            }
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    // MARK: - Header Card

    private var headerCard: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.md) {
            PetAvatarView(pet: pet, size: 56, showRing: true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(pet.nickname)
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)

                    Text(
                        session.t(
                            zh: "3D 毛绒动效",
                            en: "3D Animated",
                            ja: "3D アニメ",
                            ko: "3D 애니메이션"
                        )
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Theme.tint, in: Capsule())
                }

                Text(
                    session.t(
                        zh: "用 1 张自家毛孩子照片，定制专属 3D 卡通毛绒手办与 3 段无缝循环动画（待机呼吸眨眼、摸头开心撒娇、开心吃零食）。",
                        en: "Turn 1 photo of your pet into a custom 3D plush figurine with 3 seamless looping animations (idle breathing, happy petting, and treat time).",
                        ja: "愛犬・愛猫の写真 1 枚から、3D ぬいぐるみ風フィギュアと 3 つのループアニメ（待機・なでなで・おやつ）を作成します。",
                        ko: "반려동물 사진 1장으로 3D 플러시 피규어와 3가지 자연스러운 루프 애니메이션(대기·쓰다듬기·간식)을 만들어요."
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Guest Sign-In Prompt

    private var signInPromptCard: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.action)

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    session.t(
                        zh: "登录后即可生成专属 3D 卡通互动宠",
                        en: "Sign in to generate your 3D cartoon pet",
                        ja: "ログインして 3D アニメペットを作成",
                        ko: "로그인하고 나만의 3D 카툰 펫을 만들어 보세요"
                    )
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Text(
                    session.t(
                        zh: "生成后的 3D 卡通形象与 3 段互动动画会自动保存到你的宠物档案。",
                        en: "Your 3D plush figurine and 3 interactive animations will be saved to your pet's profile.",
                        ja: "作成した 3D フィギュアと 3 つのインタラクティブ動画はペットプロフィールに保存されます。",
                        ko: "생성된 3D 피규어와 3가지 인터랙티브 애니메이션은 반려동물 프로필에 자동 저장돼요."
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button {
                session.hapticSelectionCount &+= 1
                dismiss()
                session.showLoginSheet = true
            } label: {
                Text(
                    session.t(
                        zh: "去登录",
                        en: "Sign In",
                        ja: "ログイン",
                        ko: "로그인"
                    )
                )
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
        }
        .padding(14)
        .background(Theme.tint.opacity(0.75), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.hero.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - Photo Source Selector Card

    private var photoSourceCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .center) {
                Text(
                    session.t(
                        zh: "参考照片来源",
                        en: "Reference Photo",
                        ja: "参考写真",
                        ko: "참고 사진 선택"
                    )
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Spacer()

                if selectedImage != nil {
                    Button {
                        session.hapticSelectionCount &+= 1
                        cancelPhotoLoad()
                        withAnimation(.easeOut(duration: 0.2)) {
                            selectedImage = nil
                            selectedPhotoItem = nil
                        }
                    } label: {
                        Text(
                            hasReusableAvatar
                                ? session.t(
                                    zh: "改用当前头像",
                                    en: "Use Current Avatar",
                                    ja: "現在のアイコンを使う",
                                    ko: "현재 프로필 사진 사용"
                                )
                                : session.t(
                                    zh: "清除所选",
                                    en: "Clear",
                                    ja: "クリア",
                                    ko: "선택 해제"
                                )
                        )
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.hero)
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating)
                }
            }

            HStack(alignment: .center, spacing: Theme.Spacing.md) {
                photoSourceThumbnail

                VStack(alignment: .leading, spacing: 8) {
                    Text(photoSourceStatusTitle)
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(photoSourceStatusSubtitle)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(hasPhotoSource ? Theme.inkSecondary : Theme.accentHeart)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        HStack(spacing: 6) {
                            if isLoadingPhoto {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(Theme.action)
                            } else {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(
                                selectedImage != nil
                                    ? session.t(
                                        zh: "重选相册照片",
                                        en: "Choose Another Photo",
                                        ja: "別の写真を選ぶ",
                                        ko: "다른 사진 고르기"
                                    )
                                    : session.t(
                                        zh: "从相册选择照片",
                                        en: "Pick from Photos",
                                        ja: "アルバムから選ぶ",
                                        ko: "앨범에서 사진 선택"
                                    )
                            )
                            .font(Theme.Typography.metaSemibold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(Theme.tint, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                    .disabled(isGenerating || isLoadingPhoto)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    @ViewBuilder
    private var photoSourceThumbnail: some View {
        ZStack(alignment: .bottomTrailing) {
            if let selectedImage {
                Image(uiImage: selectedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else if let avatarURL = MediaURLResolver.resolve(trimmedAvatarUrl) {
                Color.clear
                    .overlay(
                        MettageRemoteImage(
                            url: avatarURL,
                            role: .thumbnail,
                            contentMode: .fill
                        ) {
                            avatarThumbnailFallback
                        }
                    )
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.surfaceMuted)
                    .frame(width: 84, height: 84)
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(Theme.hero.opacity(0.75))
                            Text(
                                session.t(
                                    zh: "待选照",
                                    en: "No Photo",
                                    ja: "未選択",
                                    ko: "사진 없음"
                                )
                            )
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.inkTertiary)
                        }
                    )
            }

            if hasPhotoSource {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .background(Circle().fill(.white).padding(2))
                    .offset(x: 4, y: 4)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(hasPhotoSource ? Theme.hero.opacity(0.24) : Theme.hairline, lineWidth: 1)
        )
    }

    private var avatarThumbnailFallback: some View {
        ZStack {
            Theme.tint
            Image(systemName: pet.species.symbolName)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.action)
        }
    }

    private var photoSourceStatusTitle: String {
        if selectedImage != nil {
            return session.t(
                zh: "已选用新拍摄/相册照片",
                en: "New Photo Selected",
                ja: "新しい写真を選択済み",
                ko: "새 사진이 선택되었어요"
            )
        }
        if hasReusableAvatar {
            return session.t(
                zh: "直接使用当前宠物头像",
                en: "Using Current Pet Avatar",
                ja: "現在のペットアイコンを使用",
                ko: "현재 반려동물 프로필 사진 사용"
            )
        }
        return session.t(
            zh: "请先选择一张宠物照片",
            en: "Please Select a Pet Photo First",
            ja: "まずはペットの写真を選んでください",
            ko: "먼저 반려동물 사진을 선택해 주세요"
        )
    }

    private var photoSourceStatusSubtitle: String {
        if selectedImage != nil {
            return session.t(
                zh: "将自动优化分辨率并保留真实毛发与五官特征。",
                en: "Automatically resized while preserving real fur & facial details.",
                ja: "解像度を自動最適化し、毛並みや表情の特徴をそのまま再現します。",
                ko: "해상도를 자동 최적화해 실제 털결과 얼굴 특징을 그대로 살려요."
            )
        }
        if hasReusableAvatar {
            return session.t(
                zh: "可直接一键生成，也可以从相册另选一张正面清晰照片。",
                en: "Ready to generate now, or pick another clear front-facing photo.",
                ja: "このまま生成できます。正面がはっきり写った別の写真も選べます。",
                ko: "바로 생성하거나 정면이 선명한 다른 사진을 고를 수도 있어요."
            )
        }
        return session.t(
            zh: "当前档案还没有头像，请选择 1 张清晰的正面照以开始生成。",
            en: "This pet has no avatar yet. Pick 1 clear front-facing photo to start.",
            ja: "アイコンが未設定です。正面がはっきり写った写真を 1 枚選んでください。",
            ko: "아직 프로필 사진이 없어요. 선명한 정면 사진 1장을 선택해 주세요."
        )
    }

    // MARK: - Calm Generating Progress Card

    private var generatingProgressCard: some View {
        HStack(alignment: .center, spacing: 12) {
            ProgressView()
                .tint(Theme.action)
                .controlSize(.regular)

            VStack(alignment: .leading, spacing: 3) {
                Text(
                    session.t(
                        zh: "正在为你的毛孩子定制 3D 卡通毛绒形象与 3 段无缝循环动画，约需 35–50 秒…",
                        en: "Crafting your pet's 3D plush figurine & 3 seamless looping animations (~35–50s)...",
                        ja: "3D ぬいぐるみ風フィギュアと 3 つのシームレス動画を作成中（約 35〜50 秒）…",
                        ko: "3D 플러시 피규어와 3가지 자연스러운 루프 애니메이션을 제작 중이에요 (약 35~50초 소요)..."
                    )
                )
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.inkPrimary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

                Text(
                    session.t(
                        zh: "包含待机呼吸眨眼、摸头开心与喂零食 3 套动效，生成后会自动透明抠像并同步至首页，请保持页面开启。",
                        en: "Creating idle breathing, happy petting, and treat-time loops with transparent matting. Please keep this page open.",
                        ja: "待機・なでなで・おやつの 3 アニメを順番に生成して透過処理しています。画面を閉じずにお待ちください。",
                        ko: "대기·쓰다듬기·간식 3가지 애니메이션 생성과 투명 배경 처리를 진행 중이에요. 잠시만 기다려 주세요."
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tint.opacity(0.68), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.hero.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - Error Banner

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accentHeart)

            Text(message)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if session.isLoggedIn && hasPhotoSource {
                Button {
                    generateInteractivePet()
                } label: {
                    Text(
                        session.t(
                            zh: "重试",
                            en: "Retry",
                            ja: "再試行",
                            ko: "재시도"
                        )
                    )
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.accentHeart, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.95))
                .disabled(isGenerating)
            }
        }
        .padding(12)
        .background(
            Theme.accentHeart.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.accentHeart.opacity(0.28), lineWidth: 1)
        )
    }

    // MARK: - Primary CTA Button

    private var generateCTAButton: some View {
        Button {
            generateInteractivePet()
        } label: {
            HStack(spacing: 9) {
                if isGenerating {
                    ProgressView()
                        .tint(.white)
                    Text(
                        session.t(
                            zh: "3D 卡通动画生成中…",
                            en: "Generating 3D Animated Pet...",
                            ja: "3D アニメペットを生成中…",
                            ko: "3D 카툰 펫 생성 중..."
                        )
                    )
                    .font(.system(size: 15.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                    Text(
                        hasGeneratedCartoonVideos
                            ? session.t(
                                zh: "重新生成 3D 卡通动画互动宠",
                                en: "Regenerate 3D Animated Pet",
                                ja: "3D アニメペットを再生成",
                                ko: "3D 카툰 애니메이션 펫 다시 생성"
                            )
                            : session.t(
                                zh: "生成 3D 卡通动画互动宠",
                                en: "Generate 3D Animated Pet",
                                ja: "3D アニメペットを生成",
                                ko: "3D 카툰 애니메이션 펫 생성"
                            )
                    )
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                canTriggerGeneration ? Theme.action : Theme.action.opacity(0.45),
                in: Capsule()
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(!canTriggerGeneration)
    }

    // MARK: - Preview Section

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            if let videoURLs = resolvedVideoURLs {
                liveCartoonVideoPreviewCard(videoURLs: videoURLs)
            } else if let frameURLs = resolvedFrameURLs {
                liveInteractivePreviewCard(frameURLs: frameURLs)
            }

            if resolvedVideoURLs == nil, let heroURL = resolvedHeroURL {
                homeHeroPreviewCard(heroURL: heroURL)
            }
        }
    }

    private func liveCartoonVideoPreviewCard(videoURLs: InteractiveCartoonVideoURLs) -> some View {
        let treatEmoji = pet.species == .cat ? "🐟" : "🦴"
        let treatTitle = session.t(
            zh: "喂零食",
            en: "Give Treat",
            ja: "おやつ",
            ko: "간식 주기"
        )

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 6) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.action)
                Text(
                    session.t(
                        zh: "3D 卡通动画互动实测",
                        en: "Live 3D Animated Preview",
                        ja: "3D アニメリアルタイム体験",
                        ko: "3D 카툰 애니메이션 실시간 체험"
                    )
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Spacer()

                Text(
                    session.t(
                        zh: "已同步至首页看板",
                        en: "Active on Home",
                        ja: "ホームに反映済み",
                        ko: "홈 화면 적용됨"
                    )
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.tint, in: Capsule())
            }

            // Stage mimicking the Olive Hero + Curved Cream Card edge
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    Theme.heroBackground
                        .frame(height: 172)
                    Theme.card
                        .frame(height: 24)
                }

                UnevenRoundedRectangle(
                    topLeadingRadius: 24,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 24,
                    style: .continuous
                )
                .fill(Theme.card)
                .frame(height: 36)

                InteractiveCartoonVideoPetView(
                    videoURLs: videoURLs,
                    petName: pet.nickname,
                    species: pet.species,
                    session: session,
                    externalTrigger: previewTrigger,
                    onDirectPat: nil,
                    size: CGSize(width: 170, height: 158)
                )
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Theme.hero.opacity(0.18), lineWidth: 1)
            )

            Text(
                session.t(
                    zh: "待机时自然呼吸与眨眼；直接轻点/轻抚宠物，或点击下方「摸摸头」「喂零食」立即测试透明动效。",
                    en: "Breathes and blinks naturally when idle. Tap or pet directly, or use the buttons below to trigger live animations.",
                    ja: "待機中は自然に呼吸やまばたきをします。タップや下のボタンですぐにアニメーションを体験できます。",
                    ko: "가만히 있을 때 자연스럽게 숨 쉬고 눈을 깜빡여요. 직접 쓰다듬거나 아래 버튼으로 애니메이션을 바로 테스트해 보세요."
                )
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    session.hapticSelectionCount &+= 1
                    previewTrigger = HeroPetInteractionTrigger(kind: .pat)
                } label: {
                    HStack(spacing: 6) {
                        Text("✋")
                            .font(.system(size: 14))
                        Text(
                            session.t(
                                zh: "摸摸头",
                                en: "Pat Head",
                                ja: "なでなで",
                                ko: "쓰담쓰담"
                            )
                        )
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(Theme.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.surfaceMuted, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Theme.hero.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))

                Button {
                    session.hapticSelectionCount &+= 1
                    previewTrigger = HeroPetInteractionTrigger(kind: .treat)
                } label: {
                    HStack(spacing: 6) {
                        Text(treatEmoji)
                            .font(.system(size: 14))
                        Text(treatTitle)
                            .font(Theme.Typography.label)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    private func liveInteractivePreviewCard(frameURLs: InteractivePetFrameURLs) -> some View {
        let treatEmoji = pet.species == .cat ? "🐟" : "🦴"
        let treatTitle = pet.species == .cat
            ? session.t(zh: "喂猫条", en: "Cat Treat", ja: "ちゅ〜る", ko: "츄르 간식")
            : session.t(zh: "喂骨头", en: "Feed Bone", ja: "骨おやつ", ko: "뼈다귀 간식")

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 6) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
                Text(
                    session.t(
                        zh: "4 格真五官互动实测",
                        en: "Live 4-Frame Interactive Preview",
                        ja: "4 種のリアル表情プレビュー",
                        ko: "4가지 실사 표정 실시간 체험"
                    )
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Spacer()

                Text(
                    session.t(
                        zh: "已同步至首页看板",
                        en: "Active on Home",
                        ja: "ホームに反映済み",
                        ko: "홈 화면 적용됨"
                    )
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.tint, in: Capsule())
            }

            // Stage mimicking the Olive Hero + Curved Cream Card edge
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    Theme.heroBackground
                        .frame(height: 146)
                    Theme.card
                        .frame(height: 22)
                }

                UnevenRoundedRectangle(
                    topLeadingRadius: 24,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 24,
                    style: .continuous
                )
                .fill(Theme.card)
                .frame(height: 36)

                InteractivePhotoPetView(
                    frameURLs: frameURLs,
                    petName: pet.nickname,
                    species: pet.species,
                    session: session,
                    externalTrigger: previewTrigger,
                    onDirectPat: nil,
                    size: CGSize(width: 152, height: 136)
                )
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Theme.hero.opacity(0.18), lineWidth: 1)
            )

            Text(
                session.t(
                    zh: "静止时每 3–5 秒自然眨眼；点击或轻抚宠物头部，或点下方按钮立即测试切帧效果。",
                    en: "Blinks naturally every 3–5s when idle. Tap/pat the head or use the buttons below to test live frame switching.",
                    ja: "待機時は 3〜5 秒ごとに自然にまばたきします。頭をタップ・なでるか、下のボタンで表情切り替えを試せます。",
                    ko: "가만히 있을 때 3~5초마다 자연스럽게 눈을 깜빡여요. 머리를 쓰다듬거나 아래 버튼으로 표정을 바로 테스트해 보세요."
                )
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    session.hapticSelectionCount &+= 1
                    previewTrigger = HeroPetInteractionTrigger(kind: .pat)
                } label: {
                    HStack(spacing: 6) {
                        Text("✋")
                            .font(.system(size: 14))
                        Text(
                            session.t(
                                zh: "摸摸头",
                                en: "Pat Head",
                                ja: "なでなで",
                                ko: "쓰담쓰담"
                            )
                        )
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(Theme.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.surfaceMuted, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Theme.hero.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))

                Button {
                    session.hapticSelectionCount &+= 1
                    previewTrigger = HeroPetInteractionTrigger(kind: .treat)
                } label: {
                    HStack(spacing: 6) {
                        Text(treatEmoji)
                            .font(.system(size: 14))
                        Text(treatTitle)
                            .font(Theme.Typography.label)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    private func homeHeroPreviewCard(heroURL: URL) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Image(systemName: "photo.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.action)
                    Text(
                        session.t(
                            zh: "棚拍首页主视觉大片",
                            en: "Studio Home Hero Portrait",
                            ja: "スタジオ風ホームメイン写真",
                            ko: "스튜디오 홈 메인 화보"
                        )
                    )
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                }

                Spacer()

                if let generatedAt {
                    Text(generatedAt.dotYMD())
                        .font(Theme.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkTertiary)
                }
            }

            MettageRemoteImage(
                url: heroURL,
                role: .gridTile,
                contentMode: .fit,
                placeholder: {
                    ZStack {
                        Theme.surfaceMuted
                        ProgressView()
                            .tint(Theme.action)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                },
                failure: {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(Theme.inkTertiary)
                        Text(
                            session.t(
                                zh: "首页主视觉图加载失败",
                                en: "Couldn't load hero portrait",
                                ja: "ホーム写真を読み込めませんでした",
                                ko: "홈 화보를 불러오지 못했어요"
                            )
                        )
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .background(Theme.surfaceMuted)
                }
            )
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 280)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Theme.hero.opacity(0.22), lineWidth: 1.2)
            )

            Text(
                session.t(
                    zh: "单反棚拍真实毛发质感，双爪轻搭在奶油卡片边缘的专属纪念大片。",
                    en: "DSLR studio fur detail with soft olive glow and warm cream card edge.",
                    ja: "一眼レフのスタジオ撮影質感で仕上げた、専用のホーム記念ビジュアルです。",
                    ko: "DSLR 스튜디오 털결 질감과 따뜻한 올리브·크림 톤으로 완성된 전용 화보예요."
                )
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    // MARK: - Actions

    @MainActor
    private func cancelPhotoLoad() {
        photoLoadTask?.cancel()
        photoLoadTask = nil
        photoLoadGate.cancel()
        isLoadingPhoto = false
    }

    @MainActor
    private func loadPickedPhoto(from item: PhotosPickerItem) {
        photoLoadTask?.cancel()
        let token = photoLoadGate.beginLoad()
        isLoadingPhoto = true
        errorMessage = nil

        photoLoadTask = Task { @MainActor in
            defer {
                if photoLoadGate.isCurrent(token) {
                    isLoadingPhoto = false
                    photoLoadTask = nil
                }
            }
            let loadFailedCopy = session.t(
                zh: "无法读取所选照片，请换一张常见格式的图片再试。",
                en: "Couldn't read the selected photo. Please try another image.",
                ja: "選択した写真を読み込めませんでした。別の写真をお試しください。",
                ko: "선택한 사진을 읽을 수 없어요. 다른 이미지를 선택해 주세요."
            )
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                if !Task.isCancelled && photoLoadGate.isCurrent(token) {
                    errorMessage = loadFailedCopy
                }
                return
            }
            guard !Task.isCancelled, photoLoadGate.isCurrent(token) else { return }

            let decodedImage = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let cgImage = PetPhotoThumbnail.decode(data) else { return nil }
                return UIImage(cgImage: cgImage)
            }.value
            guard !Task.isCancelled, photoLoadGate.isCurrent(token) else { return }
            guard let decodedImage else {
                errorMessage = loadFailedCopy
                return
            }
            withAnimation(.easeOut(duration: 0.2)) {
                selectedImage = decodedImage
            }
        }
    }

    private func generateInteractivePet() {
        guard !isGenerating else { return }
        session.hapticSelectionCount &+= 1
        errorMessage = nil

        guard session.isLoggedIn else {
            errorMessage = session.t(
                zh: "请先登录账号后再生成 3D 卡通互动宠。",
                en: "Please sign in before generating your 3D cartoon pet.",
                ja: "3D アニメペットを生成するには先にログインしてください。",
                ko: "3D 카툰 펫을 생성하려면 먼저 로그인해 주세요."
            )
            return
        }

        guard hasPhotoSource else {
            errorMessage = session.t(
                zh: "请先从相册选择 1 张清晰的宠物照片。",
                en: "Please pick 1 clear pet photo from your library first.",
                ja: "先にアルバムからペットの写真を 1 枚選んでください。",
                ko: "먼저 앨범에서 반려동물 사진 1장을 선택해 주세요."
            )
            return
        }

        guard let remote = repo as? RemoteDataRepository else {
            errorMessage = session.t(
                zh: "当前为离线模式，连接服务器后即可生成专属 3D 卡通互动宠。",
                en: "You are offline. Connect to the server to generate your 3D cartoon pet.",
                ja: "オフライン中です。サーバー接続後に 3D アニメペットを生成できます。",
                ko: "오프라인 상태입니다. 서버 연결 후 3D 카툰 펫을 생성할 수 있어요."
            )
            return
        }

        isGenerating = true
        let petId = pet.id
        let petNickname = pet.nickname
        let imageToEncode = selectedImage

        Task {
            defer { isGenerating = false }

            var encodedBase64: String? = nil
            var mimeType: String? = nil
            if let imageToEncode {
                let base64 = await Task.detached(priority: .userInitiated) {
                    PetImageBase64Encoder.encodeJPEG(imageToEncode)
                }.value
                guard let base64 else {
                    errorMessage = session.t(
                        zh: "照片编码失败，请换一张图片再试。",
                        en: "Failed to prepare the selected photo. Please try another image.",
                        ja: "写真の処理に失敗しました。別の写真をお試しください。",
                        ko: "사진 처리에 실패했어요. 다른 이미지를 선택해 주세요."
                    )
                    return
                }
                encodedBase64 = base64
                mimeType = "image/jpeg"
            }

            do {
                let response = try await remote.generatePetInteractiveVideo(
                    petId: petId,
                    sourceImageBase64: encodedBase64,
                    sourceImageMimeType: mimeType
                )
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    interactiveVideos = response.aiInteractiveVideos
                    generatedAt = response.aiInteractiveVideos.generatedAt ?? Date()
                }
                session.hapticSuccessCount &+= 1
                session.notifyPetsChanged()
                session.showToast(
                    icon: "sparkles",
                    text: session.t(
                        zh: "\(petNickname) 的 3D 卡通互动宠已生成！",
                        en: "\(petNickname)'s 3D animated pet is ready!",
                        ja: "\(petNickname) の 3D アニメペットが完成しました！",
                        ko: "\(petNickname)의 3D 카툰 펫이 완성됐어요!"
                    ),
                    tint: Theme.action
                )
            } catch {
                errorMessage = friendlyErrorMessage(for: error)
            }
        }
    }

    // MARK: - Safe 4-Language Error Mapping

    private func friendlyErrorMessage(for error: Error) -> String {
        if let apiError = error as? APIError {
            switch apiError {
            case .unauthorized:
                return session.t(
                    zh: "登录状态已失效，请重新登录后再试。",
                    en: "Your session expired. Please sign in again and retry.",
                    ja: "ログインの有効期限が切れました。再ログインしてお試しください。",
                    ko: "로그인 세션이 만료되었어요. 다시 로그인 후 시도해 주세요."
                )
            case .server(let status, _):
                switch status {
                case 400:
                    return session.t(
                        zh: "参考照片缺失或格式不支持，请重新选择清晰的宠物照片后再试。",
                        en: "The reference photo is missing or unsupported. Please pick a clear pet photo and try again.",
                        ja: "参考写真が不足しているか非対応の形式です。鮮明な写真を選び直してお試しください。",
                        ko: "참고 사진이 없거나 지원하지 않는 형식이에요. 선명한 사진으로 다시 시도해 주세요."
                    )
                case 401, 403:
                    return session.t(
                        zh: "暂无权限操作该宠物档案，请确认已使用主人账号登录。",
                        en: "You don't have permission for this pet. Please sign in with the owner account.",
                        ja: "このペットへの権限がありません。飼い主アカウントでログインしてください。",
                        ko: "이 반려동물 프로필 권한이 없어요. 보호자 계정으로 로그인해 주세요."
                    )
                case 429:
                    return session.t(
                        zh: "生成请求有些频繁，请稍候片刻再试。",
                        en: "Too many generation requests. Please wait a moment and try again.",
                        ja: "生成リクエストが集中しています。少し待ってから再度お試しください。",
                        ko: "생성 요청이 너무 많아요. 잠시 후 다시 시도해 주세요."
                    )
                case 503:
                    return session.t(
                        zh: "AI 3D 动画生成服务暂未就绪或繁忙，请稍后重试。",
                        en: "The AI 3D animation service is temporarily unavailable or busy. Please try again later.",
                        ja: "AI 3D アニメ生成サービスが一時的に利用できません。しばらくしてからお試しください。",
                        ko: "AI 3D 애니메이션 생성 서비스가 일시적으로 바쁘거나 준비 중이에요. 잠시 후 다시 시도해 주세요."
                    )
                default:
                    return session.t(
                        zh: "服务端生成遇到临时异常，请点击重试。",
                        en: "The server ran into a temporary issue while generating. Please retry.",
                        ja: "サーバーで一時的なエラーが発生しました。再試行してください。",
                        ko: "생성 중 일시적인 서버 오류가 발생했어요. 다시 시도해 주세요."
                    )
                }
            case .network(let underlying):
                if let urlError = underlying as? URLError {
                    switch urlError.code {
                    case .timedOut:
                        return session.t(
                            zh: "生图耗时较长导致连接超时，请检查网络后点击重试。",
                            en: "Generation timed out. Please check your connection and retry.",
                            ja: "生成に時間がかかりタイムアウトしました。通信環境を確認して再試行してください。",
                            ko: "생성 시간이 길어져 요청이 시간 초과됐어요. 네트워크를 확인하고 다시 시도해 주세요."
                        )
                    case .notConnectedToInternet, .dataNotAllowed:
                        return session.t(
                            zh: "当前无网络连接，请连网后重试。",
                            en: "No internet connection. Please reconnect and try again.",
                            ja: "インターネットに接続されていません。接続後に再試行してください。",
                            ko: "인터넷에 연결되어 있지 않아요. 연결 후 다시 시도해 주세요."
                        )
                    default:
                        break
                    }
                }
                return session.t(
                    zh: "网络连接不稳定，请稍后点击重试。",
                    en: "Network connection was interrupted. Please tap Retry.",
                    ja: "通信が不安定です。しばらくしてから再試行してください。",
                    ko: "네트워크 연결이 불안정해요. 잠시 후 다시 시도해 주세요."
                )
            case .invalidURL, .decoding:
                return session.t(
                    zh: "返回结果解析异常，请点击重试。",
                    en: "Received an unexpected response. Please try again.",
                    ja: "結果の読み込みに失敗しました。もう一度お試しください。",
                    ko: "응답을 처리하는 중 문제가 발생했어요. 다시 시도해 주세요."
                )
            }
        }

        return session.t(
            zh: "生成失败，请检查网络后重试。",
            en: "Generation failed. Please check your connection and try again.",
            ja: "生成に失敗しました。通信環境を確認してもう一度お試しください。",
            ko: "생성에 실패했어요. 네트워크를 확인한 뒤 다시 시도해 주세요."
        )
    }
}
