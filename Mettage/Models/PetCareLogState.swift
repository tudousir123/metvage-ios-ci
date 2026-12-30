import Foundation

// MARK: - Concurrency & Scope Tokens

/// Snapshot captured when launching a GET request for either care records or weight records.
struct PetCareScopeToken: Equatable, Sendable {
    let accountId: UUID?
    let petId: UUID?
    let generation: Int
    let sessionGeneration: UInt64
}

/// Snapshot captured when launching a write mutation (POST / PATCH / DELETE).
struct PetCareMutationScope: Equatable, Sendable {
    let accountId: UUID?
    let petId: UUID?
    let sessionGeneration: UInt64
    let scopeRevision: Int

    init(
        accountId: UUID?,
        petId: UUID?,
        sessionGeneration: UInt64,
        scopeRevision: Int = 0
    ) {
        self.accountId = accountId
        self.petId = petId
        self.sessionGeneration = sessionGeneration
        self.scopeRevision = scopeRevision
    }
}

/// Shared live `(accountId, petId)` reference box updated whenever the host view switches
/// accounts or pets, so editor sheets and async write closures validate against live scope
/// instead of a stale captured `pet.id`.
@MainActor
final class PetCareLiveScopeBox {
    private(set) var accountId: UUID?
    private(set) var petId: UUID?
    private(set) var scopeRevision: Int = 0
    private(set) var isActive: Bool = false

    init(accountId: UUID? = nil, petId: UUID? = nil) {
        self.accountId = accountId
        self.petId = petId
        self.isActive = (accountId != nil && petId != nil)
    }

    func update(accountId: UUID?, petId: UUID?) {
        let nextActive = (accountId != nil && petId != nil)
        let scopeChanged = (self.accountId != accountId || self.petId != petId)
        let reactivated = (!self.isActive && nextActive)
        self.accountId = accountId
        self.petId = petId
        self.isActive = nextActive
        if scopeChanged || reactivated {
            scopeRevision += 1
        }
    }

    func invalidate() {
        isActive = false
        scopeRevision += 1
    }

    func makeMutationScope(sessionGeneration: UInt64) -> PetCareMutationScope? {
        guard isActive, let accountId, let petId else {
            return nil
        }
        return PetCareMutationScope(
            accountId: accountId,
            petId: petId,
            sessionGeneration: sessionGeneration,
            scopeRevision: scopeRevision
        )
    }

    func matches(
        _ scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isActive,
              let currentAccountId = accountId,
              let currentPetId = petId else {
            return false
        }
        return scope.accountId == currentAccountId
            && scope.petId == currentPetId
            && scope.sessionGeneration == currentSessionGeneration
            && scope.scopeRevision == scopeRevision
    }

    func matches(
        _ token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isActive,
              let currentAccountId = accountId,
              let currentPetId = petId else {
            return false
        }
        return token.accountId == currentAccountId
            && token.petId == currentPetId
            && token.sessionGeneration == currentSessionGeneration
    }
}

// MARK: - Entry Access Gate Evaluator

/// Family co-edit membership status used to gate entry to the private pet care log.
enum PetCareFamilyAccessStatus: String, CaseIterable, Equatable, Hashable, Sendable {
    case unknown
    case activeMember
    case pendingInvite
    case revoked
    case blocked
    case none
}

/// Fail-closed entry gate evaluator for the private pet care log & weight curve.
/// Returns `true` ONLY when logged in with a valid `currentUserId` AND either the user
/// owns the pet or holds `.activeMember` family access.
enum PetCareEntryAccessEvaluator {
    static func canAccessCareLog(
        isLoggedIn: Bool,
        currentUserId: UUID?,
        petOwnerId: UUID,
        familyAccess: PetCareFamilyAccessStatus
    ) -> Bool {
        guard isLoggedIn, let currentUserId else {
            return false
        }
        return currentUserId == petOwnerId || familyAccess == .activeMember
    }
}

// MARK: - Weight Chart Projection Point

/// Normalized point projected for SwiftUI line/area chart rendering (ascending by `recordedAt`).
struct PetWeightChartPoint: Identifiable, Equatable, Sendable {
    let id: String
    let recordedAt: Date
    let weightKg: Double
    /// Normalized Y coordinate in `0.0...1.0`. Defaults to `0.5` when all points are equal
    /// or only one point exists so chart layout never divides by zero.
    let normalizedY: Double
    let note: String?
}

// MARK: - Pet Care Log & Weight State Machine

