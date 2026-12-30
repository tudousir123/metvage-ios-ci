import SwiftUI
import UIKit
import AVFoundation
import CoreVideo
import Nuke

/// Seamless transparent 3D cartoon interactive video pet view for the Profile hero slot
/// and Studio preview sheet.
///
/// Rendering rules:
/// - Plays on-device transcoded `HEVC with Alpha` (`.mov`) clips prepared by `PetVideoAlphaCache`.
/// - Preloads paused `AVPlayer` + `AVPlayerLayer` slots for `pettingHappy` and `eatingTreat`
///   primed at `CMTime.zero`, keeping only ONE active decoder running at a time while switching
///   layers atomically inside a disabled-action `CATransaction` for 0ms zero-flash response.
/// - Anchors video frames flush to the bottom edge (`bounds.maxY`) so paws always rest cleanly
///   on the cream card top edge with zero white/green/black box halo.
/// - Constrains speech bubbles to the trailing pet slot so they never overlap left hero text.
struct InteractiveCartoonVideoPetView: View {
    let videoURLs: InteractiveCartoonVideoURLs
    let petName: String
    let species: PetSpecies
    let session: AppSession
    var playbackEligible: Bool = true
    var externalTrigger: HeroPetInteractionTrigger? = nil
    var onDirectPat: (() -> Void)? = nil
    var size: CGSize = CGSize(width: 186, height: 190)

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabActive) private var isTabActive

    @StateObject private var stateMachine = InteractiveCartoonVideoStateMachine()
    @State private var idleMovURL: URL? = nil
    @State private var pettingMovURL: URL? = nil
    @State private var eatingMovURL: URL? = nil
    @State private var failedActionClips: Set<InteractiveCartoonVideoClip> = []
    @State private var placeholderImage: UIImage? = nil
    @State private var videoLoadGeneration: UInt64 = 0
    @State private var isPreparingIdle: Bool = false
    @State private var isActionVisualActive: Bool = false
    @State private var lastInteractionRequestedAt: Date = .distantPast
    @State private var failedActionFallbackTask: Task<Void, Never>? = nil

    @State private var isViewVisible: Bool = false
    @State private var hasTriggeredPatInDrag: Bool = false
    @State private var memoryPressure: Bool = false

    private var actionSlotsPlaybackEligible: Bool {
        PetHeroPlayback.shouldPlay(
            appeared: isViewVisible,
            eligible: playbackEligible && isTabActive,
            sceneActive: scenePhase == .active
        )
    }

    private var retainActionSlots: Bool {
        PetVideoSlotKeep.shouldRetainActionSlots(
            playbackEligible: actionSlotsPlaybackEligible,
            memoryPressure: memoryPressure
        )
    }

    private var hasAnyVideoStageAsset: Bool {
        idleMovURL != nil || pettingMovURL != nil || eatingMovURL != nil
    }

    private var showPlaceholder: Bool {
        guard placeholderImage != nil else { return false }
        return idleMovURL == nil && !isActionVisualActive
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Soft warm contact shadow directly beneath the paws resting on the cream edge
            if idleMovURL != nil || isActionVisualActive || placeholderImage != nil {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(hex: "#273024").opacity(0.19),
                                Color(hex: "#273024").opacity(0.06),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 3,
                            endRadius: size.width * 0.40
                        )
                    )
                    .frame(width: size.width * 0.74, height: 14)
                    .offset(y: 3)
                    .allowsHitTesting(false)
            }

            if let placeholderImage, showPlaceholder {
                Image(uiImage: placeholderImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size.width, height: size.height, alignment: .bottom)
                    .shadow(color: Color(hex: "#273024").opacity(0.14), radius: 7, x: 0, y: 4)
                    .transition(.opacity)
            }

            if hasAnyVideoStageAsset {
                TransparentAlphaVideoStageView(
                    idleURL: idleMovURL,
                    pettingURL: pettingMovURL,
                    eatingURL: eatingMovURL,
                    activeClip: stateMachine.activeClip,
                    interactionToken: stateMachine.interactionToken,
                    interactionRequestedAt: lastInteractionRequestedAt,
                    isPaused: stateMachine.isPaused,
                    retainActionSlots: retainActionSlots,
                    onActionClipDidFinish: { token in
                        stateMachine.handleActionClipDidFinish(for: token)
                    },
                    onActionVisualActiveChanged: { isActive in
                        if isActionVisualActive != isActive {
                            isActionVisualActive = isActive
                        }
                    }
                )
                .frame(width: size.width, height: size.height, alignment: .bottom)
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture {
            handleInteraction(.pat, fireDirectCallback: true)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    if !hasTriggeredPatInDrag && dx > 20 && dx > dy * 1.25 {
                        hasTriggeredPatInDrag = true
                        handleInteraction(.pat, fireDirectCallback: true)
                    }
                }
                .onEnded { _ in
                    hasTriggeredPatInDrag = false
                }
        )
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .topTrailing) {
            if let bubbleText = stateMachine.speechBubbleText {
                speechBubble(text: bubbleText)
                    .frame(maxWidth: max(size.width, 164), alignment: .trailing)
                    .offset(x: 0, y: -12)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 4)),
                            removal: .opacity.combined(with: .offset(y: -4))
                        )
                    )
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: stateMachine.speechBubbleText)
        .animation(.easeInOut(duration: 0.25), value: idleMovURL)
        .animation(.easeOut(duration: 0.2), value: placeholderImage != nil)
        .task(id: videoURLs) {
            await loadAndPrewarmClips(for: videoURLs)
        }
        .onAppear {
            isViewVisible = true
            syncPauseState()
        }
        .onDisappear {
            videoLoadGeneration &+= 1
            isViewVisible = false
            failedActionFallbackTask?.cancel()
            failedActionFallbackTask = nil
            isActionVisualActive = false
            stateMachine.setPaused(true)
            stateMachine.stop()
        }
        .onChange(of: scenePhase) { _, _ in
            syncPauseState()
        }
        .onChange(of: isTabActive) { _, _ in
            syncPauseState()
        }
        .onChange(of: actionSlotsPlaybackEligible) { wasEligible, isEligible in
            if !wasEligible && isEligible {
                memoryPressure = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didReceiveMemoryWarningNotification
        )) { _ in
            memoryPressure = true
        }
        .onChange(of: externalTrigger) { _, newValue in
            guard let trigger = newValue else { return }
            handleInteraction(trigger.kind, fireDirectCallback: false)
        }
    }

    // MARK: - Loading & Prewarming

    @MainActor
    private func loadAndPrewarmClips(for urls: InteractiveCartoonVideoURLs) async {
        guard !Task.isCancelled else { return }
        videoLoadGeneration &+= 1
        let loadGeneration = videoLoadGeneration
        failedActionFallbackTask?.cancel()
        failedActionFallbackTask = nil
        failedActionClips.removeAll()
        isActionVisualActive = false
        stateMachine.reset()

        // 1. Instant 0ms disk cache lookup for returning visits
        async let cachedIdleLookup = PetVideoAlphaCache.shared.cachedMovURL(for: urls.idle)
        async let cachedPettingLookup = PetVideoAlphaCache.shared.cachedMovURL(for: urls.pettingHappy)
        async let cachedEatingLookup = PetVideoAlphaCache.shared.cachedMovURL(for: urls.eatingTreat)

        let cachedIdle = await cachedIdleLookup
        let cachedPetting = await cachedPettingLookup
        let cachedEating = await cachedEatingLookup
        guard !Task.isCancelled, loadGeneration == videoLoadGeneration else { return }

        idleMovURL = cachedIdle
        pettingMovURL = cachedPetting
        eatingMovURL = cachedEating
        placeholderImage = nil

        // 2. If idle is not yet cached, load & matte-crop cartoonImage in parallel while clips transcode
        var placeholderTask: Task<Void, Never>? = nil
        if cachedIdle == nil {
            isPreparingIdle = true
            let cartoonURL = urls.cartoonImage
            placeholderTask = Task { @MainActor in
                guard !Task.isCancelled, loadGeneration == videoLoadGeneration else { return }
                let request = MettageImageRequestBuilder.request(
                    for: cartoonURL,
                    role: .detail,
                    preferThumbnail: false
                )
                guard let rawImage = try? await ImagePipeline.shared.image(for: request) else {
                    return
                }
                guard !Task.isCancelled, loadGeneration == videoLoadGeneration else { return }
                let processed = await Task.detached(priority: .userInitiated) {
                    CartoonPlaceholderProcessor.prepareGroundedPlaceholder(from: rawImage)
                }.value
                guard !Task.isCancelled, loadGeneration == videoLoadGeneration else { return }
                if idleMovURL == nil {
                    placeholderImage = processed
                }
            }
        } else {
            isPreparingIdle = false
        }

        let placeholder = placeholderTask
        defer {
            placeholder?.cancel()
            if !Task.isCancelled, loadGeneration == videoLoadGeneration {
                isPreparingIdle = false
            }
        }

        // Deliver idle before letting uncached actions compete for the transcode gate.
        await withTaskCancellationHandler {
            await IdleFirstPrewarm.run(
                idle: .init(clip: InteractiveCartoonVideoClip.idle, remoteURL: urls.idle,
                            cachedURL: cachedIdle),
                actions: [
                    .init(clip: .pettingHappy, remoteURL: urls.pettingHappy,
                          cachedURL: cachedPetting),
                    .init(clip: .eatingTreat, remoteURL: urls.eatingTreat,
                          cachedURL: cachedEating)
                ],
                prepare: { remoteURL in
                    try? await PetVideoAlphaCache.shared.prepareTransparentMov(for: remoteURL)
                },
                deliver: { clip, preparedURL in
                    guard !Task.isCancelled,
                          loadGeneration == videoLoadGeneration else { return }
                    switch clip {
                    case .idle:
                        isPreparingIdle = false
                        if let preparedURL {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                idleMovURL = preparedURL
                            }
                            placeholder?.cancel()
                        }
                    case .pettingHappy:
                        if let preparedURL {
                            pettingMovURL = preparedURL
                        } else {
                            failedActionClips.insert(.pettingHappy)
                            handleFailedPendingActionIfNeeded(.pettingHappy)
                        }
                    case .eatingTreat:
                        if let preparedURL {
                            eatingMovURL = preparedURL
                        } else {
                            failedActionClips.insert(.eatingTreat)
                            handleFailedPendingActionIfNeeded(.eatingTreat)
                        }
                    }
                }
            )
            if !Task.isCancelled, loadGeneration == videoLoadGeneration, idleMovURL == nil {
                await placeholder?.value
            }
        } onCancel: {
            placeholder?.cancel()
        }
    }

    // MARK: - Interactions & Lifecycle

    private func syncPauseState() {
        let shouldPause = !isViewVisible || !isTabActive || scenePhase != .active
        stateMachine.setPaused(shouldPause)
    }

    private func handleInteraction(_ kind: HeroPetInteraction, fireDirectCallback: Bool) {
        UIImpactFeedbackGenerator(style: kind == .treat ? .light : .soft).impactOccurred()
        lastInteractionRequestedAt = Date()
        stateMachine.trigger(
            kind,
            petName: petName,
            species: species,
            language: session.language
        )
        if fireDirectCallback {
            onDirectPat?()
        }

        if failedActionClips.contains(stateMachine.activeClip) {
            scheduleFailedActionFallback(for: stateMachine.interactionToken)
        } else {
            failedActionFallbackTask?.cancel()
            failedActionFallbackTask = nil
        }
    }

    private func handleFailedPendingActionIfNeeded(_ failedClip: InteractiveCartoonVideoClip) {
        guard stateMachine.activeClip == failedClip else { return }
        scheduleFailedActionFallback(for: stateMachine.interactionToken)
    }

    private func scheduleFailedActionFallback(for token: UUID) {
        failedActionFallbackTask?.cancel()
        let remaining = max(0.1, stateMachine.bubbleDuration)
        let sleepNanos = UInt64((remaining * 1_000_000_000).rounded())
        failedActionFallbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: sleepNanos)
            guard !Task.isCancelled else { return }
            stateMachine.handleActionClipDidFinish(for: token)
        }
    }

    private var accessibilityLabelText: String {
        let trimmedName = petName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return session.t(
                zh: "摸摸宠物头部",
                en: "Pat pet's head",
                ja: "ペットの頭をなでる",
                ko: "반려동물 머리 쓰다듬기"
            )
        }
        return session.t(
            zh: "摸摸\(trimmedName)的头",
            en: "Pat \(trimmedName)'s head",
            ja: "\(trimmedName)の頭をなでる",
            ko: "\(trimmedName) 머리 쓰다듬기"
        )
    }

    // MARK: - Speech Bubble

    private func speechBubble(text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Theme.inkPrimary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .background(
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.hero.opacity(0.18), lineWidth: 1)
                        )

                    Circle()
                        .fill(Theme.card)
                        .frame(width: 7, height: 7)
                        .overlay(
                            Circle()
                                .stroke(Theme.hero.opacity(0.16), lineWidth: 0.8)
                        )
                        .offset(x: -22, y: 4.5)

                    Circle()
                        .fill(Theme.card)
                        .frame(width: 4.5, height: 4.5)
                        .offset(x: -27, y: 9)
                }
            )
            .shadow(color: Color(hex: "#273024").opacity(0.12), radius: 8, x: 0, y: 4)
    }
}

