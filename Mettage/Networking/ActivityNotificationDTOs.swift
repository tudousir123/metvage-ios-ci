import Foundation

// MARK: - Activity Notification Enums (GET /api/v1/notifications & POST /read)

/// Notification event type with safe forward-compatible degradation for unknown server values.
enum ActivityNotificationType: Equatable, Hashable, Codable, Sendable {
    case comment
    case postLike
    case petFollow
    case familyJoined
    case unknown(String)

    init(rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "comment":
            self = .comment
        case "post_like", "postlike":
            self = .postLike
        case "pet_follow", "petfollow":
            self = .petFollow
        case "family_joined", "familyjoined":
            self = .familyJoined
        default:
            self = .unknown(trimmed)
        }
    }

    var rawValue: String {
        switch self {
        case .comment:
            return "comment"
        case .postLike:
            return "post_like"
        case .petFollow:
            return "pet_follow"
        case .familyJoined:
            return "family_joined"
        case .unknown(let raw):
            return raw
        }
    }

    var defaultCategory: ActivityNotificationCategory {
        switch self {
        case .comment:
            return .comment
        case .postLike:
            return .like
        case .petFollow:
            return .follow
        case .familyJoined:
            return .family
        case .unknown:
            return .all
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        self = ActivityNotificationType(rawValue: raw)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum ActivityNotificationCategory: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case all
    case comment
    case like
    case follow
    case family

    var id: String { rawValue }

    static func resolve(
        rawValue: String?,
        fallbackType: ActivityNotificationType
    ) -> ActivityNotificationCategory {
        guard let raw = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return fallbackType.defaultCategory
        }
        if let exact = ActivityNotificationCategory(rawValue: raw) {
            return exact
        }
        switch raw {
        case "post_like", "likes":
            return .like
        case "pet_follow", "follows":
            return .follow
        case "family_joined":
            return .family
        case "comments":
            return .comment
        default:
            return fallbackType.defaultCategory
        }
    }
}

// MARK: - Shared Decoding Helpers

private enum ActivityNotificationCodingHelper {
    static func decodeOptionalDate<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) -> Date? {
        if camel.contains(camelKey) {
            return decodeOptionalDateValue(from: camel, forKey: camelKey)
        }
        if snake.contains(snakeKey) {
            return decodeOptionalDateValue(from: snake, forKey: snakeKey)
        }
        return nil
    }

    private static func decodeOptionalDateValue<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) -> Date? {
        if (try? container.decodeNil(forKey: key)) == true {
            return nil
        }
        if let raw = try? container.decode(String.self, forKey: key) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            return ISO8601DateFormatter.parseFlexible(trimmed)
        }
        return try? container.decode(Date.self, forKey: key)
    }

    static func decodeString<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> String? {
        if camel.contains(camelKey) {
            return try camel.decodeIfPresent(String.self, forKey: camelKey)
        }
        return try snake.decodeIfPresent(String.self, forKey: snakeKey)
    }

    static func decodeInt<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> Int? {
        if camel.contains(camelKey) {
            return try camel.decodeIfPresent(Int.self, forKey: camelKey)
        }
        return try snake.decodeIfPresent(Int.self, forKey: snakeKey)
    }

    static func decodeBool<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> Bool? {
        if camel.contains(camelKey) {
            return try camel.decodeIfPresent(Bool.self, forKey: camelKey)
        }
        return try snake.decodeIfPresent(Bool.self, forKey: snakeKey)
    }
}

// MARK: - Counts DTO

struct ActivityNotificationCountsDto: Codable, Equatable, Sendable {
    var comment: Int
    var like: Int
    var follow: Int
    var family: Int

    static let zero = ActivityNotificationCountsDto()

    var total: Int {
        comment + like + follow + family
    }

    var likesAndFollows: Int {
        like + follow
    }

    init(
        comment: Int = 0,
        like: Int = 0,
        follow: Int = 0,
        family: Int = 0
    ) {
        self.comment = max(0, comment)
        self.like = max(0, like)
        self.follow = max(0, follow)
        self.family = max(0, family)
    }

    subscript(_ category: ActivityNotificationCategory) -> Int {
        switch category {
        case .all:
            return total
        case .comment:
            return comment
        case .like:
            return like
        case .follow:
            return follow
        case .family:
            return family
        }
    }

    mutating func decrement(category: ActivityNotificationCategory, by amount: Int = 1) {
        let delta = max(0, amount)
        guard delta > 0 else { return }
        switch category {
        case .comment:
            comment = max(0, comment - delta)
        case .like:
            like = max(0, like - delta)
        case .follow:
            follow = max(0, follow - delta)
        case .family:
            family = max(0, family - delta)
        case .all:
            break
        }
    }

