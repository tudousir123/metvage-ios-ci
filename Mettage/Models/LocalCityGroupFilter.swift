import Foundation

/// Species filter for local city interest groups.
/// Filtering by `.cat` or `.dog` always includes `"all"`-species groups so mixed groups remain discoverable.
enum LocalCitySpeciesFilter: String, CaseIterable, Identifiable, Equatable, Hashable, Codable {
    case all
    case cat
    case dog

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .all:
            return isChinese ? "全部宠种" : "All Pets"
        case .cat:
            return isChinese ? "猫咪" : "Cats"
        case .dog:
            return isChinese ? "狗狗" : "Dogs"
        }
    }

    func badgeLabel(isChinese: Bool) -> String? {
        switch self {
        case .all:
            return nil
        case .cat:
            return isChinese ? "猫咪专场" : "Cats"
        case .dog:
            return isChinese ? "狗狗专场" : "Dogs"
        }
    }

    var iconName: String {
        switch self {
        case .all:
            return "pawprint.fill"
        case .cat:
            return "cat.fill"
        case .dog:
            return "dog.fill"
        }
    }

    func matches(speciesFocus: String) -> Bool {
        let normalized = speciesFocus
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch self {
        case .all:
            return true
        case .cat:
            return normalized.isEmpty || normalized == "all" || normalized == "cat"
        case .dog:
            return normalized.isEmpty || normalized == "all" || normalized == "dog"
        }
    }
}

/// Bilingual display labels and normalization helpers for local community interest tags.
enum CommunityInterestTagCatalog {
    private static let labels: [String: (zh: String, en: String)] = [
        "short_leg": ("短腿遛弯", "Short-Leg Walks"),
        "city_walk": ("城市漫步", "City Walk"),
        "hiking": ("轻徒步", "Hiking"),
        "indoor_cat": ("室内猫", "Indoor Cats"),
        "senior_care": ("老年护理", "Senior Care"),
        "home_care": ("居家互助", "Home Care"),
        "cafe_meetup": ("宠友咖啡", "Cafe Meetup"),
        "weekend_trip": ("周末约伴", "Weekend Trip"),
        "off_leash": ("无绳撒欢", "Off-Leash"),
    ]

    static func normalize(_ rawTag: String) -> String {
        rawTag
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    static func label(for rawTag: String, isChinese: Bool) -> String {
        let normalized = normalize(rawTag)
        if let mapped = labels[normalized] {
            return isChinese ? mapped.zh : mapped.en
        }
        guard !normalized.isEmpty else { return "" }
        let words = normalized
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return isChinese ? words : words.capitalized
    }
}

/// Pure-Swift local city / species / interest-tag filter for Metvage interest groups.
/// Users pick any city manually — no GPS or CoreLocation permission is required.
struct LocalCityGroupFilter: Equatable {
    /// Local city group discovery never requires device location permission.
    static let requiresLocationPermission: Bool = false

    private(set) var activeAccountId: UUID?
    private(set) var selectedCity: String?
    private(set) var selectedSpecies: LocalCitySpeciesFilter
    private(set) var selectedInterestTag: String?

    init(
        activeAccountId: UUID? = nil,
        selectedCity: String? = nil,
        selectedSpecies: LocalCitySpeciesFilter = .all,
        selectedInterestTag: String? = nil
    ) {
        self.activeAccountId = activeAccountId
        self.selectedCity = Self.normalizedOptionalText(selectedCity)
        self.selectedSpecies = selectedSpecies
        self.selectedInterestTag = Self.normalizedOptionalTag(selectedInterestTag)
    }

    var hasActiveFilters: Bool {
        selectedCity != nil || selectedSpecies != .all || selectedInterestTag != nil
    }

    // MARK: - Selection Mutations

    mutating func selectCity(_ city: String?) {
        selectedCity = Self.normalizedOptionalText(city)
    }

    mutating func selectSpecies(_ species: LocalCitySpeciesFilter) {
        selectedSpecies = species
    }

    mutating func selectInterestTag(_ tag: String?) {
        selectedInterestTag = Self.normalizedOptionalTag(tag)
    }

    mutating func reset() {
        selectedCity = nil
        selectedSpecies = .all
        selectedInterestTag = nil
    }

