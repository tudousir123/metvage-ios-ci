import Foundation

struct PostDetailCommentDrafts {
    struct Handle: Equatable {
        let ownerId: UUID?
        let postId: UUID
        let petId: UUID?
        fileprivate let generation: UInt64
    }

    struct Submission {
        let handle: Handle
        let text: String
        fileprivate let revision: UInt64
    }

    private struct Draft {
        var text: String
        var revision: UInt64
    }

    private var ownerId: UUID?
    private var postId: UUID?
    private var generation: UInt64 = 0
    private var revision: UInt64 = 0
    private var drafts: [UUID?: Draft] = [:]

    init() {}

    mutating func scope(ownerId: UUID?, postId: UUID) {
        guard self.ownerId != ownerId || self.postId != postId else { return }
        drafts.removeAll()
        self.ownerId = ownerId
        self.postId = postId
        generation &+= 1
    }

    mutating func discard() {
        drafts.removeAll()
        ownerId = nil
        postId = nil
        generation &+= 1
    }

    func handle(ownerId: UUID?, postId: UUID, petId: UUID?) -> Handle? {
        guard self.ownerId == ownerId, self.postId == postId else { return nil }
        return Handle(
            ownerId: ownerId,
            postId: postId,
            petId: petId,
            generation: generation
        )
    }

    private func isCurrent(
        _ handle: Handle,
        ownerId: UUID?,
        postId: UUID,
        petId: UUID?
    ) -> Bool {
        handle.generation == generation
            && handle.ownerId == self.ownerId
            && handle.ownerId == ownerId
            && handle.postId == self.postId
            && handle.postId == postId
            && handle.petId == petId
    }

    func text(
        for handle: Handle,
        ownerId: UUID?,
        postId: UUID,
        petId: UUID?
    ) -> String {
        guard isCurrent(handle, ownerId: ownerId, postId: postId, petId: petId) else {
            return ""
        }
        return drafts[handle.petId]?.text ?? ""
    }

    @discardableResult
    mutating func write(
        _ text: String,
        for handle: Handle,
        ownerId: UUID?,
        postId: UUID,
        petId: UUID?
    ) -> Bool {
        guard isCurrent(handle, ownerId: ownerId, postId: postId, petId: petId) else {
            return false
        }
        revision &+= 1
        drafts[handle.petId] = Draft(text: text, revision: revision)
        return true
    }

    func submission(
        for handle: Handle,
        ownerId: UUID?,
        postId: UUID,
        petId: UUID?
    ) -> Submission? {
        guard ownerId != nil,
              petId != nil,
              isCurrent(handle, ownerId: ownerId, postId: postId, petId: petId),
              let draft = drafts[handle.petId]
        else {
            return nil
        }
        let trimmed = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Submission(handle: handle, text: trimmed, revision: draft.revision)
    }

    @discardableResult
    mutating func consume(
        _ submission: Submission,
        ownerId: UUID?,
        postId: UUID,
        petId: UUID?
    ) -> Bool {
        guard isCurrent(submission.handle, ownerId: ownerId, postId: postId, petId: petId),
              drafts[petId]?.revision == submission.revision
        else {
            return false
        }
        drafts.removeValue(forKey: petId)
        return true
    }
}