// MARK: - Transparent Alpha Video Stage (UIViewRepresentable)

private struct TransparentAlphaVideoStageView: UIViewRepresentable {
    let idleURL: URL?
    let pettingURL: URL?
    let eatingURL: URL?
    let activeClip: InteractiveCartoonVideoClip
    let interactionToken: UUID
    let interactionRequestedAt: Date
    let isPaused: Bool
    let retainActionSlots: Bool
    let onActionClipDidFinish: (UUID) -> Void
    let onActionVisualActiveChanged: (Bool) -> Void

    func makeUIView(context: Context) -> AlphaVideoContainerView {
        let view = AlphaVideoContainerView()
        view.onActionClipDidFinish = onActionClipDidFinish
        view.onActionVisualActiveChanged = onActionVisualActiveChanged
        view.configureIdle(url: idleURL, isPaused: isPaused)
        view.setActionSlotsRetained(
            retainActionSlots,
            pettingURL: pettingURL,
            eatingURL: eatingURL
        )
        view.syncPlaybackState(
            activeClip: activeClip,
            interactionToken: interactionToken,
            interactionRequestedAt: interactionRequestedAt,
            pettingURL: pettingURL,
            eatingURL: eatingURL,
            isPaused: isPaused
        )
        return view
    }

    func updateUIView(_ uiView: AlphaVideoContainerView, context: Context) {
        uiView.onActionClipDidFinish = onActionClipDidFinish
        uiView.onActionVisualActiveChanged = onActionVisualActiveChanged
        uiView.configureIdle(url: idleURL, isPaused: isPaused)
        uiView.setActionSlotsRetained(
            retainActionSlots,
            pettingURL: pettingURL,
            eatingURL: eatingURL
        )
        uiView.syncPlaybackState(
            activeClip: activeClip,
            interactionToken: interactionToken,
            interactionRequestedAt: interactionRequestedAt,
            pettingURL: pettingURL,
            eatingURL: eatingURL,
            isPaused: isPaused
        )
    }

