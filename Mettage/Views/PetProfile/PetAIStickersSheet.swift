import SwiftUI

// MARK: - AI 4-Mood Sticker Studio Sheet

struct PetAIStickersSheet: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss

    @State private var selectedStyle: String
    @State private var stickers: PetAIMoodStickers?
    @State private var activeMoodKey: String?
    @State private var isGenerating: Bool = false
    @State private var isUpdatingMood: Bool = false
    @State private var errorMessage: String? = nil

    private struct MoodSlot: Identifiable {
        let key: String
        let icon: String
        let accentHex: String
        let zh: String
        let en: String
        let ja: String
        let ko: String

        var id: String { key }

        @MainActor
        func label(for session: AppSession) -> String {
            session.t(zh: zh, en: en, ja: ja, ko: ko)
        }
    }

    private static let moodSlots: [MoodSlot] = [
        MoodSlot(
            key: "happy",
            icon: "sun.max.fill",
            accentHex: "#D4A34A",
            zh: "开心撒欢",
            en: "Happy & Bouncy",
            ja: "ごきげんルンルン",
            ko: "신나서 폴짝"
        ),
        MoodSlot(
            key: "sleepy",
            icon: "moon.zzz.fill",
            accentHex: "#7A8966",
            zh: "困觉贴贴",
            en: "Sleepy Cuddles",
            ja: "ねむねむ甘えんぼ",
            ko: "졸려서 꾹꾹이"
        ),
        MoodSlot(
            key: "hungry",
            icon: "fork.knife",
            accentHex: "#C97D52",
            zh: "干饭馋嘴",
            en: "Hungry for Treats",
            ja: "ごはん待ちぺこぺこ",
            ko: "간식 기다리는 중"
        ),
        MoodSlot(
            key: "playful",
            icon: "figure.walk",
            accentHex: "#506332",
            zh: "想出去玩",
            en: "Ready to Play",
            ja: "お散歩いきたい",
            ko: "산책 가고 싶어"
        )
    ]

    init(pet: Pet, session: AppSession, repo: DataRepository) {
        self.pet = pet
        self.session = session
        self.repo = repo
        _selectedStyle = State(initialValue: pet.aiAvatarStyle ?? "cream_journal")
        _stickers = State(initialValue: pet.aiMoodStickers)
        _activeMoodKey = State(initialValue: Self.matchedMoodKey(for: pet.todayMood))
    }

    private let gridColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    petStudioHeaderCard
                    styleSelectorSection
                    stickerGridSection

                    if let errorMessage {
                        errorBanner(errorMessage)
                    }

                    generateCTAButton
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.lg)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(
                session.t(
                    zh: "AI 心情贴纸工坊",
                    en: "AI Mood Stickers",
                    ja: "AI きぶんスタンプ",
                    ko: "AI 기분 스티커"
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
                        dismiss()
                    }
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.action)
                }
            }
        }
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    // MARK: - Header Card

    private var petStudioHeaderCard: some View {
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
                            zh: "专属 AI 心情贴纸",
                            en: "AI Mood Pack",
                            ja: "専用 AI スタンプ",
                            ko: "전용 AI 스티커"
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
                        zh: "一键生成 2×2 奶油手账风专属贴纸，与「今日心情」自动联动（每月享免费生成额度）",
                        en: "Generate a 2×2 cream-journal sticker pack linked to Today's Mood (free monthly quota included).",
                        ja: "2×2 のクリーム手帳風スタンプをワンタップ生成。「今日のきぶん」と連動します（毎月無料枠あり）",
                        ko: "원탭으로 2×2 크림 다이어리 스티커 팩을 생성하고 '오늘의 기분'과 자동 연동해요 (매월 무료 횟수 제공)"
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

    // MARK: - Style Selector Pills

    private var styleSelectorSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(
                session.t(
                    zh: "选择插画风格",
                    en: "Illustration Style",
                    ja: "イラストスタイル",
                    ko: "일러스트 스타일"
                )
            )
            .font(Theme.Typography.label)
            .foregroundStyle(Theme.inkPrimary)

            HStack(spacing: 10) {
                stylePill(
                    key: "cream_journal",
                    icon: "book.closed.fill",
                    title: session.t(
                        zh: "奶油手账风",
                        en: "Cream Journal",
                        ja: "クリーム手帳風",
                        ko: "크림 다이어리풍"
                    )
                )

                stylePill(
                    key: "watercolor",
                    icon: "paintbrush.pointed.fill",
                    title: session.t(
                        zh: "水彩插画风",
                        en: "Watercolor",
                        ja: "水彩イラスト風",
                        ko: "수채화 일러스트풍"
                    )
                )
            }
        }
    }

    private func stylePill(key: String, icon: String, title: String) -> some View {
        let isSelected = selectedStyle == key

        return Button {
            session.hapticSelectionCount &+= 1
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                selectedStyle = key
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(title)
                    .font(Theme.Typography.label)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                isSelected ? Theme.action : Theme.card,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : Theme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .disabled(isGenerating)
    }

    // MARK: - 2×2 Mood Sticker Grid

    private var stickerGridSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .center) {
                Text(
                    stickers != nil
                        ? session.t(
                            zh: "点击贴纸同步「今日心情」",
                            en: "Tap a Sticker to Set Today's Mood",
                            ja: "スタンプをタップして今日のきぶんに設定",
                            ko: "스티커를 눌러 오늘의 기분으로 설정"
                        )
                        : session.t(
                            zh: "4 格专属心情预览",
                            en: "4-Mood Pack Preview",
                            ja: "4つのきぶんプレビュー",
                            ko: "4가지 기분 미리보기"
                        )
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Spacer()

                if isUpdatingMood {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.action)
                }
            }

            LazyVGrid(columns: gridColumns, spacing: 12) {
                ForEach(Self.moodSlots) { slot in
                    stickerTile(for: slot)
                }
            }
        }
    }

    private func stickerTile(for slot: MoodSlot) -> some View {
        let stickerURLString = stickers.map { urlString(for: slot.key, in: $0) }
        let isSelected = activeMoodKey == slot.key && stickers != nil
        let caption = slot.label(for: session)

        return Button {
            if stickers != nil {
                applyMood(slot)
            }
        } label: {
            VStack(spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    if let stickerURLString,
                       let url = MediaURLResolver.resolve(stickerURLString) ?? URL(string: stickerURLString) {
                        Color.clear
                            .aspectRatio(1.0, contentMode: .fit)
                            .overlay(
                                MettageRemoteImage(
                                    url: url,
                                    role: .gridTile,
                                    contentMode: .fit,
                                    placeholder: {
                                        ZStack {
                                            Theme.surfaceMuted
                                            ProgressView()
                                                .tint(Theme.action)
                                        }
                                    },
                                    failure: {
                                        placeholderArtwork(for: slot)
                                    }
                                )
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        placeholderArtwork(for: slot)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1.0, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.action)
                            .background(Circle().fill(.white).padding(2))
                            .padding(8)
                    }
                }

                HStack(spacing: 5) {
                    Image(systemName: slot.icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.action : Theme.hero)
                    Text(caption)
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(isSelected ? Theme.action : Theme.inkPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isSelected ? Theme.tint : Theme.surfaceMuted,
                    in: Capsule()
                )
            }
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        isSelected ? Theme.action : Theme.hairline,
                        lineWidth: isSelected ? 2.5 : 1
                    )
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.97))
        .disabled(stickers == nil || isUpdatingMood || isGenerating)
    }

    private func placeholderArtwork(for slot: MoodSlot) -> some View {
        ZStack {
            LinearGradient(
                colors: [Theme.canvas, Theme.tint.opacity(0.65)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color(hex: slot.accentHex).opacity(0.16))
                        .frame(width: 58, height: 58)
                    Image(systemName: slot.icon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color(hex: slot.accentHex))
                }

                Text(
                    session.t(
                        zh: "待生成",
                        en: "Ready",
                        ja: "生成待ち",
                        ko: "생성 대기"
                    )
                )
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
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

            Button {
                generateStickers()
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

    // MARK: - Primary Generate CTA

    private var generateCTAButton: some View {
        Button {
            generateStickers()
        } label: {
            HStack(spacing: 9) {
                if isGenerating {
                    ProgressView()
                        .tint(.white)
                    Text(
                        session.t(
                            zh: "AI 正在绘制 4 格专属贴纸...",
                            en: "AI is drawing your 4-mood stickers...",
                            ja: "AI が 4 つのスタンプを描いています...",
                            ko: "AI가 4컷 전용 스티커를 그리는 중..."
                        )
                    )
                    .font(.system(size: 15.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                    Text(
                        stickers == nil
                            ? session.t(
                                zh: "生成专属 AI 心情贴纸",
                                en: "Generate AI Mood Stickers",
                                ja: "専用 AI スタンプを生成",
                                ko: "전용 AI 기분 스티커 생성"
                            )
                            : session.t(
                                zh: "重新生成 AI 贴纸",
                                en: "Regenerate AI Stickers",
                                ja: "AI スタンプを再生成",
                                ko: "AI 스티커 다시 생성"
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
                isGenerating ? Theme.action.opacity(0.68) : Theme.action,
                in: Capsule()
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(isGenerating)
        .padding(.top, 4)
    }

    // MARK: - Actions

    private func generateStickers() {
        guard !isGenerating else { return }
        session.hapticSelectionCount &+= 1
        errorMessage = nil

        guard let remote = repo as? RemoteDataRepository else {
            errorMessage = session.t(
                zh: "当前为离线模式，连接服务器后即可生成专属 AI 贴纸。",
                en: "You are offline. Connect to the server to generate AI stickers.",
                ja: "オフライン中です。サーバー接続後に AI スタンプを生成できます。",
                ko: "오프라인 상태입니다. 서버 연결 후 AI 스티커를 생성할 수 있어요."
            )
            return
        }

        isGenerating = true
        Task {
            defer { isGenerating = false }
            do {
                let response = try await remote.generatePetAIStickers(
                    petId: pet.id,
                    sourceImageUrl: pet.avatarUrl,
                    style: selectedStyle
                )
                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    stickers = response.stickers
                    selectedStyle = response.style
                }
                session.hapticSuccessCount &+= 1
                session.notifyPetsChanged()
                session.showToast(
                    icon: "sparkles",
                    text: session.t(
                        zh: "\(pet.nickname) 的 4 格 AI 贴纸已生成！",
                        en: "\(pet.nickname)'s 4 AI stickers are ready!",
                        ja: "\(pet.nickname) の AI スタンプができました！",
                        ko: "\(pet.nickname)의 AI 스티커 4종이 완성됐어요!"
                    ),
                    tint: Theme.action
                )
            } catch {
                let detail = (error as? APIError)?.errorDescription ?? error.localizedDescription
                errorMessage = session.t(
                    zh: "生成失败：\(detail)",
                    en: "Generation failed: \(detail)",
                    ja: "生成に失敗しました：\(detail)",
                    ko: "생성 실패: \(detail)"
                )
            }
        }
    }

    private func applyMood(_ slot: MoodSlot) {
        guard !isUpdatingMood else { return }
        session.hapticSelectionCount &+= 1
        let moodText = slot.label(for: session)

        if let remote = repo as? RemoteDataRepository {
            isUpdatingMood = true
            Task {
                defer { isUpdatingMood = false }
                do {
                    try await remote.updatePetMoodRemotely(pet, mood: moodText)
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                        activeMoodKey = slot.key
                    }
                    session.hapticSuccessCount &+= 1
                    session.notifyPetsChanged()
                    session.showToast(
                        icon: slot.icon,
                        text: session.t(
                            zh: "今日心情已切换为「\(moodText)」",
                            en: "Today's mood set to \(moodText)",
                            ja: "今日のきぶんを「\(moodText)」に設定しました",
                            ko: "오늘의 기분을 '\(moodText)'(으)로 변경했어요"
                        ),
                        tint: Theme.action
                    )
                } catch {
                    let detail = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    session.showToast(
                        icon: "wifi.exclamationmark",
                        text: session.t(
                            zh: "心情更新失败：\(detail)",
                            en: "Mood update failed: \(detail)",
                            ja: "きぶんの更新に失敗しました：\(detail)",
                            ko: "기분 업데이트 실패: \(detail)"
                        ),
                        tint: Theme.accentHeart
                    )
                }
            }
        } else {
            repo.updatePet(
                pet,
                nickname: pet.nickname,
                species: pet.species,
                breed: pet.breed,
                gender: pet.gender,
                birthday: pet.birthday,
                bio: pet.bio,
                avatarColorHex: pet.avatarColorHex,
                avatarPhotoFilename: pet.avatarPhotoFilename,
                avatarUrl: pet.avatarUrl,
                tags: pet.tags,
                personality: pet.personality,
                socialStatus: pet.socialStatus,
                todayMood: moodText
            )
            withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                activeMoodKey = slot.key
            }
            session.hapticSuccessCount &+= 1
            session.notifyPetsChanged()
        }
    }

    // MARK: - Helpers

    private func urlString(for key: String, in pack: PetAIMoodStickers) -> String {
        switch key {
        case "sleepy": return pack.sleepy
        case "hungry": return pack.hungry
        case "playful": return pack.playful
        default: return pack.happy
        }
    }

    private static func matchedMoodKey(for mood: String) -> String? {
        let lower = mood.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        let sleepyKeywords = ["困", "睡", "sleep", "nap", "眠", "ねむ", "졸"]
        if sleepyKeywords.contains(where: { lower.contains($0) }) { return "sleepy" }
        let hungryKeywords = ["干饭", "饿", "吃", "snack", "hungry", "treat", "食", "ごはん", "배고", "간식"]
        if hungryKeywords.contains(where: { lower.contains($0) }) { return "hungry" }
        let playfulKeywords = ["玩", "散步", "遛", "play", "walk", "散歩", "산책"]
        if playfulKeywords.contains(where: { lower.contains($0) }) { return "playful" }
        return "happy"
    }
}
