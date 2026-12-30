import Foundation
import SwiftData

private enum ModelJSONCoder {
    static let decoder = JSONDecoder()
    static let encoder = JSONEncoder()
    static let mettageDecoder = MettageJSON.makeDecoder()
    static let mettageEncoder = MettageJSON.makeEncoder()
}

/// Reference-type cache box stored in `@Transient` properties on `@Model` classes.
/// Mutating fields inside this non-`@Observable` box during a computed property `get`
/// avoids triggering SwiftData/Observation `withMutation` during SwiftUI view updates.
private final class DecodedJSONCacheBox<Value> {
    var rawData: Data?
    var value: Value?

    func get(for data: Data, decode: (Data) -> Value) -> Value {
        if rawData == data, let value {
            return value
        }
        let decoded = decode(data)
        rawData = data
        value = decoded
        return decoded
    }

    func set(_ newValue: Value, rawData: Data) {
        self.rawData = rawData
        self.value = newValue
    }
}

private final class OptionalDecodedJSONCacheBox<Value> {
    var rawData: Data?
    var value: Value?
    var isPopulated = false

    func get(for data: Data?, decode: (Data) -> Value?) -> Value? {
        guard let data, !data.isEmpty else { return nil }
        if isPopulated, rawData == data {
            return value
        }
        let decoded = decode(data)
        rawData = data
        value = decoded
        isPopulated = true
        return decoded
    }

    func set(_ newValue: Value?, rawData: Data?) {
        self.rawData = rawData
        self.value = newValue
        self.isPopulated = rawData != nil
    }
}

enum PetSocialStatus: String, Codable, CaseIterable, Identifiable {
    case friendlyAll = "friendly_all"
    case friendlyPeople = "friendly_people"
    case friendlyPets = "friendly_pets"
    case cautious = "cautious"

    var id: String { rawValue }

    func title(isChinese: Bool) -> String {
        switch self {
        case .friendlyAll:
            return isChinese ? "对人对宠都友好" : "Friendly with people & pets"
        case .friendlyPeople:
            return isChinese ? "对人友好 · 对宠慢热" : "Friendly with people, cautious with pets"
        case .friendlyPets:
            return isChinese ? "对宠友好 · 对人慢热" : "Friendly with pets, shy with people"
        case .cautious:
            return isChinese ? "都不友好 · 请保持距离" : "Cautious · Please give space"
        }
    }

    func shortLabel(isChinese: Bool) -> String {
        switch self {
        case .friendlyAll:
            return isChinese ? "社牛友好" : "Super friendly"
        case .friendlyPeople:
            return isChinese ? "亲人" : "People-friendly"
        case .friendlyPets:
            return isChinese ? "亲宠" : "Pet-friendly"
        case .cautious:
            return isChinese ? "需保持距离" : "Give space"
        }
    }

    var symbolName: String {
        switch self {
        case .friendlyAll: return "heart.circle.fill"
        case .friendlyPeople: return "person.fill.checkmark"
        case .friendlyPets: return "pawprint.circle.fill"
        case .cautious: return "hand.raised.circle.fill"
        }
    }
}

enum PetProfilePresets {
    static func breeds(for species: PetSpecies, isChinese: Bool) -> [String] {
        switch species {
        case .cat:
            return isChinese
                ? ["银渐层", "金渐层", "布偶", "英短", "美短", "狸花", "橘猫", "暹罗", "无毛猫", "混血/串串"]
                : ["Silver Shaded", "Golden Shaded", "Ragdoll", "British Shorthair", "American Shorthair", "Dragon Li", "Orange Tabby", "Siamese", "Sphynx", "Mixed Breed"]
        case .dog:
            return isChinese
                ? ["柯基", "柴犬", "金毛", "边牧", "泰迪", "萨摩耶", "拉布拉多", "比熊", "哈士奇", "法斗", "混血/串串"]
                : ["Corgi", "Shiba Inu", "Golden Retriever", "Border Collie", "Toy Poodle", "Samoyed", "Labrador", "Bichon Frise", "Husky", "French Bulldog", "Mixed Breed"]
        }
    }

