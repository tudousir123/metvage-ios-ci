import Foundation

// MARK: - JSON coding helpers

/// NestJS serializes dates as ISO8601 (usually with fractional seconds).
extension ISO8601DateFormatter {
    static let withFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parseFlexible(_ string: String) -> Date? {
        withFractional.date(from: string) ?? plain.date(from: string)
    }
}

enum MettageJSON {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = ISO8601DateFormatter.parseFlexible(raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unparseable date: \(raw)"
            )
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, enc in
            var container = enc.singleValueContainer()
            try container.encode(ISO8601DateFormatter.withFractional.string(from: date))
        }
        return encoder
    }
}

// MARK: - Remote ID mapping

/// Server users use integer PKs while the local SwiftData models use UUIDs.
/// Deterministic mapping keeps the same server user → same UUID across launches
/// and allows reversing a mapped UUID back to its integer server ID.
enum RemoteIDMapper {
    static func userUUID(from serverId: Int) -> UUID {
        guard serverId > 0 else { return UUID() }
        let hex = String(format: "%032llx", UInt64(serverId))
        let i8 = hex.index(hex.startIndex, offsetBy: 8)
        let i12 = hex.index(i8, offsetBy: 4)
        let i16 = hex.index(i12, offsetBy: 4)
        let i20 = hex.index(i16, offsetBy: 4)
        let formatted = "\(hex[..<i8])-\(hex[i8..<i12])-\(hex[i12..<i16])-\(hex[i16..<i20])-\(hex[i20...])"
        return UUID(uuidString: formatted) ?? UUID()
    }

    static func serverUserId(from uuid: UUID) -> Int? {
        let compact = uuid.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        guard compact.hasPrefix("0000000000000000") else { return nil }
        let tail = compact.dropFirst(16)
        guard let raw = UInt64(tail, radix: 16), raw > 0, raw <= UInt64(Int.max) else {
            return nil
        }
        return Int(raw)
    }
}

// MARK: - Cursor pagination

struct CursorPage<T: Decodable>: Decodable where T: Decodable {
    let data: [T]
    let nextCursor: String?
    let hasMore: Bool
}

// MARK: - Auth

struct LoginResponseDto: Decodable {
    let token: String
    let refreshToken: String
    let tokenExpires: Int?
    let user: UserDto
}

struct RefreshResponseDto: Decodable {
    let token: String
    let refreshToken: String
    let tokenExpires: Int?
}

struct RegisterRequestDto: Encodable {
    let email: String
    let password: String
    let firstName: String
    let lastName: String
    let displayName: String?
    let region: String?
    let locale: String?
}

struct AppleLoginRequestDto: Encodable {
    let idToken: String
    let firstName: String?
    let lastName: String?
}

struct ForgotPasswordRequestDto: Encodable {
    let email: String
}

struct ResetPasswordRequestDto: Encodable {
    let password: String
    let hash: String
}

// MARK: - Users / Pets

struct UserRoleDto: Codable, Equatable, Sendable {
    let id: Int
    let name: String?

    init(id: Int, name: String? = nil) {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let intId = try? container.decode(Int.self, forKey: .id) {
            self.id = intId
        } else if let strId = try? container.decode(String.self, forKey: .id),
                  let parsed = Int(strId.trimmingCharacters(in: .whitespacesAndNewlines)) {
            self.id = parsed
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .id,
                in: container,
                debugDescription: "Expected integer role id"
            )
        }
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
    }
}

struct UserDto: Decodable {
    let id: Int
    let email: String?
    let displayName: String?
    let handle: String?
    let region: String?
    let locale: String?
    let firstName: String?
    let lastName: String?
    let role: UserRoleDto?
    let pets: [PetDto]?
}

struct PetDto: Decodable {
    let id: UUID
    let ownerId: Int
    let nickname: String
    let species: String
    let breed: String?
    let gender: String?
    let birthday: Date?
    let bio: String?
    let avatarUrl: String?
    let avatarColorHex: String?
    let tags: [String]?
    let personality: String?
    let socialStatus: String?
    let todayMood: String?
    let todayMoodUpdatedAt: Date?
    let aiMoodStickers: PetAIMoodStickers?
    let aiAvatarStyle: String?
    let aiGeneratedAt: Date?
    let aiHeroImageUrl: String?
    let aiInteractiveFrames: PetAIInteractiveFrames?
    let aiInteractiveGeneratedAt: Date?
    let aiInteractiveVideos: PetAIInteractiveVideos?
    let followerCount: Int?
    let followingCount: Int?
    let postCount: Int?
    let isFollowing: Bool?
    let createdAt: Date?
}

