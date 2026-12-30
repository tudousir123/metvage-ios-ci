import Foundation
import Combine

/// Active hero rendering tier resolved by `PetHeroRenderPriority`.
enum PetHeroRenderTarget: Equatable, Sendable {
    case cartoonVideo(InteractiveCartoonVideoURLs)
    case photoFrames(InteractivePetFrameURLs)
    case riveFallback
}

/// Deterministic hero rendering priority:
/// 1. 3D cartoon interactive transparent videos (`cartoonVideo`)
/// 2. Legacy 4-frame photoreal interactive PNGs (`photoFrames`)
/// 3. Built-in Rive interactive dog fallback (`riveFallback`)
enum PetHeroRenderPriority {
    static func resolve(
        videos: PetAIInteractiveVideos?,
        frames: PetAIInteractiveFrames?,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> PetHeroRenderTarget {
        if let videoURLs = videos?.resolvedVideoURLs(apiBaseURL: apiBaseURL) {
            return .cartoonVideo(videoURLs)
        }
        if let frameURLs = frames?.resolvedFrameURLs(apiBaseURL: apiBaseURL) {
            return .photoFrames(frameURLs)
        }
        return .riveFallback
    }
}

/// The three seamless loop / one-shot video clips for an interactive 3D cartoon pet.
enum InteractiveCartoonVideoClip: String, CaseIterable, Equatable, Hashable, Sendable {
    case idle
    case pettingHappy
    case eatingTreat

    func url(from urls: InteractiveCartoonVideoURLs) -> URL {
        switch self {
        case .idle:
            return urls.idle
        case .pettingHappy:
            return urls.pettingHappy
        case .eatingTreat:
            return urls.eatingTreat
        }
    }
}

/// Drives clip transitions (`idle` ↔ `pettingHappy` / `eatingTreat`), repeated-trigger restart tokens,
/// cozy species-aware speech bubbles, and pause/teardown lifecycle for `InteractiveCartoonVideoPetView`.
@MainActor
final class InteractiveCartoonVideoStateMachine: ObservableObject {
    @Published private(set) var activeClip: InteractiveCartoonVideoClip = .idle
    @Published private(set) var speechBubbleText: String? = nil
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var interactionToken: UUID = UUID()

    let bubbleDuration: TimeInterval

    private var bubbleTask: Task<Void, Never>?
    private var bubbleGeneration: UInt64 = 0

    init(bubbleDuration: TimeInterval = 2.6) {
        self.bubbleDuration = bubbleDuration
    }

    deinit {
        bubbleTask?.cancel()
    }

    // MARK: - Interactions

    func trigger(
        _ interaction: HeroPetInteraction,
        petName: String,
        species: PetSpecies,
        language: AppLanguage? = nil
    ) {
        guard !isPaused else { return }

        switch interaction {
        case .pat, .hug:
            activeClip = .pettingHappy
        case .treat:
            activeClip = .eatingTreat
        }

        interactionToken = UUID()

        let resolvedLanguage = language ?? Self.currentAppLanguage()
        speechBubbleText = Self.speechText(
            for: interaction,
            petName: petName,
            species: species,
            language: resolvedLanguage
        )

        scheduleBubbleAutoClear()
    }

    /// Invoked by the video player when a one-shot action clip (`pettingHappy` / `eatingTreat`)
    /// reaches its end, smoothly returning the pet to the looping `idle` clip.
    func handleActionClipDidFinish() {
        handleActionClipDidFinish(for: interactionToken)
    }

    /// Token-guarded finish handler so stale completion callbacks from superseded action clips
    /// cannot prematurely interrupt a newer rapid re-trigger.
    func handleActionClipDidFinish(for token: UUID) {
        guard token == interactionToken else { return }
        activeClip = .idle
    }

    // MARK: - Lifecycle

    func setPaused(_ paused: Bool) {
        isPaused = paused
    }

    /// Resets transient interaction state (active clip, speech bubble, and interaction token)
    /// when switching pets or reloading video URLs.
    func reset() {
        cancelBubbleTask()
        speechBubbleText = nil
        activeClip = .idle
        interactionToken = UUID()
    }

    func stop() {
        reset()
    }

    // MARK: - Internal Scheduling

    private func scheduleBubbleAutoClear() {
        cancelBubbleTask()

        bubbleGeneration &+= 1
        let generation = bubbleGeneration
        let sleepNanos = nanoseconds(for: bubbleDuration)

        bubbleTask = Task { [weak self] in
            if sleepNanos > 0 {
                try? await Task.sleep(nanoseconds: sleepNanos)
            }
            guard !Task.isCancelled else { return }
            self?.clearBubbleIfCurrent(generation: generation)
        }
    }

    private func clearBubbleIfCurrent(generation: UInt64) {
        guard generation == bubbleGeneration else { return }
        bubbleTask = nil
        speechBubbleText = nil
    }

    private func cancelBubbleTask() {
        bubbleGeneration &+= 1
        bubbleTask?.cancel()
        bubbleTask = nil
    }

    private func nanoseconds(for seconds: TimeInterval) -> UInt64 {
        guard seconds > 0 else { return 0 }
        return UInt64((seconds * 1_000_000_000).rounded())
    }

    // MARK: - Cozy 4-Language Species-Aware Copy

    static func speechText(
        for interaction: HeroPetInteraction,
        petName: String,
        species: PetSpecies,
        language: AppLanguage
    ) -> String {
        switch interaction {
        case .pat:
            return localized(
                language: language,
                zh: "好舒服~ 再多摸两下嘛",
                en: "So cozy~ more head pats!",
                ja: "きもちいい〜もっとなでて♪",
                ko: "기분 좋아~ 더 쓰다듬어 줘!"
            )
        case .treat:
            switch species {
            case .dog:
                return localized(
                    language: language,
                    zh: "咔嚓咔嚓，小骨头真香！",
                    en: "Crunch crunch, yummy biscuit!",
                    ja: "カリカリ、骨おやつ最高〜！",
                    ko: "아삭아삭 뼈다귀 간식 최고!"
                )
            case .cat:
                return localized(
                    language: language,
                    zh: "吧唧吧唧，小鱼干真香！",
                    en: "Nom nom, tasty fish treat!",
                    ja: "もぐもぐ、お魚おやつおいしい〜！",
                    ko: "냠냠 생선 간식 너무 맛있어!"
                )
            }
        case .hug:
            return localized(
                language: language,
                zh: "最喜欢和你贴贴啦~",
                en: "Love snuggling with you~",
                ja: "ぎゅーってするのが一番すき♪",
                ko: "너랑 꼬옥 붙어있는 게 제일 좋아~"
            )
        }
    }

    private static func currentAppLanguage() -> AppLanguage {
        if let savedRaw = UserDefaults.standard.string(forKey: "mettage.appLanguage"),
           let saved = AppLanguage(rawValue: savedRaw) ?? AppLanguage.fromCode(savedRaw) {
            return saved
        }
        return .zhHans
    }

    private static func localized(
        language: AppLanguage,
        zh: String,
        en: String,
        ja: String,
        ko: String
    ) -> String {
        switch language {
        case .zhHans: return zh
        case .en: return en
        case .ja: return ja
        case .ko: return ko
        }
    }
}