    static func dismantleUIView(_ uiView: AlphaVideoContainerView, coordinator: ()) {
        uiView.teardown()
    }
}

// MARK: - Preloaded Multi-Slot Single-Active-Decoder Alpha Video Container

private enum PetVideoAmbientSession {
    private static let configured: Void = {
        let session = AVAudioSession.sharedInstance()
        let category = AVAudioSession.Category(rawValue: PetVideoAudioMix.categoryName)
        let options: AVAudioSession.CategoryOptions =
            PetVideoAudioMix.mixWithOthers ? [.mixWithOthers] : []
        do {
            try session.setCategory(category, options: options)
        } catch {
            try? session.setCategory(.ambient)
        }
    }()

    static func applyOnce() { _ = configured }
}

private final class AlphaVideoContainerView: UIView {
    private final class PreloadedActionSlot {
        let clip: InteractiveCartoonVideoClip
        let layer = AVPlayerLayer()

        var url: URL?
        var player: AVPlayer?
        var item: AVPlayerItem?
        var videoSize: CGSize = .zero
        var sizeTask: Task<Void, Never>?
        var readyForDisplayObs: NSKeyValueObservation?
        var statusObs: NSKeyValueObservation?
        var presentationSizeObs: NSKeyValueObservation?
        var endObserver: NSObjectProtocol?
        var failObserver: NSObjectProtocol?
        var isPrimedAtZero: Bool = false