/// Pure-Swift account-and-pet-scoped state machine for the private pet care log and weight curve.
/// Guarantees:
/// 1. Switching account or pet immediately wipes all private care/weight caches and bumps both generations.
/// 2. Any HTTP 403 for the active `(accountId, petId)`—even from an older query generation—immediately
///    sets `accessDenied = true`, bumps both generations, and clears all private caches; late 403s from
///    other accounts or pets are ignored.
/// 3. Switching `selectedCategory` immediately bumps `careGeneration` and clears stale cursors.
/// 4. Successful writes bump the corresponding generation to reject stale in-flight GET responses
///    while updating lists, reminders, and summary statistics in place.
struct PetCareLogState: Equatable, Sendable {
    static let maxUpcomingReminders = 10

    private(set) var accountId: UUID? = nil
    private(set) var petId: UUID? = nil
    private(set) var careGeneration: Int = 0
    private(set) var weightGeneration: Int = 0

    private(set) var selectedCategory: PetCareCategoryFilter = .all
    private(set) var careRecords: [PetCareRecordDto] = []
    private(set) var upcomingReminders: [PetCareRecordDto] = []
    private(set) var careSummary: PetCareSummaryDto = .zero
    private(set) var careNextCursor: String? = nil
    private(set) var careHasMore: Bool = false
    var isLoadingCare: Bool = false
    var isLoadingMoreCare: Bool = false

    private(set) var weightRecords: [PetWeightRecordDto] = []
    private(set) var latestWeightKg: Double? = nil
    private(set) var previousWeightKg: Double? = nil
    private(set) var deltaKg: Double? = nil
    private(set) var minWeightKg: Double? = nil
    private(set) var maxWeightKg: Double? = nil
    private(set) var weightTotalCount: Int = 0
    private(set) var weightNextCursor: String? = nil
    private(set) var weightHasMore: Bool = false
    var isLoadingWeights: Bool = false
    var isLoadingMoreWeights: Bool = false

    private(set) var accessDenied: Bool = false
    var errorMessage: String? = nil

    private(set) var hasLoadedCare: Bool = false
    private(set) var hasLoadedWeights: Bool = false
    private(set) var pendingAuthoritativeCareRefresh: Bool = false
    private(set) var pendingAuthoritativeWeightRefresh: Bool = false

    init(accountId: UUID? = nil, petId: UUID? = nil) {
        self.accountId = accountId
        self.petId = petId
    }

    var canLoadMoreCare: Bool {
        accountId != nil
            && petId != nil
            && !accessDenied
            && careHasMore
            && careNextCursor != nil
            && !isLoadingCare
            && !isLoadingMoreCare
    }

    var canLoadMoreWeights: Bool {
        accountId != nil
            && petId != nil
            && !accessDenied
            && weightHasMore
            && weightNextCursor != nil
            && !isLoadingWeights
            && !isLoadingMoreWeights
    }

    // MARK: - Post-Mutation Authoritative Refresh Policy

    /// Returns `true` when the caller should follow an in-place care create/update/delete
    /// with an authoritative page-1 refresh (pending flag set, initial load incomplete,
    /// more pages exist, or reminders are at the 10-item cap).
    var needsCareRefreshAfterMutation: Bool {
        pendingAuthoritativeCareRefresh
            || !hasLoadedCare
            || isLoadingCare
            || careHasMore
            || upcomingReminders.count >= Self.maxUpcomingReminders
    }

    /// Returns `true` when a newly created weight record arrived while an authoritative refresh
    /// is pending or before the authoritative first page finished loading, so the caller should
    /// re-fetch page 1.
    var needsWeightRefreshAfterCreation: Bool {
        pendingAuthoritativeWeightRefresh || !hasLoadedWeights || isLoadingWeights
    }

    /// Returns `true` when deleting a weight record requires an authoritative page-1 refresh
    /// (pending flag set, initial load incomplete, additional pages exist, local list became
    /// empty, or the deleted value matched a global stat while off-page records exist).
    func needsWeightRefreshAfterDeletion(deletedRecord: PetWeightRecordDto?) -> Bool {
        if pendingAuthoritativeWeightRefresh || !hasLoadedWeights || isLoadingWeights || weightHasMore || weightRecords.isEmpty {
            return true
        }
        if let deletedRecord, weightTotalCount > weightRecords.count {
            let target = Self.roundTwoDecimals(deletedRecord.weightKg)
            let matchesMin = minWeightKg.map { abs($0 - target) <= 1e-6 } ?? false
            let matchesMax = maxWeightKg.map { abs($0 - target) <= 1e-6 } ?? false
            let matchesLatest = latestWeightKg.map { abs($0 - target) <= 1e-6 } ?? false
            if matchesMin || matchesMax || matchesLatest {
                return true
            }
        }
        return false
    }

    // MARK: - Error Classification Helpers

    /// HTTP 403 must always trigger immediate access-denied purge for the active scope,
    /// even when `Task.isCancelled` is `true` or the error came from an older query generation.
    static func isAccessDeniedError(_ error: Error) -> Bool {
        if case APIError.server(let status, _) = error {
            return status == 403
        }
        return false
    }

