import Foundation

// MARK: - Verified Spot Policy Enums

enum SpotAcceptedPetSize: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case small = "small"
    case medium = "medium"
    case large = "large"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .small: return isChinese ? "小型宠" : "Small"
        case .medium: return isChinese ? "中型宠" : "Medium"
        case .large: return isChinese ? "大型宠" : "Large"
        }
    }

    func filterChipLabel(isChinese: Bool) -> String {
        label(isChinese: isChinese)
    }

    var symbolName: String {
        "pawprint.fill"
    }

    static func parse(_ raw: String) -> SpotAcceptedPetSize? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return SpotAcceptedPetSize(rawValue: normalized)
    }
}

enum SpotOpenArea: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case indoor = "indoor"
    case outdoor = "outdoor"
    case patio = "patio"
    case privateRoom = "private_room"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .indoor: return isChinese ? "室内区" : "Indoor"
        case .outdoor: return isChinese ? "户外区" : "Outdoor"
        case .patio: return isChinese ? "露台/外摆" : "Patio"
        case .privateRoom: return isChinese ? "独立包间" : "Private Room"
        }
    }

    static func parse(_ raw: String) -> SpotOpenArea? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return SpotOpenArea(rawValue: normalized)
    }
}

enum SpotLeashPolicy: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case required = "required"
    case offLeashArea = "off_leash_area"
    case carrierRequired = "carrier_required"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .required: return isChinese ? "全程牵绳" : "Leash Required"
        case .offLeashArea: return isChinese ? "设有免牵绳活动区" : "Off-Leash Area"
        case .carrierRequired: return isChinese ? "需宠物携带箱/包" : "Carrier / Pet Bag Required"
        }
    }

    static func parse(_ raw: String) -> SpotLeashPolicy? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return SpotLeashPolicy(rawValue: normalized)
    }
}

enum SpotClinicSpecies: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case cat = "cat"
    case dog = "dog"
    case exotic = "exotic"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .cat: return isChinese ? "猫" : "Cats"
        case .dog: return isChinese ? "犬" : "Dogs"
        case .exotic: return isChinese ? "异宠" : "Exotics"
        }
    }

    static func parse(_ raw: String) -> SpotClinicSpecies? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return SpotClinicSpecies(rawValue: normalized)
    }
}

// MARK: - Verified Spot Policy DTO

/// Forward-compatible wire model for `PetSpotDto.verifiedPolicy`.
/// Raw strings are preserved on the wire so future server enum additions never break decoding.
struct SpotVerifiedPolicyDto: Codable, Equatable, Sendable {
    let acceptedPetSizes: [String]?
    let openAreas: [String]?
    let leashPolicy: String?
    let clinicSpecies: [String]?
    let clinicSpecialties: [String]?
    let clinicHours: String?
    let note: String?

