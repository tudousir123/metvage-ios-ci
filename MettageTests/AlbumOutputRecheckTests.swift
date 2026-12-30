import XCTest
@testable import Mettage

final class AlbumOutputRecheckTests: XCTestCase {
    private let owner = UUID()
    private let other = UUID()
    private let postId = UUID()

    private func state(
        user: UUID?,
        loggedIn: Bool = true,
        petOwner: UUID? = nil,
        generation: UInt = 1,
        cancelled: Bool = false
    ) -> AlbumOutputRecheck.State {
        AlbumOutputRecheck.State(
            isLoggedIn: loggedIn,
            currentUserId: user,
            petOwnerId: petOwner ?? owner,
            generation: generation,
            cancelled: cancelled
        )
    }

    private func post(
        _ id: UUID, author: UUID, visibility: String = "public",
        content: String = "caption",
        createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date = Date(timeIntervalSince1970: 1_700_000_100),
        media: Data = Data([1, 2, 3])
    ) -> AlbumOutputRecheck.Post {
        .init(id: id, authorUserId: author, visibilityRaw: visibility,
              content: content, createdAt: createdAt, updatedAt: updatedAt,
              mediaItemsData: media)
    }

    func testUnchangedSourceAndSamePostMultiPhotoPagePass() {
        let source = post(postId, author: owner)
        let started = state(user: owner)
        XCTAssertTrue(AlbumOutputRecheck.shouldFinish(
            started: started, now: started,
            pagePosts: [source, source], // Two photos of the SAME post.
            visiblePosts: [source]
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: started, now: started,
            pagePosts: [source], visiblePosts: [source, source]
        ))
    }

    func testSameIdMediaOnlyTextOnlyAndLostPhotoFail() {
        let original = post(postId, author: owner, media: Data([1, 2, 3]))
        let started = state(user: owner)
        for changed in [
            post(postId, author: owner, media: Data([1, 2, 4])),
            post(postId, author: owner, content: "edited"),
            post(postId, author: owner, media: Data([1, 2]))
        ] {
            XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
                started: started, now: started,
                pagePosts: [original], visiblePosts: [changed]
            ))
        }
    }

    func testAuthorTimestampsAndVisibilityChangesFail() {
        let original = post(postId, author: owner)
        let started = state(user: owner)
        for changed in [
            post(postId, author: other),
            post(postId, author: owner,
                 createdAt: Date(timeIntervalSince1970: 1_700_000_001)),
            post(postId, author: owner,
                 updatedAt: Date(timeIntervalSince1970: 1_700_000_101)),
            post(postId, author: owner, visibility: "private")
        ] {
            XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
                started: started, now: started,
                pagePosts: [original], visiblePosts: [changed]
            ))
        }
    }

    func testUnchangedPrivatePostByOwnerPassesButOtherAuthorFails() {
        let started = state(user: owner)
        let own = post(postId, author: owner, visibility: "private")
        XCTAssertTrue(AlbumOutputRecheck.shouldFinish(
            started: started, now: started,
            pagePosts: [own], visiblePosts: [own]
        ))
        let another = post(postId, author: other, visibility: "private")
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: started, now: started,
            pagePosts: [another], visiblePosts: [another]
        ))
    }

    func testSameOwnerAndExtraVisiblePosts() {
        let start = state(user: owner)
        XCTAssertTrue(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: start,
            pagePosts: [post(postId, author: other)],
            visiblePosts: [post(postId, author: other), post(UUID(), author: other)]
        ))
    }

    func testLogoutAccountSwitchAndNonOwnerFail() {
        let start = state(user: owner)
        let page = [post(postId, author: owner)]
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: state(user: nil, loggedIn: false),
            pagePosts: page,
            visiblePosts: page
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: state(user: other),
            pagePosts: page,
            visiblePosts: page
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: state(user: other),
            now: state(user: other),
            pagePosts: page,
            visiblePosts: page
        ))
    }

    func testCancellationGenerationAndMissingOriginalFail() {
        let start = state(user: owner)
        let page = [post(postId, author: owner)]
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: state(user: owner, cancelled: true),
            pagePosts: page,
            visiblePosts: page
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: state(user: owner, generation: 2),
            pagePosts: page,
            visiblePosts: page
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: start,
            pagePosts: page,
            visiblePosts: []
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: start,
            pagePosts: [],
            visiblePosts: page
        ))
    }

    func testPrivateOriginalRequiresCurrentAccountAsAuthor() {
        let start = state(user: owner)
        let privateOwn = [post(postId, author: owner, visibility: "private")]
        XCTAssertTrue(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: start,
            pagePosts: privateOwn,
            visiblePosts: privateOwn
        ))
        XCTAssertFalse(AlbumOutputRecheck.shouldFinish(
            started: start,
            now: start,
            pagePosts: privateOwn,
            visiblePosts: [post(postId, author: other, visibility: "private")]
        ))
    }
}