    /// HTTP 404 or 401 on private list endpoints must wipe private caches and bump both generations.
    static func isResourceUnavailableOrUnauthorizedError(_ error: Error) -> Bool {
        if case APIError.unauthorized = error {
            return true
        }
        if case APIError.server(let status, _) = error {
            return status == 401 || status == 404
        }
        return false
    }

    // MARK: - Scope & Access-Denied Guards

    /// Switches the active `(accountId, petId)` scope. Whenever either changes—or becomes `nil`—
    /// immediately clears every private care/weight record, reminder, cursor, and summary, bumps
    /// both generations, and resets loading/error/access flags.
    @discardableResult
    mutating func resetForScopeChange(accountId newAccountId: UUID?, petId newPetId: UUID?) -> Bool {
        if let newAccountId, let newPetId,
           newAccountId == accountId, newPetId == petId {
            return false
        }
        clearAllPrivateData()
        selectedCategory = .all
        accessDenied = false
        errorMessage = nil
        accountId = newAccountId
        petId = newPetId
        careGeneration += 1
        weightGeneration += 1
        return true
    }

    /// Captures a mutation scope snapshot for write calls (POST / PATCH / DELETE).
    func makeMutationScope(sessionGeneration: UInt64) -> PetCareMutationScope {
        PetCareMutationScope(
            accountId: accountId,
            petId: petId,
            sessionGeneration: sessionGeneration
        )
    }

    /// Handles HTTP 403 revocation for a given `(accountId, petId)`.
    /// Deliberately ignores `generation` when the scope matches the active `(accountId, petId)`
    /// so even a stale filter/pagination 403 revokes access and purges all private data immediately.
    /// Late 403s from a different account or pet are ignored.
    @discardableResult
    mutating func handleAccessDenied(
        forAccountId incomingAccountId: UUID?,
        petId incomingPetId: UUID?,
        errorMessage: String? = nil
    ) -> Bool {
        guard let currentAccountId = accountId,
              let currentPetId = petId,
              incomingAccountId == currentAccountId,
              incomingPetId == currentPetId else {
            return false
        }
        clearAllPrivateData()
        accessDenied = true
        self.errorMessage = errorMessage
        careGeneration += 1
        weightGeneration += 1
        return true
    }

    @discardableResult
    mutating func handleAccessDenied(
        for token: PetCareScopeToken,
        errorMessage: String? = nil
    ) -> Bool {
        handleAccessDenied(
            forAccountId: token.accountId,
            petId: token.petId,
            errorMessage: errorMessage
        )
    }

    @discardableResult
    mutating func handleAccessDenied(
        for scope: PetCareMutationScope,
        errorMessage: String? = nil
    ) -> Bool {
        handleAccessDenied(
            forAccountId: scope.accountId,
            petId: scope.petId,
            errorMessage: errorMessage
        )
    }

    /// Handles HTTP 404 (deleted/unavailable pet) or HTTP 401 (unauthorized session) on private
    /// endpoints for the active `(accountId, petId)`: immediately wipes all private care/weight
    /// caches and reminders, marks `accessDenied = true` so late in-flight write responses cannot
    /// re-populate private data in the same session, and bumps both generations.
    @discardableResult
    mutating func handleResourceUnavailableOrUnauthorized(
        forAccountId incomingAccountId: UUID?,
        petId incomingPetId: UUID?,
        errorMessage: String? = nil
    ) -> Bool {
        guard let currentAccountId = accountId,
              let currentPetId = petId,
              incomingAccountId == currentAccountId,
              incomingPetId == currentPetId else {
            return false
        }
        clearAllPrivateData()
        accessDenied = true
        self.errorMessage = errorMessage
        careGeneration += 1
        weightGeneration += 1
        return true
    }

    @discardableResult
    mutating func handleResourceUnavailableOrUnauthorized(
        for token: PetCareScopeToken,
        errorMessage: String? = nil
    ) -> Bool {
        handleResourceUnavailableOrUnauthorized(
            forAccountId: token.accountId,
            petId: token.petId,
            errorMessage: errorMessage
        )
    }

    @discardableResult
    mutating func handleResourceUnavailableOrUnauthorized(
        for scope: PetCareMutationScope,
        errorMessage: String? = nil
    ) -> Bool {
        handleResourceUnavailableOrUnauthorized(
            forAccountId: scope.accountId,
            petId: scope.petId,
            errorMessage: errorMessage
        )
    }