    static func otherBreeds(isChinese: Bool) -> [String] {
        isChinese
            ? ["荷兰垂耳兔", "仓鼠", "鹦鹉", "龙猫", "混血/其他"]
            : ["Holland Lop", "Hamster", "Parrot", "Chinchilla", "Mixed / Other"]
    }

    static func tags(isChinese: Bool) -> [String] {
        isChinese
            ? ["干饭王者", "粘人小妖精", "晒太阳专家", "拆家潜力股", "社牛本牛", "安静美宠", "撒娇怪", "户外探险家", "零食雷达", "睡神"]
            : ["Foodie", "Velcro Pet", "Sunbather", "Chaos Gremlin", "Social Butterfly", "Quiet Angel", "Cuddle Bug", "Explorer", "Treat Radar", "Nap Champ"]
    }

    static func personalities(isChinese: Bool) -> [String] {
        isChinese
            ? ["粘人精", "社牛", "慢热乖巧", "活泼好动", "高冷傲娇", "胆小敏感", "温顺治愈"]
            : ["Clingy", "Outgoing", "Gentle & Shy", "Playful", "Aloof & Sassy", "Sensitive", "Calm & Sweet"]
    }

    static func moods(isChinese: Bool) -> [String] {
        isChinese
            ? ["☀️ 开心晒太阳", "🐾 想出去玩", "🍖 干饭中", "😴 困困打盹", "🎾 精力满满", "🥰 求贴贴", "🛋️ 宅家发呆"]
            : ["☀️ Sunbathing", "🐾 Wanna Play", "🍖 Snack Time", "😴 Sleepy Nap", "🎾 Full of Energy", "🥰 Need Cuddles", "🛋️ Chilling"]
    }
}

@Model
final class UserAccount {
    @Attribute(.unique) var id: UUID
    var displayName: String
    var handle: String
    var emailOrPhone: String
    var regionTag: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        displayName: String,
        handle: String,
        emailOrPhone: String,
        regionTag: String = "CN / EU",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.handle = handle
        self.emailOrPhone = emailOrPhone
        self.regionTag = regionTag
        self.createdAt = createdAt
    }
}

struct PetAIMoodStickers: Codable, Equatable {
    let happy: String
    let sleepy: String
    let hungry: String
    let playful: String

    func urlString(forMood mood: String) -> String {
        let lower = mood.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sleepyKeywords = ["困", "睡", "sleep", "nap", "眠", "졸"]
        if sleepyKeywords.contains(where: { lower.contains($0) }) {
            return sleepy
        }
        let hungryKeywords = ["干饭", "饿", "吃", "snack", "hungry", "食", "배고"]
        if hungryKeywords.contains(where: { lower.contains($0) }) {
            return hungry
        }
        let playfulKeywords = ["玩", "散步", "遛", "play", "walk", "散歩", "산책"]
        if playfulKeywords.contains(where: { lower.contains($0) }) {
            return playful
        }
        return happy
    }

    var allEntries: [(key: String, url: String)] {
        [
            (key: "happy", url: happy),
            (key: "sleepy", url: sleepy),
            (key: "hungry", url: hungry),
            (key: "playful", url: playful)
        ]
    }
}

