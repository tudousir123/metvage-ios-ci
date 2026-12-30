import Foundation

struct PostPublishIdempotency {
    struct DraftFingerprint: Equatable {
        let authorUserId: UUID?
        let authorPetId: UUID?
        let content: String
        let mediaValues: [String]
        let visibilityRawValue: String
        let linkedPetIds: [UUID]
        let locationTag: String
        let communityId: String?

        init(
            authorUserId: UUID?,
            authorPetId: UUID?,
            content: String,
            mediaValues: [String],
            visibilityRawValue: String,
            linkedPetIds: [UUID],
            locationTag: String,
            communityId: String?
        ) {
            self.authorUserId = authorUserId
            self.authorPetId = authorPetId
            self.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
            self.mediaValues = mediaValues
            self.visibilityRawValue = visibilityRawValue
            var uniqueLinked = Set(linkedPetIds)
            if let authorPetId {
                uniqueLinked.insert(authorPetId)
            }
            self.linkedPetIds = uniqueLinked.sorted { $0.uuidString < $1.uuidString }
            self.locationTag = locationTag.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedCommunity = communityId?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.communityId = (trimmedCommunity?.isEmpty == false) ? trimmedCommunity?.lowercased() : nil
        }
    }

    private let keyGenerator: () -> String
    private(set) var currentFingerprint: DraftFingerprint?
    private(set) var currentKey: String?

    init(keyGenerator: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        self.keyGenerator = keyGenerator
    }

    /// Returns a stable Idempotency-Key for the given draft fingerprint.
    /// Retries of the same unchanged draft reuse the same key; any draft mutation
    /// rotates to a fresh key so the backend never rejects with 409 payload mismatch.
    mutating func key(for fingerprint: DraftFingerprint) -> String {
        if let currentKey, currentFingerprint == fingerprint {
            return currentKey
        }
        let nextKey = keyGenerator()
        currentFingerprint = fingerprint
        currentKey = nextKey
        return nextKey
    }

    /// Clears the active key after a successful publish so subsequent posts
    /// always get a brand-new Idempotency-Key.
    mutating func markPublished() {
        currentFingerprint = nil
        currentKey = nil
    }

    mutating func reset() {
        currentFingerprint = nil
        currentKey = nil
    }

    /// Validates header format against backend contract (`1..128`, `[A-Za-z0-9._-]`).
    static func isValidHeaderValue(_ value: String) -> Bool {
        let count = value.count
        guard count >= 1, count <= 128 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 48...57, 65...90, 97...122, 46, 95, 45:
                return true
            default:
                return false
            }
        }
    }
}