        init(clip: InteractiveCartoonVideoClip) {
            self.clip = clip
        }

        var isReadyForInstantPlay: Bool {
            guard player != nil else { return false }
            return layer.isReadyForDisplay || item?.status == .readyToPlay
        }

        func teardown() {
            sizeTask?.cancel()
            sizeTask = nil
            readyForDisplayObs?.invalidate()
            readyForDisplayObs = nil
            statusObs?.invalidate()
            statusObs = nil
            presentationSizeObs?.invalidate()
            presentationSizeObs = nil
            if let observer = endObserver {
                NotificationCenter.default.removeObserver(observer)
                endObserver = nil
            }
            if let observer = failObserver {
                NotificationCenter.default.removeObserver(observer)
                failObserver = nil
            }
            player?.pause()
            player = nil
            item = nil
            url = nil
            videoSize = .zero
            isPrimedAtZero = false
            layer.isHidden = true
            layer.player = nil
        }
    }

    var onActionClipDidFinish: ((UUID) -> Void)?
    var onActionVisualActiveChanged: ((Bool) -> Void)?

    private let idleLayer = AVPlayerLayer()
    private let pettingSlot = PreloadedActionSlot(clip: .pettingHappy)
    private let eatingSlot = PreloadedActionSlot(clip: .eatingTreat)

    private var idlePlayer: AVQueuePlayer?
    private var idleLooper: AVPlayerLooper?
    private var currentIdleURL: URL?
    private var idleVideoSize: CGSize = .zero
    private var idleSizeTask: Task<Void, Never>?
    private var idlePresentationSizeObs: NSKeyValueObservation?

    private var actionRevealFallbackWorkItem: DispatchWorkItem?
    private var actionWatchdogWorkItem: DispatchWorkItem?

    private var actionGeneration: UInt64 = 0
    private var activeActionClip: InteractiveCartoonVideoClip? = nil
    private var isActionRevealed: Bool = false
    private var isPausedState: Bool = false
    private var lastReportedActionVisualActive: Bool = false

    private var lastHandledInteractionToken: UUID?
    private var activeInteractionToken: UUID?
    private var pendingInteractionToken: UUID?
    private var pendingInteractionRequestedAt: Date?