struct CreatePetRequestDto: Encodable {
    var nickname: String
    var species: String? = nil
    var breed: String? = nil
    var gender: String? = nil
    var birthday: Date? = nil
    var bio: String? = nil
    var avatarUrl: String? = nil
    var avatarColorHex: String? = nil
    var tags: [String]? = nil
    var personality: String? = nil
    var socialStatus: String? = nil
    var todayMood: String? = nil
    var todayMoodUpdatedAt: Date? = nil
}

struct UpdatePetRequestDto: Encodable {
    var nickname: String? = nil
    var species: String? = nil
    var breed: String? = nil
    var gender: String? = nil
    var bio: String? = nil
    var avatarUrl: String? = nil
    var avatarColorHex: String? = nil
    var tags: [String]? = nil
    var personality: String? = nil
    var socialStatus: String? = nil
    var todayMood: String? = nil
    var todayMoodUpdatedAt: Date? = nil
}

// MARK: - Posts / media

struct PostMediaItemDto: Codable, Hashable {
    var id: String
    var kind: String
    var value: String
    var key: String?
    var width: Int?
    var height: Int?
}

struct HydratedPostDto: Decodable {
    let id: UUID
    let authorUserId: Int
    let authorPetId: UUID
    let authorPet: PetDto?
    let linkedPetIds: [UUID]?
    let content: String?
    let mediaItems: [PostMediaItemDto]?
    let visibility: String?
    let locationTag: String?
    let likeCount: Int?
    let commentCount: Int?
    let isLiked: Bool?
    let createdAt: Date?
    let updatedAt: Date?
}

struct CreatePostRequestDto: Encodable {
    var authorPetId: UUID
    var linkedPetIds: [UUID]?
    var content: String?
    var mediaItems: [PostMediaItemDto]?
    var visibility: String?
    var locationTag: String?
    var communityId: String? = nil
}

struct UpdatePostRequestDto: Encodable {
    var content: String?
    var visibility: String?
    var linkedPetIds: [UUID]?
    var locationTag: String?
    var mediaItems: [PostMediaItemDto]?
}

// MARK: - Interactions

struct CommentDto: Decodable {
    let id: UUID
    let postId: UUID
    let authorUserId: Int
    let authorPetId: UUID
    let authorPet: PetDto?
    let content: String?
    let createdAt: Date?
}

struct ToggleLikeRequestDto: Encodable {
    let petId: UUID
}

struct ToggleLikeResponseDto: Decodable {
    let liked: Bool
    let likeCount: Int
}

struct ToggleFollowRequestDto: Encodable {
    let followerPetId: UUID
}

struct ToggleFollowResponseDto: Decodable {
    let following: Bool
    let followerCount: Int
    let followingCount: Int
}

struct CreateCommentRequestDto: Encodable {
    let petId: UUID
    let content: String
}

// MARK: - Feed / Discover

struct DiscoverDto: Decodable {
    let pets: [PetDto]
    let posts: CursorPage<HydratedPostDto>
}

// MARK: - Media presign

struct PresignRequestDto: Encodable {
    let fileName: String
    let mimeType: String
    let fileSize: Int
    let scene: String?
}

struct PresignResponseDto: Decodable {
    let uploadUrl: String
    let objectKey: String
    let cdnUrl: String
    let expiresIn: Int?
    let driver: String?
}

// MARK: - Safety (reports & blocks)

enum SafetyReportTargetType: String, Encodable {
    case post
    case comment
    case pet
    case user
}

struct CreateSafetyReportRequestDto: Encodable {
    let targetType: String
    let targetId: String
    let reason: String
    let details: String?
}

struct SafetyReportResponseDto: Decodable {
    let id: UUID
    let targetType: String
    let targetId: String
    let reason: String
    let details: String?
    let status: String?
    let createdAt: Date?
}

struct BlockUserRequestDto: Encodable {
    let blockedUserId: Int
}

