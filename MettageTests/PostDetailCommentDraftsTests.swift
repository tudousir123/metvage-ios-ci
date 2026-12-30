import Foundation
import XCTest
@testable import Mettage

final class PostDetailCommentDraftsTests: XCTestCase {
    func testSwitchingPetsKeepsDraftsSeparateAndRejectsStaleBindings() throws {
        let owner = UUID(), post = UUID(), a = UUID(), b = UUID()
        var drafts = PostDetailCommentDrafts()
        drafts.scope(ownerId: owner, postId: post)
        let aHandle = try XCTUnwrap(drafts.handle(ownerId: owner, postId: post, petId: a))
        XCTAssertTrue(drafts.write("A text", for: aHandle, ownerId: owner, postId: post, petId: a))
        let bHandle = try XCTUnwrap(drafts.handle(ownerId: owner, postId: post, petId: b))
        XCTAssertEqual(drafts.text(for: bHandle, ownerId: owner, postId: post, petId: b), "")
        XCTAssertNil(drafts.submission(for: bHandle, ownerId: owner, postId: post, petId: b))
        XCTAssertFalse(drafts.write("stale", for: aHandle, ownerId: owner, postId: post, petId: b))
        XCTAssertTrue(drafts.write("B text", for: bHandle, ownerId: owner, postId: post, petId: b))
        XCTAssertEqual(drafts.text(for: aHandle, ownerId: owner, postId: post, petId: a), "A text")
        XCTAssertEqual(drafts.text(for: bHandle, ownerId: owner, postId: post, petId: b), "B text")
    }

    func testOldSubmissionCannotClearLaterEditsOrCrossIdentity() throws {
        let owner = UUID(), post = UUID(), a = UUID(), b = UUID()
        var drafts = PostDetailCommentDrafts()
        drafts.scope(ownerId: owner, postId: post)
        let handle = try XCTUnwrap(drafts.handle(ownerId: owner, postId: post, petId: a))
        drafts.write("  first  ", for: handle, ownerId: owner, postId: post, petId: a)
        let first = try XCTUnwrap(drafts.submission(for: handle, ownerId: owner, postId: post, petId: a))
        XCTAssertEqual(first.text, "first")
        XCTAssertFalse(drafts.consume(first, ownerId: owner, postId: post, petId: b))
        drafts.write("later", for: handle, ownerId: owner, postId: post, petId: a)
        XCTAssertFalse(drafts.consume(first, ownerId: owner, postId: post, petId: a))
        XCTAssertEqual(drafts.text(for: handle, ownerId: owner, postId: post, petId: a), "later")
        let later = try XCTUnwrap(drafts.submission(for: handle, ownerId: owner, postId: post, petId: a))
        XCTAssertTrue(drafts.consume(later, ownerId: owner, postId: post, petId: a))
        XCTAssertEqual(drafts.text(for: handle, ownerId: owner, postId: post, petId: a), "")
        XCTAssertFalse(drafts.consume(later, ownerId: owner, postId: post, petId: a))
    }

    func testWhitespaceAndMissingIdentityDoNotSubmit() throws {
        let owner = UUID(), post = UUID(), pet = UUID()
        var drafts = PostDetailCommentDrafts()
        drafts.scope(ownerId: owner, postId: post)
        let handle = try XCTUnwrap(drafts.handle(ownerId: owner, postId: post, petId: pet))
        drafts.write(" \n ", for: handle, ownerId: owner, postId: post, petId: pet)
        XCTAssertNil(drafts.submission(for: handle, ownerId: owner, postId: post, petId: pet))
        drafts.scope(ownerId: nil, postId: post)
        let anonymous = try XCTUnwrap(drafts.handle(ownerId: nil, postId: post, petId: nil))
        drafts.write("before login", for: anonymous, ownerId: nil, postId: post, petId: nil)
        XCTAssertNil(drafts.submission(for: anonymous, ownerId: nil, postId: post, petId: nil))
    }

    func testLogoutAccountPostAndExitDiscardDrafts() throws {
        let owner = UUID(), other = UUID(), post = UUID(), nextPost = UUID(), pet = UUID()
        var drafts = PostDetailCommentDrafts()
        drafts.scope(ownerId: owner, postId: post)
        let old = try XCTUnwrap(drafts.handle(ownerId: owner, postId: post, petId: pet))
        drafts.write("private", for: old, ownerId: owner, postId: post, petId: pet)
        drafts.scope(ownerId: nil, postId: post)
        drafts.scope(ownerId: owner, postId: post)
        XCTAssertEqual(drafts.text(for: old, ownerId: owner, postId: post, petId: pet), "")
        drafts.write(
            "old",
            for: try XCTUnwrap(drafts.handle(ownerId: owner, postId: post, petId: pet)),
            ownerId: owner,
            postId: post,
            petId: pet
        )
        drafts.scope(ownerId: other, postId: post)
        drafts.scope(ownerId: owner, postId: nextPost)
        XCTAssertNil(drafts.submission(for: old, ownerId: owner, postId: nextPost, petId: pet))
        drafts.discard()
        XCTAssertNil(drafts.handle(ownerId: owner, postId: nextPost, petId: pet))
    }
}
