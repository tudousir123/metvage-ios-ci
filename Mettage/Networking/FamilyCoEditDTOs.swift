import Foundation

// MARK: - Family Co-Edit Enums

enum FamilyMemberRole: String, Codable, Hashable, Sendable {
    case owner
    case familyContributor = "family_contributor"

    var isOwner: Bool {
        self == .owner
    }
}

enum FamilyInviteStatus: String, Codable, Hashable, Sendable {
    case pending
    case accepted
    case declined
    case revoked
}

enum FamilyInviteRespondAction: String, Codable, Hashable, Sendable {
    case accept
    case decline
}

// MARK: - Date & Media Decoding Helpers

private enum FamilyCoEditCodingHelper {
    static func decodeDate<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) throws -> Date {
        if let raw = try? container.decode(String.self, forKey: key) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = ISO8601DateFormatter.parseFlexible(trimmed) {
                return parsed
            }
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: container,
                debugDescription: "Unparseable ISO-8601 date: \(raw)"
            )
        }
        return try container.decode(Date.self, forKey: key)
    }

    static func decodeOptionalDate<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) throws -> Date? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true {
            return nil
        }
        if let raw = try? container.decode(String.self, forKey: key) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return nil
            }
            if let parsed = ISO8601DateFormatter.parseFlexible(trimmed) {
                return parsed
            }
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: container,
                debugDescription: "Unparseable ISO-8601 date: \(raw)"
            )
        }
        return try container.decodeIfPresent(Date.self, forKey: key)
    }

    static func decodeMediaKind(_ raw: String) -> PostMediaItem.Kind {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "preset":
            return .preset
        case "localfile", "local_file":
            return .localFile
        case "remoteurl", "remote_url":
            return .remoteURL
        default:
            return .remoteURL
        }
    }
}

// MARK: - Family Invites & Members DTOs

struct FamilyMemberInviteDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let petId: String
    let petName: String
    let ownerUserId: Int
    let ownerDisplayName: String
    let memberUserId: Int
    let memberDisplayName: String
    let memberHandle: String?
    let role: FamilyMemberRole
    var status: FamilyInviteStatus
    let canPublishPublicly: Bool
    let invitedAt: Date
    let expiresAt: Date
    var respondedAt: Date?
    var revokedAt: Date?

    var inviteUUID: UUID? { UUID(uuidString: id) }
    var petUUID: UUID? { UUID(uuidString: petId) }
    var ownerAccountUUID: UUID { RemoteIDMapper.userUUID(from: ownerUserId) }
    var memberAccountUUID: UUID { RemoteIDMapper.userUUID(from: memberUserId) }

    func isExpired(at now: Date = Date()) -> Bool {
        expiresAt <= now
    }

    func isActivePending(at now: Date = Date()) -> Bool {
        status == .pending && !isExpired(at: now)
    }

    init(
        id: String,
        petId: String,
        petName: String = "",
        ownerUserId: Int,
        ownerDisplayName: String = "",
        memberUserId: Int,
        memberDisplayName: String = "",
        memberHandle: String? = nil,
        role: FamilyMemberRole = .familyContributor,
        status: FamilyInviteStatus = .pending,
        canPublishPublicly: Bool = false,
        invitedAt: Date,
        expiresAt: Date,
        respondedAt: Date? = nil,
        revokedAt: Date? = nil
    ) {
        self.id = id
        self.petId = petId
        self.petName = petName
        self.ownerUserId = ownerUserId
        self.ownerDisplayName = ownerDisplayName
        self.memberUserId = memberUserId
        self.memberDisplayName = memberDisplayName
        self.memberHandle = memberHandle
        self.role = role
        self.status = status
        self.canPublishPublicly = role == .owner ? canPublishPublicly : false
        self.invitedAt = invitedAt
        self.expiresAt = expiresAt
        self.respondedAt = respondedAt
        self.revokedAt = revokedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case petId
        case petName
        case ownerUserId
        case ownerDisplayName
        case memberUserId
        case memberDisplayName
        case memberHandle
        case role
        case status
        case canPublishPublicly
        case invitedAt
        case expiresAt
        case respondedAt
        case revokedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        petId = try container.decode(String.self, forKey: .petId)
        petName = try container.decodeIfPresent(String.self, forKey: .petName) ?? ""
        ownerUserId = try container.decode(Int.self, forKey: .ownerUserId)
        ownerDisplayName = try container.decodeIfPresent(String.self, forKey: .ownerDisplayName) ?? ""
        memberUserId = try container.decode(Int.self, forKey: .memberUserId)
        memberDisplayName = try container.decodeIfPresent(String.self, forKey: .memberDisplayName) ?? ""
        memberHandle = try container.decodeIfPresent(String.self, forKey: .memberHandle)
        let decodedRole = try container.decodeIfPresent(FamilyMemberRole.self, forKey: .role) ?? .familyContributor
        role = decodedRole
        status = try container.decode(FamilyInviteStatus.self, forKey: .status)
        let decodedCanPublish = try container.decodeIfPresent(Bool.self, forKey: .canPublishPublicly) ?? false
        canPublishPublicly = decodedRole == .owner ? decodedCanPublish : false
        invitedAt = try FamilyCoEditCodingHelper.decodeDate(from: container, forKey: .invitedAt)
        expiresAt = try FamilyCoEditCodingHelper.decodeDate(from: container, forKey: .expiresAt)
        respondedAt = try FamilyCoEditCodingHelper.decodeOptionalDate(from: container, forKey: .respondedAt)
        revokedAt = try FamilyCoEditCodingHelper.decodeOptionalDate(from: container, forKey: .revokedAt)
    }
}

