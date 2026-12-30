import Foundation

// MARK: - Segment Filter

enum ActivityNotificationSegment: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case comment
    case likesAndFollows
    case family

    var id: String { rawValue }

    func title(isChinese: Bool) -> String {
        switch self {
        case .all:
            return isChinese ? "全部" : "All"
        case .comment:
            return isChinese ? "评论" : "Comments"
        case .likesAndFollows:
            return isChinese ? "赞与关注" : "Likes & Follows"
        case .family:
            return isChinese ? "家庭" : "Family"
        }
    }

    /// Maps the 4-tab UI segment onto the backend `category` query parameter.
    /// `likesAndFollows` queries `.all` so chronological cursor pagination stays intact across
    /// both `like` and `follow` events while `visibleItems` filters locally.
    var apiQueryCategory: ActivityNotificationCategory {
        switch self {
        case .all:
            return .all
        case .comment:
            return .comment
        case .likesAndFollows:
            return .all
        case .family:
            return .family
        }
    }

    func matches(_ item: ActivityNotificationItemDto) -> Bool {
        switch self {
        case .all:
            return true
        case .comment:
            return item.category == .comment
        case .likesAndFollows:
            return item.category == .like || item.category == .follow
        case .family:
            return item.category == .family
        }
    }

    func badgeCount(in counts: ActivityNotificationCountsDto, totalUnread: Int) -> Int {
        switch self {
        case .all:
            return max(0, totalUnread)
        case .comment:
            return counts.comment
        case .likesAndFollows:
            return counts.likesAndFollows
        case .family:
            return counts.family
        }
    }
}

// MARK: - Account-Scoped Pure Swift State Machine

/// Pure-Swift account-scoped state machine for the lightweight activity notification center.
/// Guarantees zero cross-account preview leakage, generation-guarded pagination/refresh commits,
/// per-response local bidirectional block delta filtering without double-deducting authoritative
/// server counts, and smooth legacy `CommentInbox` 404 fallback support.
struct ActivityNotificationState: Equatable, Sendable {
    /// Safety cap for automatic forward pagination when the active segment/block filter
    /// leaves `visibleItems` empty while older server pages remain available.
    static let maxAutoLoadMorePagesWhenEmpty: Int = 4

    private(set) var accountID: UUID? = nil
    /// Monotonic generation guard so stale in-flight GET responses started before an account
    /// switch, segment/filter change, block, deletion, or newer refresh cannot restore revoked rows.
    private(set) var requestGeneration: UInt64 = 0
    var selectedSegment: ActivityNotificationSegment = .all
    var unreadOnly: Bool = false

    private(set) var items: [ActivityNotificationItemDto] = []
    private(set) var unreadCount: Int = 0
    private(set) var countsByCategory: ActivityNotificationCountsDto = .zero
    private(set) var nextCursor: String? = nil
    private(set) var hasMore: Bool = false
    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var errorMessage: String? = nil
    private(set) var isUsingLegacyFallback: Bool = false
    private(set) var hasLoadedOnce: Bool = false

    /// Account-scoped memory of notification IDs filtered out due to local bidirectional blocks.
    /// Cleared on `purgeCachedItemsAndInvalidate()` (e.g. when block state changes/unblocks) and
    /// on account switch/sign-out so unblocked items can reappear on the next refresh.
    private(set) var locallyBlockedItemIds: Set<String> = []

    init(accountID: UUID? = nil) {
        self.accountID = accountID
    }

    /// Items filtered by the currently selected segment and `unreadOnly` toggle.
    var visibleItems: [ActivityNotificationItemDto] {
        items.filter { item in
            if unreadOnly && item.isRead {
                return false
            }
            return selectedSegment.matches(item)
        }
    }

    /// True whenever another page can be fetched, independent of whether `visibleItems` is empty.
    var canLoadMore: Bool {
        accountID != nil && hasMore && nextCursor != nil && !isLoading && !isLoadingMore
    }

    /// True when the view should automatically fetch the next page because local filtering
    /// (e.g. `likesAndFollows` or local blocks) left `visibleItems` empty while older pages exist.
    func shouldAutoContinuePagination(
        autoPagesLoaded: Int,
        maxAutoPages: Int = Self.maxAutoLoadMorePagesWhenEmpty
    ) -> Bool {
        visibleItems.isEmpty && canLoadMore && autoPagesLoaded < maxAutoPages
    }

