import Foundation
import Combine

/// The four transparent photorealistic PNG keyframe states for a user's AI interactive pet.
/// All motion comes strictly from switching between these real-expression frames.
enum InteractivePetFrameState: String, CaseIterable, Equatable, Hashable, Sendable {
    case idleOpen
    case idleBlink
    case pettingHappy
    case eatingTreat
}

/// Complete set of 4 frame URLs required before rendering `InteractivePhotoPetView`.
/// Initialization fails (`nil`) if any frame URL is missing so callers automatically fall back to Rive.
struct InteractivePetFrameURLs: Equatable, Hashable, Sendable {
    let idleOpen: URL
    let idleBlink: URL
    let pettingHappy: URL
    let eatingTreat: URL

    init(idleOpen: URL, idleBlink: URL, pettingHappy: URL, eatingTreat: URL) {
        self.idleOpen = idleOpen
        self.idleBlink = idleBlink
        self.pettingHappy = pettingHappy
        self.eatingTreat = eatingTreat
    }

    init?(idleOpen: URL?, idleBlink: URL?, pettingHappy: URL?, eatingTreat: URL?) {
        guard let idleOpen, let idleBlink, let pettingHappy, let eatingTreat else {
            return nil
        }
        self.idleOpen = idleOpen
        self.idleBlink = idleBlink
        self.pettingHappy = pettingHappy
        self.eatingTreat = eatingTreat
    }

    func url(for state: InteractivePetFrameState) -> URL {
        switch state {
        case .idleOpen:
            return idleOpen
        case .idleBlink:
            return idleBlink
        case .pettingHappy:
            return pettingHappy
        case .eatingTreat:
            return eatingTreat
        }
    }
}

/// Active rendering mode for the hero pet slot.
enum InteractivePetRenderMode: Equatable, Sendable {
    case photoFrames
    case riveFallback
}

/// Timing configuration for idle blinking and interactive expression recovery.
struct InteractivePetTimingConfig: Equatable, Sendable {
    var blinkMinInterval: TimeInterval
    var blinkMaxInterval: TimeInterval
    var blinkDuration: TimeInterval
    var pettingDuration: TimeInterval
    var eatingDuration: TimeInterval

    init(
        blinkMinInterval: TimeInterval = 3.0,
        blinkMaxInterval: TimeInterval = 5.0,
        blinkDuration: TimeInterval = 0.18,
        pettingDuration: TimeInterval = 2.2,
        eatingDuration: TimeInterval = 2.5
    ) {
        self.blinkMinInterval = blinkMinInterval
        self.blinkMaxInterval = blinkMaxInterval
        self.blinkDuration = blinkDuration
        self.pettingDuration = pettingDuration
        self.eatingDuration = eatingDuration
    }
}

/// Drives frame transitions (`idleOpen` ↔ `idleBlink`, `pettingHappy`, `eatingTreat`),
/// speech bubble visibility, lifecycle pause/resume, and Rive fallback readiness.
@MainActor
final class InteractivePetFrameStateMachine: ObservableObject {
    @Published private(set) var currentFrame: InteractivePetFrameState = .idleOpen
    @Published private(set) var renderMode: InteractivePetRenderMode = .riveFallback
    @Published private(set) var activeBubbleText: String? = nil
    @Published private(set) var isPaused: Bool = false

    private let timing: InteractivePetTimingConfig
    private let randomInterval: (TimeInterval, TimeInterval) -> TimeInterval

    private var isStarted: Bool = false
    private var blinkTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var blinkGeneration: UInt64 = 0
    private var recoveryGeneration: UInt64 = 0

    init(
        timing: InteractivePetTimingConfig = InteractivePetTimingConfig(),
        randomInterval: @escaping (TimeInterval, TimeInterval) -> TimeInterval = { minVal, maxVal in
            let lower = max(0, minVal)
            let upper = max(lower, maxVal)
            guard upper > lower else { return lower }
            return Double.random(in: lower...upper)
        }
    ) {
        self.timing = timing
        self.randomInterval = randomInterval
    }

    deinit {
        blinkTask?.cancel()
        recoveryTask?.cancel()
    }

    // MARK: - Readiness & Lifecycle

    func setFramesReady(_ ready: Bool) {
        if ready {
            renderMode = .photoFrames
            startBlinkLoopIfNeeded()
        } else {
            renderMode = .riveFallback
            cancelAllTasks()
            currentFrame = .idleOpen
            activeBubbleText = nil
        }
    }

