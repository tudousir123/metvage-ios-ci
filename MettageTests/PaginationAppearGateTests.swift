import XCTest
@testable import Mettage

final class PaginationAppearGateTests: XCTestCase {
    func testFalseToTrueReturnsTrue() {
        var gate = PaginationAppearGate()
        XCTAssertTrue(gate.setVisible(true))
    }

    func testTrueToTrueReturnsFalse() {
        var gate = PaginationAppearGate()
        XCTAssertTrue(gate.setVisible(true))
        XCTAssertFalse(gate.setVisible(true))
    }

    func testTrueToFalseReturnsFalse() {
        var gate = PaginationAppearGate()
        XCTAssertTrue(gate.setVisible(true))
        XCTAssertFalse(gate.setVisible(false))
    }

    func testHiddenThenVisibleAgainReturnsTrue() {
        var gate = PaginationAppearGate()
        XCTAssertFalse(gate.setVisible(false))
        XCTAssertTrue(gate.setVisible(true))
        XCTAssertFalse(gate.setVisible(true))
        XCTAssertFalse(gate.setVisible(false))
        XCTAssertFalse(gate.setVisible(false))
        XCTAssertTrue(gate.setVisible(true))
    }

    func testFooterIntersectsViewport() {
        let viewport = CGSize(width: 390, height: 800)
        let onScreen = CGRect(x: 0, y: 700, width: 390, height: 44)
        let belowFold = CGRect(x: 0, y: 1200, width: 390, height: 44)
        XCTAssertTrue(PaginationAppearGate.isFooterVisible(onScreen, in: viewport))
        XCTAssertFalse(PaginationAppearGate.isFooterVisible(belowFold, in: viewport))
        XCTAssertFalse(PaginationAppearGate.isFooterVisible(.null, in: viewport))
        XCTAssertFalse(PaginationAppearGate.isFooterVisible(onScreen, in: .zero))
    }

    func testShouldLoadSkipsWhileLoadingThenFires() {
        var gate = PaginationAppearGate()
        XCTAssertFalse(gate.shouldLoad(visible: true, isLoading: true))
        XCTAssertTrue(gate.shouldLoad(visible: true, isLoading: false))
        XCTAssertFalse(gate.shouldLoad(visible: true, isLoading: false))
    }

    func testShouldLoadHideDuringLoadAllowsLaterShow() {
        var gate = PaginationAppearGate()
        XCTAssertFalse(gate.shouldLoad(visible: true, isLoading: true))
        XCTAssertFalse(gate.shouldLoad(visible: false, isLoading: true))
        XCTAssertFalse(gate.shouldLoad(visible: false, isLoading: false))
        XCTAssertTrue(gate.shouldLoad(visible: true, isLoading: false))
    }
}
