import XCTest
@testable import Mettage

final class ComposerPublishGateTests: XCTestCase {
    func testSecondBeginFailsWhileInFlight() {
        var gate = ComposerPublishGate()
        XCTAssertTrue(gate.tryBegin())
        XCTAssertTrue(gate.isInFlight)
        XCTAssertFalse(gate.tryBegin())
        XCTAssertTrue(gate.isInFlight)
    }

    func testFinishAllowsRetry() {
        var gate = ComposerPublishGate()
        XCTAssertTrue(gate.tryBegin())
        gate.finish()
        XCTAssertFalse(gate.isInFlight)
        XCTAssertTrue(gate.tryBegin())
    }

    func testFailureCleanupAllowsRetry() {
        struct SimulatedFailure: Error {}
        var gate = ComposerPublishGate()
        XCTAssertTrue(gate.tryBegin())
        do {
            throw SimulatedFailure()
        } catch {
            gate.finish()
        }
        XCTAssertFalse(gate.isInFlight)
        XCTAssertTrue(gate.tryBegin())
    }
}