    private static let actionWatchdogSeconds: TimeInterval = 7.0
    private static let pendingActionExpirySeconds: TimeInterval = 8.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        idleSizeTask?.cancel()
        actionRevealFallbackWorkItem?.cancel()
        actionWatchdogWorkItem?.cancel()
        idlePresentationSizeObs?.invalidate()
        idleLooper?.disableLooping()
        idlePlayer?.pause()
        pettingSlot.teardown()
        eatingSlot.teardown()
    }

    private func commonInit() {
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true
        layer.backgroundColor = UIColor.clear.cgColor
        layer.isOpaque = false

        configurePlayerLayer(idleLayer, initiallyHidden: true)
        configurePlayerLayer(pettingSlot.layer, initiallyHidden: true)
        configurePlayerLayer(eatingSlot.layer, initiallyHidden: true)

        layer.addSublayer(idleLayer)
        layer.addSublayer(pettingSlot.layer)
        layer.addSublayer(eatingSlot.layer)
    }

    private func configurePlayerLayer(_ playerLayer: AVPlayerLayer, initiallyHidden: Bool) {
        playerLayer.backgroundColor = UIColor.clear.cgColor
        playerLayer.isOpaque = false
        playerLayer.videoGravity = .resizeAspect
        playerLayer.needsDisplayOnBoundsChange = true
        playerLayer.isHidden = initiallyHidden
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        idleLayer.frame = bottomGroundedFrame(for: idleVideoSize, in: bounds)
        pettingSlot.layer.frame = bottomGroundedFrame(for: resolvedVideoSize(for: pettingSlot), in: bounds)
        eatingSlot.layer.frame = bottomGroundedFrame(for: resolvedVideoSize(for: eatingSlot), in: bounds)
        CATransaction.commit()
    }

    /// Anchors each video layer flush at `bounds.maxY` so paws stay grounded on the card edge
    /// instead of floating due to `.resizeAspect` vertical centering.
    private func bottomGroundedFrame(for naturalSize: CGSize, in bounds: CGRect) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        guard naturalSize.width > 0, naturalSize.height > 0 else { return bounds }
        let fitted = AVMakeRect(aspectRatio: naturalSize, insideRect: bounds)
        return CGRect(
            x: (bounds.width - fitted.width) * 0.5,
            y: bounds.height - fitted.height,
            width: fitted.width,
            height: fitted.height
        )
    }

    private func resolvedVideoSize(for slot: PreloadedActionSlot) -> CGSize {
        if slot.videoSize.width > 0 && slot.videoSize.height > 0 {
            return slot.videoSize
        }
        return idleVideoSize
    }

    private func slot(for clip: InteractiveCartoonVideoClip) -> PreloadedActionSlot? {
        switch clip {
        case .idle:
            return nil
        case .pettingHappy:
            return pettingSlot
        case .eatingTreat:
            return eatingSlot
        }
    }

    private func otherSlot(from clip: InteractiveCartoonVideoClip) -> PreloadedActionSlot? {
        switch clip {
        case .idle:
            return nil
        case .pettingHappy:
            return eatingSlot
        case .eatingTreat:
            return pettingSlot
        }
    }

    // MARK: - Idle Player Configuration

    func configureIdle(url: URL?, isPaused: Bool) {
        guard currentIdleURL != url else { return }
        isPausedState = isPaused

        let wasSwitchingExistingIdle = (currentIdleURL != nil)
        if wasSwitchingExistingIdle {
            lastHandledInteractionToken = nil
            pendingInteractionToken = nil
            pendingInteractionRequestedAt = nil
            stopActiveActionAndReprime(notifyCompletion: false)
        }

        tearDownIdlePlayer()

        guard let url else {
            return
        }

        currentIdleURL = url
        idleVideoSize = .zero

        let asset = AVURLAsset(url: url)
        let templateItem = AVPlayerItem(asset: asset)
        PetVideoAmbientSession.applyOnce()
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true
        queuePlayer.allowsExternalPlayback = false
        queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
        queuePlayer.actionAtItemEnd = .none

        let looper = AVPlayerLooper(player: queuePlayer, templateItem: templateItem)

        idlePlayer = queuePlayer
        idleLooper = looper

        let actionCurrentlyRevealed = (activeActionClip != nil && isActionRevealed)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        idleLayer.player = queuePlayer
        idleLayer.isHidden = actionCurrentlyRevealed
        CATransaction.commit()

        idlePresentationSizeObs = queuePlayer.observe(\.currentItem?.presentationSize, options: [.initial, .new]) { [weak self] player, _ in
            guard let size = player.currentItem?.presentationSize, size.width > 0, size.height > 0 else { return }
            DispatchQueue.main.async { [weak self] in
                self?.updateIdleVideoSize(size)
            }
        }

        idleSizeTask = Task { [weak self] in
            if let naturalSize = await Self.loadOrientedVideoSize(for: asset) {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.updateIdleVideoSize(naturalSize)
                }
            }
        }

        setNeedsLayout()

        if !isPausedState && !actionCurrentlyRevealed {
            queuePlayer.play()
        }
    }

    // MARK: - Preloaded Action Clip Slots

    func configureActionClips(pettingURL: URL?, eatingURL: URL?) {
        configureActionSlot(pettingSlot, url: pettingURL)
        configureActionSlot(eatingSlot, url: eatingURL)
    }

    func setActionSlotsRetained(
        _ retain: Bool,
        pettingURL: URL?,
        eatingURL: URL?
    ) {
        if retain {
            configureActionClips(pettingURL: pettingURL, eatingURL: eatingURL)
        } else {
            if pettingSlot.player != nil || pettingSlot.url != nil {
                pettingSlot.teardown()
            }
            if eatingSlot.player != nil || eatingSlot.url != nil {
                eatingSlot.teardown()
            }
        }
    }

    private func configureActionSlot(_ slot: PreloadedActionSlot, url: URL?) {
        guard slot.url != url else { return }

        if activeActionClip == slot.clip {
            stopActiveActionAndReprime(notifyCompletion: false)
        }

        slot.teardown()

        guard let url else {
            return
        }

        slot.url = url
        slot.videoSize = idleVideoSize

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        PetVideoAmbientSession.applyOnce()
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = false
        player.actionAtItemEnd = .pause

        slot.item = item
        slot.player = player

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        slot.layer.isHidden = true
        slot.layer.player = player
        CATransaction.commit()

        // Prime frame 0 immediately while paused so tapping triggers a 0ms switch
        player.pause()
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak slot] finished in
            slot?.isPrimedAtZero = finished
        }

        slot.presentationSizeObs = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self, weak slot] observedItem, _ in
            let size = observedItem.presentationSize
            guard size.width > 0, size.height > 0 else { return }
            DispatchQueue.main.async { [weak self, weak slot] in
                guard let self, let slot, slot.item === observedItem else { return }
                self.updateSlotVideoSize(size, for: slot)
            }
        }

        slot.sizeTask = Task { [weak self, weak slot] in
            if let naturalSize = await Self.loadOrientedVideoSize(for: asset) {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, let slot, slot.url == url else { return }
                    self.updateSlotVideoSize(naturalSize, for: slot)
                }
            }
        }

        slot.readyForDisplayObs = slot.layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak slot] observedLayer, _ in
            guard observedLayer.isReadyForDisplay else { return }
            DispatchQueue.main.async { [weak self, weak slot] in
                guard let self, let slot else { return }
                if self.activeActionClip == slot.clip && !self.isActionRevealed {
                    self.revealActiveActionSlotIfCurrent(generation: self.actionGeneration)
                }
            }
        }

        slot.statusObs = item.observe(\.status, options: [.initial, .new]) { [weak self, weak slot] observedItem, _ in
            DispatchQueue.main.async { [weak self, weak slot] in
                guard let self, let slot, slot.item === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    if self.activeActionClip == slot.clip {
                        if !self.isActionRevealed {
                            if slot.layer.isReadyForDisplay {
                                self.revealActiveActionSlotIfCurrent(generation: self.actionGeneration)
                            } else {
                                self.scheduleRevealFallback(generation: self.actionGeneration)
                            }
                        }
                        if !self.isPausedState, let activePlayer = slot.player, activePlayer.timeControlStatus != .playing {
                            activePlayer.play()
                        }
                    } else if !slot.isPrimedAtZero {
                        slot.player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak slot] finished in
                            slot?.isPrimedAtZero = finished
                        }
                    }
                case .failed:
                    if self.activeActionClip == slot.clip {
                        self.finishActiveActionIfCurrent(generation: self.actionGeneration)
                    }
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        slot.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak slot] _ in
            guard let self, let slot, self.activeActionClip == slot.clip else { return }
            self.finishActiveActionIfCurrent(generation: self.actionGeneration)
        }

        slot.failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak slot] _ in
            guard let self, let slot, self.activeActionClip == slot.clip else { return }
            self.finishActiveActionIfCurrent(generation: self.actionGeneration)
        }

        setNeedsLayout()
    }

    // MARK: - Clip & Pause Synchronization

    func syncPlaybackState(
        activeClip: InteractiveCartoonVideoClip,
        interactionToken: UUID,
        interactionRequestedAt: Date,
        pettingURL: URL?,
        eatingURL: URL?,
        isPaused: Bool
    ) {
        let pauseChanged = (isPausedState != isPaused)
        isPausedState = isPaused

        switch activeClip {
        case .idle:
            pendingInteractionToken = nil
            pendingInteractionRequestedAt = nil
            if activeActionClip != nil {
                stopActiveActionAndReprime(notifyCompletion: false)
            }
        case .pettingHappy, .eatingTreat:
            let actionURL = (activeClip == .pettingHappy) ? pettingURL : eatingURL
            if interactionToken != lastHandledInteractionToken {
                if actionURL != nil, let targetSlot = slot(for: activeClip), targetSlot.player != nil {
                    let effectiveRequestedAt: Date
                    if pendingInteractionToken == interactionToken, let pendingDate = pendingInteractionRequestedAt {
                        effectiveRequestedAt = pendingDate
                    } else if interactionRequestedAt != .distantPast {
                        effectiveRequestedAt = interactionRequestedAt
                    } else {
                        effectiveRequestedAt = Date()
                    }

                    if Date().timeIntervalSince(effectiveRequestedAt) > Self.pendingActionExpirySeconds {
                        lastHandledInteractionToken = interactionToken
                        pendingInteractionToken = nil
                        pendingInteractionRequestedAt = nil
                        let expiredToken = interactionToken
                        DispatchQueue.main.async { [weak self] in
                            self?.onActionClipDidFinish?(expiredToken)
                        }
                    } else if !isPausedState {
                        lastHandledInteractionToken = interactionToken
                        pendingInteractionToken = nil
                        pendingInteractionRequestedAt = nil
                        startActionClip(clip: activeClip, interactionToken: interactionToken)
                    } else if pendingInteractionToken != interactionToken {
                        pendingInteractionToken = interactionToken
                        pendingInteractionRequestedAt = effectiveRequestedAt
                    }
                } else {
                    // Target action clip is still transcoding: keep idle / placeholder running cleanly
                    if let currentActive = activeActionClip, currentActive != activeClip {
                        stopActiveActionAndReprime(notifyCompletion: false)
                    }
                    if pendingInteractionToken != interactionToken {
                        pendingInteractionToken = interactionToken
                        pendingInteractionRequestedAt = interactionRequestedAt != .distantPast ? interactionRequestedAt : Date()
                    }
                }
            }
        }

        if pauseChanged {
            applyPauseState()
        } else if !isPausedState {
            ensureActivePlayerRunning()
        }
    }

    private func applyPauseState() {
        if isPausedState {
            pettingSlot.player?.pause()
            eatingSlot.player?.pause()
            idlePlayer?.pause()
        } else {
            ensureActivePlayerRunning()
        }
    }

    private func ensureActivePlayerRunning() {
        guard !isPausedState else { return }
        if let activeClip = activeActionClip, let activePlayer = slot(for: activeClip)?.player {
            if activePlayer.timeControlStatus != .playing {
                activePlayer.play()
            }
            if !isActionRevealed, let idlePlayer, idlePlayer.timeControlStatus != .playing {
                idlePlayer.play()
            }
        } else if let idlePlayer, idlePlayer.timeControlStatus != .playing {
            idlePlayer.play()
        }
    }

    // MARK: - Instant Preloaded Action Clip Switching

    private func startActionClip(clip: InteractiveCartoonVideoClip, interactionToken: UUID) {
        guard let targetSlot = slot(for: clip), let targetPlayer = targetSlot.player else { return }

        actionRevealFallbackWorkItem?.cancel()
        actionRevealFallbackWorkItem = nil
        actionWatchdogWorkItem?.cancel()
        actionWatchdogWorkItem = nil

        // Pause and re-prime the other action slot if it was playing
        if let other = otherSlot(from: clip) {
            if activeActionClip == other.clip || !other.layer.isHidden {
                other.player?.pause()
                other.isPrimedAtZero = false
                other.player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak other] finished in
                    other?.isPrimedAtZero = finished
                }
            }
        }

        let wasSameClipPlaying = (activeActionClip == clip)
        actionGeneration &+= 1
        let generation = actionGeneration
        activeActionClip = clip
        activeInteractionToken = interactionToken

        let currentTime = targetPlayer.currentTime()
        let needsSeekToZero = wasSameClipPlaying
            || !targetSlot.isPrimedAtZero
            || (currentTime.isValid && CMTimeCompare(currentTime, .zero) != 0)

        if needsSeekToZero {
            targetSlot.isPrimedAtZero = false
            targetPlayer.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            targetSlot.isPrimedAtZero = false
        }

        if targetSlot.isReadyForInstantPlay {
            // 0ms atomic swap directly to preloaded layer
            isActionRevealed = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            targetSlot.layer.frame = bottomGroundedFrame(for: resolvedVideoSize(for: targetSlot), in: bounds)
            targetSlot.layer.isHidden = false
            otherSlot(from: clip)?.layer.isHidden = true
            idleLayer.isHidden = true
            CATransaction.commit()

            // Keep only ONE decoder active at a time
            idlePlayer?.pause()
            notifyActionVisualActive(true)
        } else {
            // Newly mounted asset still finishing initial decode: reveal on first ready frame
            isActionRevealed = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            targetSlot.layer.isHidden = true
            otherSlot(from: clip)?.layer.isHidden = true
            if idlePlayer != nil {
                idleLayer.isHidden = false
            }
            CATransaction.commit()

            if targetSlot.item?.status == .readyToPlay {
                scheduleRevealFallback(generation: generation)
            }
        }

        // Start playback watchdog only once the action player actually begins playing
        startActionWatchdog(generation: generation)

        if !isPausedState {
            targetPlayer.play()
        }
    }

    private func startActionWatchdog(generation: UInt64) {
        actionWatchdogWorkItem?.cancel()
        let watchdog = DispatchWorkItem { [weak self] in
            self?.finishActiveActionIfCurrent(generation: generation)
        }
        actionWatchdogWorkItem = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.actionWatchdogSeconds, execute: watchdog)
    }

    private func scheduleRevealFallback(generation: UInt64) {
        actionRevealFallbackWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.revealActiveActionSlotIfCurrent(generation: generation)
        }
        actionRevealFallbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: workItem)
    }

    private func revealActiveActionSlotIfCurrent(generation: UInt64) {
        guard actionGeneration == generation,
              !isActionRevealed,
              let clip = activeActionClip,
              let targetSlot = slot(for: clip),
              targetSlot.player != nil else {
            return
        }

        isActionRevealed = true
        actionRevealFallbackWorkItem?.cancel()
        actionRevealFallbackWorkItem = nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        targetSlot.layer.frame = bottomGroundedFrame(for: resolvedVideoSize(for: targetSlot), in: bounds)
        targetSlot.layer.isHidden = false
        otherSlot(from: clip)?.layer.isHidden = true
        idleLayer.isHidden = true
        CATransaction.commit()

        // Pause idle decoder so only 1 HEVC-with-Alpha decoder runs at a time
        idlePlayer?.pause()
        notifyActionVisualActive(true)
    }

    private func finishActiveActionIfCurrent(generation: UInt64) {
        guard actionGeneration == generation else { return }
        stopActiveActionAndReprime(notifyCompletion: true)
    }

    /// Returns cleanly to `idle` (when available), pauses the finished action slot,
    /// and immediately seeks it back to `CMTime.zero` so the next tap switches in 0ms.
    private func stopActiveActionAndReprime(notifyCompletion: Bool) {
        actionGeneration &+= 1
        isActionRevealed = false

        actionRevealFallbackWorkItem?.cancel()
        actionRevealFallbackWorkItem = nil
        actionWatchdogWorkItem?.cancel()
        actionWatchdogWorkItem = nil

        let finishedClip = activeActionClip
        let finishedToken = activeInteractionToken
        activeActionClip = nil
        activeInteractionToken = nil

        let finishedSlot = finishedClip.flatMap { slot(for: $0) }
        finishedSlot?.player?.pause()
        finishedSlot?.isPrimedAtZero = false

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if idlePlayer != nil {
            idleLayer.isHidden = false
            if !isPausedState {
                idlePlayer?.play()
            }
        } else {
            idleLayer.isHidden = true
        }
        pettingSlot.layer.isHidden = true
        eatingSlot.layer.isHidden = true
        CATransaction.commit()

        notifyActionVisualActive(false)

        if let finishedSlot {
            finishedSlot.player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak finishedSlot] finished in
                finishedSlot?.isPrimedAtZero = finished
            }
        }

        if notifyCompletion, finishedClip != nil, let finishedToken {
            let callback = onActionClipDidFinish
            DispatchQueue.main.async {
                callback?(finishedToken)
            }
        }
    }

    private func notifyActionVisualActive(_ isActive: Bool) {
        guard lastReportedActionVisualActive != isActive else { return }
        lastReportedActionVisualActive = isActive
        let callback = onActionVisualActiveChanged
        DispatchQueue.main.async {
            callback?(isActive)
        }
    }

    // MARK: - Teardown & Size Helpers

    func teardown() {
        actionGeneration &+= 1
        isActionRevealed = false
        activeActionClip = nil
        activeInteractionToken = nil
        pendingInteractionToken = nil
        pendingInteractionRequestedAt = nil
        lastHandledInteractionToken = nil

        actionRevealFallbackWorkItem?.cancel()
        actionRevealFallbackWorkItem = nil
        actionWatchdogWorkItem?.cancel()
        actionWatchdogWorkItem = nil

        pettingSlot.teardown()
        eatingSlot.teardown()
        tearDownIdlePlayer()

        onActionClipDidFinish = nil
        onActionVisualActiveChanged = nil
    }

    private func tearDownIdlePlayer() {
        idleSizeTask?.cancel()
        idleSizeTask = nil
        idlePresentationSizeObs?.invalidate()
        idlePresentationSizeObs = nil
        idleLooper?.disableLooping()
        idleLooper = nil
        idlePlayer?.pause()
        idlePlayer = nil
        idleLayer.player = nil
        idleLayer.isHidden = true
        currentIdleURL = nil
        idleVideoSize = .zero
    }

    private func updateIdleVideoSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0, idleVideoSize != size else { return }
        idleVideoSize = size
        setNeedsLayout()
        layoutIfNeeded()
    }

    private func updateSlotVideoSize(_ size: CGSize, for slot: PreloadedActionSlot) {
        guard size.width > 0, size.height > 0, slot.videoSize != size else { return }
        slot.videoSize = size
        setNeedsLayout()
        layoutIfNeeded()
    }

    private static func loadOrientedVideoSize(for asset: AVURLAsset) async -> CGSize? {
        guard let tracks = try? await asset.loadTracks(withMediaType: .video),
              let track = tracks.first,
              let naturalSize = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else {
            return nil
        }
        let transformed = naturalSize.applying(transform)
        let width = abs(transformed.width)
        let height = abs(transformed.height)
        guard width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }
}

