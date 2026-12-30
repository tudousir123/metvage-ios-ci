import Foundation
import XCTest
@testable import Mettage

final class PostPublishConfirmationTests: XCTestCase {
    func testMissingAuthorCannotProduceConfirmation() {
        XCTAssertNil(PostPublishConfirmation.make(
            authorPetId: nil,
            visibilityRawValue: "public",
            linkedPetIds: [],
            authorNickname: "",
            visibilityDisplay: "Public",
            petNames: [:]
        ))
    }

    func testSnapshotShowsAndSendsExactlyTheSameLinkedPets() throws {
        let author = UUID(), companion = UUID()
        let snapshot = try XCTUnwrap(PostPublishConfirmation.make(
            authorPetId: author,
            visibilityRawValue: "public",
            linkedPetIds: [companion],
            authorNickname: "Mochi",
            visibilityDisplay: "Public",
            petNames: [author: "Mochi", companion: "Biscuit"]
        ))
        XCTAssertEqual(snapshot.authorNickname, "Mochi")
        XCTAssertEqual(snapshot.visibilityDisplay, "Public")
        XCTAssertEqual(Set(snapshot.linkedPetIds), Set([author, companion]))
        XCTAssertEqual(Set(snapshot.linkedPetDisplayNames), Set(["Mochi", "Biscuit"]))
        XCTAssertTrue(snapshot.matchesForm(
            authorPetId: author,
            visibilityRawValue: "public",
            linkedPetIds: [companion]
        ))
        XCTAssertTrue(snapshot.matchesPayload(
            authorPetId: author,
            visibilityRawValue: "public",
            linkedPetIds: snapshot.linkedPetIds
        ))
    }

    func testChangedFormOrPayloadMustBeConfirmedAgain() throws {
        let author = UUID(), other = UUID(), linked = UUID()
        let snapshot = try XCTUnwrap(PostPublishConfirmation.make(
            authorPetId: author,
            visibilityRawValue: "private",
            linkedPetIds: [linked],
            authorNickname: "Mochi",
            visibilityDisplay: "Private",
            petNames: [author: "Mochi", linked: "Biscuit"]
        ))
        XCTAssertFalse(snapshot.matchesForm(
            authorPetId: other,
            visibilityRawValue: "private",
            linkedPetIds: [linked]
        ))
        XCTAssertFalse(snapshot.matchesForm(
            authorPetId: author,
            visibilityRawValue: "public",
            linkedPetIds: [linked]
        ))
        XCTAssertFalse(snapshot.matchesForm(
            authorPetId: author,
            visibilityRawValue: "private",
            linkedPetIds: []
        ))
        XCTAssertFalse(snapshot.matchesPayload(
            authorPetId: other,
            visibilityRawValue: "private",
            linkedPetIds: snapshot.linkedPetIds
        ))
        XCTAssertFalse(snapshot.matchesPayload(
            authorPetId: author,
            visibilityRawValue: "public",
            linkedPetIds: snapshot.linkedPetIds
        ))
        XCTAssertFalse(snapshot.matchesPayload(
            authorPetId: author,
            visibilityRawValue: "private",
            linkedPetIds: [linked]
        ))
        XCTAssertFalse(snapshot.matchesPayload(
            authorPetId: author,
            visibilityRawValue: "private",
            linkedPetIds: Array(snapshot.linkedPetIds.reversed())
        ))
    }

    func testRemovedLinkedPetWhileAuthorRemainsOwnedMustBlockPublish() throws {
        // Reproduces item 88: author A stays owned while linked companion pet B leaves ownedPetIds.
        let a = UUID(), b = UUID()
        let linked: Set<UUID> = [a, b]
        let snapshot = try XCTUnwrap(PostPublishConfirmation.make(
            authorPetId: a,
            visibilityRawValue: "private",
            linkedPetIds: linked,
            authorNickname: "A",
            visibilityDisplay: "Private",
            petNames: [a: "A", b: "B"],
            ownedPetIds: linked,
            photoCount: 2
        ))

        XCTAssertTrue(snapshot.matchesOwnedPets(linked))
        XCTAssertTrue(PostPublishConfirmation.hasValidOwnedPets(
            authorPetId: a,
            linkedPetIds: linked,
            ownedPetIds: linked
        ))

        let ownedAfterBRemoved: Set<UUID> = [a]
        XCTAssertFalse(snapshot.matchesOwnedPets(ownedAfterBRemoved))
        XCTAssertFalse(PostPublishConfirmation.hasValidOwnedPets(
            authorPetId: a,
            linkedPetIds: linked,
            ownedPetIds: ownedAfterBRemoved
        ))
        XCTAssertNil(PostPublishConfirmation.make(
            authorPetId: a,
            visibilityRawValue: "private",
            linkedPetIds: linked,
            authorNickname: "A",
            visibilityDisplay: "Private",
            petNames: [a: "A"],
            ownedPetIds: ownedAfterBRemoved,
            photoCount: 2
        ))
    }

    func testRemovedAuthorPetAlsoBlocksConfirmationAndPublish() throws {
        let a = UUID(), b = UUID()
        let snapshot = try XCTUnwrap(PostPublishConfirmation.make(
            authorPetId: a,
            visibilityRawValue: "public",
            linkedPetIds: [a, b],
            authorNickname: "A",
            visibilityDisplay: "Public",
            petNames: [a: "A", b: "B"],
            ownedPetIds: [a, b]
        ))

        XCTAssertFalse(snapshot.matchesOwnedPets([b]))
        XCTAssertFalse(snapshot.matchesOwnedPets([]))
        XCTAssertFalse(PostPublishConfirmation.hasValidOwnedPets(
            authorPetId: a,
            linkedPetIds: [b],
            ownedPetIds: [b]
        ))
    }

    func testConfirmationSummaryShowsAuthorVisibilityPhotoCountAndLinkedPets() throws {
        let a = UUID(), b = UUID()
        let snapshot = try XCTUnwrap(PostPublishConfirmation.make(
            authorPetId: a,
            visibilityRawValue: "public",
            linkedPetIds: [a, b],
            authorNickname: "豆包",
            visibilityDisplay: "公开动态",
            petNames: [a: "豆包", b: "年糕"],
            ownedPetIds: [a, b],
            photoCount: 3
        ))

        let zh = snapshot.confirmationSummary(isChinese: true)
        XCTAssertTrue(zh.contains("豆包"))
        XCTAssertTrue(zh.contains("公开动态"))
        XCTAssertTrue(zh.contains("3 张照片"))
        XCTAssertTrue(zh.contains("年糕"))

        let en = snapshot.confirmationSummary(isChinese: false)
        XCTAssertTrue(en.contains("豆包"))
        XCTAssertTrue(en.contains("3 photos"))
        XCTAssertTrue(en.contains("年糕"))

        XCTAssertTrue(snapshot.matchesForm(
            authorPetId: a,
            visibilityRawValue: "public",
            linkedPetIds: [a, b],
            photoCount: 3
        ))
        XCTAssertFalse(snapshot.matchesForm(
            authorPetId: a,
            visibilityRawValue: "public",
            linkedPetIds: [a, b],
            photoCount: 2
        ))
    }
}
