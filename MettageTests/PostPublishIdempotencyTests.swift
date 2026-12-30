import Foundation
import XCTest
@testable import Mettage

final class PostPublishIdempotencyTests: XCTestCase {
    private func makeFingerprint(
        userId: UUID,
        authorPetId: UUID,
        content: String = "Sunny walk at the park",
        mediaValues: [String] = ["remoteURL|https://cdn.example.com/1.jpg"],
        visibilityRawValue: String = "public",
        linkedPetIds: [UUID]? = nil,
        locationTag: String = "Central Park",
        communityId: String? = "shanghai"
    ) -> PostPublishIdempotency.DraftFingerprint {
        PostPublishIdempotency.DraftFingerprint(
            authorUserId: userId,
            authorPetId: authorPetId,
            content: content,
            mediaValues: mediaValues,
            visibilityRawValue: visibilityRawValue,
            linkedPetIds: linkedPetIds ?? [authorPetId],
            locationTag: locationTag,
            communityId: communityId
        )
    }

    func testUnchangedDraftRetriesReuseSameIdempotencyKey() {
        let user = UUID(), pet = UUID(), companion = UUID()
        var counter = 0
        var idempotency = PostPublishIdempotency {
            counter += 1
            return "key-\(counter)"
        }

        let firstAttempt = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "  Sunny walk  ",
            linkedPetIds: [companion, pet],
            locationTag: " Park ",
            communityId: " Shanghai "
        )
        let retryAttempt = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "Sunny walk",
            linkedPetIds: [pet, companion],
            locationTag: "Park",
            communityId: "shanghai"
        )

        let key1 = idempotency.key(for: firstAttempt)
        let key2 = idempotency.key(for: retryAttempt)
        XCTAssertEqual(key1, "key-1")
        XCTAssertEqual(key2, "key-1")
        XCTAssertEqual(counter, 1)
    }

    func testChangingAnyDraftFieldRotatesIdempotencyKey() {
        let user = UUID(), otherUser = UUID(), pet = UUID(), otherPet = UUID(), companion = UUID()
        var counter = 0
        var idempotency = PostPublishIdempotency {
            counter += 1
            return "key-\(counter)"
        }

        let base = makeFingerprint(userId: user, authorPetId: pet)
        let k0 = idempotency.key(for: base)
        XCTAssertEqual(k0, "key-1")

        let changedContent = makeFingerprint(userId: user, authorPetId: pet, content: "Edited caption")
        let k1 = idempotency.key(for: changedContent)
        XCTAssertNotEqual(k1, k0)

        let changedMedia = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"]
        )
        let k2 = idempotency.key(for: changedMedia)
        XCTAssertNotEqual(k2, k1)

        let changedVisibility = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"],
            visibilityRawValue: "private"
        )
        let k3 = idempotency.key(for: changedVisibility)
        XCTAssertNotEqual(k3, k2)

        let changedLinked = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"],
            visibilityRawValue: "private",
            linkedPetIds: [pet, companion]
        )
        let k4 = idempotency.key(for: changedLinked)
        XCTAssertNotEqual(k4, k3)

        let changedLocation = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"],
            visibilityRawValue: "private",
            linkedPetIds: [pet, companion],
            locationTag: "Riverside"
        )
        let k5 = idempotency.key(for: changedLocation)
        XCTAssertNotEqual(k5, k4)

        let changedCommunity = makeFingerprint(
            userId: user,
            authorPetId: pet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"],
            visibilityRawValue: "private",
            linkedPetIds: [pet, companion],
            locationTag: "Riverside",
            communityId: "tokyo"
        )
        let k6 = idempotency.key(for: changedCommunity)
        XCTAssertNotEqual(k6, k5)

        let changedAuthorPet = makeFingerprint(
            userId: user,
            authorPetId: otherPet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"],
            visibilityRawValue: "private",
            linkedPetIds: [pet, companion],
            locationTag: "Riverside",
            communityId: "tokyo"
        )
        let k7 = idempotency.key(for: changedAuthorPet)
        XCTAssertNotEqual(k7, k6)

        let changedAccount = makeFingerprint(
            userId: otherUser,
            authorPetId: otherPet,
            content: "Edited caption",
            mediaValues: ["remoteURL|https://cdn.example.com/1.jpg", "remoteURL|https://cdn.example.com/2.jpg"],
            visibilityRawValue: "private",
            linkedPetIds: [pet, companion],
            locationTag: "Riverside",
            communityId: "tokyo"
        )
        let k8 = idempotency.key(for: changedAccount)
        XCTAssertNotEqual(k8, k7)
    }

    func testMarkPublishedResetsKeyEvenForIdenticalSubsequentDraft() {
        let user = UUID(), pet = UUID()
        var idempotency = PostPublishIdempotency()
        let draft = makeFingerprint(userId: user, authorPetId: pet)

        let firstKey = idempotency.key(for: draft)
        XCTAssertTrue(PostPublishIdempotency.isValidHeaderValue(firstKey))
        XCTAssertEqual(idempotency.key(for: draft), firstKey)

        idempotency.markPublished()

        let nextKey = idempotency.key(for: draft)
        XCTAssertTrue(PostPublishIdempotency.isValidHeaderValue(nextKey))
        XCTAssertNotEqual(nextKey, firstKey)
    }

    func testHeaderValidationMatchesBackendContract() {
        XCTAssertTrue(PostPublishIdempotency.isValidHeaderValue(UUID().uuidString.lowercased()))
        XCTAssertTrue(PostPublishIdempotency.isValidHeaderValue("post_2026.12.30-abc"))
        XCTAssertFalse(PostPublishIdempotency.isValidHeaderValue(""))
        XCTAssertFalse(PostPublishIdempotency.isValidHeaderValue("bad key with space"))
        XCTAssertFalse(PostPublishIdempotency.isValidHeaderValue("bad/slash"))
        XCTAssertFalse(PostPublishIdempotency.isValidHeaderValue(String(repeating: "a", count: 129)))
    }

    @MainActor
    func testAPIClientAttachesIdempotencyKeyWithoutOverridingAuthorization() throws {
        let client = APIClient(baseURL: URL(string: "https://example.com/api/v1")!)
        client.updateTokens(token: "real-token", refreshToken: "refresh-token")

        struct Payload: Encodable { let content: String }
        let endpoint = Endpoint.json(
            .post,
            "posts",
            body: Payload(content: "Hello"),
            requiresAuth: true,
            extraHeaders: [
                "Idempotency-Key": "550e8400-e29b-41d4-a716-446655440000",
                "Authorization": "Bearer spoofed",
            ]
        )

        let request = try client.buildRequest(endpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "550e8400-e29b-41d4-a716-446655440000")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer real-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }
}