    mutating func increment(category: ActivityNotificationCategory, by amount: Int = 1) {
        let delta = max(0, amount)
        guard delta > 0 else { return }
        switch category {
        case .comment:
            comment += delta
        case .like:
            like += delta
        case .follow:
            follow += delta
        case .family:
            family += delta
        case .all:
            break
        }
    }

    mutating func clear(category: ActivityNotificationCategory) {
        switch category {
        case .comment:
            comment = 0
        case .like:
            like = 0
        case .follow:
            follow = 0
        case .family:
            family = 0
        case .all:
            self = .zero
        }
    }

    private enum CodingKeys: String, CodingKey {
        case comment
        case like
        case follow
        case family
    }

    private enum FallbackCodingKeys: String, CodingKey {
        case postLike = "post_like"
        case petFollow = "pet_follow"
        case familyJoined = "family_joined"
    }

    init(from decoder: Decoder) throws {
        let primary = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = try decoder.container(keyedBy: FallbackCodingKeys.self)

        comment = max(0, try primary.decodeIfPresent(Int.self, forKey: .comment) ?? 0)
        if primary.contains(.like) {
            like = max(0, try primary.decodeIfPresent(Int.self, forKey: .like) ?? 0)
        } else {
            like = max(0, try fallback.decodeIfPresent(Int.self, forKey: .postLike) ?? 0)
        }
        if primary.contains(.follow) {
            follow = max(0, try primary.decodeIfPresent(Int.self, forKey: .follow) ?? 0)
        } else {
            follow = max(0, try fallback.decodeIfPresent(Int.self, forKey: .petFollow) ?? 0)
        }
        if primary.contains(.family) {
            family = max(0, try primary.decodeIfPresent(Int.self, forKey: .family) ?? 0)
        } else {
            family = max(0, try fallback.decodeIfPresent(Int.self, forKey: .familyJoined) ?? 0)
        }
    }
}

// MARK: - Notification Item DTO

