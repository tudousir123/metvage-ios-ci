import Foundation

// MARK: - Admin Spot Filters & Status

enum AdminSpotStatusFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all = "all"
    case pending = "pending"
    case approved = "approved"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .all: return isChinese ? "全部状态" : "All Status"
        case .pending: return isChinese ? "待审核" : "Pending"
        case .approved: return isChinese ? "已公开" : "Approved"
        }
    }
}

enum AdminSpotVerifiedFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all = "all"
    case verified = "verified"
    case unverified = "unverified"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .all: return isChinese ? "全部核实" : "All"
        case .verified: return isChinese ? "已核实" : "Verified"
        case .unverified: return isChinese ? "待核实" : "Unverified"
        }
    }
}

enum AdminSpotPublishStatus: String, CaseIterable, Identifiable, Codable, Sendable {
    case pending = "pending"
    case approved = "approved"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .pending: return isChinese ? "待审核" : "Pending"
        case .approved: return isChinese ? "已公开" : "Approved"
        }
    }

    static func parse(_ raw: String?) -> AdminSpotPublishStatus? {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        return AdminSpotPublishStatus(rawValue: normalized)
    }
}

// MARK: - Admin Map Spots Response DTOs

struct AdminMapSpotsSummaryDto: Codable, Equatable, Sendable {
    let total: Int
    let pendingCount: Int
    let approvedCount: Int
    let verifiedCount: Int

    static let empty = AdminMapSpotsSummaryDto(
        total: 0,
        pendingCount: 0,
        approvedCount: 0,
        verifiedCount: 0
    )

    init(
        total: Int,
        pendingCount: Int,
        approvedCount: Int,
        verifiedCount: Int
    ) {
        self.total = total
        self.pendingCount = pendingCount
        self.approvedCount = approvedCount
        self.verifiedCount = verifiedCount
    }

    private enum CodingKeys: String, CodingKey {
        case total
        case pendingCount
        case approvedCount
        case verifiedCount
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case pendingCount = "pending_count"
        case approvedCount = "approved_count"
        case verifiedCount = "verified_count"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        total = try camel.decodeIfPresent(Int.self, forKey: .total) ?? 0
        pendingCount = camel.contains(.pendingCount)
            ? (try camel.decodeIfPresent(Int.self, forKey: .pendingCount) ?? 0)
            : (try snake.decodeIfPresent(Int.self, forKey: .pendingCount) ?? 0)
        approvedCount = camel.contains(.approvedCount)
            ? (try camel.decodeIfPresent(Int.self, forKey: .approvedCount) ?? 0)
            : (try snake.decodeIfPresent(Int.self, forKey: .approvedCount) ?? 0)
        verifiedCount = camel.contains(.verifiedCount)
            ? (try camel.decodeIfPresent(Int.self, forKey: .verifiedCount) ?? 0)
            : (try snake.decodeIfPresent(Int.self, forKey: .verifiedCount) ?? 0)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(total, forKey: .total)
        try container.encode(pendingCount, forKey: .pendingCount)
        try container.encode(approvedCount, forKey: .approvedCount)
        try container.encode(verifiedCount, forKey: .verifiedCount)
    }
}

