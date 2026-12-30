import Foundation

struct PostAuthorRoleCardSnapshot: Equatable {
    let postId: UUID?
    let authorNickname: String
    let mood: String?
    let visibilityRawValue: String
    let postText: String

    init(
        postId: UUID? = nil,
        authorNickname: String,
        mood: String?,
        visibilityRawValue: String,
        postText: String
    ) {
        self.postId = postId
        self.authorNickname = authorNickname
        self.mood = mood
        self.visibilityRawValue = visibilityRawValue
        self.postText = postText
    }

    enum Choice {
        case skip
        case askOneQuestion
    }

    enum Action: Equatable {
        case dismiss
        case focusExistingCommentInput
    }

    struct ReturnEffect: Equatable {
        let shouldFocusCommentInput: Bool
        let switchesActivePet: Bool
        let overwritesDraft: Bool
        let autoSendsComment: Bool
        let targetPostId: UUID?
    }

    static func displayedMood(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func canDisplay(visibilityRawValue: String, viewerIsOwner: Bool) -> Bool {
        if visibilityRawValue == "public" {
            return true
        }
        return visibilityRawValue == "private" && viewerIsOwner
    }

    static func make(
        postId: UUID,
        authorNickname: String,
        rawMood: String,
        visibilityRawValue: String,
        postText: String,
        viewerIsOwner: Bool
    ) -> Self? {
        guard canDisplay(visibilityRawValue: visibilityRawValue, viewerIsOwner: viewerIsOwner) else {
            return nil
        }
        return Self(
            postId: postId,
            authorNickname: authorNickname,
            mood: displayedMood(rawMood),
            visibilityRawValue: visibilityRawValue,
            postText: postText
        )
    }

    func matchesPost(_ currentPostId: UUID) -> Bool {
        guard let postId else { return true }
        return postId == currentPostId
    }

    func action(for choice: Choice) -> Action {
        switch choice {
        case .skip: return .dismiss
        case .askOneQuestion: return .focusExistingCommentInput
        }
    }

    func returnEffect(for choice: Choice, currentPostId: UUID) -> ReturnEffect {
        let samePost = matchesPost(currentPostId)
        let shouldFocus = samePost && action(for: choice) == .focusExistingCommentInput
        return ReturnEffect(
            shouldFocusCommentInput: shouldFocus,
            switchesActivePet: false,
            overwritesDraft: false,
            autoSendsComment: false,
            targetPostId: samePost ? postId : nil
        )
    }
}