    init(
        acceptedPetSizes: [String]? = nil,
        openAreas: [String]? = nil,
        leashPolicy: String? = nil,
        clinicSpecies: [String]? = nil,
        clinicSpecialties: [String]? = nil,
        clinicHours: String? = nil,
        note: String? = nil
    ) {
        self.acceptedPetSizes = acceptedPetSizes
        self.openAreas = openAreas
        self.leashPolicy = leashPolicy
        self.clinicSpecies = clinicSpecies
        self.clinicSpecialties = clinicSpecialties
        self.clinicHours = clinicHours
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case acceptedPetSizes
        case openAreas
        case leashPolicy
        case clinicSpecies
        case clinicSpecialties
        case clinicHours
        case note
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case acceptedPetSizes = "accepted_pet_sizes"
        case openAreas = "open_areas"
        case leashPolicy = "leash_policy"
        case clinicSpecies = "clinic_species"
        case clinicSpecialties = "clinic_specialties"
        case clinicHours = "clinic_hours"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        acceptedPetSizes = camel.contains(.acceptedPetSizes)
            ? try camel.decodeIfPresent([String].self, forKey: .acceptedPetSizes)
            : try snake.decodeIfPresent([String].self, forKey: .acceptedPetSizes)
        openAreas = camel.contains(.openAreas)
            ? try camel.decodeIfPresent([String].self, forKey: .openAreas)
            : try snake.decodeIfPresent([String].self, forKey: .openAreas)
        leashPolicy = camel.contains(.leashPolicy)
            ? try camel.decodeIfPresent(String.self, forKey: .leashPolicy)
            : try snake.decodeIfPresent(String.self, forKey: .leashPolicy)
        clinicSpecies = camel.contains(.clinicSpecies)
            ? try camel.decodeIfPresent([String].self, forKey: .clinicSpecies)
            : try snake.decodeIfPresent([String].self, forKey: .clinicSpecies)
        clinicSpecialties = camel.contains(.clinicSpecialties)
            ? try camel.decodeIfPresent([String].self, forKey: .clinicSpecialties)
            : try snake.decodeIfPresent([String].self, forKey: .clinicSpecialties)
        clinicHours = camel.contains(.clinicHours)
            ? try camel.decodeIfPresent(String.self, forKey: .clinicHours)
            : try snake.decodeIfPresent(String.self, forKey: .clinicHours)
        note = try camel.decodeIfPresent(String.self, forKey: .note)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(acceptedPetSizes, forKey: .acceptedPetSizes)
        try container.encodeIfPresent(openAreas, forKey: .openAreas)
        try container.encodeIfPresent(leashPolicy, forKey: .leashPolicy)
        try container.encodeIfPresent(clinicSpecies, forKey: .clinicSpecies)
        try container.encodeIfPresent(clinicSpecialties, forKey: .clinicSpecialties)
        try container.encodeIfPresent(clinicHours, forKey: .clinicHours)
        try container.encodeIfPresent(note, forKey: .note)
    }

    static func typed(
        sizes: [SpotAcceptedPetSize]? = nil,
        areas: [SpotOpenArea]? = nil,
        leash: SpotLeashPolicy? = nil,
        clinicSpecies: [SpotClinicSpecies]? = nil,
        clinicSpecialties: [String]? = nil,
        clinicHours: String? = nil,
        note: String? = nil
    ) -> SpotVerifiedPolicyDto {
        SpotVerifiedPolicyDto(
            acceptedPetSizes: sizes?.map(\.rawValue),
            openAreas: areas?.map(\.rawValue),
            leashPolicy: leash?.rawValue,
            clinicSpecies: clinicSpecies?.map(\.rawValue),
            clinicSpecialties: clinicSpecialties,
            clinicHours: clinicHours,
            note: note
        )
    }

    var parsedAcceptedPetSizes: [SpotAcceptedPetSize] {
        Self.deduplicatedParse(acceptedPetSizes, parse: SpotAcceptedPetSize.parse)
    }

    var parsedOpenAreas: [SpotOpenArea] {
        Self.deduplicatedParse(openAreas, parse: SpotOpenArea.parse)
    }

    var parsedLeashPolicy: SpotLeashPolicy? {
        guard let leashPolicy else { return nil }
        return SpotLeashPolicy.parse(leashPolicy)
    }

    var parsedClinicSpecies: [SpotClinicSpecies] {
        Self.deduplicatedParse(clinicSpecies, parse: SpotClinicSpecies.parse)
    }

    var normalizedClinicSpecialties: [String] {
        Self.normalizedNonEmptyStrings(clinicSpecialties)
    }

    var normalizedClinicHours: String? {
        Self.normalizedNonEmpty(clinicHours)
    }

    var normalizedNote: String? {
        Self.normalizedNonEmpty(note)
    }

    var hasClinicDetails: Bool {
        !parsedClinicSpecies.isEmpty
            || !normalizedClinicSpecialties.isEmpty
            || normalizedClinicHours != nil
    }

    var hasAnyContent: Bool {
        !parsedAcceptedPetSizes.isEmpty
            || !parsedOpenAreas.isEmpty
            || parsedLeashPolicy != nil
            || Self.normalizedNonEmpty(leashPolicy) != nil
            || !parsedClinicSpecies.isEmpty
            || !normalizedClinicSpecialties.isEmpty
            || normalizedClinicHours != nil
            || normalizedNote != nil
    }