struct ActivityNotificationItemDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let type: ActivityNotificationType
    let category: ActivityNotificationCategory
    let actorUserId: Int?
    let actorDisplayName: String
    let actorHandle: String?
    let postId: String?
    let petId: String?
    let petNickname: String?
    let entityId: String?
    let title: String
    let previewText: String?
    var isRead: Bool
    var readAt: Date?
    let createdAt: Date

    var postUUID: UUID? {
        guard let trimmed = postId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    var petUUID: UUID? {
        guard let trimmed = petId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    var actorUserUUID: UUID? {
        guard let actorUserId, actorUserId > 0 else { return nil }
        return RemoteIDMapper.userUUID(from: actorUserId)
    }

    init(
        id: String,
        type: ActivityNotificationType,
        category: ActivityNotificationCategory? = nil,
        actorUserId: Int? = nil,
        actorDisplayName: String = "",
        actorHandle: String? = nil,
        postId: String? = nil,
        petId: String? = nil,
        petNickname: String? = nil,
        entityId: String? = nil,
        title: String = "",
        previewText: String? = nil,
        isRead: Bool = false,
        readAt: Date? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.id = id
        self.type = type
        self.category = category ?? type.defaultCategory
        self.actorUserId = actorUserId
        self.actorDisplayName = actorDisplayName
        self.actorHandle = actorHandle
        self.postId = postId
        self.petId = petId
        self.petNickname = petNickname
        self.entityId = entityId
        self.title = title
        self.previewText = previewText
        self.isRead = isRead
        self.readAt = readAt
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case category
        case actorUserId
        case actorDisplayName
        case actorHandle
        case postId
        case petId
        case petNickname
        case entityId
        case title
        case previewText
        case isRead
        case readAt
        case createdAt
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case actorUserId = "actor_user_id"
        case actorDisplayName = "actor_display_name"
        case actorHandle = "actor_handle"
        case postId = "post_id"
        case petId = "pet_id"
        case petNickname = "pet_nickname"
        case entityId = "entity_id"
        case previewText = "preview_text"
        case isRead = "is_read"
        case readAt = "read_at"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        id = try camel.decode(String.self, forKey: .id)
        let rawType = try camel.decodeIfPresent(String.self, forKey: .type) ?? ""
        let resolvedType = ActivityNotificationType(rawValue: rawType)
        type = resolvedType

        let rawCategory = try camel.decodeIfPresent(String.self, forKey: .category)
        category = ActivityNotificationCategory.resolve(
            rawValue: rawCategory,
            fallbackType: resolvedType
        )

        actorUserId = try ActivityNotificationCodingHelper.decodeInt(
            camel: camel,
            camelKey: .actorUserId,
            snake: snake,
            snakeKey: .actorUserId
        )
        actorDisplayName = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .actorDisplayName,
            snake: snake,
            snakeKey: .actorDisplayName
        ) ?? ""
        actorHandle = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .actorHandle,
            snake: snake,
            snakeKey: .actorHandle
        )
        postId = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .postId,
            snake: snake,
            snakeKey: .postId
        )
        petId = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .petId,
            snake: snake,
            snakeKey: .petId
        )
        petNickname = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .petNickname,
            snake: snake,
            snakeKey: .petNickname
        )
        entityId = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .entityId,
            snake: snake,
            snakeKey: .entityId
        )
        title = try camel.decodeIfPresent(String.self, forKey: .title) ?? ""
        previewText = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .previewText,
            snake: snake,
            snakeKey: .previewText
        )
        isRead = try ActivityNotificationCodingHelper.decodeBool(
            camel: camel,
            camelKey: .isRead,
            snake: snake,
            snakeKey: .isRead
        ) ?? false
        readAt = ActivityNotificationCodingHelper.decodeOptionalDate(
            camel: camel,
            camelKey: .readAt,
            snake: snake,
            snakeKey: .readAt
        )
        createdAt = ActivityNotificationCodingHelper.decodeOptionalDate(
            camel: camel,
            camelKey: .createdAt,
            snake: snake,
            snakeKey: .createdAt
        ) ?? Date(timeIntervalSince1970: 0)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(category, forKey: .category)
        try container.encodeIfPresent(actorUserId, forKey: .actorUserId)
        try container.encode(actorDisplayName, forKey: .actorDisplayName)
        try container.encodeIfPresent(actorHandle, forKey: .actorHandle)
        try container.encodeIfPresent(postId, forKey: .postId)
        try container.encodeIfPresent(petId, forKey: .petId)
        try container.encodeIfPresent(petNickname, forKey: .petNickname)
        try container.encodeIfPresent(entityId, forKey: .entityId)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(previewText, forKey: .previewText)
        try container.encode(isRead, forKey: .isRead)
        try container.encodeIfPresent(readAt, forKey: .readAt)
        try container.encode(createdAt, forKey: .createdAt)
    }

    /// Pure conversion from a legacy `CommentInboxItemDTO` for 404 fallback compatibility.
    static func fromLegacyCommentInboxItem(_ item: CommentInboxItemDTO) -> ActivityNotificationItemDto {
        let actorName = item.commenterPetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetPetName = item.postAuthorPetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle: String = {
            let speaker = actorName.isEmpty ? "毛孩子" : actorName
            if !targetPetName.isEmpty {
                return "\(speaker) 评论了 \(targetPetName) 的动态"
            }
            return "\(speaker) 评论了你的动态"
        }()

        let commentBody = item.commentContent.trimmingCharacters(in: .whitespacesAndNewlines)
        let postPreview = item.postContentPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPreview: String? = {
            if !commentBody.isEmpty { return commentBody }
            if !postPreview.isEmpty { return postPreview }
            return nil
        }()

        let normalizedPostId = item.postId.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPetId = item.commenterPetId.trimmingCharacters(in: .whitespacesAndNewlines)

        return ActivityNotificationItemDto(
            id: item.commentId,
            type: .comment,
            category: .comment,
            actorUserId: nil,
            actorDisplayName: actorName,
            actorHandle: nil,
            postId: normalizedPostId.isEmpty ? nil : normalizedPostId,
            petId: normalizedPetId.isEmpty ? nil : normalizedPetId,
            petNickname: targetPetName.isEmpty ? nil : targetPetName,
            entityId: item.commentId,
            title: resolvedTitle,
            previewText: resolvedPreview,
            isRead: item.isRead,
            readAt: nil,
            createdAt: item.createdAt
        )
    }
}

// MARK: - List Response DTO

struct ActivityNotificationsResponseDto: Decodable, Equatable, Sendable {
    let data: [ActivityNotificationItemDto]
    let unreadCount: Int
    let countsByCategory: ActivityNotificationCountsDto
    let nextCursor: String?
    let hasMore: Bool

