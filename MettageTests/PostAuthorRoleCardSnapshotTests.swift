import Foundation
import XCTest
@testable import Mettage

final class PostAuthorRoleCardSnapshotTests: XCTestCase {
    func testCardContainsOnlyExistingPostDisplayValues() {
        let card = PostAuthorRoleCardSnapshot(
            authorNickname: "Mochi",
            mood: "Happy",
            visibilityRawValue: "public",
            postText: "At the park"
        )
        XCTAssertEqual(card.authorNickname, "Mochi")
        XCTAssertEqual(card.mood, "Happy")
        XCTAssertEqual(card.visibilityRawValue, "public")
        XCTAssertEqual(card.postText, "At the park")
    }

    func testWhitespaceMoodIsOmittedLikeTheHeaderCapsule() {
        XCTAssertNil(PostAuthorRoleCardSnapshot.displayedMood("  \n "))
        XCTAssertEqual(PostAuthorRoleCardSnapshot.displayedMood(" Happy "), "Happy")
    }

    func testSkipAndAskHaveNoSendOrIdentitySwitchAction() {
        let card = PostAuthorRoleCardSnapshot(
            authorNickname: "Mochi",
            mood: nil,
            visibilityRawValue: "private",
            postText: "Hello"
        )
        XCTAssertEqual(card.action(for: .skip), .dismiss)
        XCTAssertEqual(card.action(for: .askOneQuestion), .focusExistingCommentInput)
        XCTAssertNil(card.mood)
    }

    func testPrivatePostRoleCardRequiresOwnerAndPublicAllowsEveryone() throws {
        let postId = UUID()
        XCTAssertNil(PostAuthorRoleCardSnapshot.make(
            postId: postId,
            authorNickname: "Mochi",
            rawMood: "Sleepy",
            visibilityRawValue: "private",
            postText: "Secret note",
            viewerIsOwner: false
        ))

        let ownerPrivate = try XCTUnwrap(PostAuthorRoleCardSnapshot.make(
            postId: postId,
            authorNickname: "Mochi",
            rawMood: " Sleepy ",
            visibilityRawValue: "private",
            postText: "Secret note",
            viewerIsOwner: true
        ))
        XCTAssertEqual(ownerPrivate.postId, postId)
        XCTAssertEqual(ownerPrivate.mood, "Sleepy")

        let publicCard = try XCTUnwrap(PostAuthorRoleCardSnapshot.make(
            postId: postId,
            authorNickname: "Mochi",
            rawMood: "  ",
            visibilityRawValue: "public",
            postText: "Park walk",
            viewerIsOwner: false
        ))
        XCTAssertEqual(publicCard.postId, postId)
        XCTAssertNil(publicCard.mood)
        XCTAssertEqual(publicCard.postText, "Park walk")
    }

    func testReturnEffectPreservesActivePetDraftAndBlocksCrossPostLeak() throws {
        let postId = UUID(), otherPostId = UUID()
        let card = try XCTUnwrap(PostAuthorRoleCardSnapshot.make(
            postId: postId,
            authorNickname: "Mochi",
            rawMood: "Happy",
            visibilityRawValue: "public",
            postText: "At the park",
            viewerIsOwner: false
        ))

        let askSamePost = card.returnEffect(for: .askOneQuestion, currentPostId: postId)
        XCTAssertTrue(askSamePost.shouldFocusCommentInput)
        XCTAssertFalse(askSamePost.switchesActivePet)
        XCTAssertFalse(askSamePost.overwritesDraft)
        XCTAssertFalse(askSamePost.autoSendsComment)
        XCTAssertEqual(askSamePost.targetPostId, postId)

        let skipSamePost = card.returnEffect(for: .skip, currentPostId: postId)
        XCTAssertFalse(skipSamePost.shouldFocusCommentInput)
        XCTAssertFalse(skipSamePost.switchesActivePet)
        XCTAssertFalse(skipSamePost.overwritesDraft)
        XCTAssertFalse(skipSamePost.autoSendsComment)
        XCTAssertEqual(skipSamePost.targetPostId, postId)

        // If the view has moved to a different post before dismissal, do not focus its input.
        let askDifferentPost = card.returnEffect(for: .askOneQuestion, currentPostId: otherPostId)
        XCTAssertFalse(askDifferentPost.shouldFocusCommentInput)
        XCTAssertFalse(askDifferentPost.switchesActivePet)
        XCTAssertFalse(askDifferentPost.overwritesDraft)
        XCTAssertFalse(askDifferentPost.autoSendsComment)
        XCTAssertNil(askDifferentPost.targetPostId)
    }
}