    private mutating func clearAllPrivateData() {
        careRecords = []
        upcomingReminders = []
        careSummary = .zero
        careNextCursor = nil
        careHasMore = false
        isLoadingCare = false
        isLoadingMoreCare = false
        hasLoadedCare = false
        pendingAuthoritativeCareRefresh = false

        weightRecords = []
        latestWeightKg = nil
        previousWeightKg = nil
        deltaKg = nil
        minWeightKg = nil
        maxWeightKg = nil
        weightTotalCount = 0
        weightNextCursor = nil
        weightHasMore = false
        isLoadingWeights = false
        isLoadingMoreWeights = false
        hasLoadedWeights = false
        pendingAuthoritativeWeightRefresh = false
    }

    // MARK: - Care Log Category, Loading & Pagination

    /// Switches category filter, bumps `careGeneration`, clears stale cursor/pagination state
    /// to prevent cross-category page contamination, resets `hasLoadedCare`, and clears cached list rows.
    @discardableResult
    mutating func selectCategory(_ category: PetCareCategoryFilter) -> Bool {
        guard selectedCategory != category else { return false }
        selectedCategory = category
        careGeneration += 1
        careNextCursor = nil
        careHasMore = false
        isLoadingCare = false
        isLoadingMoreCare = false
        hasLoadedCare = false
        errorMessage = nil
        careRecords = []
        return true
    }

    /// Starts a care-records fetch or pagination load and returns the scope token to pass on completion.
    mutating func beginLoadingCare(
        isAppending: Bool,
        sessionGeneration: UInt64
    ) -> PetCareScopeToken? {
        guard accountId != nil, petId != nil, !accessDenied else {
            isLoadingCare = false
            isLoadingMoreCare = false
            return nil
        }
        if isAppending {
            guard !isLoadingCare, !isLoadingMoreCare, careHasMore, careNextCursor != nil else {
                return nil
            }
            isLoadingMoreCare = true
        } else {
            careGeneration += 1
            isLoadingCare = true
            isLoadingMoreCare = false
        }
        errorMessage = nil
        return PetCareScopeToken(
            accountId: accountId,
            petId: petId,
            generation: careGeneration,
            sessionGeneration: sessionGeneration
        )
    }

    @discardableResult
    mutating func applyCareRecordsResponse(
        _ response: PetCareRecordsResponseDto,
        isAppending: Bool,
        token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentCareToken(token, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }

        if isAppending {
            var seenIds = Set(careRecords.map { Self.normalizedId($0.id) })
            for item in response.data {
                let key = Self.normalizedId(item.id)
                if seenIds.insert(key).inserted {
                    careRecords.append(item)
                }
            }
        } else {
            var seenIds = Set<String>()
            var deduped: [PetCareRecordDto] = []
            deduped.reserveCapacity(response.data.count)
            for item in response.data {
                let key = Self.normalizedId(item.id)
                if seenIds.insert(key).inserted {
                    deduped.append(item)
                }
            }
            careRecords = deduped
        }

        upcomingReminders = Self.sortReminders(response.upcomingReminders)
        careSummary = response.summary
        careNextCursor = response.nextCursor
        careHasMore = response.hasMore && response.nextCursor != nil
        isLoadingCare = false
        isLoadingMoreCare = false
        errorMessage = nil
        hasLoadedCare = true
        if !isAppending {
            pendingAuthoritativeCareRefresh = false
        }
        return true
    }

    mutating func applyCareFailure(
        _ message: String,
        isAppending: Bool,
        token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) {
        guard isCurrentCareToken(token, currentSessionGeneration: currentSessionGeneration) else {
            return
        }
        if isAppending {
            isLoadingMoreCare = false
        } else {
            isLoadingCare = false
        }
        errorMessage = message
    }

    mutating func cancelCareLoadingIfCurrent(
        isAppending: Bool,
        token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) {
        guard isCurrentCareToken(token, currentSessionGeneration: currentSessionGeneration) else {
            return
        }
        if isAppending {
            isLoadingMoreCare = false
        } else {
            isLoadingCare = false
        }
    }

    // MARK: - Care Log Write Mutations (Create / Update / Delete)

    /// Applies a newly created care record in place and bumps `careGeneration` so any earlier
    /// in-flight GET response cannot roll back the newly created record.
    @discardableResult
    mutating func applyCreatedCareRecord(
        _ record: PetCareRecordDto,
        scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentMutationScope(scope, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }
        let shouldFlagRefreshBefore = !hasLoadedCare
            || isLoadingCare
            || careHasMore
            || upcomingReminders.count >= Self.maxUpcomingReminders

        careGeneration += 1
        isLoadingCare = false
        isLoadingMoreCare = false
        errorMessage = nil

        let targetId = Self.normalizedId(record.id)
        let alreadyInList = careRecords.contains { Self.normalizedId($0.id) == targetId }
        let alreadyInReminders = upcomingReminders.contains { Self.normalizedId($0.id) == targetId }
        let isNewRecord = !alreadyInList && !alreadyInReminders

        if selectedCategory.matches(record) {
            var updatedList = careRecords.filter { Self.normalizedId($0.id) != targetId }
            updatedList.append(record)
            careRecords = Self.sortCareRecords(updatedList)
        }

        if isNewRecord {
            careSummary.total += 1
            applySummaryDelta(oldStatus: nil, newStatus: record.dueStatus)
        }
        upsertReminder(record)

        if shouldFlagRefreshBefore
            || upcomingReminders.count >= Self.maxUpcomingReminders
            || (careRecords.isEmpty && careHasMore) {
            pendingAuthoritativeCareRefresh = true
        }
        return true
    }