    /// Resets filter selections when switching accounts or signing out to prevent cross-account leakage.
    /// Returns `true` when an account transition occurred.
    @discardableResult
    mutating func switchAccount(to accountId: UUID?) -> Bool {
        guard activeAccountId != accountId else {
            return false
        }
        activeAccountId = accountId
        reset()
        return true
    }

    /// Clears `selectedCity` back to `nil` ("All Cities") if it is no longer present in `availableCities`.
    /// Returns `true` when a stale city selection was cleared.
    @discardableResult
    mutating func reconcileSelectedCity(with availableCities: [CommunityCitySummaryDto]) -> Bool {
        guard selectedCity != nil else {
            return false
        }
        if availableCities.contains(where: { isCitySelected($0) }) {
            return false
        }
        selectedCity = nil
        return true
    }

    // MARK: - Matching & Filtering

    func isCitySelected(_ city: CommunityCitySummaryDto) -> Bool {
        guard let selected = selectedCity?.lowercased(), !selected.isEmpty else {
            return false
        }
        let zh = city.nameZh.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let en = city.nameEn.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (!zh.isEmpty && selected == zh) || (!en.isEmpty && selected == en)
    }

    func selectedCityDisplayLabel(
        from cities: [CommunityCitySummaryDto],
        isChinese: Bool
    ) -> String? {
        guard let selectedCity else { return nil }
        if let matched = cities.first(where: { isCitySelected($0) }) {
            return matched.label(isChinese: isChinese)
        }
        return selectedCity
    }

    func matchesCity(_ community: CommunityDto) -> Bool {
        guard let selected = selectedCity?.lowercased(), !selected.isEmpty else {
            return true
        }
        let zh = community.cityNameZh?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let en = community.cityNameEn?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return (!zh.isEmpty && selected == zh) || (!en.isEmpty && selected == en)
    }

    func matchesSpecies(_ community: CommunityDto) -> Bool {
        selectedSpecies.matches(speciesFocus: community.speciesFocus)
    }

    func matchesInterestTag(_ community: CommunityDto) -> Bool {
        guard let targetTag = selectedInterestTag else {
            return true
        }
        return community.interestTags.contains {
            CommunityInterestTagCatalog.normalize($0) == targetTag
        }
    }

    func matches(_ community: CommunityDto) -> Bool {
        matchesCity(community) && matchesSpecies(community) && matchesInterestTag(community)
    }

    func filter(_ communities: [CommunityDto]) -> [CommunityDto] {
        guard hasActiveFilters else { return communities }
        return communities.filter { matches($0) }
    }

    // MARK: - Option Derivation

    /// Derives available cities sorted by `communityCount DESC`, preferring non-empty server summaries
    /// and falling back to aggregating city metadata directly from the community list.
    static func availableCities(
        from communities: [CommunityDto],
        serverCities: [CommunityCitySummaryDto] = []
    ) -> [CommunityCitySummaryDto] {
        let validServerCities = serverCities.filter {
            $0.communityCount > 0 && (!$0.nameZh.isEmpty || !$0.nameEn.isEmpty)
        }
        if !validServerCities.isEmpty {
            var deduped: [String: CommunityCitySummaryDto] = [:]
            for city in validServerCities {
                let key = city.id
                if let existing = deduped[key] {
                    if city.communityCount > existing.communityCount {
                        deduped[key] = city
                    }
                } else {
                    deduped[key] = city
                }
            }
            return sortCities(Array(deduped.values))
        }

        var buckets: [String: (nameZh: String, nameEn: String, count: Int)] = [:]
        for community in communities {
            let zh = community.cityNameZh?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let en = community.cityNameEn?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !zh.isEmpty || !en.isEmpty else { continue }

            let resolvedZh = zh.isEmpty ? en : zh
            let resolvedEn = en.isEmpty ? zh : en
            let key = resolvedEn.lowercased()
            if let existing = buckets[key] {
                buckets[key] = (
                    nameZh: existing.nameZh.isEmpty ? resolvedZh : existing.nameZh,
                    nameEn: existing.nameEn.isEmpty ? resolvedEn : existing.nameEn,
                    count: existing.count + 1
                )
            } else {
                buckets[key] = (nameZh: resolvedZh, nameEn: resolvedEn, count: 1)
            }
        }

        let derived = buckets.values.map {
            CommunityCitySummaryDto(nameZh: $0.nameZh, nameEn: $0.nameEn, communityCount: $0.count)
        }
        return sortCities(derived)
    }