    private static func deduplicatedParse<T: Hashable>(
        _ rawValues: [String]?,
        parse: (String) -> T?
    ) -> [T] {
        guard let rawValues else { return [] }
        var seen: Set<T> = []
        var result: [T] = []
        for raw in rawValues {
            if let value = parse(raw), !seen.contains(value) {
                seen.insert(value)
                result.append(value)
            }
        }
        return result
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func normalizedNonEmptyStrings(_ values: [String]?) -> [String] {
        guard let values else { return [] }
        var seen: Set<String> = []
        var result: [String] = []
        for raw in values {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !seen.contains(trimmed) {
                seen.insert(trimmed)
                result.append(trimmed)
            }
        }
        return result
    }
}

// MARK: - Presentation & Formatting

struct SpotVerifiedPolicyDetailRow: Equatable, Identifiable, Sendable {
    let id: String
    let icon: String
    let label: String
    let value: String
}

/// Strictly separates officially verified venue/clinic rules from unverified spots.
/// Never infers verification from user reviews, ratings, notes, or free-form tags.
enum SpotVerificationPresentation: Equatable, Sendable {
    case verified(
        verifiedAt: Date,
        verifiedBy: String?,
        policy: SpotVerifiedPolicyDto
    )
    case unverified

    static func from(
        verifiedPolicy: SpotVerifiedPolicyDto?,
        verifiedAt: Date?,
        verifiedBy: String?
    ) -> SpotVerificationPresentation {
        guard let verifiedAt,
              let policy = verifiedPolicy,
              policy.hasAnyContent else {
            return .unverified
        }
        let cleanedVerifier = verifiedBy?.trimmingCharacters(in: .whitespacesAndNewlines)
        let verifier = (cleanedVerifier?.isEmpty == false) ? cleanedVerifier : nil
        return .verified(verifiedAt: verifiedAt, verifiedBy: verifier, policy: policy)
    }

    var isVerified: Bool {
        if case .verified = self { return true }
        return false
    }

    var hasClinicDetails: Bool {
        guard case .verified(_, _, let policy) = self else { return false }
        return policy.hasClinicDetails
    }

    var verifiedNote: String? {
        guard case .verified(_, _, let policy) = self else { return nil }
        return policy.normalizedNote
    }

    func badgeTitle(isChinese: Bool) -> String {
        switch self {
        case .verified:
            return isChinese ? "已核实门店规则" : "Verified Venue Policy"
        case .unverified:
            return isChinese ? "接待规则待核实" : "Unverified Policy"
        }
    }

    func unverifiedNotice(isChinese: Bool) -> String {
        isChinese
            ? "尚未核实，出发前建议致电确认"
            : "Not yet verified. Please call ahead to confirm before visiting."
    }

    func formattedVerifiedDate(calendar: Calendar = .current) -> String? {
        guard case .verified(let verifiedAt, _, _) = self else { return nil }
        let comps = calendar.dateComponents([.year, .month, .day], from: verifiedAt)
        guard let year = comps.year, let month = comps.month, let day = comps.day else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    func verifiedMetaLine(isChinese: Bool, calendar: Calendar = .current) -> String? {
        guard case .verified(_, let verifiedBy, _) = self,
              let dateText = formattedVerifiedDate(calendar: calendar) else {
            return nil
        }
        let dateLabel = isChinese ? "核实日期 \(dateText)" : "Verified \(dateText)"
        if let verifiedBy, !verifiedBy.isEmpty {
            return "\(verifiedBy) · \(dateLabel)"
        }
        return dateLabel
    }

    func detailRows(isChinese: Bool) -> [SpotVerifiedPolicyDetailRow] {
        guard case .verified(_, _, let policy) = self else { return [] }
        let separator = isChinese ? " · " : " · "
        var rows: [SpotVerifiedPolicyDetailRow] = []

        let sizes = policy.parsedAcceptedPetSizes
        if !sizes.isEmpty {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "accepted_pet_sizes",
                    icon: "pawprint.fill",
                    label: isChinese ? "可接待体型" : "Pet Sizes",
                    value: sizes.map { $0.label(isChinese: isChinese) }.joined(separator: separator)
                )
            )
        }