    func start() {
        isStarted = true
        isPaused = false
        startBlinkLoopIfNeeded()
    }

    func stop() {
        isStarted = false
        isPaused = false
        cancelAllTasks()
        currentFrame = .idleOpen
        activeBubbleText = nil
    }

    func pause() {
        isPaused = true
        cancelAllTasks()
        currentFrame = .idleOpen
        activeBubbleText = nil
    }

    func resume() {
        guard isStarted else { return }
        isPaused = false
        startBlinkLoopIfNeeded()
    }

    // MARK: - Interactions

    func triggerPat(bubbleText: String?) {
        triggerInteraction(
            frame: .pettingHappy,
            duration: timing.pettingDuration,
            bubbleText: bubbleText
        )
    }

    func triggerTreat(bubbleText: String?) {
        triggerInteraction(
            frame: .eatingTreat,
            duration: timing.eatingDuration,
            bubbleText: bubbleText
        )
    }

    func triggerHug(bubbleText: String?) {
        triggerInteraction(
            frame: .pettingHappy,
            duration: timing.pettingDuration,
            bubbleText: bubbleText
        )
    }

    // MARK: - Internal Scheduling

    private func triggerInteraction(
        frame: InteractivePetFrameState,
        duration: TimeInterval,
        bubbleText: String?
    ) {
        guard renderMode == .photoFrames, !isPaused else { return }

        cancelBlinkTask()
        cancelRecoveryTask()

        currentFrame = frame
        activeBubbleText = bubbleText

        recoveryGeneration &+= 1
        let generation = recoveryGeneration
        let sleepNanos = nanoseconds(for: duration)

        recoveryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: sleepNanos)
            guard !Task.isCancelled else { return }
            self?.finishInteraction(generation: generation)
        }
    }

    private func finishInteraction(generation: UInt64) {
        guard generation == recoveryGeneration else { return }
        recoveryTask = nil
        guard renderMode == .photoFrames, !isPaused else { return }
        currentFrame = .idleOpen
        activeBubbleText = nil
        startBlinkLoopIfNeeded()
    }

    private func startBlinkLoopIfNeeded() {
        guard isStarted,
              !isPaused,
              renderMode == .photoFrames,
              currentFrame == .idleOpen,
              recoveryTask == nil,
              blinkTask == nil
        else {
            return
        }

        blinkGeneration &+= 1
        let generation = blinkGeneration

        blinkTask = Task { [weak self] in
            await self?.runBlinkLoop(generation: generation)
        }
    }

    private func runBlinkLoop(generation: UInt64) async {
        defer {
            if generation == blinkGeneration {
                blinkTask = nil
            }
        }

        while !Task.isCancelled {
            guard generation == blinkGeneration,
                  isStarted,
                  !isPaused,
                  renderMode == .photoFrames,
                  recoveryTask == nil
            else {
                return
            }

            let waitSeconds = max(0, randomInterval(timing.blinkMinInterval, timing.blinkMaxInterval))
            try? await Task.sleep(nanoseconds: nanoseconds(for: waitSeconds))

            guard !Task.isCancelled,
                  generation == blinkGeneration,
                  isStarted,
                  !isPaused,
                  renderMode == .photoFrames,
                  recoveryTask == nil
            else {
                return
            }

            currentFrame = .idleBlink

            let blinkNanos = nanoseconds(for: timing.blinkDuration)
            try? await Task.sleep(nanoseconds: blinkNanos)

            guard !Task.isCancelled,
                  generation == blinkGeneration,
                  isStarted,
                  !isPaused,
                  renderMode == .photoFrames,
                  recoveryTask == nil
            else {
                return
            }

            currentFrame = .idleOpen
        }
    }

    private func cancelAllTasks() {
        cancelBlinkTask()
        cancelRecoveryTask()
    }

    private func cancelBlinkTask() {
        blinkGeneration &+= 1
        blinkTask?.cancel()
        blinkTask = nil
    }

    private func cancelRecoveryTask() {
        recoveryGeneration &+= 1
        recoveryTask?.cancel()
        recoveryTask = nil
    }

    private func nanoseconds(for seconds: TimeInterval) -> UInt64 {
        guard seconds > 0 else { return 0 }
        return UInt64((seconds * 1_000_000_000).rounded())
    }
}