    /// Derives unique normalized interest tags across communities, ordered by frequency DESC then tag ASC.
    static func availableInterestTags(from communities: [CommunityDto]) -> [String] {
        var counts: [String: Int] = [:]
        for community in communities {
            var seenInCommunity = Set<String>()
            for rawTag in community.interestTags {
                let normalized = CommunityInterestTagCatalog.normalize(rawTag)
                guard !normalized.isEmpty, seenInCommunity.insert(normalized).inserted else { continue }
                counts[normalized, default: 0] += 1
            }
        }

        return counts.keys.sorted { lhs, rhs in
            let lCount = counts[lhs] ?? 0
            let rCount = counts[rhs] ?? 0
            if lCount != rCount { return lCount > rCount }
            return lhs < rhs
        }
    }

    /// Derives interest tags relevant to the currently selected city and species,
    /// keeping the currently selected interest tag visible so it can always be cleared.
    func availableInterestTags(in communities: [CommunityDto]) -> [String] {
        let scoped = communities.filter { matchesCity($0) && matchesSpecies($0) }
        var tags = Self.availableInterestTags(from: scoped)
        if let selectedInterestTag, !tags.contains(selectedInterestTag) {
            tags.insert(selectedInterestTag, at: 0)
        }
        return tags
    }

    // MARK: - Private Helpers

    private static func sortCities(_ cities: [CommunityCitySummaryDto]) -> [CommunityCitySummaryDto] {
        cities.sorted { lhs, rhs in
            if lhs.communityCount != rhs.communityCount {
                return lhs.communityCount > rhs.communityCount
            }
            let lEn = lhs.nameEn.lowercased()
            let rEn = rhs.nameEn.lowercased()
            if lEn != rEn { return lEn < rEn }
            return lhs.nameZh < rhs.nameZh
        }
    }

    private static func normalizedOptionalText(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func normalizedOptionalTag(_ value: String?) -> String? {
        guard let value else { return nil }
        let normalized = CommunityInterestTagCatalog.normalize(value)
        return normalized.isEmpty ? nil : normalized
    }
}

/// Immutable request identity capturing account scope, continent filter, and monotonic generation.
struct CommunityLoadToken: Equatable, Hashable, Sendable {
    let accountID: UUID?
    let continent: CommunityContinent?
    let requestGeneration: UInt64
}

/// Pure-Swift race guard preventing stale or cross-account community responses from committing.
struct CommunityLoadGate: Equatable {
    private(set) var currentGeneration: UInt64
    private(set) var activeAccountID: UUID?
    private(set) var activeContinent: CommunityContinent?

    init(
        activeAccountID: UUID? = nil,
        activeContinent: CommunityContinent? = nil,
        currentGeneration: UInt64 = 0
    ) {
        self.activeAccountID = activeAccountID
        self.activeContinent = activeContinent
        self.currentGeneration = currentGeneration
    }

    /// Advances generation and returns an immutable token for a newly initiated request.
    mutating func beginLoad(
        accountID: UUID?,
        continent: CommunityContinent?
    ) -> CommunityLoadToken {
        currentGeneration &+= 1
        activeAccountID = accountID
        activeContinent = continent
        return CommunityLoadToken(
            accountID: accountID,
            continent: continent,
            requestGeneration: currentGeneration
        )
    }

    /// Advances generation to invalidate any in-flight requests (e.g. on account switch or disappear).
    mutating func invalidate(
        accountID: UUID?,
        continent: CommunityContinent?
    ) {
        currentGeneration &+= 1
        activeAccountID = accountID
        activeContinent = continent
    }

    /// Returns `true` only when the response token still matches the latest generation,
    /// the current account scope, and the current selected continent.
    func shouldCommit(
        token: CommunityLoadToken,
        currentAccountID: UUID?,
        currentContinent: CommunityContinent?
    ) -> Bool {
        token.requestGeneration == currentGeneration
            && token.accountID == activeAccountID
            && token.continent == activeContinent
            && token.accountID == currentAccountID
            && token.continent == currentContinent
    }
}