    /// Applies an updated care record in place, reconciling summary counts & upcoming reminders,
    /// and bumps `careGeneration` to block late stale GET responses.
    @discardableResult
    mutating func applyUpdatedCareRecord(
        _ updated: PetCareRecordDto,
        scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentMutationScope(scope, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }
        let shouldFlagRefreshBefore = !hasLoadedCare
            || isLoadingCare
            || careHasMore
            || upcomingReminders.count >= Self.maxUpcomingReminders

        careGeneration += 1
        isLoadingCare = false
        isLoadingMoreCare = false
        errorMessage = nil

        let targetId = Self.normalizedId(updated.id)
        let previousRecord = careRecords.first { Self.normalizedId($0.id) == targetId }
            ?? upcomingReminders.first { Self.normalizedId($0.id) == targetId }

        var nextRecords = careRecords.filter { Self.normalizedId($0.id) != targetId }
        if selectedCategory.matches(updated) {
            nextRecords.append(updated)
            careRecords = Self.sortCareRecords(nextRecords)
        } else {
            careRecords = nextRecords
        }

        if let previousRecord {
            applySummaryDelta(oldStatus: previousRecord.dueStatus, newStatus: updated.dueStatus)
        }
        upsertReminder(updated)

        if shouldFlagRefreshBefore
            || upcomingReminders.count >= Self.maxUpcomingReminders
            || (careRecords.isEmpty && careHasMore) {
            pendingAuthoritativeCareRefresh = true
        }
        return true
    }

    /// Removes a deleted care record in place, updates summary & reminders, and bumps `careGeneration`.
    @discardableResult
    mutating func applyDeletedCareRecord(
        id recordId: String,
        scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentMutationScope(scope, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }
        let targetId = Self.normalizedId(recordId)
        guard !targetId.isEmpty else { return false }

        let shouldFlagRefreshBefore = !hasLoadedCare
            || isLoadingCare
            || careHasMore
            || upcomingReminders.count >= Self.maxUpcomingReminders

        careGeneration += 1
        isLoadingCare = false
        isLoadingMoreCare = false
        errorMessage = nil

        let existing = careRecords.first { Self.normalizedId($0.id) == targetId }
            ?? upcomingReminders.first { Self.normalizedId($0.id) == targetId }

        careRecords = careRecords.filter { Self.normalizedId($0.id) != targetId }
        upcomingReminders = upcomingReminders.filter { Self.normalizedId($0.id) != targetId }

        careSummary.total = max(0, careSummary.total - 1)
        if let existing {
            applySummaryDelta(oldStatus: existing.dueStatus, newStatus: nil)
        }

        if shouldFlagRefreshBefore
            || upcomingReminders.count >= Self.maxUpcomingReminders
            || (careRecords.isEmpty && careHasMore) {
            pendingAuthoritativeCareRefresh = true
        }
        return true
    }

    // MARK: - Weight Records Loading, Pagination & Mutations

    mutating func beginLoadingWeights(
        isAppending: Bool,
        sessionGeneration: UInt64
    ) -> PetCareScopeToken? {
        guard accountId != nil, petId != nil, !accessDenied else {
            isLoadingWeights = false
            isLoadingMoreWeights = false
            return nil
        }
        if isAppending {
            guard !isLoadingWeights, !isLoadingMoreWeights, weightHasMore, weightNextCursor != nil else {
                return nil
            }
            isLoadingMoreWeights = true
        } else {
            weightGeneration += 1
            isLoadingWeights = true
            isLoadingMoreWeights = false
        }
        errorMessage = nil
        return PetCareScopeToken(
            accountId: accountId,
            petId: petId,
            generation: weightGeneration,
            sessionGeneration: sessionGeneration
        )
    }

