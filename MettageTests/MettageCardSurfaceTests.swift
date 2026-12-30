import XCTest
@testable import Mettage

final class MettageCardSurfaceTests: XCTestCase {
    func testShadowConstants() {
        XCTAssertEqual(MettageCardSurface.shadowRadius, 14)
        XCTAssertEqual(MettageCardSurface.shadowY, 6)
        XCTAssertEqual(MettageCardSurface.shadowOpacity, 0.05)
    }
}
