import Foundation

/// Pure-Swift throwback selector for a single pet's personal timeline.
/// Picks at most one authentic historical memory (strictly older than today)
/// while enforcing owner/pet privacy isolation and preserving original visibility.
enum GrowthThrowbackPicker {
    struct ScopeKey: Hashable, Equatable, Codable {
        let ownerUserId: UUID
        let petId: UUID
    }

    struct Candidate: Equatable {
        let id: UUID
        let authorUserId: UUID
        let linkedPetIds: [UUID]
        let visibilityRawValue: String
        let createdAt: Date
        let content: String
        let photoCount: Int
    }

    enum Reason: Equatable {
        case sameDayYearsAgo(Int)
        case monthsAgo(Int)
        case earlierMemory(Int)
    }

    struct Selection: Equatable {
        let postId: UUID
        let visibilityRawValue: String
        let createdAt: Date
        let content: String
        let photoCount: Int
        let reason: Reason
        let daysAgo: Int
    }

    enum Outcome: Equatable {
        case selected(Selection)
        case skippedToday
        case empty
    }

    private struct Eligible {
        let candidate: Candidate
        let dayStart: Date
        let year: Int
        let month: Int
        let day: Int
        let daysAgo: Int
    }

    static let minimumEarlierMemoryDays: Int = 7

