import Foundation

// MARK: - Structured Verification Form Draft & Validator

struct AdminSpotVerificationFormDraft: Equatable, Sendable {
    static let maxVerifiedByLength = 64

    enum ValidationError: Error, Equatable, Sendable {
        case emptyPolicy
        case verifiedByTooLong(maxLength: Int)

        func message(isChinese: Bool) -> String {
            switch self {
            case .emptyPolicy:
                return isChinese
                    ? "请至少填写一项门店核实规则（体型、开放区域、牵绳要求、医院信息或备注）"
                    : "Please fill in at least one verified venue rule before saving."
            case .verifiedByTooLong(let maxLength):
                return isChinese
                    ? "核实方名称不能超过 \(maxLength) 个字符"
                    : "Verifier name must be at most \(maxLength) characters."
            }
        }
    }

    var selectedPetSizes: Set<SpotAcceptedPetSize> = []
    var selectedOpenAreas: Set<SpotOpenArea> = []
    var leashPolicy: SpotLeashPolicy? = nil
    var selectedClinicSpecies: Set<SpotClinicSpecies> = []
    var clinicSpecialtiesText: String = ""
    var clinicHours: String = ""
    var note: String = ""
    var verifiedBy: String = ""
    let isHospital: Bool

    private let originalClinicSpecialties: [String]?
    private let initialClinicSpecialtiesText: String

    init(
        selectedPetSizes: Set<SpotAcceptedPetSize> = [],
        selectedOpenAreas: Set<SpotOpenArea> = [],
        leashPolicy: SpotLeashPolicy? = nil,
        selectedClinicSpecies: Set<SpotClinicSpecies> = [],
        clinicSpecialtiesText: String = "",
        clinicHours: String = "",
        note: String = "",
        verifiedBy: String = "",
        isHospital: Bool = false,
        originalClinicSpecialties: [String]? = nil
    ) {
        self.selectedPetSizes = selectedPetSizes
        self.selectedOpenAreas = selectedOpenAreas
        self.leashPolicy = leashPolicy
        self.selectedClinicSpecies = selectedClinicSpecies
        self.clinicSpecialtiesText = clinicSpecialtiesText
        self.clinicHours = clinicHours
        self.note = note
        self.verifiedBy = verifiedBy
        self.isHospital = isHospital
        self.originalClinicSpecialties = originalClinicSpecialties
        self.initialClinicSpecialtiesText = clinicSpecialtiesText
    }

    init(spot: AdminCuratedSpotDto) {
        let policy = spot.verifiedPolicy
        self.selectedPetSizes = Set(policy?.parsedAcceptedPetSizes ?? [])
        self.selectedOpenAreas = Set(policy?.parsedOpenAreas ?? [])
        self.leashPolicy = Self.parseLeashPolicyWithLegacyFallback(policy?.leashPolicy)
        self.selectedClinicSpecies = Set(policy?.parsedClinicSpecies ?? [])
        let normalizedSpecialties = policy?.normalizedClinicSpecialties ?? []
        let joinedSpecialties = normalizedSpecialties.joined(separator: "、")
        self.clinicSpecialtiesText = joinedSpecialties
        self.originalClinicSpecialties = normalizedSpecialties.isEmpty ? nil : normalizedSpecialties
        self.initialClinicSpecialtiesText = joinedSpecialties
        self.clinicHours = policy?.normalizedClinicHours ?? ""
        self.note = policy?.normalizedNote ?? ""
        self.verifiedBy = spot.verifiedBy?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.isHospital = spot.isHospital || (policy?.hasClinicDetails ?? false)
    }

