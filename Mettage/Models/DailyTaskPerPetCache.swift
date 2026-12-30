import Foundation

/// Pure-Swift per-(userId, petId) cache, monotonic request-generation race guard,
/// and local optimistic reducer for single-pet daily moments tasks.
struct DailyTaskPerPetCache: Equatable {
    struct ScopeKey: Hashable, Equatable {
        let userId: UUID
        let petId: UUID?

        init(userId: UUID, petId: UUID? = nil) {
            self.userId = userId
            self.petId = petId
        }
    }

    struct Entry: Equatable {
        let tasks: DailyTasksTodayDto
        let fetchedAt: Date
    }

    struct RequestToken: Equatable {
        let scope: ScopeKey
        let generation: UInt64
    }

    private var entries: [ScopeKey: Entry] = [:]
    private(set) var activeScope: ScopeKey?
    private(set) var requestGeneration: UInt64 = 0

    init() {}

    var cachedScopeCount: Int {
        entries.count
    }

    static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let components = gregorian.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func isEntryValid(
        _ entry: Entry,
        now: Date = Date(),
        calendar: Calendar = .current,
        ttl: TimeInterval = DailyTasksCacheTTL.ttl
    ) -> Bool {
        let elapsed = now.timeIntervalSince(entry.fetchedAt)
        guard elapsed >= 0, elapsed < ttl else {
            return false
        }
        guard calendar.isDate(entry.fetchedAt, inSameDayAs: now) else {
            return false
        }
        let expectedDateKey = dateKey(for: now, calendar: calendar)
        if !entry.tasks.dateKey.isEmpty, entry.tasks.dateKey != expectedDateKey {
            return false
        }
        return true
    }

    /// Switches active `(userId, petId)` scope.
    /// - Switching between pets under the same account keeps each pet's cached entry isolated
    ///   while bumping `requestGeneration` so late responses from the previous pet are rejected.
    /// - Switching accounts or signing out (`scope == nil`) clears previous account entries
    ///   so no cross-account residue can ever leak.
    @discardableResult
    mutating func activateScope(_ scope: ScopeKey?) -> UInt64 {
        guard activeScope != scope else {
            return requestGeneration
        }

        if let previousUserId = activeScope?.userId, previousUserId != scope?.userId {
            invalidate(userId: previousUserId)
        }
        if scope == nil {
            entries.removeAll()
        }

        activeScope = scope
        requestGeneration &+= 1
        return requestGeneration
    }

    /// Starts a tracked async request for `scope` and returns a monotonic token.
    mutating func beginRequest(for scope: ScopeKey) -> RequestToken {
        if let previousUserId = activeScope?.userId, previousUserId != scope.userId {
            invalidate(userId: previousUserId)
        }
        activeScope = scope
        requestGeneration &+= 1
        return RequestToken(scope: scope, generation: requestGeneration)
    }

    /// Returns `true` only when `token` still matches the active scope and latest generation.
    func isCurrent(_ token: RequestToken) -> Bool {
        activeScope == token.scope && requestGeneration == token.generation
    }

    /// Commits a remote response only if `token` is still current.
    /// Late responses for a previously viewed pet or previous account are rejected cleanly.
    @discardableResult
    mutating func commitResponse(
        _ tasks: DailyTasksTodayDto,
        for token: RequestToken,
        now: Date = Date()
    ) -> Bool {
        guard isCurrent(token) else {
            return false
        }
        entries[token.scope] = Entry(tasks: tasks, fetchedAt: now)
        return true
    }

    func cached(
        for scope: ScopeKey,
        now: Date = Date(),
        calendar: Calendar = .current,
        ttl: TimeInterval = DailyTasksCacheTTL.ttl
    ) -> DailyTasksTodayDto? {
        guard let entry = entries[scope] else {
            return nil
        }
        guard Self.isEntryValid(entry, now: now, calendar: calendar, ttl: ttl) else {
            return nil
        }
        return entry.tasks
    }

    mutating func cachedPruningExpired(
        for scope: ScopeKey,
        now: Date = Date(),
        calendar: Calendar = .current,
        ttl: TimeInterval = DailyTasksCacheTTL.ttl
    ) -> DailyTasksTodayDto? {
        guard let entry = entries[scope] else {
            return nil
        }
        guard Self.isEntryValid(entry, now: now, calendar: calendar, ttl: ttl) else {
            entries.removeValue(forKey: scope)
            return nil
        }
        return entry.tasks
    }