struct UserBlockDto: Decodable, Identifiable, Equatable {
    let blockerUserId: Int
    let blockedUserId: Int
    let createdAt: Date?

    var id: Int { blockedUserId }
}

// MARK: - Map Spots (WGS-84)

enum PetSpotCategory: String, Codable, CaseIterable, Identifiable {
    case park
    case cafe
    case hospital
    case shop
    case hotel

    var id: String { rawValue }

    func displayName(isChinese: Bool) -> String {
        switch self {
        case .park: return isChinese ? "公园" : "Parks"
        case .cafe: return isChinese ? "咖啡馆" : "Cafés"
        case .hospital: return isChinese ? "宠物医院" : "Vets"
        case .shop: return isChinese ? "洗护门店" : "Shops"
        case .hotel: return isChinese ? "宠物酒店" : "Pet Hotels"
        }
    }

    var symbolName: String {
        switch self {
        case .park: return "pawprint.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .hospital: return "cross.case.fill"
        case .shop: return "storefront.fill"
        case .hotel: return "bed.double.fill"
        }
    }
}

enum PetSpotPolicyTag: String, CaseIterable, Identifiable, Codable {
    case indoorOk = "indoor_ok"
    case outdoorOnly = "outdoor_only"
    case largeDogOk = "large_dog_ok"
    case catFriendly = "cat_friendly"
    case strollerOk = "stroller_ok"
    case noPetFee = "no_pet_fee"
    case waterBowls = "water_bowls"
    case fenced = "fenced"
    case offLeash = "off_leash"
    case sizeZones = "size_zones"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .indoorOk: return isChinese ? "可进室内" : "Indoor OK"
        case .outdoorOnly: return isChinese ? "仅限户外" : "Outdoor Only"
        case .largeDogOk: return isChinese ? "欢迎大型犬" : "Large Dogs OK"
        case .catFriendly: return isChinese ? "支持猫咪" : "Cat Friendly"
        case .strollerOk: return isChinese ? "推车无障碍" : "Stroller OK"
        case .noPetFee: return isChinese ? "免清洁费" : "No Pet Fee"
        case .waterBowls: return isChinese ? "提供水碗" : "Water Bowls"
        case .fenced: return isChinese ? "全围栏" : "Fenced"
        case .offLeash: return isChinese ? "免牵绳区" : "Off-Leash"
        case .sizeZones: return isChinese ? "大小犬分区" : "Size Zones"
        }
    }

    var symbolName: String {
        switch self {
        case .indoorOk: return "house.fill"
        case .outdoorOnly: return "sun.max.fill"
        case .largeDogOk: return "pawprint.fill"
        case .catFriendly: return "cat.fill"
        case .strollerOk: return "stroller.fill"
        case .noPetFee: return "yensign.circle"
        case .waterBowls: return "drop.fill"
        case .fenced: return "square.grid.2x2"
        case .offLeash: return "wind"
        case .sizeZones: return "person.2.fill"
        }
    }

    static func matched(from rawTags: [String]) -> [PetSpotPolicyTag] {
        var result: [PetSpotPolicyTag] = []
        var seen: Set<PetSpotPolicyTag> = []
        for raw in rawTags {
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mapped: PetSpotPolicyTag?
            if let exact = PetSpotPolicyTag(rawValue: normalized) {
                mapped = exact
            } else {
                switch normalized {
                case "cat-friendly": mapped = .catFriendly
                case "off-leash": mapped = .offLeash
                case "dog-friendly": mapped = .largeDogOk
                case "fenced": mapped = .fenced
                case "water-bowls": mapped = .waterBowls
                default: mapped = nil
                }
            }
            if let tag = mapped, !seen.contains(tag) {
                seen.insert(tag)
                result.append(tag)
            }
        }
        return result
    }
}

enum SpotReviewQuickTag: String, CaseIterable, Identifiable, Codable {
    case largeDogWelcome = "large_dog_welcome"
    case strollerFriendly = "stroller_friendly"
    case cleanLawn = "clean_lawn"
    case petFeeRequired = "pet_fee_required"
    case indoorAllowed = "indoor_allowed"
    case waterProvided = "water_provided"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .largeDogWelcome: return isChinese ? "欢迎大型犬" : "Large Dogs Welcome"
        case .strollerFriendly: return isChinese ? "推车友好" : "Stroller Friendly"
        case .cleanLawn: return isChinese ? "草坪干净" : "Clean Lawn"
        case .petFeeRequired: return isChinese ? "收清洁费" : "Pet Fee Required"
        case .indoorAllowed: return isChinese ? "可进室内" : "Indoor Allowed"
        case .waterProvided: return isChinese ? "有水碗" : "Water Provided"
        }
    }

    static func label(for raw: String, isChinese: Bool) -> String {
        if let tag = SpotReviewQuickTag(rawValue: raw) {
            return tag.label(isChinese: isChinese)
        }
        return raw
    }
}