    @discardableResult
    mutating func applyWeightRecordsResponse(
        _ response: PetWeightRecordsResponseDto,
        isAppending: Bool,
        token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentWeightToken(token, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }

        if isAppending {
            var seenIds = Set(weightRecords.map { Self.normalizedId($0.id) })
            var merged = weightRecords
            for item in response.data {
                let key = Self.normalizedId(item.id)
                if seenIds.insert(key).inserted {
                    merged.append(item)
                }
            }
            weightRecords = Self.sortWeightRecordsDescending(merged)
        } else {
            var seenIds = Set<String>()
            var deduped: [PetWeightRecordDto] = []
            deduped.reserveCapacity(response.data.count)
            for item in response.data {
                let key = Self.normalizedId(item.id)
                if seenIds.insert(key).inserted {
                    deduped.append(item)
                }
            }
            weightRecords = Self.sortWeightRecordsDescending(deduped)
        }

        latestWeightKg = response.latestWeightKg
        previousWeightKg = response.previousWeightKg
        deltaKg = response.deltaKg
        minWeightKg = response.minWeightKg
        maxWeightKg = response.maxWeightKg
        weightTotalCount = max(0, response.totalCount)
        weightNextCursor = response.nextCursor
        weightHasMore = response.hasMore && response.nextCursor != nil
        isLoadingWeights = false
        isLoadingMoreWeights = false
        errorMessage = nil
        hasLoadedWeights = true
        if !isAppending {
            pendingAuthoritativeWeightRefresh = false
        }
        return true
    }

    mutating func applyWeightFailure(
        _ message: String,
        isAppending: Bool,
        token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) {
        guard isCurrentWeightToken(token, currentSessionGeneration: currentSessionGeneration) else {
            return
        }
        if isAppending {
            isLoadingMoreWeights = false
        } else {
            isLoadingWeights = false
        }
        errorMessage = message
    }

    mutating func cancelWeightLoadingIfCurrent(
        isAppending: Bool,
        token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) {
        guard isCurrentWeightToken(token, currentSessionGeneration: currentSessionGeneration) else {
            return
        }
        if isAppending {
            isLoadingMoreWeights = false
        } else {
            isLoadingWeights = false
        }
    }

    /// Inserts a newly recorded weight in place, updates summary stats (`latest/previous/delta/min/max`),
    /// and bumps `weightGeneration` so stale in-flight GETs cannot overwrite it.
    @discardableResult
    mutating func applyCreatedWeightRecord(
        _ record: PetWeightRecordDto,
        scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentMutationScope(scope, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }
        if !hasLoadedWeights || isLoadingWeights {
            pendingAuthoritativeWeightRefresh = true
        }
        weightGeneration += 1
        isLoadingWeights = false
        isLoadingMoreWeights = false
        errorMessage = nil

        let targetId = Self.normalizedId(record.id)
        let alreadyExists = weightRecords.contains { Self.normalizedId($0.id) == targetId }
        var nextRecords = weightRecords.filter { Self.normalizedId($0.id) != targetId }
        nextRecords.append(record)
        weightRecords = Self.sortWeightRecordsDescending(nextRecords)

        if !alreadyExists {
            weightTotalCount = max(weightRecords.count, weightTotalCount + 1)
        } else {
            weightTotalCount = max(weightRecords.count, weightTotalCount)
        }

        recomputeWeightStatsAfterCreate(newWeightKg: record.weightKg)
        return true
    }

    /// Removes a deleted weight record in place, updates summary stats, and bumps `weightGeneration`.
    @discardableResult
    mutating func applyDeletedWeightRecord(
        id recordId: String,
        scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard isCurrentMutationScope(scope, currentSessionGeneration: currentSessionGeneration) else {
            return false
        }
        let targetId = Self.normalizedId(recordId)
        guard !targetId.isEmpty else { return false }

        let removed = weightRecords.first { Self.normalizedId($0.id) == targetId }
        let remainingCount = removed == nil ? weightRecords.count : max(0, weightRecords.count - 1)
        let hasOffPageRecords = weightHasMore || weightTotalCount > weightRecords.count
        let remainingIsEmptyWithMore = remainingCount == 0 && hasOffPageRecords
        let deletedMatchesMinMaxOrLatestWhenHasMore: Bool
        if let removed, hasOffPageRecords {
            let target = Self.roundTwoDecimals(removed.weightKg)
            let matchesMin = minWeightKg.map { abs($0 - target) <= 1e-6 } ?? false
            let matchesMax = maxWeightKg.map { abs($0 - target) <= 1e-6 } ?? false
            let matchesLatest = latestWeightKg.map { abs($0 - target) <= 1e-6 } ?? false
            deletedMatchesMinMaxOrLatestWhenHasMore = matchesMin || matchesMax || matchesLatest
        } else {
            deletedMatchesMinMaxOrLatestWhenHasMore = false
        }
        let shouldFlagRefreshBefore = !hasLoadedWeights
            || isLoadingWeights
            || weightHasMore
            || remainingIsEmptyWithMore
            || deletedMatchesMinMaxOrLatestWhenHasMore

        weightGeneration += 1
        isLoadingWeights = false
        isLoadingMoreWeights = false
        errorMessage = nil

        weightRecords = weightRecords.filter { Self.normalizedId($0.id) != targetId }

        if weightHasMore {
            weightTotalCount = max(weightRecords.count, weightTotalCount - 1)
        } else {
            weightTotalCount = weightRecords.count
        }
        recomputeWeightStatsAfterDelete(removedWeightKg: removed?.weightKg)

        if shouldFlagRefreshBefore {
            pendingAuthoritativeWeightRefresh = true
        }
        return true
    }