    mutating func store(_ tasks: DailyTasksTodayDto, for scope: ScopeKey, now: Date = Date()) {
        entries[scope] = Entry(tasks: tasks, fetchedAt: now)
    }

    mutating func invalidate(scope: ScopeKey) {
        entries.removeValue(forKey: scope)
    }

    mutating func invalidate(userId: UUID) {
        entries = entries.filter { $0.key.userId != userId }
    }

    mutating func clearAll() {
        entries.removeAll()
        activeScope = nil
        requestGeneration &+= 1
    }

    // MARK: - Local Optimistic Reducers (Per-Pet & Offline Safe)

    /// Marks `taskKey` completed locally.
    /// - Completing a `pending` or `skipped` task upgrades it to `completed` and awards its energy.
    /// - Completing an already `completed` task is idempotent and never double-awards energy.
    /// - Increments `totalCareDays` by 1 only when transitioning from 0 completed tasks today.
    static func applyLocalComplete(
        to tasks: DailyTasksTodayDto,
        taskKey: String,
        now: Date = Date()
    ) -> DailyTasksTodayDto {
        let normalizedKey = taskKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = tasks.items.first(where: { $0.taskKey == normalizedKey }),
              !target.completed else {
            return tasks
        }

        let hadAnyCompletedBefore = tasks.items.contains(where: \.completed)
        let updatedItems = tasks.items.map { item -> DailyTaskItemDto in
            guard item.taskKey == normalizedKey else { return item }
            return DailyTaskItemDto(
                taskKey: item.taskKey,
                energy: item.energy,
                status: "completed",
                completed: true,
                completedAt: now,
                skipped: false,
                skippedAt: nil
            )
        }

        return DailyTasksTodayDto(
            dateKey: tasks.dateKey,
            petId: tasks.petId,
            totalEnergy: tasks.totalEnergy + target.energy,
            totalCareDays: hadAnyCompletedBefore ? tasks.totalCareDays : tasks.totalCareDays + 1,
            title: tasks.title,
            nextTitleEnergy: tasks.nextTitleEnergy,
            items: updatedItems
        )
    }

    /// Marks `taskKey` skipped locally.
    /// - Skipping a `pending` task marks it `skipped` without awarding energy or care days.
    /// - Skipping an already `skipped` task is idempotent.
    /// - Skipping an already `completed` task NEVER downgrades completion or deducts energy.
    static func applyLocalSkip(
        to tasks: DailyTasksTodayDto,
        taskKey: String,
        now: Date = Date()
    ) -> DailyTasksTodayDto {
        let normalizedKey = taskKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = tasks.items.first(where: { $0.taskKey == normalizedKey }),
              !target.completed,
              !target.skipped else {
            return tasks
        }

        let updatedItems = tasks.items.map { item -> DailyTaskItemDto in
            guard item.taskKey == normalizedKey else { return item }
            return DailyTaskItemDto(
                taskKey: item.taskKey,
                energy: item.energy,
                status: "skipped",
                completed: false,
                completedAt: nil,
                skipped: true,
                skippedAt: now
            )
        }

        return DailyTasksTodayDto(
            dateKey: tasks.dateKey,
            petId: tasks.petId,
            totalEnergy: tasks.totalEnergy,
            totalCareDays: tasks.totalCareDays,
            title: tasks.title,
            nextTitleEnergy: tasks.nextTitleEnergy,
            items: updatedItems
        )
    }

    @discardableResult
    mutating func applyLocalComplete(
        taskKey: String,
        for scope: ScopeKey,
        fallback: DailyTasksTodayDto? = nil,
        now: Date = Date()
    ) -> DailyTasksTodayDto? {
        guard let base = entries[scope]?.tasks ?? fallback else {
            return nil
        }
        let updated = Self.applyLocalComplete(to: base, taskKey: taskKey, now: now)
        entries[scope] = Entry(tasks: updated, fetchedAt: now)
        return updated
    }

    @discardableResult
    mutating func applyLocalSkip(
        taskKey: String,
        for scope: ScopeKey,
        fallback: DailyTasksTodayDto? = nil,
        now: Date = Date()
    ) -> DailyTasksTodayDto? {
        guard let base = entries[scope]?.tasks ?? fallback else {
            return nil
        }
        let updated = Self.applyLocalSkip(to: base, taskKey: taskKey, now: now)
        entries[scope] = Entry(tasks: updated, fetchedAt: now)
        return updated
    }
}