@Model
final class Pet {
    @Attribute(.unique) var id: UUID
    var ownerId: UUID
    var nickname: String
    var speciesRaw: String
    var breed: String
    var genderRaw: String
    var birthday: Date?
    var bio: String
    var avatarColorHex: String
    var avatarPhotoFilename: String?
    /// Remote (OSS/CDN) avatar URL, set by the backend repository.
    var avatarUrl: String?
    /// Server-side follower/following counts cached for remote mode.
    var remoteFollowerCount: Int?
    var remoteFollowingCount: Int?
    /// Profile enrichment fields (lightweight-migration safe with defaults).
    var tagsData: Data = Data()
    var personality: String = ""
    var socialStatusRaw: String = ""
    var todayMood: String = ""
    var todayMoodUpdatedAt: Date? = nil
    /// AI-generated 4-panel mood stickers (lightweight-migration safe optionals).
    var aiMoodStickersData: Data? = nil
    var aiAvatarStyle: String? = nil
    var aiGeneratedAt: Date? = nil
    /// AI-generated photoreal hero image & 4-frame interactive pet sprites (lightweight-migration safe optionals).
    var aiHeroImageUrl: String? = nil
    var aiInteractiveFramesData: Data? = nil
    var aiInteractiveGeneratedAt: Date? = nil
    /// AI-generated 3D cartoon interactive pet videos (lightweight-migration safe optional).
    var aiInteractiveVideosData: Data? = nil
    var createdAt: Date

    @Transient private var tagsCache = DecodedJSONCacheBox<[String]>()
    @Transient private var aiMoodStickersCache = OptionalDecodedJSONCacheBox<PetAIMoodStickers>()
    @Transient private var aiInteractiveFramesCache = OptionalDecodedJSONCacheBox<PetAIInteractiveFrames>()
    @Transient private var aiInteractiveVideosCache = OptionalDecodedJSONCacheBox<PetAIInteractiveVideos>()

    var species: PetSpecies {
        get { PetSpecies(rawValue: speciesRaw) ?? .cat }
        set { speciesRaw = newValue.rawValue }
    }

