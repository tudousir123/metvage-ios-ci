import Foundation
import XCTest
@testable import Mettage

final class CommentOriginalPostAccessTests: XCTestCase {
    private func allowed(
        exists: Bool = true,
        visibility: String = "public",
        owner: Bool = false,
        loggedIn: Bool = true,
        postBlocked: Bool = false,
        commentBlocked: Bool = false,
        ended: Bool = false
    ) -> (open: Bool, preview: Bool) {
        (
            CommentOriginalPostAccess.canOpenOriginalPost(
                postExists: exists,
                visibilityRawValue: visibility,
                viewerIsOwner: owner,
                viewerIsLoggedIn: loggedIn,
                postAuthorBlocked: postBlocked,
                commentAuthorBlocked: commentBlocked,
                sessionEnded: ended
            ),
            CommentOriginalPostAccess.shouldShowPreview(
                postExists: exists,
                visibilityRawValue: visibility,
                viewerIsOwner: owner,
                viewerIsLoggedIn: loggedIn,
                postAuthorBlocked: postBlocked,
                commentAuthorBlocked: commentBlocked,
                sessionEnded: ended
            )
        )
    }

    private func assertDenied(
        _ result: (open: Bool, preview: Bool),
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(result.open, file: file, line: line)
        XCTAssertFalse(result.preview, file: file, line: line)
        XCTAssertEqual(result.open, result.preview, file: file, line: line)
    }

    private func assertAllowed(
        _ result: (open: Bool, preview: Bool),
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(result.open, file: file, line: line)
        XCTAssertTrue(result.preview, file: file, line: line)
        XCTAssertEqual(result.open, result.preview, file: file, line: line)
    }

    func testPublicAndPrivateAccess() {
        assertAllowed(allowed())
        assertDenied(allowed(visibility: "private"))
        assertAllowed(allowed(visibility: "private", owner: true))
        assertDenied(allowed(visibility: "unknown", owner: true))
    }

    func testDeletionBlocksLogoutAndEitherBlockedAuthorDenyBoth() {
        assertDenied(allowed(exists: false))
        assertDenied(allowed(loggedIn: false))
        assertDenied(allowed(ended: true))
        assertDenied(allowed(postBlocked: true))
        assertDenied(allowed(commentBlocked: true))
        assertDenied(allowed(visibility: "private", owner: true, ended: true))
    }

    func testPrivateOwnershipIsViewerAccountNotActivePet() {
        let viewerUserId = UUID()
        let authorUserId = UUID()
        XCTAssertNotEqual(viewerUserId, authorUserId)
        let viewerIsOwner = viewerUserId == authorUserId
        let firstActivePetId = UUID()
        let secondActivePetId = UUID()
        XCTAssertNotEqual(firstActivePetId, secondActivePetId)
        assertDenied(allowed(visibility: "private", owner: viewerIsOwner))
        assertDenied(allowed(visibility: "private", owner: viewerIsOwner))
    }
}
