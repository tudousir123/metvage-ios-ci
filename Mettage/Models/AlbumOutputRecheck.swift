import Foundation

enum AlbumOutputRecheck {
    struct State: Equatable {
        let isLoggedIn: Bool
        let currentUserId: UUID?
        let petOwnerId: UUID
        let generation: UInt
        let cancelled: Bool
    }

    struct Post: Equatable {
        let id: UUID
        let authorUserId: UUID
        let visibilityRaw: String
        let content: String
        let createdAt: Date
        let updatedAt: Date
        let mediaItemsData: Data
    }

    static func shouldFinish(
        started: State,
        now: State,
        pagePosts: [Post],
        visiblePosts: [Post]
    ) -> Bool {
        guard !pagePosts.isEmpty,
              !started.cancelled, !now.cancelled,
              started.generation == now.generation,
              started.isLoggedIn, now.isLoggedIn,
              let userId = started.currentUserId,
              now.currentUserId == userId,
              started.petOwnerId == now.petOwnerId,
              userId == now.petOwnerId else { return false }

        for pagePost in pagePosts {
            let matches = visiblePosts.filter { $0.id == pagePost.id }
            guard matches.count == 1 else { return false }
            let current = matches[0]
            guard current == pagePost else { return false }
            switch current.visibilityRaw.lowercased() {
            case "public":
                break
            case "private":
                guard current.authorUserId == userId else { return false }
            default:
                return false
            }
        }
        return true
    }
}
