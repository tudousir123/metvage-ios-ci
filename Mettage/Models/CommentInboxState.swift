import Foundation

/// Pure-Swift account-scoped state machine for the in-app comment inbox.
/// Guarantees zero cross-account preview leakage and never fabricates offline demo comments.
struct CommentInboxState: Equatable, Sendable {
    private(set) var items: [CommentInboxItemDTO] = []
    private(set) var unreadCount: Int = 0
    private(set) var nextCursor: String? = nil
    private(set) var hasMore: Bool = false
    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var errorMessage: String? = nil
    private(set) var ownerAccountId: UUID? = nil
    private(set) var hasLoadedOnce: Bool = false
    /// Monotonic generation guard so stale in-flight GET responses started before a block,
    /// deletion, logout, or newer refresh cannot restore revoked previews or unread counts.
    private(set) var requestGeneration: UInt64 = 0

    init(ownerAccountId: UUID? = nil) {
        self.ownerAccountId = ownerAccountId
    }

    /// True only when an authenticated user is connected to a remote repository.
    /// Offline / guest sessions must not fabricate placeholder comments.
    func canLoad(isLoggedIn: Bool, hasRemoteRepository: Bool) -> Bool {
        isLoggedIn && hasRemoteRepository && ownerAccountId != nil
    }

    /// Clears all cached previews and counters whenever the active account changes or signs out.
    /// Calling with the same non-nil account ID is a no-op to preserve loaded inbox state.
    mutating func resetForAccountChange(to newAccountId: UUID?) {
        if let newAccountId, newAccountId == ownerAccountId {
            return
        }
        items = []
        unreadCount = 0
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        hasLoadedOnce = false
        ownerAccountId = newAccountId
        requestGeneration &+= 1
    }

    /// Invalidates all currently in-flight inbox loads (e.g., after blocking a user or
    /// deleting/hiding a post) so their delayed responses cannot restore revoked rows.
    mutating func invalidateInFlight() {
        requestGeneration &+= 1
        isLoading = false
        isLoadingMore = false
    }

    /// Immediately clears cached inbox previews & unread count while keeping `ownerAccountId`,
    /// and bumps `requestGeneration` so neither uncached blocked commenters nor stale GETs
    /// can resurface if a subsequent refresh fails.
    mutating func purgeCachedItemsAndInvalidate() {
        items = []
        unreadCount = 0
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        requestGeneration &+= 1
    }

    /// Marks the beginning of a load or pagination request for the active account.
    /// Returns the request generation token to pass back to `applyLoadedPage` / `applyFailure`.
    @discardableResult
    mutating func beginLoading(isAppending: Bool) -> Bool {
        guard ownerAccountId != nil else {
            isLoading = false
            isLoadingMore = false
            return false
        }
        if isAppending {
            guard hasMore, !isLoadingMore, nextCursor != nil else { return false }
            isLoadingMore = true
        } else {
            requestGeneration &+= 1
            isLoading = true
            isLoadingMore = false
        }
        errorMessage = nil
        return true
    }

    /// Applies a server page response. Rejects responses when logged out, when `forAccountId`
    /// does not match `ownerAccountId`, or when `generation` has been superseded.
    @discardableResult
    mutating func applyLoadedPage(
        _ response: CommentInboxResponseDTO,
        isAppending: Bool,
        forAccountId accountId: UUID? = nil,
        generation: UInt64? = nil
    ) -> Bool {
        guard let currentOwner = ownerAccountId else {
            isLoading = false
            isLoadingMore = false
            return false
        }
        if let accountId, accountId != currentOwner {
            return false
        }
        if let generation, generation != requestGeneration {
            return false
        }

        if isAppending {
            var seenIds = Set(items.map { $0.commentId.lowercased() })
            for item in response.data {
                let normalizedId = item.commentId.lowercased()
                if seenIds.insert(normalizedId).inserted {
                    items.append(item)
                }
            }
        } else {
            var seenIds = Set<String>()
            var deduplicated: [CommentInboxItemDTO] = []
            deduplicated.reserveCapacity(response.data.count)
            for item in response.data {
                let normalizedId = item.commentId.lowercased()
                if seenIds.insert(normalizedId).inserted {
                    deduplicated.append(item)
                }
            }
            items = deduplicated
        }

        unreadCount = max(0, response.unreadCount)
        let trimmedCursor = response.nextCursor?.trimmingCharacters(in: .whitespacesAndNewlines)
        nextCursor = (trimmedCursor?.isEmpty == false) ? trimmedCursor : nil
        hasMore = response.hasMore && nextCursor != nil
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        hasLoadedOnce = true
        return true
    }