struct AdminCuratedSpotDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let address: String?
    let city: String?
    let latitude: Double
    let longitude: Double
    let description: String?
    let source: String
    let status: String?
    let policyTags: [String]
    let verifiedPolicy: SpotVerifiedPolicyDto?
    let verifiedAt: Date?
    let verifiedBy: String?
    let reviewCount: Int
    let averageRating: Double?
    let createdAt: Date?
    let updatedAt: Date?

    init(
        id: String,
        name: String,
        category: String,
        address: String? = nil,
        city: String? = nil,
        latitude: Double = 0,
        longitude: Double = 0,
        description: String? = nil,
        source: String = "curated",
        status: String? = nil,
        policyTags: [String] = [],
        verifiedPolicy: SpotVerifiedPolicyDto? = nil,
        verifiedAt: Date? = nil,
        verifiedBy: String? = nil,
        reviewCount: Int = 0,
        averageRating: Double? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.address = address
        self.city = city
        self.latitude = latitude
        self.longitude = longitude
        self.description = description
        self.source = source
        self.status = status
        self.policyTags = policyTags
        self.verifiedPolicy = verifiedPolicy
        self.verifiedAt = verifiedAt
        self.verifiedBy = verifiedBy
        self.reviewCount = reviewCount
        self.averageRating = averageRating
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case category
        case address
        case city
        case lat
        case lng
        case latitude
        case longitude
        case description
        case petFriendlyNotes
        case source
        case status
        case policyTags
        case tags
        case verifiedPolicy
        case verifiedAt
        case verifiedBy
        case reviewCount
        case averageRating
        case createdAt
        case updatedAt
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case petFriendlyNotes = "pet_friendly_notes"
        case policyTags = "policy_tags"
        case verifiedPolicy = "verified_policy"
        case verifiedAt = "verified_at"
        case verifiedBy = "verified_by"
        case reviewCount = "review_count"
        case averageRating = "average_rating"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        id = try camel.decode(String.self, forKey: .id)
        name = try camel.decode(String.self, forKey: .name)
        category = try camel.decode(String.self, forKey: .category)
        address = try camel.decodeIfPresent(String.self, forKey: .address)
        city = try camel.decodeIfPresent(String.self, forKey: .city)

        if camel.contains(.lat) {
            latitude = try camel.decodeIfPresent(Double.self, forKey: .lat) ?? 0
        } else {
            latitude = try camel.decodeIfPresent(Double.self, forKey: .latitude) ?? 0
        }

        if camel.contains(.lng) {
            longitude = try camel.decodeIfPresent(Double.self, forKey: .lng) ?? 0
        } else {
            longitude = try camel.decodeIfPresent(Double.self, forKey: .longitude) ?? 0
        }

        if camel.contains(.description) {
            description = try camel.decodeIfPresent(String.self, forKey: .description)
        } else if camel.contains(.petFriendlyNotes) {
            description = try camel.decodeIfPresent(String.self, forKey: .petFriendlyNotes)
        } else {
            description = try snake.decodeIfPresent(String.self, forKey: .petFriendlyNotes)
        }

        source = try camel.decodeIfPresent(String.self, forKey: .source) ?? "curated"
        status = try camel.decodeIfPresent(String.self, forKey: .status)

        if camel.contains(.policyTags) {
            policyTags = try camel.decodeIfPresent([String].self, forKey: .policyTags) ?? []
        } else if snake.contains(.policyTags) {
            policyTags = try snake.decodeIfPresent([String].self, forKey: .policyTags) ?? []
        } else {
            policyTags = try camel.decodeIfPresent([String].self, forKey: .tags) ?? []
        }

        verifiedPolicy = camel.contains(.verifiedPolicy)
            ? try camel.decodeIfPresent(SpotVerifiedPolicyDto.self, forKey: .verifiedPolicy)
            : try snake.decodeIfPresent(SpotVerifiedPolicyDto.self, forKey: .verifiedPolicy)

        verifiedAt = camel.contains(.verifiedAt)
            ? try Self.decodeFlexibleDateIfPresent(from: camel, forKey: .verifiedAt)
            : try Self.decodeFlexibleDateIfPresent(from: snake, forKey: .verifiedAt)

        verifiedBy = camel.contains(.verifiedBy)
            ? try camel.decodeIfPresent(String.self, forKey: .verifiedBy)
            : try snake.decodeIfPresent(String.self, forKey: .verifiedBy)

        reviewCount = camel.contains(.reviewCount)
            ? (try camel.decodeIfPresent(Int.self, forKey: .reviewCount) ?? 0)
            : (try snake.decodeIfPresent(Int.self, forKey: .reviewCount) ?? 0)

        averageRating = camel.contains(.averageRating)
            ? try camel.decodeIfPresent(Double.self, forKey: .averageRating)
            : try snake.decodeIfPresent(Double.self, forKey: .averageRating)

        createdAt = camel.contains(.createdAt)
            ? try Self.decodeFlexibleDateIfPresent(from: camel, forKey: .createdAt)
            : try Self.decodeFlexibleDateIfPresent(from: snake, forKey: .createdAt)

        updatedAt = camel.contains(.updatedAt)
            ? try Self.decodeFlexibleDateIfPresent(from: camel, forKey: .updatedAt)
            : try Self.decodeFlexibleDateIfPresent(from: snake, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(category, forKey: .category)
        try container.encodeIfPresent(address, forKey: .address)
        try container.encodeIfPresent(city, forKey: .city)
        try container.encode(latitude, forKey: .lat)
        try container.encode(longitude, forKey: .lng)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(status, forKey: .status)
        try container.encode(policyTags, forKey: .policyTags)
        try container.encodeIfPresent(verifiedPolicy, forKey: .verifiedPolicy)
        try container.encodeIfPresent(verifiedAt, forKey: .verifiedAt)
        try container.encodeIfPresent(verifiedBy, forKey: .verifiedBy)
        try container.encode(reviewCount, forKey: .reviewCount)
        try container.encodeIfPresent(averageRating, forKey: .averageRating)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    private static func decodeFlexibleDateIfPresent<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key
    ) throws -> Date? {
        if let date = try? container.decodeIfPresent(Date.self, forKey: key) {
            return date
        }
        if let rawString = try container.decodeIfPresent(String.self, forKey: key) {
            return ISO8601DateFormatter.parseFlexible(rawString)
        }
        return nil
    }

    var publishStatus: AdminSpotPublishStatus? {
        AdminSpotPublishStatus.parse(status)
    }

    var isApproved: Bool {
        publishStatus == .approved
    }

    var isPending: Bool {
        publishStatus == .pending
    }

    var isHospital: Bool {
        category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "hospital"
    }

    var verificationPresentation: SpotVerificationPresentation {
        SpotVerificationPresentation.from(
            verifiedPolicy: verifiedPolicy,
            verifiedAt: verifiedAt,
            verifiedBy: verifiedBy
        )
    }

    var isOfficiallyVerified: Bool {
        verificationPresentation.isVerified
    }

    func categoryDisplayName(isChinese: Bool) -> String {
        let normalized = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let known = PetSpotCategory(rawValue: normalized) {
            return known.displayName(isChinese: isChinese)
        }
        switch normalized {
        case "store": return isChinese ? "洗护门店" : "Shop"
        case "beach": return isChinese ? "海滩" : "Beach"
        case "other": return isChinese ? "其他" : "Other"
        default: return category
        }
    }

    var categorySymbolName: String {
        let normalized = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let known = PetSpotCategory(rawValue: normalized) {
            return known.symbolName
        }
        switch normalized {
        case "store": return "storefront.fill"
        case "beach": return "beach.umbrella.fill"
        default: return "mappin.circle.fill"
        }
    }

    /// Preserves existing publish status/metadata if an endpoint such as `PATCH /verification`
    /// returns a `PetSpotDto`-shaped object without repeating `status` or `createdAt`.
    func preservingStatusIfMissing(from previous: AdminCuratedSpotDto) -> AdminCuratedSpotDto {
        AdminCuratedSpotDto(
            id: id,
            name: name,
            category: category,
            address: address ?? previous.address,
            city: city ?? previous.city,
            latitude: latitude,
            longitude: longitude,
            description: description ?? previous.description,
            source: source,
            status: status ?? previous.status,
            policyTags: policyTags.isEmpty ? previous.policyTags : policyTags,
            verifiedPolicy: verifiedPolicy,
            verifiedAt: verifiedAt,
            verifiedBy: verifiedBy,
            reviewCount: reviewCount,
            averageRating: averageRating,
            createdAt: createdAt ?? previous.createdAt,
            updatedAt: updatedAt ?? previous.updatedAt
        )
    }
}

