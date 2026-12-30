import XCTest
@testable import Mettage

final class RefreshAllFeedScopeTests: XCTestCase {
    func testHomeFetchesOnlyFirstScreenFeed() {
        XCTAssertTrue(RefreshAllFeedScope.home.recommended)
        XCTAssertFalse(RefreshAllFeedScope.home.discover)
        XCTAssertFalse(RefreshAllFeedScope.home.following)
    }

    func testAllIncludesEveryFeed() {
        XCTAssertTrue(RefreshAllFeedScope.all.recommended)
        XCTAssertTrue(RefreshAllFeedScope.all.discover)
        XCTAssertTrue(RefreshAllFeedScope.all.following)
    }
}