    func unreadCount(for segment: ActivityNotificationSegment) -> Int {
        segment.badgeCount(in: countsByCategory, totalUnread: unreadCount)
    }

    /// True only when an authenticated user is connected to a remote repository.
    func canLoad(isLoggedIn: Bool, hasRemoteRepository: Bool) -> Bool {
        isLoggedIn && hasRemoteRepository && accountID != nil
    }

    /// Clears all cached previews, counts, and cursors whenever the active account changes or signs out.
    /// Calling with the same non-nil account ID is a no-op to preserve loaded state.
    mutating func resetForAccountChange(to newAccountID: UUID?) {
        if let newAccountID, newAccountID == accountID {
            return
        }
        items = []
        unreadCount = 0
        countsByCategory = .zero
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        isUsingLegacyFallback = false
        hasLoadedOnce = false
        selectedSegment = .all
        unreadOnly = false
        locallyBlockedItemIds = []
        accountID = newAccountID
        requestGeneration &+= 1
    }

    /// Switches the active segment filter and invalidates any in-flight page load for the old segment.
    @discardableResult
    mutating func selectSegment(_ segment: ActivityNotificationSegment) -> Bool {
        guard selectedSegment != segment else { return false }
        selectedSegment = segment
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        requestGeneration &+= 1
        return true
    }

    /// Toggles `unreadOnly` and invalidates any in-flight page load for the previous filter.
    @discardableResult
    mutating func setUnreadOnly(_ enabled: Bool) -> Bool {
        guard unreadOnly != enabled else { return false }
        unreadOnly = enabled
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        requestGeneration &+= 1
        return true
    }

    private mutating func invalidateGenerationAndResetLoading() {
        requestGeneration &+= 1
        isLoading = false
        isLoadingMore = false
    }

    /// Invalidates all currently in-flight loads so their delayed responses cannot overwrite state.
    mutating func invalidateInFlight() {
        invalidateGenerationAndResetLoading()
    }

    /// Immediately clears cached notifications, counters, and local block ID suppression memory
    /// while keeping `accountID` and filter choice, bumping `requestGeneration` so earlier
    /// in-flight responses cannot resurrect revoked previews and unblocked items can reappear on refresh.
    mutating func purgeCachedItemsAndInvalidate() {
        items = []
        unreadCount = 0
        countsByCategory = .zero
        nextCursor = nil
        hasMore = false
        errorMessage = nil
        locallyBlockedItemIds = []
        invalidateGenerationAndResetLoading()
    }

    /// Clears loading indicators on task cancellation ONLY if `accountID` and `generation`
    /// still match the cancelled request, preventing a stuck spinner without disturbing a newer load.
    mutating func cancelLoadingIfCurrent(
        isAppending: Bool,
        forAccountID expectedAccountID: UUID,
        generation expectedGeneration: UInt64
    ) {
        guard accountID == expectedAccountID, requestGeneration == expectedGeneration else {
            return
        }
        if isAppending {
            isLoadingMore = false
        } else {
            isLoading = false
        }
    }

    /// Marks the beginning of a load or pagination request for the active account.
    @discardableResult
    mutating func beginLoading(isAppending: Bool) -> Bool {
        guard accountID != nil else {
            isLoading = false
            isLoadingMore = false
            return false
        }
        if isAppending {
            guard !isLoading, !isLoadingMore, hasMore, nextCursor != nil else { return false }
            isLoadingMore = true
        } else {
            requestGeneration &+= 1
            isLoading = true
            isLoadingMore = false
        }
        errorMessage = nil
        return true
    }