struct FamilyMembersListResponseDto: Decodable, Equatable, Sendable {
    let data: [FamilyMemberInviteDto]
    let activeContributorCount: Int
    let pendingInviteCount: Int

    init(
        data: [FamilyMemberInviteDto] = [],
        activeContributorCount: Int = 0,
        pendingInviteCount: Int = 0
    ) {
        self.data = data
        self.activeContributorCount = max(0, activeContributorCount)
        self.pendingInviteCount = max(0, pendingInviteCount)
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case activeContributorCount
        case pendingInviteCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        data = try container.decodeIfPresent([FamilyMemberInviteDto].self, forKey: .data) ?? []
        activeContributorCount = max(0, try container.decodeIfPresent(Int.self, forKey: .activeContributorCount) ?? 0)
        pendingInviteCount = max(0, try container.decodeIfPresent(Int.self, forKey: .pendingInviteCount) ?? 0)
    }
}

struct IncomingFamilyInvitesResponseDto: Decodable, Equatable, Sendable {
    let data: [FamilyMemberInviteDto]
    let pendingCount: Int

    init(
        data: [FamilyMemberInviteDto] = [],
        pendingCount: Int = 0
    ) {
        self.data = data
        self.pendingCount = max(0, pendingCount)
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case pendingCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        data = try container.decodeIfPresent([FamilyMemberInviteDto].self, forKey: .data) ?? []
        pendingCount = max(0, try container.decodeIfPresent(Int.self, forKey: .pendingCount) ?? 0)
    }
}

struct CreateFamilyInviteRequestDto: Encodable, Equatable, Sendable {
    let memberIdentifier: String

