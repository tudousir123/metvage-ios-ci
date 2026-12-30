import XCTest
@testable import Mettage

final class LocationPickerSpotsGateTests: XCTestCase {
    func testLaterLoadInvalidatesEarlierLoad() {
        var gate = LocationPickerSpotsGate()
        let first = gate.beginLoad()
        let latest = gate.beginLoad()
        XCTAssertFalse(gate.isCurrent(first))
        XCTAssertTrue(gate.isCurrent(latest))
    }

    func testCancelInvalidatesCurrentLoad() {
        var gate = LocationPickerSpotsGate()
        let token = gate.beginLoad()
        gate.cancel()
        XCTAssertFalse(gate.isCurrent(token))
    }

    func testLatestTokenStaysCurrentUntilNextChange() {
        var gate = LocationPickerSpotsGate()
        let token = gate.beginLoad()
        XCTAssertTrue(gate.isCurrent(token))
        XCTAssertTrue(gate.isCurrent(token))
        _ = gate.beginLoad()
        XCTAssertFalse(gate.isCurrent(token))
    }

    func testCancelThenBeginIssuesANewCurrentToken() {
        var gate = LocationPickerSpotsGate()
        let first = gate.beginLoad()
        gate.cancel()
        XCTAssertFalse(gate.isCurrent(first))
        let second = gate.beginLoad()
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(gate.isCurrent(second))
        XCTAssertFalse(gate.isCurrent(first))
    }
}