    /// Records a network/server error without fabricating mock inbox rows.
    mutating func applyFailure(
        _ message: String,
        isAppending: Bool = false,
        forAccountId accountId: UUID? = nil,
        generation: UInt64? = nil
    ) {
        if let accountId, accountId != ownerAccountId {
            return
        }
        if let generation, generation != requestGeneration {
            return
        }
        if isAppending {
            isLoadingMore = false
        } else {
            isLoading = false
        }
        errorMessage = message
    }

    /// Marks all locally cached inbox comments belonging to `postId` as read.
    /// Returns the `commentId`s that transitioned from unread to read.
    @discardableResult
    mutating func markReadLocally(postId: String) -> [String] {
        let target = postId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return [] }

        var newlyReadIds: [String] = []
        for index in items.indices {
            if items[index].postId.lowercased() == target, !items[index].isRead {
                items[index].isRead = true
                newlyReadIds.append(items[index].commentId)
            }
        }
        if !newlyReadIds.isEmpty {
            unreadCount = max(0, unreadCount - newlyReadIds.count)
        }
        return newlyReadIds
    }

    @discardableResult
    mutating func markReadLocally(postId: UUID) -> [String] {
        markReadLocally(postId: postId.uuidString)
    }

    /// Marks specific locally cached comments as read and returns the number newly marked read.
    @discardableResult
    mutating func markReadLocally(commentIds: [String]) -> Int {
        let targets = Set(
            commentIds
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        guard !targets.isEmpty else { return 0 }

        var newlyReadCount = 0
        for index in items.indices {
            if targets.contains(items[index].commentId.lowercased()), !items[index].isRead {
                items[index].isRead = true
                newlyReadCount += 1
            }
        }
        if newlyReadCount > 0 {
            unreadCount = max(0, unreadCount - newlyReadCount)
        }
        return newlyReadCount
    }

    /// Marks every cached item read and zeroes `unreadCount`. Returns the previous `unreadCount`.
    @discardableResult
    mutating func markAllReadLocally() -> Int {
        let previousUnread = unreadCount
        for index in items.indices where !items[index].isRead {
            items[index].isRead = true
        }
        unreadCount = 0
        return previousUnread
    }

    /// Reconciles `unreadCount` with the authoritative server response for the current account.
    mutating func reconcileServerUnreadCount(
        _ serverUnreadCount: Int,
        forAccountId accountId: UUID? = nil,
        generation: UInt64? = nil
    ) {
        guard let currentOwner = ownerAccountId else { return }
        if let accountId, accountId != currentOwner {
            return
        }
        if let generation, generation != requestGeneration {
            return
        }
        unreadCount = max(0, serverUnreadCount)
    }

    /// Purges all inbox rows for a post that became inaccessible (deleted / private / blocked)
    /// and invalidates any earlier in-flight loads so no residual preview can be restored.
    @discardableResult
    mutating func removeItems(forPostId postId: String) -> Int {
        requestGeneration &+= 1
        let target = postId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return 0 }

        var removedCount = 0
        var removedUnreadCount = 0
        items.removeAll { item in
            let matches = item.postId.lowercased() == target
            if matches {
                removedCount += 1
                if !item.isRead {
                    removedUnreadCount += 1
                }
            }
            return matches
        }
        if removedUnreadCount > 0 {
            unreadCount = max(0, unreadCount - removedUnreadCount)
        }
        return removedCount
    }

    /// Purges inbox items matching a revocation predicate (e.g., commenter became blocked or post vanished)
    /// and invalidates in-flight GETs when any item is removed so stale responses cannot bring them back.
    @discardableResult
    mutating func removeItems(where shouldRemove: (CommentInboxItemDTO) -> Bool) -> Int {
        var removedCount = 0
        var removedUnreadCount = 0
        items.removeAll { item in
            let matches = shouldRemove(item)
            if matches {
                removedCount += 1
                if !item.isRead {
                    removedUnreadCount += 1
                }
            }
            return matches
        }
        if removedCount > 0 {
            requestGeneration &+= 1
        }
        if removedUnreadCount > 0 {
            unreadCount = max(0, unreadCount - removedUnreadCount)
        }
        return removedCount
    }
}
