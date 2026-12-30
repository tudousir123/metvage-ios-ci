import XCTest
@testable import Mettage

final class PetPhotoLoadGateTests: XCTestCase {
    func testLaterLoadInvalidatesEarlierLoad() {
        var gate = PetPhotoLoadGate()
        let first = gate.beginLoad()
        let second = gate.beginLoad()
        XCTAssertFalse(gate.isCurrent(first))
        XCTAssertTrue(gate.isCurrent(second))
    }

    func testCancelInvalidatesCurrentLoad() {
        var gate = PetPhotoLoadGate()
        let token = gate.beginLoad()
        gate.cancel()
        XCTAssertFalse(gate.isCurrent(token))
    }

    func testTokenRemainsCurrentUntilNextBeginOrCancel() {
        var gate = PetPhotoLoadGate()
        let token = gate.beginLoad()
        XCTAssertTrue(gate.isCurrent(token))
        XCTAssertTrue(gate.isCurrent(token))
        _ = gate.beginLoad()
        XCTAssertFalse(gate.isCurrent(token))
    }

    func testCancelThenBeginIssuesANewCurrentToken() {
        var gate = PetPhotoLoadGate()
        let first = gate.beginLoad()
        gate.cancel()
        XCTAssertFalse(gate.isCurrent(first))
        let second = gate.beginLoad()
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(gate.isCurrent(second))
        XCTAssertFalse(gate.isCurrent(first))
    }
}