    init(
        data: [ActivityNotificationItemDto] = [],
        unreadCount: Int = 0,
        countsByCategory: ActivityNotificationCountsDto = .zero,
        nextCursor: String? = nil,
        hasMore: Bool = false
    ) {
        self.data = data
        self.unreadCount = max(0, unreadCount)
        self.countsByCategory = countsByCategory
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case unreadCount
        case countsByCategory
        case nextCursor
        case hasMore
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case unreadCount = "unread_count"
        case countsByCategory = "counts_by_category"
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        data = try camel.decodeIfPresent([ActivityNotificationItemDto].self, forKey: .data) ?? []
        unreadCount = max(
            0,
            try ActivityNotificationCodingHelper.decodeInt(
                camel: camel,
                camelKey: .unreadCount,
                snake: snake,
                snakeKey: .unreadCount
            ) ?? 0
        )
        if camel.contains(.countsByCategory) {
            countsByCategory = try camel.decodeIfPresent(ActivityNotificationCountsDto.self, forKey: .countsByCategory) ?? .zero
        } else {
            countsByCategory = try snake.decodeIfPresent(ActivityNotificationCountsDto.self, forKey: .countsByCategory) ?? .zero
        }
        nextCursor = try ActivityNotificationCodingHelper.decodeString(
            camel: camel,
            camelKey: .nextCursor,
            snake: snake,
            snakeKey: .nextCursor
        )
        hasMore = try ActivityNotificationCodingHelper.decodeBool(
            camel: camel,
            camelKey: .hasMore,
            snake: snake,
            snakeKey: .hasMore
        ) ?? false
    }

    /// Pure conversion from legacy `CommentInboxResponseDTO` when `/api/v1/notifications` returns 404.
    static func fromLegacyCommentInbox(_ legacy: CommentInboxResponseDTO) -> ActivityNotificationsResponseDto {
        let unread = max(0, legacy.unreadCount)
        return ActivityNotificationsResponseDto(
            data: legacy.data.map(ActivityNotificationItemDto.fromLegacyCommentInboxItem),
            unreadCount: unread,
            countsByCategory: ActivityNotificationCountsDto(comment: unread, like: 0, follow: 0, family: 0),
            nextCursor: legacy.nextCursor,
            hasMore: legacy.hasMore
        )
    }
}

// MARK: - Unread Summary DTO

struct ActivityUnreadSummaryDto: Decodable, Equatable, Sendable {
    let unreadCount: Int
    let countsByCategory: ActivityNotificationCountsDto

    init(
        unreadCount: Int = 0,
        countsByCategory: ActivityNotificationCountsDto = .zero
    ) {
        self.unreadCount = max(0, unreadCount)
        self.countsByCategory = countsByCategory
    }

    private enum CodingKeys: String, CodingKey {
        case unreadCount
        case countsByCategory
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case unreadCount = "unread_count"
        case countsByCategory = "counts_by_category"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        unreadCount = max(
            0,
            try ActivityNotificationCodingHelper.decodeInt(
                camel: camel,
                camelKey: .unreadCount,
                snake: snake,
                snakeKey: .unreadCount
            ) ?? 0
        )
        if camel.contains(.countsByCategory) {
            countsByCategory = try camel.decodeIfPresent(ActivityNotificationCountsDto.self, forKey: .countsByCategory) ?? .zero
        } else {
            countsByCategory = try snake.decodeIfPresent(ActivityNotificationCountsDto.self, forKey: .countsByCategory) ?? .zero
        }
    }

    static func fromLegacyCommentInbox(_ legacy: CommentInboxResponseDTO) -> ActivityUnreadSummaryDto {
        let unread = max(0, legacy.unreadCount)
        return ActivityUnreadSummaryDto(
            unreadCount: unread,
            countsByCategory: ActivityNotificationCountsDto(comment: unread, like: 0, follow: 0, family: 0)
        )
    }
}

// MARK: - Mark Read Request & Response DTOs

/// Strictly mutually-exclusive request payload for `POST /api/v1/notifications/read`.
/// Construct only through `.ids(...)`, `.category(...)`, or `.markAll`.
struct MarkNotificationsReadRequestDto: Encodable, Equatable, Sendable {
    static let maxBatchSize = 100

    let notificationIds: [String]?
    let category: String?
    let markAll: Bool?

    private init(
        notificationIds: [String]?,
        category: String?,
        markAll: Bool?
    ) {
        self.notificationIds = notificationIds
        self.category = category
        self.markAll = markAll
    }

