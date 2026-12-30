import Foundation

enum CommentOriginalPostAccess {
    static func canOpenOriginalPost(
        postExists: Bool,
        visibilityRawValue: String,
        viewerIsOwner: Bool,
        viewerIsLoggedIn: Bool,
        postAuthorBlocked: Bool,
        commentAuthorBlocked: Bool,
        sessionEnded: Bool
    ) -> Bool {
        guard !sessionEnded, postExists, viewerIsLoggedIn,
              !postAuthorBlocked, !commentAuthorBlocked else { return false }

        switch visibilityRawValue.lowercased() {
        case "public": return true
        case "private": return viewerIsOwner
        default: return false
        }
    }

    static func shouldShowPreview(
        postExists: Bool,
        visibilityRawValue: String,
        viewerIsOwner: Bool,
        viewerIsLoggedIn: Bool,
        postAuthorBlocked: Bool,
        commentAuthorBlocked: Bool,
        sessionEnded: Bool
    ) -> Bool {
        canOpenOriginalPost(
            postExists: postExists,
            visibilityRawValue: visibilityRawValue,
            viewerIsOwner: viewerIsOwner,
            viewerIsLoggedIn: viewerIsLoggedIn,
            postAuthorBlocked: postAuthorBlocked,
            commentAuthorBlocked: commentAuthorBlocked,
            sessionEnded: sessionEnded
        )
    }
}
