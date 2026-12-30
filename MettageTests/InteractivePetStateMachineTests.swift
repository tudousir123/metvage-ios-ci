import XCTest
import Combine
@testable import Mettage

@MainActor
final class InteractivePetStateMachineTests: XCTestCase {
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    // MARK: - Helpers

    private func waitUntil(
        timeout: TimeInterval = 0.6,
        pollIntervalNanos: UInt64 = 5_000_000,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(nanoseconds: pollIntervalNanos)
        }
        return condition()
    }

    private func makeFastTiming(
        blinkInterval: TimeInterval = 0.04,
        blinkDuration: TimeInterval = 0.03,
        pettingDuration: TimeInterval = 0.08,
        eatingDuration: TimeInterval = 0.10
    ) -> InteractivePetTimingConfig {
        InteractivePetTimingConfig(
            blinkMinInterval: blinkInterval,
            blinkMaxInterval: blinkInterval,
            blinkDuration: blinkDuration,
            pettingDuration: pettingDuration,
            eatingDuration: eatingDuration
        )
    }

    // MARK: - Tests

    func testIncompleteFrameURLsReturnNilAndCompleteURLsMapEveryState() {
        let openURL = URL(string: "https://example.com/idle_open.png")!
        let blinkURL = URL(string: "https://example.com/idle_blink.png")!
        let petURL = URL(string: "https://example.com/petting_happy.png")!
        let treatURL = URL(string: "https://example.com/eating_treat.png")!

        XCTAssertNil(InteractivePetFrameURLs(idleOpen: nil, idleBlink: blinkURL, pettingHappy: petURL, eatingTreat: treatURL))
        XCTAssertNil(InteractivePetFrameURLs(idleOpen: openURL, idleBlink: nil, pettingHappy: petURL, eatingTreat: treatURL))
        XCTAssertNil(InteractivePetFrameURLs(idleOpen: openURL, idleBlink: blinkURL, pettingHappy: nil, eatingTreat: treatURL))
        XCTAssertNil(InteractivePetFrameURLs(idleOpen: openURL, idleBlink: blinkURL, pettingHappy: petURL, eatingTreat: nil))

        let complete = InteractivePetFrameURLs(
            idleOpen: openURL,
            idleBlink: blinkURL,
            pettingHappy: petURL,
            eatingTreat: treatURL
        )
        XCTAssertEqual(complete.url(for: .idleOpen), openURL)
        XCTAssertEqual(complete.url(for: .idleBlink), blinkURL)
        XCTAssertEqual(complete.url(for: .pettingHappy), petURL)
        XCTAssertEqual(complete.url(for: .eatingTreat), treatURL)
    }

    func testInitialAndUnreadyStateMachineRemainsInRiveFallback() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        XCTAssertEqual(sm.renderMode, .riveFallback)
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertNil(sm.activeBubbleText)
        XCTAssertFalse(sm.isPaused)

        sm.start()
        sm.triggerPat(bubbleText: "Should ignore in fallback")
        sm.triggerTreat(bubbleText: "Should ignore in fallback")

        XCTAssertEqual(sm.renderMode, .riveFallback)
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertNil(sm.activeBubbleText)

        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertEqual(sm.renderMode, .riveFallback)
    }

    func testSetFramesReadySwitchesModeAndLosingReadinessRevertsCleanly() {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 1.0),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        sm.start()
        sm.setFramesReady(true)
        XCTAssertEqual(sm.renderMode, .photoFrames)

        sm.triggerPat(bubbleText: "So cozy~")
        XCTAssertEqual(sm.currentFrame, .pettingHappy)
        XCTAssertEqual(sm.activeBubbleText, "So cozy~")

        sm.setFramesReady(false)
        XCTAssertEqual(sm.renderMode, .riveFallback)
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertNil(sm.activeBubbleText)
    }

    func testIdleBlinkCyclesOpenBlinkOpenAndRepeats() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 0.035, blinkDuration: 0.035),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        var observedFrames: [InteractivePetFrameState] = []
        sm.$currentFrame
            .removeDuplicates()
            .sink { frame in
                observedFrames.append(frame)
            }
            .store(in: &cancellables)

        sm.setFramesReady(true)
        sm.start()

        let reachedTwoBlinks = await waitUntil(timeout: 0.8) {
            observedFrames.count >= 5
        }

        XCTAssertTrue(reachedTwoBlinks, "Expected repeated idle blink cycles, got \(observedFrames)")
        XCTAssertEqual(
            Array(observedFrames.prefix(5)),
            [.idleOpen, .idleBlink, .idleOpen, .idleBlink, .idleOpen]
        )
    }

    func testPauseResetsMidBlinkCancelsLoopAndResumeRestartsBlinking() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 0.03, blinkDuration: 0.25),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        sm.setFramesReady(true)
        sm.start()

        let enteredBlink = await waitUntil(timeout: 0.5) {
            sm.currentFrame == .idleBlink
        }
        XCTAssertTrue(enteredBlink, "Expected state machine to enter .idleBlink")

        sm.pause()
        XCTAssertTrue(sm.isPaused)
        XCTAssertEqual(sm.currentFrame, .idleOpen, "pause() must immediately reset mid-blink back to .idleOpen")
        XCTAssertNil(sm.activeBubbleText)

        var blinkedWhilePaused = false
        sm.$currentFrame
            .dropFirst()
            .sink { frame in
                if frame == .idleBlink {
                    blinkedWhilePaused = true
                }
            }
            .store(in: &cancellables)

        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(blinkedWhilePaused, "No blink should occur while paused")

        sm.resume()
        XCTAssertFalse(sm.isPaused)

        let resumedBlink = await waitUntil(timeout: 0.5) {
            sm.currentFrame == .idleBlink
        }
        XCTAssertTrue(resumedBlink, "Expected idle blink loop to restart after resume()")
    }

    func testTriggerPatSwitchesToPettingHappyAndRecoversAfterDuration() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 1.0, pettingDuration: 0.08),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        sm.setFramesReady(true)
        sm.start()

        let triggeredAt = Date()
        sm.triggerPat(bubbleText: "好舒服~ 再多摸两下嘛")

        XCTAssertEqual(sm.currentFrame, .pettingHappy)
        XCTAssertEqual(sm.activeBubbleText, "好舒服~ 再多摸两下嘛")

        let recovered = await waitUntil(timeout: 0.5) {
            sm.currentFrame == .idleOpen && sm.activeBubbleText == nil
        }

        XCTAssertTrue(recovered, "Expected petting state to recover to .idleOpen")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(triggeredAt), 0.06)
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertNil(sm.activeBubbleText)
    }

    func testTriggerTreatSwitchesToEatingTreatAndRecoversAfterDuration() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 1.0, eatingDuration: 0.10),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        sm.setFramesReady(true)
        sm.start()

        let triggeredAt = Date()
        sm.triggerTreat(bubbleText: "咔嚓咔嚓，小骨头真香！")

        XCTAssertEqual(sm.currentFrame, .eatingTreat)
        XCTAssertEqual(sm.activeBubbleText, "咔嚓咔嚓，小骨头真香！")

        let recovered = await waitUntil(timeout: 0.5) {
            sm.currentFrame == .idleOpen && sm.activeBubbleText == nil
        }

        XCTAssertTrue(recovered, "Expected eating state to recover to .idleOpen")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(triggeredAt), 0.08)
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertNil(sm.activeBubbleText)
    }

    func testTriggerHugSwitchesToPettingHappyAndRecoversAfterDuration() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 1.0, pettingDuration: 0.08),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        sm.setFramesReady(true)
        sm.start()

        sm.triggerHug(bubbleText: "最喜欢和你贴贴啦~")

        XCTAssertEqual(sm.currentFrame, .pettingHappy)
        XCTAssertEqual(sm.activeBubbleText, "最喜欢和你贴贴啦~")

        let recovered = await waitUntil(timeout: 0.5) {
            sm.currentFrame == .idleOpen && sm.activeBubbleText == nil
        }

        XCTAssertTrue(recovered, "Expected hug state to recover to .idleOpen")
        XCTAssertEqual(sm.currentFrame, .idleOpen)
        XCTAssertNil(sm.activeBubbleText)
    }

    func testSupersedingPatWithTreatCancelsPriorTimerWithoutPrematureReset() async {
        let sm = InteractivePetFrameStateMachine(
            timing: makeFastTiming(blinkInterval: 1.0, pettingDuration: 0.08, eatingDuration: 0.22),
            randomInterval: { minVal, _ in minVal }
        )
        defer { sm.stop() }

        sm.setFramesReady(true)
        sm.start()

        sm.triggerPat(bubbleText: "Pat")
        XCTAssertEqual(sm.currentFrame, .pettingHappy)

        // Mid-pat (40ms < 80ms), supersede with treat (220ms).
        try? await Task.sleep(nanoseconds: 40_000_000)
        sm.triggerTreat(bubbleText: "Treat")
        XCTAssertEqual(sm.currentFrame, .eatingTreat)
        XCTAssertEqual(sm.activeBubbleText, "Treat")

        // Advance 80ms (t=120ms since pat start, well past the original 80ms pat timeout,
        // but still well inside the 220ms treat duration).
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(
            sm.currentFrame,
            .eatingTreat,
            "Cancelled pat recovery timer must not prematurely reset active eating state"
        )
        XCTAssertEqual(sm.activeBubbleText, "Treat")

        // Now wait for the full treat duration to elapse and recover cleanly.
        let recovered = await waitUntil(timeout: 0.6) {
            sm.currentFrame == .idleOpen && sm.activeBubbleText == nil
        }
        XCTAssertTrue(recovered, "Expected eating state to recover after eatingDuration")
    }
}