// MARK: - Grounded Cartoon Placeholder Processor

private enum CartoonPlaceholderProcessor {
    /// Prepares `videoURLs.cartoonImage` for seamless cross-fade into the transcoded transparent video:
    /// keys out solid green-screen backdrops if present and applies the same paw-grounded crop framing.
    static func prepareGroundedPlaceholder(from image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return image }

        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
            return image
        }

        let drawn = draw(cgImage: cgImage, intoBGRA: buffer)
        guard drawn else { return image }

        let cornersTransparent = hasTransparentCorners(inBGRA: buffer)
        if !cornersTransparent {
            let backdrop = AdaptiveChromaKeyMatte.sampleCornerBackdrop(inBGRA: buffer)
            if AdaptiveChromaKeyMatte.isGreenScreenBackdrop(backdrop) {
                AdaptiveChromaKeyMatte.applyMatteInPlace(toBGRA: buffer)
            } else {
                // Non-green opaque image: preserve original without aggressive matting
                return image
            }
        }

        let foregroundBox = AdaptiveChromaKeyMatte.foregroundBoundingBox(inBGRA: buffer, alphaThreshold: 24)
        let cropRect = AdaptiveChromaKeyMatte.computeGroundedCropRect(
            foregroundBox: foregroundBox,
            frameSize: CGSize(width: width, height: height)
        )

        return makeUIImage(fromBGRA: buffer, cropRect: cropRect, scale: image.scale) ?? image
    }

    private static func draw(cgImage: CGImage, intoBGRA buffer: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return false }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return false
        }

        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }

    private static func hasTransparentCorners(inBGRA buffer: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return false }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        let insetX = min(4, max(0, width - 1))
        let insetY = min(4, max(0, height - 1))
        let samplePoints = [
            (insetX, insetY),
            (max(0, width - 1 - insetX), insetY),
            (insetX, max(0, height - 1 - insetY)),
            (max(0, width - 1 - insetX), max(0, height - 1 - insetY)),
        ]

        var alphaSum = 0
        for (x, y) in samplePoints {
            alphaSum += Int(ptr[y * bytesPerRow + x * 4 + 3])
        }
        return (alphaSum / samplePoints.count) < 200
    }

    private static func makeUIImage(
        fromBGRA buffer: CVPixelBuffer,
        cropRect: CGRect,
        scale: CGFloat
    ) -> UIImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ),
              let fullCG = context.makeImage() else {
            return nil
        }

        let finalCG: CGImage
        if !cropRect.isEmpty, let cropped = fullCG.cropping(to: cropRect) {
            finalCG = cropped
        } else {
            finalCG = fullCG
        }
        return UIImage(cgImage: finalCG, scale: scale, orientation: .up)
    }
}