struct AdminMapSpotsResponseDto: Decodable, Equatable, Sendable {
    let data: [AdminCuratedSpotDto]
    let summary: AdminMapSpotsSummaryDto
    let nextCursor: String?
    let hasMore: Bool

    init(
        data: [AdminCuratedSpotDto],
        summary: AdminMapSpotsSummaryDto,
        nextCursor: String? = nil,
        hasMore: Bool = false
    ) {
        self.data = data
        self.summary = summary
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case summary
        case nextCursor
        case hasMore
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        data = try camel.decodeIfPresent([AdminCuratedSpotDto].self, forKey: .data) ?? []
        summary = try camel.decodeIfPresent(AdminMapSpotsSummaryDto.self, forKey: .summary) ?? .empty
        nextCursor = camel.contains(.nextCursor)
            ? try camel.decodeIfPresent(String.self, forKey: .nextCursor)
            : try snake.decodeIfPresent(String.self, forKey: .nextCursor)
        hasMore = camel.contains(.hasMore)
            ? (try camel.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false)
            : (try snake.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false)
    }
}

// MARK: - Admin Mutation Request DTOs

struct UpdateSpotVerificationRequestDto: Encodable, Equatable, Sendable {
    let clear: Bool?
    let verifiedPolicy: SpotVerifiedPolicyDto?
    let verifiedBy: String?

    private enum CodingKeys: String, CodingKey {
        case clear
        case verifiedPolicy
        case verifiedBy
    }

    init(
        clear: Bool? = nil,
        verifiedPolicy: SpotVerifiedPolicyDto? = nil,
        verifiedBy: String? = nil
    ) {
        self.clear = clear
        self.verifiedPolicy = verifiedPolicy
        self.verifiedBy = verifiedBy
    }

    static func verify(
        policy: SpotVerifiedPolicyDto,
        verifiedBy: String? = nil
    ) -> UpdateSpotVerificationRequestDto {
        let cleanedVerifier = verifiedBy?.trimmingCharacters(in: .whitespacesAndNewlines)
        return UpdateSpotVerificationRequestDto(
            clear: nil,
            verifiedPolicy: policy,
            verifiedBy: (cleanedVerifier?.isEmpty == false) ? cleanedVerifier : nil
        )
    }

    static let clearVerification = UpdateSpotVerificationRequestDto(
        clear: true,
        verifiedPolicy: nil,
        verifiedBy: nil
    )

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(clear, forKey: .clear)
        try container.encodeIfPresent(verifiedPolicy, forKey: .verifiedPolicy)
        try container.encodeIfPresent(verifiedBy, forKey: .verifiedBy)
    }
}

struct UpdateSpotStatusRequestDto: Encodable, Equatable, Sendable {
    let status: String

    init(status: AdminSpotPublishStatus) {
        self.status = status.rawValue
    }
}
