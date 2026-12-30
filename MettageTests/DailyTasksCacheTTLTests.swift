import Foundation
import XCTest
@testable import Mettage

final class DailyTasksCacheTTLTests: XCTestCase {
    func testFreshnessBoundaries() {
        XCTAssertEqual(DailyTasksCacheTTL.ttl, 60)
        XCTAssertFalse(DailyTasksCacheTTL.isFresh(elapsed: -0.001))
        XCTAssertTrue(DailyTasksCacheTTL.isFresh(elapsed: 0))
        XCTAssertTrue(DailyTasksCacheTTL.isFresh(elapsed: 59.999))
        XCTAssertFalse(DailyTasksCacheTTL.isFresh(elapsed: 60))
        XCTAssertFalse(DailyTasksCacheTTL.isFresh(elapsed: 61))
    }
}