    var gender: PetGender {
        get { PetGender(rawValue: genderRaw) ?? .unspecified }
        set { genderRaw = newValue.rawValue }
    }

    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let trimmed = String(item.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            result.append(trimmed)
            if result.count == 10 { break }
        }
        return result
    }

    var tags: [String] {
        get {
            guard !tagsData.isEmpty else { return [] }
            return tagsCache.get(for: tagsData) { data in
                let decoded = (try? ModelJSONCoder.decoder.decode([String].self, from: data)) ?? []
                return Pet.normalizedTags(decoded)
            }
        }
        set {
            let clamped = Pet.normalizedTags(newValue)
            let encoded = (try? ModelJSONCoder.encoder.encode(clamped)) ?? Data()
            tagsData = encoded
            tagsCache.set(clamped, rawData: encoded)
        }
    }

    var socialStatus: PetSocialStatus? {
        get {
            guard !socialStatusRaw.isEmpty else { return nil }
            return PetSocialStatus(rawValue: socialStatusRaw)
        }
        set {
            socialStatusRaw = newValue?.rawValue ?? ""
        }
    }

    var aiMoodStickers: PetAIMoodStickers? {
        get {
            aiMoodStickersCache.get(for: aiMoodStickersData) { data in
                try? ModelJSONCoder.decoder.decode(PetAIMoodStickers.self, from: data)
            }
        }
        set {
            if let newValue {
                let encoded = try? ModelJSONCoder.encoder.encode(newValue)
                aiMoodStickersData = encoded
                aiMoodStickersCache.set(encoded != nil ? newValue : nil, rawData: encoded)
            } else {
                aiMoodStickersData = nil
                aiMoodStickersCache.set(nil, rawData: nil)
            }
        }
    }

    var aiInteractiveFrames: PetAIInteractiveFrames? {
        get {
            aiInteractiveFramesCache.get(for: aiInteractiveFramesData) { data in
                try? ModelJSONCoder.decoder.decode(PetAIInteractiveFrames.self, from: data)
            }
        }
        set {
            if let newValue {
                let encoded = try? ModelJSONCoder.encoder.encode(newValue)
                aiInteractiveFramesData = encoded
                aiInteractiveFramesCache.set(encoded != nil ? newValue : nil, rawData: encoded)
            } else {
                aiInteractiveFramesData = nil
                aiInteractiveFramesCache.set(nil, rawData: nil)
            }
        }
    }

    var hasCompleteAIInteractiveFrames: Bool {
        aiInteractiveFrames?.isComplete == true
    }

    var aiInteractiveVideos: PetAIInteractiveVideos? {
        get {
            aiInteractiveVideosCache.get(for: aiInteractiveVideosData) { data in
                try? ModelJSONCoder.mettageDecoder.decode(PetAIInteractiveVideos.self, from: data)
            }
        }
        set {
            if let newValue {
                let encoded = try? ModelJSONCoder.mettageEncoder.encode(newValue)
                aiInteractiveVideosData = encoded
                aiInteractiveVideosCache.set(encoded != nil ? newValue : nil, rawData: encoded)
            } else {
                aiInteractiveVideosData = nil
                aiInteractiveVideosCache.set(nil, rawData: nil)
            }
        }
    }

    var hasCompleteAIInteractiveVideos: Bool {
        aiInteractiveVideos?.isComplete == true
    }

    init(
        id: UUID = UUID(),
        ownerId: UUID,
        nickname: String,
        species: PetSpecies = .cat,
        breed: String = "",
        gender: PetGender = .unspecified,
        birthday: Date? = nil,
        bio: String = "",
        avatarColorHex: String = "#E97D3F",
        avatarPhotoFilename: String? = nil,
        avatarUrl: String? = nil,
        remoteFollowerCount: Int? = nil,
        remoteFollowingCount: Int? = nil,
        tags: [String] = [],
        personality: String = "",
        socialStatus: PetSocialStatus? = nil,
        todayMood: String = "",
        todayMoodUpdatedAt: Date? = nil,
        aiMoodStickers: PetAIMoodStickers? = nil,
        aiAvatarStyle: String? = nil,
        aiGeneratedAt: Date? = nil,
        aiHeroImageUrl: String? = nil,
        aiInteractiveFrames: PetAIInteractiveFrames? = nil,
        aiInteractiveGeneratedAt: Date? = nil,
        aiInteractiveVideos: PetAIInteractiveVideos? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.ownerId = ownerId
        self.nickname = nickname
        self.speciesRaw = species.rawValue
        self.breed = breed
        self.genderRaw = gender.rawValue
        self.birthday = birthday
        self.bio = bio
        self.avatarColorHex = avatarColorHex
        self.avatarPhotoFilename = avatarPhotoFilename
        self.avatarUrl = avatarUrl
        self.remoteFollowerCount = remoteFollowerCount
        self.remoteFollowingCount = remoteFollowingCount
        let clampedTags = Pet.normalizedTags(tags)
        let encodedTags = (try? ModelJSONCoder.encoder.encode(clampedTags)) ?? Data()
        self.tagsData = encodedTags
        self.tagsCache.set(clampedTags, rawData: encodedTags)
        self.personality = personality
        self.socialStatusRaw = socialStatus?.rawValue ?? ""
        self.todayMood = todayMood
        self.todayMoodUpdatedAt = todayMoodUpdatedAt
        let encodedStickers = aiMoodStickers.flatMap { try? ModelJSONCoder.encoder.encode($0) }
        self.aiMoodStickersData = encodedStickers
        self.aiMoodStickersCache.set(encodedStickers != nil ? aiMoodStickers : nil, rawData: encodedStickers)
        self.aiAvatarStyle = aiAvatarStyle
        self.aiGeneratedAt = aiGeneratedAt
        self.aiHeroImageUrl = aiHeroImageUrl
        let encodedFrames = aiInteractiveFrames.flatMap { try? ModelJSONCoder.encoder.encode($0) }
        self.aiInteractiveFramesData = encodedFrames
        self.aiInteractiveFramesCache.set(encodedFrames != nil ? aiInteractiveFrames : nil, rawData: encodedFrames)
        self.aiInteractiveGeneratedAt = aiInteractiveGeneratedAt
        let encodedVideos = aiInteractiveVideos.flatMap { try? ModelJSONCoder.mettageEncoder.encode($0) }
        self.aiInteractiveVideosData = encodedVideos
        self.aiInteractiveVideosCache.set(encodedVideos != nil ? aiInteractiveVideos : nil, rawData: encodedVideos)
        self.createdAt = createdAt
    }

    func ageText(isChinese: Bool) -> String? {
        guard let birthday else { return nil }
        let components = Calendar.current.dateComponents([.year, .month], from: birthday, to: Date())
        let years = max(0, components.year ?? 0)
        let months = max(0, components.month ?? 0)
        if years > 0 {
            return isChinese ? "\(years)岁\(months > 0 ? "\(months)个月" : "")" : "\(years)y\(months > 0 ? " \(months)m" : "")"
        } else {
            return isChinese ? "\(max(1, months))个月" : "\(max(1, months))m"
        }
    }
}