    private static func parseLeashPolicyWithLegacyFallback(_ raw: String?) -> SpotLeashPolicy? {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return nil
        }
        if let exact = SpotLeashPolicy.parse(normalized) {
            return exact
        }
        if normalized == "leash_required" {
            return .required
        }
        return nil
    }

    mutating func togglePetSize(_ size: SpotAcceptedPetSize) {
        if selectedPetSizes.contains(size) {
            selectedPetSizes.remove(size)
        } else {
            selectedPetSizes.insert(size)
        }
    }

    mutating func toggleOpenArea(_ area: SpotOpenArea) {
        if selectedOpenAreas.contains(area) {
            selectedOpenAreas.remove(area)
        } else {
            selectedOpenAreas.insert(area)
        }
    }

    mutating func toggleLeashPolicy(_ policy: SpotLeashPolicy) {
        if leashPolicy == policy {
            leashPolicy = nil
        } else {
            leashPolicy = policy
        }
    }

    mutating func toggleClinicSpecies(_ species: SpotClinicSpecies) {
        if selectedClinicSpecies.contains(species) {
            selectedClinicSpecies.remove(species)
        } else {
            selectedClinicSpecies.insert(species)
        }
    }

    func parsedClinicSpecialties() -> [String] {
        if let originalClinicSpecialties,
           clinicSpecialtiesText == initialClinicSpecialtiesText {
            return originalClinicSpecialties
        }
        let separators = CharacterSet(charactersIn: ",，、;\n")
        var seen: Set<String> = []
        var result: [String] = []
        for rawPart in clinicSpecialtiesText.components(separatedBy: separators) {
            let trimmed = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !seen.contains(trimmed) {
                seen.insert(trimmed)
                result.append(trimmed)
            }
        }
        return result
    }

    /// Builds a clean wire-ready `SpotVerifiedPolicyDto` where empty arrays and blank strings
    /// are omitted (`nil`) so server validation (`@ArrayNotEmpty`, `@Matches(/\S/)`) never rejects them.
    /// Returns `nil` when no verified rule fields have content.
    func buildVerifiedPolicy() -> SpotVerifiedPolicyDto? {
        let orderedSizes = SpotAcceptedPetSize.allCases.filter { selectedPetSizes.contains($0) }
        let orderedAreas = SpotOpenArea.allCases.filter { selectedOpenAreas.contains($0) }
        let orderedSpecies = SpotClinicSpecies.allCases.filter { selectedClinicSpecies.contains($0) }
        let specialties = parsedClinicSpecialties()
        let cleanedHours = Self.cleanedNonEmpty(clinicHours)
        let cleanedNote = Self.cleanedNonEmpty(note)

        let sizesPayload: [String]? = orderedSizes.isEmpty ? nil : orderedSizes.map(\.rawValue)
        let areasPayload: [String]? = orderedAreas.isEmpty ? nil : orderedAreas.map(\.rawValue)
        let leashPayload: String? = leashPolicy?.rawValue
        let speciesPayload: [String]? = (isHospital && !orderedSpecies.isEmpty) ? orderedSpecies.map(\.rawValue) : nil
        let specialtiesPayload: [String]? = (isHospital && !specialties.isEmpty) ? specialties : nil
        let hoursPayload: String? = isHospital ? cleanedHours : nil

        let dto = SpotVerifiedPolicyDto(
            acceptedPetSizes: sizesPayload,
            openAreas: areasPayload,
            leashPolicy: leashPayload,
            clinicSpecies: speciesPayload,
            clinicSpecialties: specialtiesPayload,
            clinicHours: hoursPayload,
            note: cleanedNote
        )

        return dto.hasAnyContent ? dto : nil
    }

    var hasAnyRuleContent: Bool {
        buildVerifiedPolicy() != nil
    }

    func validateAndBuildRequest() -> Result<UpdateSpotVerificationRequestDto, ValidationError> {
        let cleanedVerifier = Self.cleanedNonEmpty(verifiedBy)
        if let cleanedVerifier, cleanedVerifier.count > Self.maxVerifiedByLength {
            return .failure(.verifiedByTooLong(maxLength: Self.maxVerifiedByLength))
        }
        guard let policy = buildVerifiedPolicy() else {
            return .failure(.emptyPolicy)
        }
        return .success(.verify(policy: policy, verifiedBy: cleanedVerifier))
    }

    private static func cleanedNonEmpty(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Mutation Scope Guard

struct AdminSpotMutationScope: Equatable, Sendable {
    let accountId: UUID
    let sessionGeneration: UInt64

    func isStillValid(currentAccountId: UUID?, currentSessionGeneration: UInt64) -> Bool {
        currentAccountId == accountId && currentSessionGeneration == sessionGeneration
    }
}

// MARK: - Admin Spot Workbench Pure State Machine

struct AdminSpotWorkbenchState: Equatable, Sendable {
    struct RequestToken: Equatable, Sendable {
        let accountId: UUID
        let generation: UInt64
    }

    enum ErrorApplyOutcome: Equatable, Sendable {
        case ignored
        case updatedError
        case accessRevoked
    }

    var statusFilter: AdminSpotStatusFilter = .all {
        didSet {
            if oldValue != statusFilter {
                nextCursor = nil
                hasMore = false
            }
        }
    }
    var verifiedFilter: AdminSpotVerifiedFilter = .all {
        didSet {
            if oldValue != verifiedFilter {
                nextCursor = nil
                hasMore = false
            }
        }
    }
    var categoryFilter: String? = nil {
        didSet {
            if oldValue != categoryFilter {
                nextCursor = nil
                hasMore = false
            }
        }
    }
    var searchDraft: String = ""
    private(set) var committedSearchQuery: String = ""

    var spots: [AdminCuratedSpotDto] = []
    var summary: AdminMapSpotsSummaryDto = .empty
    var nextCursor: String? = nil
    var hasMore: Bool = false

    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var errorMessage: String? = nil
    var accessRevoked: Bool = false

    private(set) var ownerAccountId: UUID? = nil
    private(set) var requestGeneration: UInt64 = 0

    var trimmedCommittedSearchQuery: String? {
        let trimmed = committedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(80))
    }

    mutating func commitSearchDraft() {
        let nextQuery = searchDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if committedSearchQuery != nextQuery {
            committedSearchQuery = nextQuery
            nextCursor = nil
            hasMore = false
        }
    }

    mutating func clearSearch() {
        searchDraft = ""
        if !committedSearchQuery.isEmpty {
            committedSearchQuery = ""
            nextCursor = nil
            hasMore = false
        }
    }

    mutating func resetForAccountChange(to newAccountId: UUID?) {
        let isSwitchingAccounts = ownerAccountId != nil && ownerAccountId != newAccountId
        requestGeneration &+= 1
        ownerAccountId = newAccountId
        if isSwitchingAccounts {
            searchDraft = ""
            committedSearchQuery = ""
        }
        spots = []
        summary = .empty
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        accessRevoked = false
    }

    mutating func beginLoad(reset: Bool, accountId: UUID?) -> RequestToken? {
        guard let accountId, !accessRevoked else { return nil }
        if ownerAccountId != accountId {
            resetForAccountChange(to: accountId)
        }

        if reset {
            requestGeneration &+= 1
            nextCursor = nil
            hasMore = false
            isLoading = true
            isLoadingMore = false
            errorMessage = nil
            return RequestToken(accountId: accountId, generation: requestGeneration)
        } else {
            guard hasMore,
                  let cursor = nextCursor,
                  !cursor.isEmpty,
                  !isLoading,
                  !isLoadingMore else {
                return nil
            }
            isLoadingMore = true
            errorMessage = nil
            return RequestToken(accountId: accountId, generation: requestGeneration)
        }
    }

    func isCurrent(_ token: RequestToken) -> Bool {
        !accessRevoked
            && ownerAccountId == token.accountId
            && requestGeneration == token.generation
    }

    @discardableResult
    mutating func applyPage(
        _ response: AdminMapSpotsResponseDto,
        reset: Bool,
        token: RequestToken
    ) -> Bool {
        guard isCurrent(token) else { return false }

        if reset {
            spots = response.data
        } else {
            var existingIds = Set(spots.map(\.id))
            for item in response.data where !existingIds.contains(item.id) {
                existingIds.insert(item.id)
                spots.append(item)
            }
        }
        summary = response.summary
        nextCursor = response.nextCursor
        hasMore = response.hasMore && (response.nextCursor?.isEmpty == false)
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        return true
    }

    @discardableResult
    mutating func applyError(
        token: RequestToken,
        isForbidden: Bool,
        message: String?
    ) -> ErrorApplyOutcome {
        // Cross-account late error: ignore unconditionally.
        guard ownerAccountId == token.accountId else {
            return .ignored
        }

        // Same-account 403 revokes access immediately even if a newer filter/search
        // request has already superseded `token.generation`.
        if isForbidden {
            handleAccessRevoked()
            return .accessRevoked
        }

        guard isCurrent(token) else {
            return .ignored
        }

        isLoading = false
        isLoadingMore = false
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        errorMessage = trimmed.isEmpty ? nil : trimmed
        return .updatedError
    }

    @discardableResult
    mutating func applyError(
        _ error: Error,
        token: RequestToken,
        isChinese: Bool
    ) -> ErrorApplyOutcome {
        let isForbidden = Self.isForbiddenError(error)
        let rawMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        let resolvedMessage = rawMessage.isEmpty
            ? (isChinese ? "加载门店列表失败，请重试" : "Failed to load spots. Please try again.")
            : rawMessage
        return applyError(
            token: token,
            isForbidden: isForbidden,
            message: resolvedMessage
        )
    }

    mutating func handleAccessRevoked() {
        requestGeneration &+= 1
        accessRevoked = true
        spots = []
        summary = .empty
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
    }

    func matchesActiveFilters(_ spot: AdminCuratedSpotDto) -> Bool {
        switch statusFilter {
        case .all:
            break
        case .pending:
            guard spot.publishStatus == .pending else { return false }
        case .approved:
            guard spot.publishStatus == .approved else { return false }
        }

        switch verifiedFilter {
        case .all:
            break
        case .verified:
            guard spot.isOfficiallyVerified else { return false }
        case .unverified:
            guard !spot.isOfficiallyVerified else { return false }
        }

        return true
    }

    /// Applies a PATCH mutation guarded by the initiating account and API session generation.
    @discardableResult
    mutating func applySpotMutation(
        _ updated: AdminCuratedSpotDto,
        scope: AdminSpotMutationScope,
        currentAccountId: UUID?,
        currentSessionGeneration: UInt64
    ) -> Bool {
        guard scope.isStillValid(
            currentAccountId: currentAccountId,
            currentSessionGeneration: currentSessionGeneration
        ) else {
            return false
        }
        return applyUpdatedSpot(updated, accountId: scope.accountId)
    }

    /// Evaluates a PATCH mutation error guarded by the initiating account and API session generation.
    @discardableResult
    mutating func applyMutationError(
        isForbidden: Bool,
        scope: AdminSpotMutationScope,
        currentAccountId: UUID?,
        currentSessionGeneration: UInt64
    ) -> ErrorApplyOutcome {
        guard scope.isStillValid(
            currentAccountId: currentAccountId,
            currentSessionGeneration: currentSessionGeneration
        ) else {
            return .ignored
        }
        guard ownerAccountId == scope.accountId else {
            return .ignored
        }
        if isForbidden {
            handleAccessRevoked()
            return .accessRevoked
        }
        return .updatedError
    }

    /// Updates one spot after a verification or publish-status mutation, invalidates earlier
    /// in-flight GET generations so stale fetches cannot overwrite the change, reconciles
    /// `summary` counts based on the exact delta, and removes the spot if it no longer matches
    /// the active `statusFilter` / `verifiedFilter`.
    @discardableResult
    mutating func applyUpdatedSpot(
        _ updated: AdminCuratedSpotDto,
        accountId: UUID?
    ) -> Bool {
        guard let accountId,
              !accessRevoked,
              ownerAccountId == accountId else {
            return false
        }

        requestGeneration &+= 1
        isLoading = false
        isLoadingMore = false

        guard let index = spots.firstIndex(where: { $0.id == updated.id }) else {
            return false
        }

        let previous = spots[index]
        let merged = updated.preservingStatusIfMissing(from: previous)

        var pending = summary.pendingCount
        var approved = summary.approvedCount
        var verified = summary.verifiedCount

        if previous.publishStatus != merged.publishStatus {
            switch previous.publishStatus {
            case .pending: pending = max(0, pending - 1)
            case .approved: approved = max(0, approved - 1)
            case nil: break
            }
            switch merged.publishStatus {
            case .pending: pending += 1
            case .approved: approved += 1
            case nil: break
            }
        }

        if previous.isOfficiallyVerified != merged.isOfficiallyVerified {
            if merged.isOfficiallyVerified {
                verified += 1
            } else {
                verified = max(0, verified - 1)
            }
        }

        summary = AdminMapSpotsSummaryDto(
            total: summary.total,
            pendingCount: pending,
            approvedCount: approved,
            verifiedCount: verified
        )

        if matchesActiveFilters(merged) {
            spots[index] = merged
        } else {
            spots.remove(at: index)
        }
        return true
    }

    static func isForbiddenError(_ error: Error) -> Bool {
        if case let APIError.server(status, _) = error, status == 403 {
            return true
        }
        return false
    }
}