    /// Commits a server page response only if `accountID` and `generation` still match.
    /// When `isBlocked` is supplied (or previously blocked IDs exist in this account session),
    /// locally blocked items are excluded atomically during page commit — including pruning
    /// earlier pages' items that became newly blocked while paginating.
    @discardableResult
    mutating func applyLoadedPage(
        _ response: ActivityNotificationsResponseDto,
        isAppending: Bool,
        usedLegacyFallback: Bool = false,
        forAccountID expectedAccountID: UUID? = nil,
        generation: UInt64? = nil,
        isBlocked: ((ActivityNotificationItemDto) -> Bool)? = nil
    ) -> Bool {
        guard let currentAccount = accountID else {
            isLoading = false
            isLoadingMore = false
            return false
        }
        if let expectedAccountID, expectedAccountID != currentAccount {
            return false
        }
        if let generation, generation != requestGeneration {
            return false
        }

        func isLocallySuppressed(_ item: ActivityNotificationItemDto) -> Bool {
            let normalizedId = item.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if locallyBlockedItemIds.contains(normalizedId) {
                return true
            }
            if let isBlocked, isBlocked(item) {
                return true
            }
            return false
        }

        var deductedBlockedUnreadIds = Set<String>()
        var deductedBlockedUnreadCategories: [ActivityNotificationCategory] = []

        if isAppending {
            var keptExisting: [ActivityNotificationItemDto] = []
            keptExisting.reserveCapacity(items.count)
            var newlySuppressed: [ActivityNotificationItemDto] = []
            for existing in items {
                if isLocallySuppressed(existing) {
                    newlySuppressed.append(existing)
                } else {
                    keptExisting.append(existing)
                }
            }
            items = keptExisting
            for suppressed in newlySuppressed {
                recordLocallyBlocked(suppressed)
            }

            var seenIds = Set(items.map { $0.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            for item in response.data {
                let normalizedId = item.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if isLocallySuppressed(item) {
                    recordLocallyBlocked(item)
                    if let isBlocked, isBlocked(item), !item.isRead, !normalizedId.isEmpty,
                       deductedBlockedUnreadIds.insert(normalizedId).inserted {
                        deductedBlockedUnreadCategories.append(item.category)
                    }
                    continue
                }
                if seenIds.insert(normalizedId).inserted {
                    items.append(item)
                }
            }
        } else {
            var seenIds = Set<String>()
            var deduplicated: [ActivityNotificationItemDto] = []
            deduplicated.reserveCapacity(response.data.count)
            for item in response.data {
                let normalizedId = item.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if isLocallySuppressed(item) {
                    recordLocallyBlocked(item)
                    if let isBlocked, isBlocked(item), !item.isRead, !normalizedId.isEmpty,
                       deductedBlockedUnreadIds.insert(normalizedId).inserted {
                        deductedBlockedUnreadCategories.append(item.category)
                    }
                    continue
                }
                if seenIds.insert(normalizedId).inserted {
                    deduplicated.append(item)
                }
            }
            items = deduplicated
        }

        applyAuthoritativeServerCounts(
            serverUnreadCount: response.unreadCount,
            serverCountsByCategory: response.countsByCategory,
            deductingBlockedUnreadInResponse: deductedBlockedUnreadCategories
        )
        let trimmedCursor = response.nextCursor?.trimmingCharacters(in: .whitespacesAndNewlines)
        nextCursor = (trimmedCursor?.isEmpty == false) ? trimmedCursor : nil
        hasMore = response.hasMore && nextCursor != nil
        isUsingLegacyFallback = usedLegacyFallback
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        hasLoadedOnce = true
        return true
    }

    /// Applies lightweight unread summary counts (e.g. for the home bell badge) without touching list items.
    @discardableResult
    mutating func applyUnreadSummary(
        _ summary: ActivityUnreadSummaryDto,
        usedLegacyFallback: Bool = false,
        forAccountID expectedAccountID: UUID? = nil,
        generation: UInt64? = nil
    ) -> Bool {
        guard let currentAccount = accountID else { return false }
        if let expectedAccountID, expectedAccountID != currentAccount {
            return false
        }
        if let generation, generation != requestGeneration {
            return false
        }
        applyAuthoritativeServerCounts(
            serverUnreadCount: summary.unreadCount,
            serverCountsByCategory: summary.countsByCategory
        )
        isUsingLegacyFallback = usedLegacyFallback
        return true
    }

    /// Records a network/server error without fabricating mock notifications.
    mutating func applyFailure(
        _ message: String,
        isAppending: Bool = false,
        forAccountID expectedAccountID: UUID? = nil,
        generation: UInt64? = nil
    ) {
        if let expectedAccountID, expectedAccountID != accountID {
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

    // MARK: - Local Read Marking & Server Reconciliation

    @discardableResult
    mutating func markReadLocally(notificationId: String, readAt: Date = Date()) -> Bool {
        markReadLocally(notificationIds: [notificationId], readAt: readAt) > 0
    }

    /// Marks specific locally cached notifications as read, decrementing `unreadCount` and
    /// corresponding `countsByCategory`. Returns the number of newly marked items.
    @discardableResult
    mutating func markReadLocally(notificationIds: [String], readAt: Date = Date()) -> Int {
        let targets = Set(
            notificationIds
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        guard !targets.isEmpty else { return 0 }

        var newlyReadCount = 0
        for index in items.indices {
            if targets.contains(items[index].id.lowercased()), !items[index].isRead {
                items[index].isRead = true
                items[index].readAt = readAt
                countsByCategory.decrement(category: items[index].category, by: 1)
                newlyReadCount += 1
            }
        }
        if newlyReadCount > 0 {
            unreadCount = max(0, unreadCount - newlyReadCount)
        }
        return newlyReadCount
    }

    /// Marks a specific category as read locally and clears that category's unread badge count.
    @discardableResult
    mutating func markReadLocally(category: ActivityNotificationCategory, readAt: Date = Date()) -> Int {
        if category == .all {
            return markAllReadLocally(readAt: readAt)
        }
        var newlyReadInItems = 0
        for index in items.indices {
            if items[index].category == category, !items[index].isRead {
                items[index].isRead = true
                items[index].readAt = readAt
                newlyReadInItems += 1
            }
        }
        let categoryUnreadBefore = countsByCategory[category]
        let decrement = max(newlyReadInItems, categoryUnreadBefore)
        if decrement > 0 {
            unreadCount = max(0, unreadCount - decrement)
        }
        countsByCategory.clear(category: category)
        return newlyReadInItems
    }

    /// Marks all locally cached items read and zeroes both `unreadCount` and `countsByCategory`.
    /// Returns the previous `unreadCount`.
    @discardableResult
    mutating func markAllReadLocally(readAt: Date = Date()) -> Int {
        let previousUnread = unreadCount
        for index in items.indices where !items[index].isRead {
            items[index].isRead = true
            items[index].readAt = readAt
        }
        unreadCount = 0
        countsByCategory = .zero
        return previousUnread
    }

    /// Reverts an optimistic local mark-read when the server request fails, restoring the item's
    /// unread badge and counts ONLY if account and generation still match.
    @discardableResult
    mutating func rollbackMarkReadLocally(
        notificationId: String,
        previousReadAt: Date? = nil,
        forAccountID expectedAccountID: UUID,
        generation expectedGeneration: UInt64
    ) -> Bool {
        guard accountID == expectedAccountID, requestGeneration == expectedGeneration else {
            return false
        }
        let target = notificationId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return false }
        guard let index = items.firstIndex(where: { $0.id.lowercased() == target }),
              items[index].isRead else {
            return false
        }
        items[index].isRead = false
        items[index].readAt = previousReadAt
        unreadCount += 1
        countsByCategory.increment(category: items[index].category, by: 1)
        return true
    }

    /// Atomically marks all locally cached items read and reconciles authoritative server counts
    /// ONLY when both `accountID` and `requestGeneration` match the values captured before the request.
    /// After committing, bumps `requestGeneration` and clears loading flags so any earlier in-flight
    /// GET carrying the old generation is rejected and cannot resurrect unread state.
    @discardableResult
    mutating func applyMarkAllReadIfCurrent(
        _ response: MarkNotificationsReadResponseDto,
        forAccountID expectedAccountID: UUID,
        generation expectedGeneration: UInt64,
        readAt: Date = Date()
    ) -> Bool {
        guard accountID == expectedAccountID, requestGeneration == expectedGeneration else {
            return false
        }
        for index in items.indices where !items[index].isRead {
            items[index].isRead = true
            items[index].readAt = readAt
        }
        applyAuthoritativeServerCounts(
            serverUnreadCount: response.unreadCount,
            serverCountsByCategory: response.countsByCategory
        )
        invalidateGenerationAndResetLoading()
        return true
    }

    /// Reconciles `unreadCount` and `countsByCategory` with the authoritative server mark-read response.
    @discardableResult
    mutating func reconcileMarkReadResponse(
        _ response: MarkNotificationsReadResponseDto,
        forAccountID expectedAccountID: UUID? = nil,
        generation: UInt64? = nil
    ) -> Bool {
        guard let currentAccount = accountID else { return false }
        if let expectedAccountID, expectedAccountID != currentAccount {
            return false
        }
        if let generation, generation != requestGeneration {
            return false
        }
        applyAuthoritativeServerCounts(
            serverUnreadCount: response.unreadCount,
            serverCountsByCategory: response.countsByCategory
        )
        return true
    }

    // MARK: - Bidirectional Block & Inaccessible Target Revocation

    private mutating func recordLocallyBlocked(_ item: ActivityNotificationItemDto) {
        let normalizedId = item.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedId.isEmpty else { return }
        locallyBlockedItemIds.insert(normalizedId)
    }

    /// Applies authoritative server unread counts. Only unread items that actually appeared in the
    /// current page's `response.data` and were filtered out by the caller's `isBlocked` predicate
    /// are deducted for that response; historical blocks are never subtracted across subsequent
    /// authoritative server responses.
    private mutating func applyAuthoritativeServerCounts(
        serverUnreadCount: Int,
        serverCountsByCategory: ActivityNotificationCountsDto,
        deductingBlockedUnreadInResponse blockedUnreadCategories: [ActivityNotificationCategory] = []
    ) {
        let clampedServerUnread = max(0, serverUnreadCount)
        if clampedServerUnread == 0 {
            unreadCount = 0
            countsByCategory = .zero
            return
        }

        guard !blockedUnreadCategories.isEmpty else {
            unreadCount = clampedServerUnread
            countsByCategory = serverCountsByCategory
            return
        }

        var adjustedCounts = serverCountsByCategory
        var blockedByCategory: [ActivityNotificationCategory: Int] = [:]
        for category in blockedUnreadCategories {
            blockedByCategory[category, default: 0] += 1
        }
        for (category, blockedCount) in blockedByCategory {
            adjustedCounts.decrement(category: category, by: blockedCount)
        }

        unreadCount = max(0, clampedServerUnread - blockedUnreadCategories.count)
        countsByCategory = adjustedCounts
    }

    /// Removes notifications matching a predicate (e.g. locally blocked actor or revoked target),
    /// synchronously deducting `unreadCount` and corresponding `countsByCategory`, bumps
    /// `requestGeneration` and clears loading flags when any item is removed so delayed responses
    /// cannot restore them or leave spinners stuck.
    @discardableResult
    mutating func removeItems(
        recordAsLocallyBlocked: Bool = true,
        where shouldRemove: (ActivityNotificationItemDto) -> Bool
    ) -> Int {
        var removedCount = 0
        var removedUnreadTotal = 0
        var removedByCategory: [ActivityNotificationCategory: Int] = [:]

        var keptItems: [ActivityNotificationItemDto] = []
        keptItems.reserveCapacity(items.count)
        var removedItems: [ActivityNotificationItemDto] = []
        for item in items {
            if shouldRemove(item) {
                removedItems.append(item)
            } else {
                keptItems.append(item)
            }
        }
        items = keptItems

        for item in removedItems {
            removedCount += 1
            if recordAsLocallyBlocked {
                recordLocallyBlocked(item)
            }
            if !item.isRead {
                removedUnreadTotal += 1
                removedByCategory[item.category, default: 0] += 1
            }
        }

        if removedCount > 0 {
            invalidateGenerationAndResetLoading()
        }
        if removedUnreadTotal > 0 {
            unreadCount = max(0, unreadCount - removedUnreadTotal)
            for (category, count) in removedByCategory {
                countsByCategory.decrement(category: category, by: count)
            }
        }
        return removedCount
    }

    /// Removes notifications referencing a deleted/private/blocked post and invalidates in-flight GETs.
    @discardableResult
    mutating func removeItems(forPostId postId: String) -> Int {
        invalidateGenerationAndResetLoading()
        let target = postId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return 0 }
        return removeItems(recordAsLocallyBlocked: false) { item in
            item.postId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target
        }
    }

    /// Removes notifications referencing an inaccessible pet and invalidates in-flight GETs.
    @discardableResult
    mutating func removeItems(forPetId petId: String) -> Int {
        invalidateGenerationAndResetLoading()
        let target = petId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return 0 }
        return removeItems(recordAsLocallyBlocked: false) { item in
            item.petId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target
        }
    }
}
