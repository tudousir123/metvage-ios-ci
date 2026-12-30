import XCTest
@testable import Mettage

final class CommunityComposerRefreshTests: XCTestCase {
    func testPublishReloadsButCancelDoesNot() {
        XCTAssertTrue(CommunityComposerRefresh.shouldReload(didPublish: true))
        XCTAssertFalse(CommunityComposerRefresh.shouldReload(didPublish: false))
    }

    func testRepeatedChecksStayStable() {
        XCTAssertTrue(CommunityComposerRefresh.shouldReload(didPublish: true))
        XCTAssertTrue(CommunityComposerRefresh.shouldReload(didPublish: true))
        XCTAssertFalse(CommunityComposerRefresh.shouldReload(didPublish: false))
        XCTAssertFalse(CommunityComposerRefresh.shouldReload(didPublish: false))
    }
}