    static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let comps = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            comps.year ?? 0,
            comps.month ?? 0,
            comps.day ?? 0
        )
    }

    static func pick(
        from candidates: [Candidate],
        ownerUserId: UUID,
        petId: UUID,
        now: Date = Date(),
        calendar: Calendar = .current,
        skippedDateKeysByScope: [ScopeKey: Set<String>] = [:],
        excludedPostIdsByScope: [ScopeKey: Set<UUID>] = [:]
    ) -> Selection? {
        switch evaluate(
            from: candidates,
            ownerUserId: ownerUserId,
            petId: petId,
            now: now,
            calendar: calendar,
            skippedDateKeysByScope: skippedDateKeysByScope,
            excludedPostIdsByScope: excludedPostIdsByScope
        ) {
        case .selected(let selection):
            return selection
        case .skippedToday, .empty:
            return nil
        }
    }

    static func evaluate(
        from candidates: [Candidate],
        ownerUserId: UUID,
        petId: UUID,
        now: Date = Date(),
        calendar: Calendar = .current,
        skippedDateKeysByScope: [ScopeKey: Set<String>] = [:],
        excludedPostIdsByScope: [ScopeKey: Set<UUID>] = [:]
    ) -> Outcome {
        let scope = ScopeKey(ownerUserId: ownerUserId, petId: petId)
        let todayKey = dateKey(for: now, calendar: calendar)

        if skippedDateKeysByScope[scope]?.contains(todayKey) == true {
            return .skippedToday
        }

        let excludedIds = excludedPostIdsByScope[scope] ?? []
        let todayStart = calendar.startOfDay(for: now)
        let todayComps = calendar.dateComponents([.year, .month, .day], from: todayStart)
        guard let todayYear = todayComps.year,
              let todayMonth = todayComps.month,
              let todayDay = todayComps.day else {
            return .empty
        }

        var sameDayYearsMatches: [(Eligible, Int)] = []
        var monthsAgoMatches: [(Eligible, Int)] = []
        var earlierMatches: [Eligible] = []

        for candidate in candidates {
            // Strict privacy & scope isolation: owner-only & current-pet-only.
            guard candidate.authorUserId == ownerUserId,
                  candidate.linkedPetIds.contains(petId),
                  !excludedIds.contains(candidate.id) else {
                continue
            }

            let candidateStart = calendar.startOfDay(for: candidate.createdAt)
            // Must be strictly older than today (never surface today's or future posts).
            guard candidateStart < todayStart else { continue }
            guard let daysAgo = calendar.dateComponents([.day], from: candidateStart, to: todayStart).day,
                  daysAgo >= 1 else {
                continue
            }

            let comps = calendar.dateComponents([.year, .month, .day], from: candidateStart)
            guard let year = comps.year, let month = comps.month, let day = comps.day else {
                continue
            }

            let eligible = Eligible(
                candidate: candidate,
                dayStart: candidateStart,
                year: year,
                month: month,
                day: day,
                daysAgo: daysAgo
            )

            let yearsDiff = todayYear - year
            if yearsDiff >= 1, month == todayMonth, day == todayDay {
                sameDayYearsMatches.append((eligible, yearsDiff))
                continue
            }

            let monthsDiff = (todayYear - year) * 12 + (todayMonth - month)
            if (1...11).contains(monthsDiff), day == todayDay {
                monthsAgoMatches.append((eligible, monthsDiff))
                continue
            }

            if daysAgo >= minimumEarlierMemoryDays {
                earlierMatches.append(eligible)
            }
        }

        // Priority 1: Same month & day in previous years.
        if !sameDayYearsMatches.isEmpty {
            let sorted = sameDayYearsMatches.sorted { lhs, rhs in
                let lhsHasPhoto = lhs.0.candidate.photoCount > 0
                let rhsHasPhoto = rhs.0.candidate.photoCount > 0
                if lhsHasPhoto != rhsHasPhoto { return lhsHasPhoto }
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 } // Prefer 1 year ago over older ties
                if lhs.0.candidate.createdAt != rhs.0.candidate.createdAt {
                    return lhs.0.candidate.createdAt > rhs.0.candidate.createdAt
                }
                return lhs.0.candidate.id.uuidString < rhs.0.candidate.id.uuidString
            }
            let picked = sorted[0]
            return .selected(makeSelection(picked.0, reason: .sameDayYearsAgo(picked.1)))
        }

        // Priority 2: Full-month milestones (e.g. 1 / 3 / 6 months ago on the same day).
        if !monthsAgoMatches.isEmpty {
            let preferredMilestones: Set<Int> = [1, 3, 6]
            let sorted = monthsAgoMatches.sorted { lhs, rhs in
                let lhsHasPhoto = lhs.0.candidate.photoCount > 0
                let rhsHasPhoto = rhs.0.candidate.photoCount > 0
                if lhsHasPhoto != rhsHasPhoto { return lhsHasPhoto }
                let lhsPreferred = preferredMilestones.contains(lhs.1)
                let rhsPreferred = preferredMilestones.contains(rhs.1)
                if lhsPreferred != rhsPreferred { return lhsPreferred }
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                if lhs.0.candidate.createdAt != rhs.0.candidate.createdAt {
                    return lhs.0.candidate.createdAt > rhs.0.candidate.createdAt
                }
                return lhs.0.candidate.id.uuidString < rhs.0.candidate.id.uuidString
            }
            let picked = sorted[0]
            return .selected(makeSelection(picked.0, reason: .monthsAgo(picked.1)))
        }

        // Priority 3: Authentic earlier memories (>= 7 days ago), preferring photo posts,
        // selected deterministically by date so same-day refreshes never flicker.
        if !earlierMatches.isEmpty {
            let photoPool = earlierMatches.filter { $0.candidate.photoCount > 0 }
            let pool = (photoPool.isEmpty ? earlierMatches : photoPool).sorted { lhs, rhs in
                if lhs.candidate.createdAt != rhs.candidate.createdAt {
                    return lhs.candidate.createdAt < rhs.candidate.createdAt
                }
                return lhs.candidate.id.uuidString < rhs.candidate.id.uuidString
            }
            let seed = "\(ownerUserId.uuidString)|\(petId.uuidString)|\(todayKey)"
            let index = Int(stableHash64(seed) % UInt64(pool.count))
            let picked = pool[index]
            return .selected(makeSelection(picked, reason: .earlierMemory(picked.daysAgo)))
        }

        return .empty
    }

    private static func makeSelection(_ item: Eligible, reason: Reason) -> Selection {
        Selection(
            postId: item.candidate.id,
            visibilityRawValue: item.candidate.visibilityRawValue,
            createdAt: item.candidate.createdAt,
            content: item.candidate.content,
            photoCount: item.candidate.photoCount,
            reason: reason,
            daysAgo: item.daysAgo
        )
    }

    /// FNV-1a 64-bit stable hash (independent of process hash seed).
    static func stableHash64(_ input: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return hash
    }
}

/// Scoped preference store for per-(owner, pet) daily skips and permanent post exclusions.
/// Persists ONLY date keys (`yyyy-MM-dd`) and post UUIDs under `(ownerUserId, petId)`-scoped keys —
/// never stores any post text, media URLs, or images.
struct GrowthThrowbackStore {
    private static let skippedKeyPrefix = "mettage.growthThrowback.skippedDates."
    private static let excludedKeyPrefix = "mettage.growthThrowback.excludedPosts."
    private static let maxPersistedSkippedDates = 14