struct PetSpotDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let source: String
    let latitude: Double
    let longitude: Double
    let address: String?
    let city: String?
    let petFriendlyNotes: String?
    let tags: [String]?
    let attribution: String?
    let distanceMeters: Double?
    let averageRating: Double?
    let reviewCount: Int?
    let verifiedPolicy: SpotVerifiedPolicyDto?
    let verifiedAt: Date?
    let verifiedBy: String?

    init(
        id: String,
        name: String,
        category: String,
        source: String,
        latitude: Double,
        longitude: Double,
        address: String?,
        city: String?,
        petFriendlyNotes: String?,
        tags: [String]?,
        attribution: String?,
        distanceMeters: Double?,
        averageRating: Double?,
        reviewCount: Int?,
        verifiedPolicy: SpotVerifiedPolicyDto? = nil,
        verifiedAt: Date? = nil,
        verifiedBy: String? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.source = source
        self.latitude = latitude
        self.longitude = longitude
        self.address = address
        self.city = city
        self.petFriendlyNotes = petFriendlyNotes
        self.tags = tags
        self.attribution = attribution
        self.distanceMeters = distanceMeters
        self.averageRating = averageRating
        self.reviewCount = reviewCount
        self.verifiedPolicy = verifiedPolicy
        self.verifiedAt = verifiedAt
        self.verifiedBy = verifiedBy
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, category, source, latitude, longitude
        case address, city, petFriendlyNotes, tags, attribution
        case distanceMeters, averageRating, reviewCount
        case verifiedPolicy, verifiedAt, verifiedBy
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case verifiedPolicy = "verified_policy"
        case verifiedAt = "verified_at"
        case verifiedBy = "verified_by"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        id = try camel.decode(String.self, forKey: .id)
        name = try camel.decode(String.self, forKey: .name)
        category = try camel.decode(String.self, forKey: .category)
        source = try camel.decode(String.self, forKey: .source)
        latitude = try camel.decode(Double.self, forKey: .latitude)
        longitude = try camel.decode(Double.self, forKey: .longitude)
        address = try camel.decodeIfPresent(String.self, forKey: .address)
        city = try camel.decodeIfPresent(String.self, forKey: .city)
        petFriendlyNotes = try camel.decodeIfPresent(String.self, forKey: .petFriendlyNotes)
        tags = try camel.decodeIfPresent([String].self, forKey: .tags)
        attribution = try camel.decodeIfPresent(String.self, forKey: .attribution)
        distanceMeters = try camel.decodeIfPresent(Double.self, forKey: .distanceMeters)
        averageRating = try camel.decodeIfPresent(Double.self, forKey: .averageRating)
        reviewCount = try camel.decodeIfPresent(Int.self, forKey: .reviewCount)

        verifiedPolicy = camel.contains(.verifiedPolicy)
            ? try camel.decodeIfPresent(SpotVerifiedPolicyDto.self, forKey: .verifiedPolicy)
            : try snake.decodeIfPresent(SpotVerifiedPolicyDto.self, forKey: .verifiedPolicy)
        verifiedAt = camel.contains(.verifiedAt)
            ? try camel.decodeIfPresent(Date.self, forKey: .verifiedAt)
            : try snake.decodeIfPresent(Date.self, forKey: .verifiedAt)
        verifiedBy = camel.contains(.verifiedBy)
            ? try camel.decodeIfPresent(String.self, forKey: .verifiedBy)
            : try snake.decodeIfPresent(String.self, forKey: .verifiedBy)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(category, forKey: .category)
        try container.encode(source, forKey: .source)
        try container.encode(latitude, forKey: .latitude)
        try container.encode(longitude, forKey: .longitude)
        try container.encodeIfPresent(address, forKey: .address)
        try container.encodeIfPresent(city, forKey: .city)
        try container.encodeIfPresent(petFriendlyNotes, forKey: .petFriendlyNotes)
        try container.encodeIfPresent(tags, forKey: .tags)
        try container.encodeIfPresent(attribution, forKey: .attribution)
        try container.encodeIfPresent(distanceMeters, forKey: .distanceMeters)
        try container.encodeIfPresent(averageRating, forKey: .averageRating)
        try container.encodeIfPresent(reviewCount, forKey: .reviewCount)
        try container.encodeIfPresent(verifiedPolicy, forKey: .verifiedPolicy)
        try container.encodeIfPresent(verifiedAt, forKey: .verifiedAt)
        try container.encodeIfPresent(verifiedBy, forKey: .verifiedBy)
    }

    var spotCategory: PetSpotCategory {
        PetSpotCategory(rawValue: category) ?? .park
    }

    var policyTags: [PetSpotPolicyTag] {
        PetSpotPolicyTag.matched(from: tags ?? [])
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
}