    // MARK: - Weight Trend Chart Projection

    /// Projects the most recent `limit` valid weight records into ascending chronological order
    /// (`recordedAtMicros ASC`) with normalized Y coordinates in `0.0...1.0`.
    /// Defensively drops abnormal server weights (`!isFinite || < 0.05 || > 150.0`) before scaling.
    /// Single-point and all-equal-weight datasets normalize cleanly to `0.5` without dividing by zero.
    func weightChartPoints(limit: Int = 12) -> [PetWeightChartPoint] {
        guard limit > 0, !weightRecords.isEmpty else { return [] }
        let validRecords = weightRecords.filter { record in
            record.weightKg.isFinite
                && record.weightKg >= PetWeightFormDraft.minWeightKg
                && record.weightKg <= PetWeightFormDraft.maxWeightKg
        }
        guard !validRecords.isEmpty else { return [] }

        let recentDescending = Self.sortWeightRecordsDescending(validRecords).prefix(limit)
        let chronological = Array(recentDescending.reversed())

        let weights = chronological.map(\.weightKg)
        guard let minVal = weights.min(), let maxVal = weights.max() else {
            return []
        }
        let span = maxVal - minVal
        let hasSpread = span > 1e-9

        return chronological.map { record in
            let y: Double
            if !hasSpread {
                y = 0.5
            } else {
                let rawY = (record.weightKg - minVal) / span
                y = min(1.0, max(0.0, rawY))
            }
            return PetWeightChartPoint(
                id: record.id,
                recordedAt: record.recordedAt,
                weightKg: record.weightKg,
                normalizedY: y,
                note: record.note
            )
        }
    }

    // MARK: - Permission Helper

    /// Contract §1 edit/delete permission check:
    /// Pet owner OR the active family member who originally created the record.
    static func canModifyOrDelete(
        createdByUserId: Int,
        currentUserId: UUID?,
        isPetOwner: Bool
    ) -> Bool {
        if isPetOwner {
            return true
        }
        guard let currentUserId, createdByUserId > 0 else {
            return false
        }
        return RemoteIDMapper.userUUID(from: createdByUserId) == currentUserId
    }

    func canModifyOrDelete(
        createdByUserId: Int,
        isPetOwner: Bool
    ) -> Bool {
        Self.canModifyOrDelete(
            createdByUserId: createdByUserId,
            currentUserId: accountId,
            isPetOwner: isPetOwner
        )
    }

    // MARK: - Private Helpers

    private func isCurrentCareToken(
        _ token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard let currentAccountId = accountId,
              let currentPetId = petId,
              !accessDenied else {
            return false
        }
        return token.accountId == currentAccountId
            && token.petId == currentPetId
            && token.generation == careGeneration
            && token.sessionGeneration == currentSessionGeneration
    }

    private func isCurrentWeightToken(
        _ token: PetCareScopeToken,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard let currentAccountId = accountId,
              let currentPetId = petId,
              !accessDenied else {
            return false
        }
        return token.accountId == currentAccountId
            && token.petId == currentPetId
            && token.generation == weightGeneration
            && token.sessionGeneration == currentSessionGeneration
    }

    private func isCurrentMutationScope(
        _ scope: PetCareMutationScope,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard let currentAccountId = accountId,
              let currentPetId = petId,
              !accessDenied else {
            return false
        }
        return scope.accountId == currentAccountId
            && scope.petId == currentPetId
            && scope.sessionGeneration == currentSessionGeneration
    }

    private mutating func applySummaryDelta(
        oldStatus: PetCareDueStatus?,
        newStatus: PetCareDueStatus?
    ) {
        if oldStatus == .overdue {
            careSummary.overdueCount = max(0, careSummary.overdueCount - 1)
        } else if oldStatus == .dueSoon {
            careSummary.dueSoonCount = max(0, careSummary.dueSoonCount - 1)
        }

        if newStatus == .overdue {
            careSummary.overdueCount += 1
        } else if newStatus == .dueSoon {
            careSummary.dueSoonCount += 1
        }
    }