    private(set) var skippedDateKeysByScope: [GrowthThrowbackPicker.ScopeKey: Set<String>] = [:]
    private(set) var excludedPostIdsByScope: [GrowthThrowbackPicker.ScopeKey: Set<UUID>] = [:]
    private var loadedScopes: Set<GrowthThrowbackPicker.ScopeKey> = []
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }

    static func skippedStorageKey(ownerUserId: UUID, petId: UUID) -> String {
        "\(skippedKeyPrefix)\(ownerUserId.uuidString).\(petId.uuidString)"
    }

    static func excludedStorageKey(ownerUserId: UUID, petId: UUID) -> String {
        "\(excludedKeyPrefix)\(ownerUserId.uuidString).\(petId.uuidString)"
    }

    mutating func loadIfNeeded(ownerUserId: UUID, petId: UUID) {
        let scope = GrowthThrowbackPicker.ScopeKey(ownerUserId: ownerUserId, petId: petId)
        guard !loadedScopes.contains(scope) else { return }
        loadedScopes.insert(scope)

        guard let defaults else { return }
        if let savedDates = defaults.stringArray(
            forKey: Self.skippedStorageKey(ownerUserId: ownerUserId, petId: petId)
        ) {
            skippedDateKeysByScope[scope] = Set(savedDates)
        }
        if let savedIds = defaults.stringArray(
            forKey: Self.excludedStorageKey(ownerUserId: ownerUserId, petId: petId)
        ) {
            let parsed = Set(savedIds.compactMap(UUID.init(uuidString:)))
            if !parsed.isEmpty {
                excludedPostIdsByScope[scope] = parsed
            }
        }
    }

    mutating func skipToday(
        ownerUserId: UUID,
        petId: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        loadIfNeeded(ownerUserId: ownerUserId, petId: petId)
        let scope = GrowthThrowbackPicker.ScopeKey(ownerUserId: ownerUserId, petId: petId)
        let key = GrowthThrowbackPicker.dateKey(for: now, calendar: calendar)
        var dates = skippedDateKeysByScope[scope] ?? []
        dates.insert(key)
        // Keep only the most recent date keys so UserDefaults stays compact.
        if dates.count > Self.maxPersistedSkippedDates {
            dates = Set(dates.sorted().suffix(Self.maxPersistedSkippedDates))
        }
        skippedDateKeysByScope[scope] = dates
        defaults?.set(
            dates.sorted(),
            forKey: Self.skippedStorageKey(ownerUserId: ownerUserId, petId: petId)
        )
    }

    mutating func excludePost(
        _ postId: UUID,
        ownerUserId: UUID,
        petId: UUID
    ) {
        loadIfNeeded(ownerUserId: ownerUserId, petId: petId)
        let scope = GrowthThrowbackPicker.ScopeKey(ownerUserId: ownerUserId, petId: petId)
        var ids = excludedPostIdsByScope[scope] ?? []
        ids.insert(postId)
        excludedPostIdsByScope[scope] = ids
        defaults?.set(
            ids.map(\.uuidString).sorted(),
            forKey: Self.excludedStorageKey(ownerUserId: ownerUserId, petId: petId)
        )
    }

    /// Clears all in-memory state when the signed-in account changes or signs out.
    mutating func resetForAccountChange() {
        skippedDateKeysByScope.removeAll()
        excludedPostIdsByScope.removeAll()
        loadedScopes.removeAll()
    }

    mutating func clearPersisted(ownerUserId: UUID, petId: UUID) {
        let scope = GrowthThrowbackPicker.ScopeKey(ownerUserId: ownerUserId, petId: petId)
        skippedDateKeysByScope.removeValue(forKey: scope)
        excludedPostIdsByScope.removeValue(forKey: scope)
        loadedScopes.remove(scope)
        defaults?.removeObject(forKey: Self.skippedStorageKey(ownerUserId: ownerUserId, petId: petId))
        defaults?.removeObject(forKey: Self.excludedStorageKey(ownerUserId: ownerUserId, petId: petId))
    }
}
