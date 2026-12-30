import Foundation
import XCTest
@testable import Mettage

final class AppSessionNotifyDomainTests: XCTestCase {
    func testLikeOnlyInvalidatesLikes() {
        XCTAssertEqual(AppSessionNotifyDomain.like, [.likes])
        XCTAssertFalse(AppSessionNotifyDomain.like.contains(.data))
    }

    func testAllIncludesEveryDomain() {
        XCTAssertEqual(AppSessionNotifyDomain.all,
                       [.data, .posts, .pets, .likes, .dailyTasks])
    }
}