    private mutating func upsertReminder(_ record: PetCareRecordDto) {
        let targetId = Self.normalizedId(record.id)
        var filtered = upcomingReminders.filter { Self.normalizedId($0.id) != targetId }
        if record.nextDueAt != nil && record.dueStatus.isReminderUrgent {
            filtered.append(record)
        }
        upcomingReminders = Self.sortReminders(filtered)
    }

    private mutating func recomputeWeightStatsAfterCreate(newWeightKg: Double) {
        guard !weightRecords.isEmpty else {
            latestWeightKg = nil
            previousWeightKg = nil
            deltaKg = nil
            minWeightKg = nil
            maxWeightKg = nil
            return
        }

        let latest = weightRecords[0].weightKg
        let previous: Double? = weightRecords.count >= 2 ? weightRecords[1].weightKg : nil
        latestWeightKg = Self.roundTwoDecimals(latest)
        previousWeightKg = previous.map(Self.roundTwoDecimals)
        deltaKg = previous.map { Self.roundTwoDecimals(latest - $0) }

        if weightHasMore {
            minWeightKg = minWeightKg.map { min($0, newWeightKg) } ?? weightRecords.map(\.weightKg).min()
            maxWeightKg = maxWeightKg.map { max($0, newWeightKg) } ?? weightRecords.map(\.weightKg).max()
        } else {
            let weights = weightRecords.map(\.weightKg)
            minWeightKg = weights.min().map(Self.roundTwoDecimals)
            maxWeightKg = weights.max().map(Self.roundTwoDecimals)
        }
    }

    private mutating func recomputeWeightStatsAfterDelete(removedWeightKg: Double?) {
        guard !weightRecords.isEmpty else {
            latestWeightKg = nil
            previousWeightKg = nil
            deltaKg = nil
            minWeightKg = nil
            maxWeightKg = nil
            return
        }

        let latest = weightRecords[0].weightKg
        let previous: Double? = weightRecords.count >= 2 ? weightRecords[1].weightKg : nil
        latestWeightKg = Self.roundTwoDecimals(latest)
        previousWeightKg = previous.map(Self.roundTwoDecimals)
        deltaKg = previous.map { Self.roundTwoDecimals(latest - $0) }

        let loadedWeights = weightRecords.map(\.weightKg)
        let loadedMin = loadedWeights.min().map(Self.roundTwoDecimals)
        let loadedMax = loadedWeights.max().map(Self.roundTwoDecimals)

        if weightHasMore {
            if let existingMin = minWeightKg, let removedWeightKg,
               abs(existingMin - removedWeightKg) > 1e-6, let loadedMin {
                minWeightKg = min(existingMin, loadedMin)
            } else {
                minWeightKg = loadedMin
            }
            if let existingMax = maxWeightKg, let removedWeightKg,
               abs(existingMax - removedWeightKg) > 1e-6, let loadedMax {
                maxWeightKg = max(existingMax, loadedMax)
            } else {
                maxWeightKg = loadedMax
            }
        } else {
            minWeightKg = loadedMin
            maxWeightKg = loadedMax
        }
    }

    private static func normalizedId(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func roundTwoDecimals(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }

    private static func sortCareRecords(_ records: [PetCareRecordDto]) -> [PetCareRecordDto] {
        records.sorted { lhs, rhs in
            if lhs.performedAtMicros != rhs.performedAtMicros {
                return lhs.performedAtMicros > rhs.performedAtMicros
            }
            if lhs.createdAtMicros != rhs.createdAtMicros {
                return lhs.createdAtMicros > rhs.createdAtMicros
            }
            return lhs.id.lowercased() > rhs.id.lowercased()
        }
    }

    private static func sortReminders(_ records: [PetCareRecordDto]) -> [PetCareRecordDto] {
        let sorted = records
            .filter { $0.nextDueAt != nil && $0.dueStatus.isReminderUrgent }
            .sorted { lhs, rhs in
                let lhsDue = lhs.nextDueAtMicros ?? Int64.max
                let rhsDue = rhs.nextDueAtMicros ?? Int64.max
                if lhsDue != rhsDue {
                    return lhsDue < rhsDue
                }
                return lhs.id.lowercased() < rhs.id.lowercased()
            }
        if sorted.count > maxUpcomingReminders {
            return Array(sorted.prefix(maxUpcomingReminders))
        }
        return sorted
    }

    private static func sortWeightRecordsDescending(_ records: [PetWeightRecordDto]) -> [PetWeightRecordDto] {
        records.sorted { lhs, rhs in
            if lhs.recordedAtMicros != rhs.recordedAtMicros {
                return lhs.recordedAtMicros > rhs.recordedAtMicros
            }
            if lhs.createdAtMicros != rhs.createdAtMicros {
                return lhs.createdAtMicros > rhs.createdAtMicros
            }
            return lhs.id.lowercased() > rhs.id.lowercased()
        }
    }
}