        let areas = policy.parsedOpenAreas
        if !areas.isEmpty {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "open_areas",
                    icon: "house.fill",
                    label: isChinese ? "开放区域" : "Open Areas",
                    value: areas.map { $0.label(isChinese: isChinese) }.joined(separator: separator)
                )
            )
        }

        if let leash = policy.parsedLeashPolicy {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "leash_policy",
                    icon: "figure.walk",
                    label: isChinese ? "牵绳要求" : "Leash Policy",
                    value: leash.label(isChinese: isChinese)
                )
            )
        } else if let rawLeash = policy.leashPolicy?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawLeash.isEmpty {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "leash_policy",
                    icon: "figure.walk",
                    label: isChinese ? "牵绳要求" : "Leash Policy",
                    value: rawLeash
                )
            )
        }

        let species = policy.parsedClinicSpecies
        if !species.isEmpty {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "clinic_species",
                    icon: "cross.case.fill",
                    label: isChinese ? "接诊物种" : "Clinic Species",
                    value: species.map { $0.label(isChinese: isChinese) }.joined(separator: separator)
                )
            )
        }

        let specialties = policy.normalizedClinicSpecialties
        if !specialties.isEmpty {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "clinic_specialties",
                    icon: "stethoscope",
                    label: isChinese ? "专科擅长" : "Specialties",
                    value: specialties.joined(separator: separator)
                )
            )
        }

        if let hours = policy.normalizedClinicHours {
            rows.append(
                SpotVerifiedPolicyDetailRow(
                    id: "clinic_hours",
                    icon: "clock.fill",
                    label: isChinese ? "接诊时间" : "Clinic Hours",
                    value: hours
                )
            )
        }

        return rows
    }
}

// MARK: - Verification Filter

/// Pure filter over verified spot policies.
/// Any active verification filter (`verifiedOnly`, `acceptedPetSize`, or `openArea`)
/// strictly requires official verification (`verifiedAt != nil` and non-empty `verifiedPolicy`).
/// Unverified spots and user reviews are never treated as verified.
struct SpotVerificationFilter: Equatable, Sendable {
    var verifiedOnly: Bool = false
    var acceptedPetSize: SpotAcceptedPetSize? = nil
    var openArea: SpotOpenArea? = nil

    init(
        verifiedOnly: Bool = false,
        acceptedPetSize: SpotAcceptedPetSize? = nil,
        openArea: SpotOpenArea? = nil
    ) {
        self.verifiedOnly = verifiedOnly
        self.acceptedPetSize = acceptedPetSize
        self.openArea = openArea
    }

    var isActive: Bool {
        verifiedOnly || acceptedPetSize != nil || openArea != nil
    }

    func queryParameters() -> [String: String] {
        var query: [String: String] = [:]
        if verifiedOnly {
            query["verifiedOnly"] = "true"
        }
        if let acceptedPetSize {
            query["acceptedPetSize"] = acceptedPetSize.rawValue
        }
        if let openArea {
            query["openArea"] = openArea.rawValue
        }
        return query
    }

    func matches(
        verifiedPolicy: SpotVerifiedPolicyDto?,
        verifiedAt: Date?
    ) -> Bool {
        guard isActive else { return true }

        guard case .verified(_, _, let policy) = SpotVerificationPresentation.from(
            verifiedPolicy: verifiedPolicy,
            verifiedAt: verifiedAt,
            verifiedBy: nil
        ) else {
            return false
        }

        if let requiredSize = acceptedPetSize,
           !policy.parsedAcceptedPetSizes.contains(requiredSize) {
            return false
        }

        if let requiredArea = openArea,
           !policy.parsedOpenAreas.contains(requiredArea) {
            return false
        }

        return true
    }

    func filter<T>(
        _ items: [T],
        policy: (T) -> SpotVerifiedPolicyDto?,
        verifiedAt: (T) -> Date?
    ) -> [T] {
        guard isActive else { return items }
        return items.filter { item in
            matches(verifiedPolicy: policy(item), verifiedAt: verifiedAt(item))
        }
    }
}
