import XCTest
@testable import Mettage

final class WalkPauseLiveGateTests: XCTestCase {
    func testAllRecordingAndPauseStates() {
        XCTAssertFalse(WalkPauseLiveGate.shouldKeepLiveUpdates(
            isRecording: false, isPaused: false
        ))
        XCTAssertFalse(WalkPauseLiveGate.shouldKeepLiveUpdates(
            isRecording: false, isPaused: true
        ))
        XCTAssertFalse(WalkPauseLiveGate.shouldKeepLiveUpdates(
            isRecording: true, isPaused: true
        ))
        XCTAssertTrue(WalkPauseLiveGate.shouldKeepLiveUpdates(
            isRecording: true, isPaused: false
        ))
    }
}