extension SpotVerificationFilter {
    func matches(_ spot: PetSpotDto) -> Bool {
        matches(verifiedPolicy: spot.verifiedPolicy, verifiedAt: spot.verifiedAt)
    }

    func filter(_ spots: [PetSpotDto]) -> [PetSpotDto] {
        filter(spots, policy: \.verifiedPolicy, verifiedAt: \.verifiedAt)
    }
}

struct MapSpotsResponseDto: Decodable {
    let items: [PetSpotDto]
}

struct CreateMapSpotRequestDto: Encodable {
    let name: String
    let category: String
    let latitude: Double
    let longitude: Double
    let address: String?
    let city: String?
    let petFriendlyNotes: String?
    let tags: [String]?
}

// MARK: - Map Spot Reviews

struct SpotReviewAuthorPetDto: Decodable, Equatable {
    let id: UUID
    let nickname: String
    let avatarUrl: String?
    let avatarColorHex: String?
    let species: String?
    let breed: String?
    let aiMoodStickers: PetAIMoodStickers?

    init(
        id: UUID,
        nickname: String,
        avatarUrl: String? = nil,
        avatarColorHex: String? = nil,
        species: String? = nil,
        breed: String? = nil,
        aiMoodStickers: PetAIMoodStickers? = nil
    ) {
        self.id = id
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.avatarColorHex = avatarColorHex
        self.species = species
        self.breed = breed
        self.aiMoodStickers = aiMoodStickers
    }
}

struct PetSpotReviewDto: Decodable, Identifiable, Equatable {
    let id: String
    let spotId: String
    let authorUserId: Int
    let authorPetId: UUID?
    let authorPet: SpotReviewAuthorPetDto?
    let rating: Int
    let content: String
    let photoUrls: [String]
    let quickTags: [String]
    let createdAt: Date?

