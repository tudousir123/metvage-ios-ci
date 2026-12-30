import XCTest
@testable import Mettage

final class WalkGPSWakeGateTests: XCTestCase {
    func testIdleAndPausedNeverWakeGPS() {
        XCTAssertFalse(WalkGPSWakeGate.shouldRequestOneShotLocation(
            isRecording: false, isPaused: false
        ))
        XCTAssertFalse(WalkGPSWakeGate.shouldRequestOneShotLocation(
            isRecording: false, isPaused: true
        ))
        XCTAssertFalse(WalkGPSWakeGate.shouldRequestOneShotLocation(
            isRecording: true, isPaused: true
        ))
    }

    func testActiveWalkMayRequestLocation() {
        XCTAssertTrue(WalkGPSWakeGate.shouldRequestOneShotLocation(
            isRecording: true, isPaused: false
        ))
    }
}