    init(memberIdentifier: String) {
        self.memberIdentifier = memberIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct RespondFamilyInviteRequestDto: Encodable, Equatable, Sendable {
    let action: String

    init(action: String) {
        self.action = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    init(action: FamilyInviteRespondAction) {
        self.action = action.rawValue
    }
}

// MARK: - Family Album Entry DTOs

struct FamilyAlbumEntryDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let petId: String
    let addedByUserId: Int
    let addedByDisplayName: String
    let isOwnerEntry: Bool
    let visibility: String
    var caption: String
    let mediaItems: [PostMediaItem]
    let takenAt: Date?
    let createdAt: Date
    var updatedAt: Date

    var entryUUID: UUID? { UUID(uuidString: id) }
    var petUUID: UUID? { UUID(uuidString: petId) }
    var addedByAccountUUID: UUID { RemoteIDMapper.userUUID(from: addedByUserId) }
    var isPrivateVisibility: Bool {
        visibility.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == PostVisibility.private.rawValue
    }

    init(
        id: String,
        petId: String,
        addedByUserId: Int,
        addedByDisplayName: String = "",
        isOwnerEntry: Bool = false,
        visibility: String = PostVisibility.private.rawValue,
        caption: String = "",
        mediaItems: [PostMediaItem] = [],
        takenAt: Date? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.petId = petId
        self.addedByUserId = addedByUserId
        self.addedByDisplayName = addedByDisplayName
        self.isOwnerEntry = isOwnerEntry
        self.visibility = visibility
        self.caption = caption
        self.mediaItems = mediaItems
        self.takenAt = takenAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case petId
        case addedByUserId
        case addedByDisplayName
        case isOwnerEntry
        case visibility
        case caption
        case mediaItems
        case takenAt
        case createdAt
        case updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        petId = try container.decode(String.self, forKey: .petId)
        addedByUserId = try container.decode(Int.self, forKey: .addedByUserId)
        addedByDisplayName = try container.decodeIfPresent(String.self, forKey: .addedByDisplayName) ?? ""
        isOwnerEntry = try container.decodeIfPresent(Bool.self, forKey: .isOwnerEntry) ?? false
        visibility = try container.decodeIfPresent(String.self, forKey: .visibility) ?? PostVisibility.private.rawValue
        caption = try container.decodeIfPresent(String.self, forKey: .caption) ?? ""

        let rawMedia = try container.decodeIfPresent([PostMediaItemDto].self, forKey: .mediaItems) ?? []
        mediaItems = rawMedia.map { item in
            PostMediaItem(
                id: item.id,
                kind: FamilyCoEditCodingHelper.decodeMediaKind(item.kind),
                value: item.value,
                key: item.key,
                width: item.width,
                height: item.height
            )
        }

        takenAt = try FamilyCoEditCodingHelper.decodeOptionalDate(from: container, forKey: .takenAt)
        createdAt = try FamilyCoEditCodingHelper.decodeDate(from: container, forKey: .createdAt)
        updatedAt = try FamilyCoEditCodingHelper.decodeDate(from: container, forKey: .updatedAt)
    }
}

struct FamilyAlbumEntriesResponseDto: Decodable, Equatable, Sendable {
    let data: [FamilyAlbumEntryDto]
    let contributorEntryCount: Int
    let viewerRole: FamilyMemberRole
    let canPublishPublicly: Bool
    let nextCursor: String?
    let hasMore: Bool

    init(
        data: [FamilyAlbumEntryDto] = [],
        contributorEntryCount: Int = 0,
        viewerRole: FamilyMemberRole = .familyContributor,
        canPublishPublicly: Bool = false,
        nextCursor: String? = nil,
        hasMore: Bool = false
    ) {
        self.data = data
        self.contributorEntryCount = max(0, contributorEntryCount)
        self.viewerRole = viewerRole
        self.canPublishPublicly = viewerRole == .owner ? canPublishPublicly : false
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case contributorEntryCount
        case viewerRole
        case canPublishPublicly
        case nextCursor
        case hasMore
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        data = try container.decodeIfPresent([FamilyAlbumEntryDto].self, forKey: .data) ?? []
        contributorEntryCount = max(0, try container.decodeIfPresent(Int.self, forKey: .contributorEntryCount) ?? 0)
        let decodedRole = try container.decodeIfPresent(FamilyMemberRole.self, forKey: .viewerRole) ?? .familyContributor
        viewerRole = decodedRole
        let decodedCanPublish = try container.decodeIfPresent(Bool.self, forKey: .canPublishPublicly) ?? false
        canPublishPublicly = decodedRole == .owner ? decodedCanPublish : false
        nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
        hasMore = try container.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
    }
}

struct CreateFamilyAlbumEntryRequestDto: Encodable, Equatable, Sendable {
    static let requiredVisibility = PostVisibility.private.rawValue

    let caption: String
    let mediaItems: [PostMediaItem]
    let visibility: String
    let takenAt: Date?

    init(
        caption: String,
        mediaItems: [PostMediaItem],
        takenAt: Date? = nil
    ) {
        self.caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mediaItems = mediaItems
        self.visibility = Self.requiredVisibility
        self.takenAt = takenAt
    }

    private enum CodingKeys: String, CodingKey {
        case caption
        case mediaItems
        case visibility
        case takenAt
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(caption, forKey: .caption)
        try container.encode(mediaItems, forKey: .mediaItems)
        try container.encode(Self.requiredVisibility, forKey: .visibility)
        try container.encodeIfPresent(takenAt, forKey: .takenAt)
    }
}

struct UpdateFamilyAlbumEntryRequestDto: Encodable, Equatable, Sendable {
    static let requiredVisibility = PostVisibility.private.rawValue

    let caption: String
    let visibility: String

    init(caption: String) {
        self.caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        self.visibility = Self.requiredVisibility
    }

    private enum CodingKeys: String, CodingKey {
        case caption
        case visibility
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(caption, forKey: .caption)
        try container.encode(Self.requiredVisibility, forKey: .visibility)
    }
}