    /// Marks specific notification UUIDs as read (trimmed, lowercased, deduplicated).
    /// Returns `nil` when `rawIds` is empty, contains any invalid UUID, or exceeds `maxBatchSize` (100)
    /// after deduplication (never silently truncates or forwards malformed IDs).
    static func ids(_ rawIds: [String]) -> MarkNotificationsReadRequestDto? {
        guard !rawIds.isEmpty else { return nil }
        var seen = Set<String>()
        var normalized: [String] = []
        normalized.reserveCapacity(min(rawIds.count, maxBatchSize))

        for raw in rawIds {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let parsedUUID = UUID(uuidString: cleaned) else {
                return nil
            }
            let canonical = parsedUUID.uuidString.lowercased()
            if seen.insert(canonical).inserted {
                if normalized.count >= maxBatchSize {
                    return nil
                }
                normalized.append(canonical)
            }
        }
        guard !normalized.isEmpty else { return nil }
        return MarkNotificationsReadRequestDto(
            notificationIds: normalized,
            category: nil,
            markAll: nil
        )
    }

    /// Marks a specific category as read. Passing `.all` cleanly normalizes to `.markAll`
    /// because the server rejects `"category": "all"`.
    static func category(_ category: ActivityNotificationCategory) -> MarkNotificationsReadRequestDto {
        if category == .all {
            return .markAll
        }
        return MarkNotificationsReadRequestDto(
            notificationIds: nil,
            category: category.rawValue,
            markAll: nil
        )
    }

    /// Marks every visible unread notification as read.
    static let markAll = MarkNotificationsReadRequestDto(
        notificationIds: nil,
        category: nil,
        markAll: true
    )

    var isValid: Bool {
        let hasValidIds: Bool = {
            guard let ids = notificationIds, !ids.isEmpty, ids.count <= Self.maxBatchSize else {
                return false
            }
            return ids.allSatisfy { UUID(uuidString: $0) != nil }
        }()
        let hasValidCategory: Bool = {
            guard let category, let parsed = ActivityNotificationCategory(rawValue: category) else {
                return false
            }
            return parsed != .all
        }()
        let hasMarkAll = (markAll == true)
        let activeBranches = [hasValidIds, hasValidCategory, hasMarkAll].filter { $0 }.count
        return activeBranches == 1
    }

    private enum CodingKeys: String, CodingKey {
        case notificationIds
        case category
        case markAll
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let notificationIds {
            try container.encode(notificationIds, forKey: .notificationIds)
        } else if let category {
            try container.encode(category, forKey: .category)
        } else if markAll == true {
            try container.encode(true, forKey: .markAll)
        }
    }
}

struct MarkNotificationsReadResponseDto: Decodable, Equatable, Sendable {
    let updatedCount: Int
    let unreadCount: Int
    let countsByCategory: ActivityNotificationCountsDto

    init(
        updatedCount: Int = 0,
        unreadCount: Int = 0,
        countsByCategory: ActivityNotificationCountsDto = .zero
    ) {
        self.updatedCount = max(0, updatedCount)
        self.unreadCount = max(0, unreadCount)
        self.countsByCategory = countsByCategory
    }

    private enum CodingKeys: String, CodingKey {
        case updatedCount
        case unreadCount
        case countsByCategory
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case updatedCount = "updated_count"
        case unreadCount = "unread_count"
        case countsByCategory = "counts_by_category"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        updatedCount = max(
            0,
            try ActivityNotificationCodingHelper.decodeInt(
                camel: camel,
                camelKey: .updatedCount,
                snake: snake,
                snakeKey: .updatedCount
            ) ?? 0
        )
        unreadCount = max(
            0,
            try ActivityNotificationCodingHelper.decodeInt(
                camel: camel,
                camelKey: .unreadCount,
                snake: snake,
                snakeKey: .unreadCount
            ) ?? 0
        )
        if camel.contains(.countsByCategory) {
            countsByCategory = try camel.decodeIfPresent(ActivityNotificationCountsDto.self, forKey: .countsByCategory) ?? .zero
        } else {
            countsByCategory = try snake.decodeIfPresent(ActivityNotificationCountsDto.self, forKey: .countsByCategory) ?? .zero
        }
    }

    static func fromLegacyCommentInboxRead(_ legacy: MarkCommentInboxReadResponseDTO) -> MarkNotificationsReadResponseDto {
        let unread = max(0, legacy.unreadCount)
        return MarkNotificationsReadResponseDto(
            updatedCount: max(0, legacy.updatedCount),
            unreadCount: unread,
            countsByCategory: ActivityNotificationCountsDto(comment: unread, like: 0, follow: 0, family: 0)
        )
    }
}

// MARK: - Fetch Result Wrappers

struct ActivityNotificationsFetchResult: Equatable, Sendable {
    let response: ActivityNotificationsResponseDto
    let usedLegacyFallback: Bool
}

struct ActivityUnreadSummaryFetchResult: Equatable, Sendable {
    let summary: ActivityUnreadSummaryDto
    let usedLegacyFallback: Bool
}