    init(
        id: String,
        spotId: String,
        authorUserId: Int,
        authorPetId: UUID? = nil,
        authorPet: SpotReviewAuthorPetDto? = nil,
        rating: Int,
        content: String,
        photoUrls: [String] = [],
        quickTags: [String] = [],
        createdAt: Date? = nil
    ) {
        self.id = id
        self.spotId = spotId
        self.authorUserId = authorUserId
        self.authorPetId = authorPetId
        self.authorPet = authorPet
        self.rating = rating
        self.content = content
        self.photoUrls = photoUrls
        self.quickTags = quickTags
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, spotId, authorUserId, authorPetId, authorPet
        case rating, content, photoUrls, quickTags, createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        spotId = try container.decode(String.self, forKey: .spotId)
        authorUserId = try container.decode(Int.self, forKey: .authorUserId)
        authorPetId = try container.decodeIfPresent(UUID.self, forKey: .authorPetId)
        authorPet = try container.decodeIfPresent(SpotReviewAuthorPetDto.self, forKey: .authorPet)
        rating = try container.decode(Int.self, forKey: .rating)
        content = try container.decode(String.self, forKey: .content)
        photoUrls = try container.decodeIfPresent([String].self, forKey: .photoUrls) ?? []
        quickTags = try container.decodeIfPresent([String].self, forKey: .quickTags) ?? []
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

struct SpotReviewSummaryDto: Decodable, Equatable {
    let averageRating: Double?
    let reviewCount: Int
}

struct SpotReviewsResponseDto: Decodable {
    let summary: SpotReviewSummaryDto
    let data: [PetSpotReviewDto]
    let nextCursor: String?
    let hasMore: Bool
}

struct CreateSpotReviewRequestDto: Encodable {
    let rating: Int
    let content: String
    let authorPetId: String?
    let photoUrls: [String]?
    let quickTags: [String]?

    init(
        rating: Int,
        content: String,
        authorPetId: String? = nil,
        photoUrls: [String]? = nil,
        quickTags: [String]? = nil
    ) {
        self.rating = rating
        self.content = content
        self.authorPetId = authorPetId?.lowercased()
        self.photoUrls = photoUrls
        self.quickTags = quickTags
    }
}

struct CreateSpotReviewResponseDto: Decodable {
    let review: PetSpotReviewDto?
    let summary: SpotReviewSummaryDto?
    let id: String?
    let spotId: String?
    let authorUserId: Int?
    let authorPetId: UUID?
    let authorPet: SpotReviewAuthorPetDto?
    let rating: Int?
    let content: String?
    let photoUrls: [String]?
    let quickTags: [String]?
    let createdAt: Date?

    var resolvedReview: PetSpotReviewDto? {
        if let review { return review }
        guard let id, let spotId, let authorUserId, let rating, let content else { return nil }
        return PetSpotReviewDto(
            id: id,
            spotId: spotId,
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            authorPet: authorPet,
            rating: rating,
            content: content,
            photoUrls: photoUrls ?? [],
            quickTags: quickTags ?? [],
            createdAt: createdAt
        )
    }
}

// MARK: - Walk Sessions

struct WalkRoutePointDto: Codable, Equatable {
    let lat: Double
    let lng: Double
    let timestamp: String?
}

struct WalkPhotoSpotDto: Codable, Equatable {
    let lat: Double
    let lng: Double
    let mediaUrl: String
    let objectKey: String?
}

struct CreateWalkRequestDto: Encodable {
    let petIds: [UUID]
    let startedAt: Date
    let endedAt: Date
    let distanceMeters: Double
    let durationSeconds: Int
    let visibility: String
    let trimHomePrivacy: Bool
    let routePoints: [WalkRoutePointDto]
    let photoSpots: [WalkPhotoSpotDto]?
    let caption: String?
    let createPost: Bool

    private enum CodingKeys: String, CodingKey {
        case petIds, startedAt, endedAt, distanceMeters, durationSeconds
        case visibility, trimHomePrivacy, routePoints, photoSpots, caption, createPost
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // PostgreSQL & JS backend compare UUID strings in lowercase; Swift's UUID.uuidString is uppercase.
        try container.encode(petIds.map { $0.uuidString.lowercased() }, forKey: .petIds)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(endedAt, forKey: .endedAt)
        try container.encode(distanceMeters, forKey: .distanceMeters)
        try container.encode(durationSeconds, forKey: .durationSeconds)
        try container.encode(visibility, forKey: .visibility)
        try container.encode(trimHomePrivacy, forKey: .trimHomePrivacy)
        try container.encode(routePoints, forKey: .routePoints)
        try container.encodeIfPresent(photoSpots, forKey: .photoSpots)
        try container.encodeIfPresent(caption, forKey: .caption)
        try container.encode(createPost, forKey: .createPost)
    }
}

struct WalkSessionDto: Decodable, Identifiable, Equatable {
    let id: String
    let petIds: [UUID]
    let startedAt: Date?
    let endedAt: Date?
    let distanceMeters: Double
    let durationSeconds: Int
    let visibility: String
    let trimHomePrivacy: Bool
    let routePoints: [WalkRoutePointDto]?
    let publicRoutePoints: [WalkRoutePointDto]?
    let photoSpots: [WalkPhotoSpotDto]?
    let caption: String?
    let postId: UUID?
    let createdAt: Date?
}

struct WalkSessionsResponseDto: Decodable {
    let items: [WalkSessionDto]
}

// MARK: - Species Requests

struct CreateSpeciesRequestDto: Encodable {
    let speciesName: String
    let note: String?
}

struct SpeciesRequestResponseDto: Decodable, Identifiable {
    let id: String
    let speciesName: String
    let status: String
    let createdAt: Date?
}