@Model
final class Post {
    @Attribute(.unique) var id: UUID
    var authorUserId: UUID
    /// The pet identity presenting this post socially.
    var authorPetId: UUID
    /// Pets whose timelines include this record. Supports unlinking historical relationships.
    var linkedPetIds: [UUID]
    var content: String
    var mediaItemsData: Data
    var visibilityRaw: String
    var locationTag: String
    /// Server-side counters cached for remote mode display.
    var remoteLikeCount: Int?
    var remoteCommentCount: Int?
    var createdAt: Date
    var updatedAt: Date

    @Transient private var mediaItemsCache = DecodedJSONCacheBox<[PostMediaItem]>()

    var visibility: PostVisibility {
        get { PostVisibility(rawValue: visibilityRaw) ?? .public }
        set { visibilityRaw = newValue.rawValue }
    }

    var mediaItems: [PostMediaItem] {
        get {
            guard !mediaItemsData.isEmpty else { return [] }
            return mediaItemsCache.get(for: mediaItemsData) { data in
                (try? ModelJSONCoder.decoder.decode([PostMediaItem].self, from: data)) ?? []
            }
        }
        set {
            let encoded = (try? ModelJSONCoder.encoder.encode(newValue)) ?? Data()
            mediaItemsData = encoded
            mediaItemsCache.set(newValue, rawData: encoded)
        }
    }

    init(
        id: UUID = UUID(),
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem] = [],
        visibility: PostVisibility = .public,
        locationTag: String = "",
        remoteLikeCount: Int? = nil,
        remoteCommentCount: Int? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.authorUserId = authorUserId
        self.authorPetId = authorPetId
        self.linkedPetIds = linkedPetIds
        self.content = content
        let encodedMediaItems = (try? ModelJSONCoder.encoder.encode(mediaItems)) ?? Data()
        self.mediaItemsData = encodedMediaItems
        self.mediaItemsCache.set(mediaItems, rawData: encodedMediaItems)
        self.visibilityRaw = visibility.rawValue
        self.locationTag = locationTag
        self.remoteLikeCount = remoteLikeCount
        self.remoteCommentCount = remoteCommentCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class Comment {
    @Attribute(.unique) var id: UUID
    var postId: UUID
    var authorUserId: UUID
    /// Presented under pet identity.
    var authorPetId: UUID
    var content: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        postId: UUID,
        authorUserId: UUID,
        authorPetId: UUID,
        content: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.postId = postId
        self.authorUserId = authorUserId
        self.authorPetId = authorPetId
        self.content = content
        self.createdAt = createdAt
    }
}

@Model
final class FollowRelation {
    @Attribute(.unique) var id: UUID
    var followerPetId: UUID
    var targetPetId: UUID
    var createdAt: Date

    init(
        id: UUID = UUID(),
        followerPetId: UUID,
        targetPetId: UUID,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.followerPetId = followerPetId
        self.targetPetId = targetPetId
        self.createdAt = createdAt
    }
}

@Model
final class LikeRelation {
    @Attribute(.unique) var id: UUID
    var postId: UUID
    var likerPetId: UUID
    var createdAt: Date

    init(
        id: UUID = UUID(),
        postId: UUID,
        likerPetId: UUID,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.postId = postId
        self.likerPetId = likerPetId
        self.createdAt = createdAt
    }
}
