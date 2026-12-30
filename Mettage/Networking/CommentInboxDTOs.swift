import Foundation

// MARK: - Comment Inbox DTOs (GET /api/v1/interactions/inbox/comments & POST /read)

struct CommentInboxItemDTO: Codable, Identifiable, Equatable, Sendable {
    let commentId: String
    let postId: String
    let postContentPreview: String
    let postThumbnailUrl: String?
    let postAuthorPetId: String
    let postAuthorPetName: String
    let postVisibility: String
    let commenterPetId: String
    let commenterPetName: String
    let commenterPetAvatarUrl: String?
    let commentContent: String
    let createdAt: Date
    var isRead: Bool

    var id: String { commentId }

    var commentUUID: UUID? { UUID(uuidString: commentId) }
    var postUUID: UUID? { UUID(uuidString: postId) }
    var postAuthorPetUUID: UUID? { UUID(uuidString: postAuthorPetId) }
    var commenterPetUUID: UUID? { UUID(uuidString: commenterPetId) }

    init(
        commentId: String,
        postId: String,
        postContentPreview: String = "",
        postThumbnailUrl: String? = nil,
        postAuthorPetId: String = "",
        postAuthorPetName: String = "",
        postVisibility: String = PostVisibility.public.rawValue,
        commenterPetId: String = "",
        commenterPetName: String = "",
        commenterPetAvatarUrl: String? = nil,
        commentContent: String = "",
        createdAt: Date = Date(timeIntervalSince1970: 0),
        isRead: Bool = false
    ) {
        self.commentId = commentId
        self.postId = postId
        self.postContentPreview = postContentPreview
        self.postThumbnailUrl = postThumbnailUrl
        self.postAuthorPetId = postAuthorPetId
        self.postAuthorPetName = postAuthorPetName
        self.postVisibility = postVisibility
        self.commenterPetId = commenterPetId
        self.commenterPetName = commenterPetName
        self.commenterPetAvatarUrl = commenterPetAvatarUrl
        self.commentContent = commentContent
        self.createdAt = createdAt
        self.isRead = isRead
    }

    private enum CodingKeys: String, CodingKey {
        case commentId
        case postId
        case postContentPreview
        case postThumbnailUrl
        case postAuthorPetId
        case postAuthorPetName
        case postVisibility
        case commenterPetId
        case commenterPetName
        case commenterPetAvatarUrl
        case commentContent
        case createdAt
        case isRead
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        commentId = try container.decode(String.self, forKey: .commentId)
        postId = try container.decode(String.self, forKey: .postId)
        postContentPreview = try container.decodeIfPresent(String.self, forKey: .postContentPreview) ?? ""
        postThumbnailUrl = try container.decodeIfPresent(String.self, forKey: .postThumbnailUrl)
        postAuthorPetId = try container.decodeIfPresent(String.self, forKey: .postAuthorPetId) ?? ""
        postAuthorPetName = try container.decodeIfPresent(String.self, forKey: .postAuthorPetName) ?? ""
        postVisibility = try container.decodeIfPresent(String.self, forKey: .postVisibility) ?? PostVisibility.public.rawValue
        commenterPetId = try container.decodeIfPresent(String.self, forKey: .commenterPetId) ?? ""
        commenterPetName = try container.decodeIfPresent(String.self, forKey: .commenterPetName) ?? ""
        commenterPetAvatarUrl = try container.decodeIfPresent(String.self, forKey: .commenterPetAvatarUrl)
        commentContent = try container.decodeIfPresent(String.self, forKey: .commentContent) ?? ""
        isRead = try container.decodeIfPresent(Bool.self, forKey: .isRead) ?? false

        if let rawDate = try? container.decode(String.self, forKey: .createdAt),
           let parsed = ISO8601DateFormatter.parseFlexible(rawDate) {
            createdAt = parsed
        } else if let decodedDate = try? container.decode(Date.self, forKey: .createdAt) {
            createdAt = decodedDate
        } else {
            createdAt = Date(timeIntervalSince1970: 0)
        }
    }
}

struct CommentInboxResponseDTO: Decodable, Equatable, Sendable {
    let data: [CommentInboxItemDTO]
    let unreadCount: Int
    let nextCursor: String?
    let hasMore: Bool

    init(
        data: [CommentInboxItemDTO] = [],
        unreadCount: Int = 0,
        nextCursor: String? = nil,
        hasMore: Bool = false
    ) {
        self.data = data
        self.unreadCount = max(0, unreadCount)
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case unreadCount
        case nextCursor
        case hasMore
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        data = try container.decodeIfPresent([CommentInboxItemDTO].self, forKey: .data) ?? []
        unreadCount = max(0, try container.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0)
        nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
        hasMore = try container.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
    }
}

struct MarkCommentInboxReadRequestDTO: Encodable, Equatable, Sendable {
    let commentIds: [String]?
    let postId: String?
    let markAll: Bool?

    init(
        commentIds: [String]? = nil,
        postId: String? = nil,
        markAll: Bool? = nil
    ) {
        self.commentIds = commentIds
        self.postId = postId
        self.markAll = markAll
    }
}

struct MarkCommentInboxReadResponseDTO: Decodable, Equatable, Sendable {
    let updatedCount: Int
    let unreadCount: Int

    init(updatedCount: Int = 0, unreadCount: Int = 0) {
        self.updatedCount = max(0, updatedCount)
        self.unreadCount = max(0, unreadCount)
    }

    private enum CodingKeys: String, CodingKey {
        case updatedCount
        case unreadCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        updatedCount = max(0, try container.decodeIfPresent(Int.self, forKey: .updatedCount) ?? 0)
        unreadCount = max(0, try container.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0)
    }
}
