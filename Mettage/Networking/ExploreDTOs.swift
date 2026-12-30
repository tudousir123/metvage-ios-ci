import Foundation

// MARK: - Global Pet Communities

enum CommunityContinent: String, CaseIterable, Identifiable, Codable, Sendable {
    case asia
    case europe
    case north_america
    case oceania

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .asia:
            return isChinese ? "亚洲" : "Asia"
        case .europe:
            return isChinese ? "欧洲" : "Europe"
        case .north_america:
            return isChinese ? "北美" : "North America"
        case .oceania:
            return isChinese ? "大洋洲" : "Oceania"
        }
    }

    var iconName: String {
        switch self {
        case .asia:
            return "globe.asia.australia.fill"
        case .europe:
            return "globe.europe.africa.fill"
        case .north_america:
            return "globe.americas.fill"
        case .oceania:
            return "globe.asia.australia"
        }
    }
}

struct CommunityContinentSummaryDto: Decodable, Identifiable, Equatable {
    let code: String
    let nameZh: String
    let nameEn: String
    let communityCount: Int

    var id: String { code }
}

struct CommunityCitySummaryDto: Decodable, Identifiable, Equatable, Hashable {
    let nameZh: String
    let nameEn: String
    let communityCount: Int

    var id: String {
        let normalizedEn = nameEn.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normalizedEn.isEmpty { return normalizedEn }
        return nameZh.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func label(isChinese: Bool) -> String {
        if isChinese {
            return nameZh.isEmpty ? nameEn : nameZh
        }
        return nameEn.isEmpty ? nameZh : nameEn
    }

    init(nameZh: String, nameEn: String, communityCount: Int) {
        self.nameZh = nameZh
        self.nameEn = nameEn
        self.communityCount = communityCount
    }

    private enum CodingKeys: String, CodingKey {
        case nameZh, nameEn, cityNameZh, cityNameEn
        case name_zh, name_en, city_name_zh, city_name_en
        case communityCount, community_count
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedZh = try Self.decodeFirstNonEmptyString(
            from: container,
            keys: [.nameZh, .cityNameZh, .name_zh, .city_name_zh]
        ) ?? ""
        let decodedEn = try Self.decodeFirstNonEmptyString(
            from: container,
            keys: [.nameEn, .cityNameEn, .name_en, .city_name_en]
        ) ?? ""
        nameZh = decodedZh.isEmpty ? decodedEn : decodedZh
        nameEn = decodedEn.isEmpty ? decodedZh : decodedEn
        communityCount = try container.decodeIfPresent(Int.self, forKey: .communityCount)
            ?? container.decodeIfPresent(Int.self, forKey: .community_count)
            ?? 0
    }

    private static func decodeFirstNonEmptyString(
        from container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) throws -> String? {
        for key in keys {
            if let value = try container.decodeIfPresent(String.self, forKey: key)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return nil
    }
}

struct CommunityEventDto: Decodable, Identifiable, Equatable {
    let id: String
    let titleZh: String
    let titleEn: String
    let dateLabel: String
    let locationLabel: String
    let attendeesCount: Int

    init(
        id: String,
        titleZh: String,
        titleEn: String,
        dateLabel: String,
        locationLabel: String,
        attendeesCount: Int
    ) {
        self.id = id
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.dateLabel = dateLabel
        self.locationLabel = locationLabel
        self.attendeesCount = attendeesCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, titleZh, titleEn, dateLabel, locationLabel, attendeesCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        titleZh = try container.decodeIfPresent(String.self, forKey: .titleZh) ?? ""
        titleEn = try container.decodeIfPresent(String.self, forKey: .titleEn) ?? titleZh
        dateLabel = try container.decodeIfPresent(String.self, forKey: .dateLabel) ?? ""
        locationLabel = try container.decodeIfPresent(String.self, forKey: .locationLabel) ?? ""
        attendeesCount = try container.decodeIfPresent(Int.self, forKey: .attendeesCount) ?? 0
    }
}

struct CommunityDto: Decodable, Identifiable, Equatable {
    let id: String
    let slug: String
    let continent: String
    let countryCode: String
    let countryNameZh: String
    let countryNameEn: String
    let cityNameZh: String?
    let cityNameEn: String?
    let speciesFocus: String
    let interestTags: [String]
    let nameZh: String
    let nameEn: String
    let descriptionZh: String
    let descriptionEn: String
    let flagEmoji: String
    let accentColorHex: String
    let coverUrl: String?
    let memberCount: Int
    let isJoined: Bool
    let upcomingEventCount: Int
    let postCount: Int
    let featuredEvents: [CommunityEventDto]?

    var continentEnum: CommunityContinent? {
        CommunityContinent(rawValue: continent)
    }

    func cityLabel(isChinese: Bool) -> String? {
        if isChinese {
            return cityNameZh ?? cityNameEn
        }
        return cityNameEn ?? cityNameZh
    }

    init(
        id: String,
        slug: String,
        continent: String,
        countryCode: String,
        countryNameZh: String,
        countryNameEn: String,
        nameZh: String,
        nameEn: String,
        descriptionZh: String,
        descriptionEn: String,
        flagEmoji: String,
        accentColorHex: String = "#65734E",
        coverUrl: String? = nil,
        memberCount: Int = 0,
        isJoined: Bool = false,
        upcomingEventCount: Int = 0,
        postCount: Int = 0,
        featuredEvents: [CommunityEventDto]? = nil,
        cityNameZh: String? = nil,
        cityNameEn: String? = nil,
        speciesFocus: String = "all",
        interestTags: [String] = []
    ) {
        self.id = id
        self.slug = slug
        self.continent = continent
        self.countryCode = countryCode
        self.countryNameZh = countryNameZh
        self.countryNameEn = countryNameEn
        let trimmedCityZh = cityNameZh?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCityEn = cityNameEn?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cityNameZh = (trimmedCityZh?.isEmpty == false) ? trimmedCityZh : nil
        self.cityNameEn = (trimmedCityEn?.isEmpty == false) ? trimmedCityEn : nil
        let normalizedSpecies = speciesFocus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.speciesFocus = ["all", "cat", "dog"].contains(normalizedSpecies) ? normalizedSpecies : "all"
        self.interestTags = interestTags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        self.nameZh = nameZh
        self.nameEn = nameEn
        self.descriptionZh = descriptionZh
        self.descriptionEn = descriptionEn
        self.flagEmoji = flagEmoji
        self.accentColorHex = accentColorHex
        self.coverUrl = coverUrl
        self.memberCount = memberCount
        self.isJoined = isJoined
        self.upcomingEventCount = upcomingEventCount
        self.postCount = postCount
        self.featuredEvents = featuredEvents
    }

    private enum CodingKeys: String, CodingKey {
        case id, slug, continent, countryCode, countryNameZh, countryNameEn
        case cityNameZh, cityNameEn, speciesFocus, interestTags
        case city_name_zh, city_name_en, species_focus, interest_tags
        case nameZh, nameEn, descriptionZh, descriptionEn
        case flagEmoji, accentColorHex, coverUrl
        case memberCount, isJoined, upcomingEventCount, postCount, featuredEvents
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        slug = try container.decodeIfPresent(String.self, forKey: .slug) ?? id
        continent = try container.decodeIfPresent(String.self, forKey: .continent) ?? CommunityContinent.asia.rawValue
        countryCode = try container.decodeIfPresent(String.self, forKey: .countryCode) ?? ""
        countryNameZh = try container.decodeIfPresent(String.self, forKey: .countryNameZh) ?? ""
        countryNameEn = try container.decodeIfPresent(String.self, forKey: .countryNameEn) ?? countryNameZh
        cityNameZh = try Self.decodeFirstNonEmptyString(
            from: container,
            keys: [.cityNameZh, .city_name_zh]
        )
        cityNameEn = try Self.decodeFirstNonEmptyString(
            from: container,
            keys: [.cityNameEn, .city_name_en]
        )
        let decodedSpecies = try Self.decodeFirstNonEmptyString(
            from: container,
            keys: [.speciesFocus, .species_focus]
        )?.lowercased()
        if let decodedSpecies, ["all", "cat", "dog"].contains(decodedSpecies) {
            speciesFocus = decodedSpecies
        } else {
            speciesFocus = "all"
        }
        let decodedTags = try container.decodeIfPresent([String].self, forKey: .interestTags)
            ?? container.decodeIfPresent([String].self, forKey: .interest_tags)
            ?? []
        interestTags = decodedTags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        nameZh = try container.decodeIfPresent(String.self, forKey: .nameZh) ?? ""
        nameEn = try container.decodeIfPresent(String.self, forKey: .nameEn) ?? nameZh
        descriptionZh = try container.decodeIfPresent(String.self, forKey: .descriptionZh) ?? ""
        descriptionEn = try container.decodeIfPresent(String.self, forKey: .descriptionEn) ?? descriptionZh
        flagEmoji = try container.decodeIfPresent(String.self, forKey: .flagEmoji) ?? "🌍"
        accentColorHex = try container.decodeIfPresent(String.self, forKey: .accentColorHex) ?? "#65734E"
        coverUrl = try container.decodeIfPresent(String.self, forKey: .coverUrl)
        memberCount = try container.decodeIfPresent(Int.self, forKey: .memberCount) ?? 0
        isJoined = try container.decodeIfPresent(Bool.self, forKey: .isJoined) ?? false
        featuredEvents = try container.decodeIfPresent([CommunityEventDto].self, forKey: .featuredEvents)
        upcomingEventCount = try container.decodeIfPresent(Int.self, forKey: .upcomingEventCount) ?? (featuredEvents?.count ?? 0)
        postCount = try container.decodeIfPresent(Int.self, forKey: .postCount) ?? 0
    }

    private static func decodeFirstNonEmptyString(
        from container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) throws -> String? {
        for key in keys {
            if let value = try container.decodeIfPresent(String.self, forKey: key)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return nil
    }
}

struct CommunitiesListResponseDto: Decodable, Equatable {
    let continents: [CommunityContinentSummaryDto]
    let cities: [CommunityCitySummaryDto]
    let items: [CommunityDto]

    init(
        continents: [CommunityContinentSummaryDto],
        cities: [CommunityCitySummaryDto] = [],
        items: [CommunityDto]
    ) {
        self.continents = continents
        self.cities = cities
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case continents, cities, items, data
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        continents = try container.decodeIfPresent([CommunityContinentSummaryDto].self, forKey: .continents) ?? []
        cities = try container.decodeIfPresent([CommunityCitySummaryDto].self, forKey: .cities) ?? []
        if let decodedItems = try container.decodeIfPresent([CommunityDto].self, forKey: .items) {
            items = decodedItems
        } else {
            items = try container.decodeIfPresent([CommunityDto].self, forKey: .data) ?? []
        }
    }
}

typealias CommunitiesResponseDto = CommunitiesListResponseDto

struct CommunityDetailResponseDto: Decodable {
    let community: CommunityDto
    let featuredEvents: [CommunityEventDto]
    let posts: [HydratedPostDto]
    let isJoined: Bool

    init(
        community: CommunityDto,
        featuredEvents: [CommunityEventDto],
        posts: [HydratedPostDto],
        isJoined: Bool
    ) {
        self.community = community
        self.featuredEvents = featuredEvents
        self.posts = posts
        self.isJoined = isJoined
    }

    private enum CodingKeys: String, CodingKey {
        case community, featuredEvents, posts, isJoined
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let nestedCommunity = try container.decodeIfPresent(CommunityDto.self, forKey: .community) {
            self.community = nestedCommunity
            self.featuredEvents = try container.decodeIfPresent([CommunityEventDto].self, forKey: .featuredEvents)
                ?? nestedCommunity.featuredEvents
                ?? []
            self.posts = try container.decodeIfPresent([HydratedPostDto].self, forKey: .posts) ?? []
            self.isJoined = try container.decodeIfPresent(Bool.self, forKey: .isJoined) ?? nestedCommunity.isJoined
        } else {
            let flatCommunity = try CommunityDto(from: decoder)
            self.community = flatCommunity
            self.featuredEvents = try container.decodeIfPresent([CommunityEventDto].self, forKey: .featuredEvents)
                ?? flatCommunity.featuredEvents
                ?? []
            self.posts = try container.decodeIfPresent([HydratedPostDto].self, forKey: .posts) ?? []
            self.isJoined = try container.decodeIfPresent(Bool.self, forKey: .isJoined) ?? flatCommunity.isJoined
        }
    }
}

struct CommunityMembershipRequestDto: Encodable {
    let joined: Bool?
}

struct CommunityMembershipResponseDto: Decodable {
    let communityId: String
    let isJoined: Bool
    let memberCount: Int
}

// MARK: - Pet Travel Guides & Q&A

enum TravelGuideCategory: String, CaseIterable, Identifiable, Codable {
    case camping
    case hiking
    case roadtrip
    case citywalk

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .camping:
            return isChinese ? "露营" : "Camping"
        case .hiking:
            return isChinese ? "徒步" : "Hiking"
        case .roadtrip:
            return isChinese ? "旅行" : "Roadtrip"
        case .citywalk:
            return isChinese ? "漫步" : "City Walk"
        }
    }

    var iconName: String {
        switch self {
        case .camping:
            return "tent.fill"
        case .hiking:
            return "figure.hiking"
        case .roadtrip:
            return "car.fill"
        case .citywalk:
            return "figure.walk"
        }
    }
}

enum TravelGuideDifficulty: String, CaseIterable, Identifiable, Codable {
    case easy
    case moderate
    case challenging

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .easy:
            return isChinese ? "轻松友好" : "Easy"
        case .moderate:
            return isChinese ? "适中" : "Moderate"
        case .challenging:
            return isChinese ? "进阶挑战" : "Challenging"
        }
    }
}

enum TravelGuideLeashPolicy: String, CaseIterable, Identifiable, Codable {
    case onLeash = "on_leash"
    case offLeashZone = "off_leash_zone"
    case mixed = "mixed"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .onLeash: return isChinese ? "全程牵绳" : "Leash Required"
        case .offLeashZone: return isChinese ? "含无绳区" : "Off-Leash Zone"
        case .mixed: return isChinese ? "部分可放绳" : "Mixed Leash"
        }
    }

    var iconName: String {
        switch self {
        case .onLeash: return "link"
        case .offLeashZone: return "pawprint.fill"
        case .mixed: return "arrow.triangle.branch"
        }
    }
}

enum TravelGuidePetSize: String, CaseIterable, Identifiable, Codable {
    case all = "all"
    case smallMedium = "small_medium"
    case largeOk = "large_ok"

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .all: return isChinese ? "全犬猫友好" : "All Pets"
        case .smallMedium: return isChinese ? "中小型犬" : "Small & Medium"
        case .largeOk: return isChinese ? "大型犬友好" : "Large Dogs OK"
        }
    }

    var iconName: String {
        switch self {
        case .all: return "heart.fill"
        case .smallMedium: return "hare.fill"
        case .largeOk: return "checkmark.shield.fill"
        }
    }
}

struct TravelGuideAuthorPetDto: Decodable, Equatable {
    let id: UUID
    let nickname: String
    let avatarUrl: String?
    let avatarColorHex: String?
}

struct TravelGuideQuestionDto: Decodable, Identifiable, Equatable {
    let id: String
    let guideId: String
    let authorUserId: Int?
    let authorPetId: UUID?
    let authorPet: TravelGuideAuthorPetDto?
    let content: String
    let createdAt: Date?
}

struct TravelGuideDto: Decodable, Identifiable, Equatable {
    let id: String
    let authorUserId: Int?
    let authorPetId: UUID?
    let authorPet: TravelGuideAuthorPetDto?
    let title: String
    let destination: String
    let category: String
    let difficulty: String
    let distanceKm: Double?
    let durationHours: Double?
    let petTips: String
    let summary: String
    let highlights: [String]
    let coverImageUrl: String?
    let startLat: Double?
    let startLng: Double?
    let leashPolicy: String?
    let suitablePetSize: String?
    let photoUrls: [String]
    let routePoints: [WalkRoutePointDto]
    let sourceWalkId: String?
    let questionCount: Int
    let createdAt: Date?
    let questions: [TravelGuideQuestionDto]?

    var categoryEnum: TravelGuideCategory {
        TravelGuideCategory(rawValue: category) ?? .hiking
    }

    var difficultyEnum: TravelGuideDifficulty {
        TravelGuideDifficulty(rawValue: difficulty) ?? .easy
    }

    var leashPolicyEnum: TravelGuideLeashPolicy? {
        leashPolicy.flatMap { TravelGuideLeashPolicy(rawValue: $0) }
    }

    var suitablePetSizeEnum: TravelGuidePetSize? {
        suitablePetSize.flatMap { TravelGuidePetSize(rawValue: $0) }
    }

    init(
        id: String,
        authorUserId: Int? = nil,
        authorPetId: UUID? = nil,
        authorPet: TravelGuideAuthorPetDto? = nil,
        title: String,
        destination: String,
        category: String,
        difficulty: String = TravelGuideDifficulty.easy.rawValue,
        distanceKm: Double? = nil,
        durationHours: Double? = nil,
        petTips: String = "",
        summary: String,
        highlights: [String] = [],
        coverImageUrl: String? = nil,
        startLat: Double? = nil,
        startLng: Double? = nil,
        leashPolicy: String? = nil,
        suitablePetSize: String? = nil,
        photoUrls: [String] = [],
        routePoints: [WalkRoutePointDto] = [],
        sourceWalkId: String? = nil,
        questionCount: Int = 0,
        createdAt: Date? = nil,
        questions: [TravelGuideQuestionDto]? = nil
    ) {
        self.id = id
        self.authorUserId = authorUserId
        self.authorPetId = authorPetId
        self.authorPet = authorPet
        self.title = title
        self.destination = destination
        self.category = category
        self.difficulty = difficulty
        self.distanceKm = distanceKm
        self.durationHours = durationHours
        self.petTips = petTips
        self.summary = summary
        self.highlights = highlights
        self.coverImageUrl = coverImageUrl
        self.startLat = startLat
        self.startLng = startLng
        self.leashPolicy = leashPolicy
        self.suitablePetSize = suitablePetSize
        self.photoUrls = photoUrls
        self.routePoints = routePoints
        self.sourceWalkId = sourceWalkId
        self.questionCount = questionCount
        self.createdAt = createdAt
        self.questions = questions
    }

    private enum CodingKeys: String, CodingKey {
        case id, authorUserId, authorPetId, authorPet
        case title, destination, category, difficulty
        case distanceKm, durationHours, petTips, summary
        case highlights, coverImageUrl
        case startLat, startLng, leashPolicy, suitablePetSize, photoUrls
        case routePoints, sourceWalkId
        case questionCount, createdAt, questions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        authorUserId = try container.decodeIfPresent(Int.self, forKey: .authorUserId)
        authorPetId = try container.decodeIfPresent(UUID.self, forKey: .authorPetId)
        authorPet = try container.decodeIfPresent(TravelGuideAuthorPetDto.self, forKey: .authorPet)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        destination = try container.decodeIfPresent(String.self, forKey: .destination) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? TravelGuideCategory.hiking.rawValue
        difficulty = try container.decodeIfPresent(String.self, forKey: .difficulty) ?? TravelGuideDifficulty.easy.rawValue
        distanceKm = try container.decodeIfPresent(Double.self, forKey: .distanceKm)
        durationHours = try container.decodeIfPresent(Double.self, forKey: .durationHours)
        petTips = try container.decodeIfPresent(String.self, forKey: .petTips) ?? ""
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        highlights = try container.decodeIfPresent([String].self, forKey: .highlights) ?? []
        coverImageUrl = try container.decodeIfPresent(String.self, forKey: .coverImageUrl)
        startLat = try container.decodeIfPresent(Double.self, forKey: .startLat)
        startLng = try container.decodeIfPresent(Double.self, forKey: .startLng)
        leashPolicy = try container.decodeIfPresent(String.self, forKey: .leashPolicy)
        suitablePetSize = try container.decodeIfPresent(String.self, forKey: .suitablePetSize)
        photoUrls = try container.decodeIfPresent([String].self, forKey: .photoUrls) ?? []
        routePoints = try container.decodeIfPresent([WalkRoutePointDto].self, forKey: .routePoints) ?? []
        sourceWalkId = try container.decodeIfPresent(String.self, forKey: .sourceWalkId)
        questions = try container.decodeIfPresent([TravelGuideQuestionDto].self, forKey: .questions)
        questionCount = try container.decodeIfPresent(Int.self, forKey: .questionCount) ?? (questions?.count ?? 0)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

struct TravelGuidesResponseDto: Decodable {
    let data: [TravelGuideDto]
    let nextCursor: String?
    let hasMore: Bool
}

struct CreateTravelGuideRequestDto: Encodable {
    let title: String
    let destination: String
    let category: String
    let difficulty: String?
    let distanceKm: Double?
    let durationHours: Double?
    let petTips: String?
    let summary: String
    let highlights: [String]?
    let coverImageUrl: String?
    let startLat: Double?
    let startLng: Double?
    let leashPolicy: String?
    let suitablePetSize: String?
    let photoUrls: [String]?
    let authorPetId: String?

    init(
        title: String,
        destination: String,
        category: String,
        difficulty: String? = nil,
        distanceKm: Double? = nil,
        durationHours: Double? = nil,
        petTips: String? = nil,
        summary: String,
        highlights: [String]? = nil,
        coverImageUrl: String? = nil,
        startLat: Double? = nil,
        startLng: Double? = nil,
        leashPolicy: String? = nil,
        suitablePetSize: String? = nil,
        photoUrls: [String]? = nil,
        authorPetId: String? = nil
    ) {
        self.title = title
        self.destination = destination
        self.category = category
        self.difficulty = difficulty
        self.distanceKm = distanceKm
        self.durationHours = durationHours
        self.petTips = petTips
        self.summary = summary
        self.highlights = highlights
        self.coverImageUrl = coverImageUrl
        self.startLat = startLat
        self.startLng = startLng
        self.leashPolicy = leashPolicy
        self.suitablePetSize = suitablePetSize
        self.photoUrls = photoUrls
        self.authorPetId = authorPetId?.lowercased()
    }
}

struct PublishWalkAsGuideRequestDto: Encodable {
    let title: String
    let destination: String
    let category: String
    let difficulty: String?
    let leashPolicy: String?
    let suitablePetSize: String?
    let petTips: String?
    let summary: String
    let highlights: [String]?
    let authorPetId: String?

    init(
        title: String,
        destination: String,
        category: String,
        difficulty: String? = nil,
        leashPolicy: String? = nil,
        suitablePetSize: String? = nil,
        petTips: String? = nil,
        summary: String,
        highlights: [String]? = nil,
        authorPetId: String? = nil
    ) {
        self.title = title
        self.destination = destination
        self.category = category
        self.difficulty = difficulty
        self.leashPolicy = leashPolicy
        self.suitablePetSize = suitablePetSize
        self.petTips = petTips
        self.summary = summary
        self.highlights = highlights
        self.authorPetId = authorPetId?.lowercased()
    }
}

struct TravelGuideQuestionsResponseDto: Decodable {
    let data: [TravelGuideQuestionDto]
    let nextCursor: String?
    let hasMore: Bool
}

struct CreateTravelGuideQuestionRequestDto: Encodable {
    let content: String
    let authorPetId: String?
}

struct CreateTravelGuideQuestionResponseDto: Decodable {
    let question: TravelGuideQuestionDto?
    let questionCount: Int?

    private let flatQuestion: TravelGuideQuestionDto?

    var resolvedQuestion: TravelGuideQuestionDto? {
        question ?? flatQuestion
    }

    private enum CodingKeys: String, CodingKey {
        case question, questionCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.questionCount = try container.decodeIfPresent(Int.self, forKey: .questionCount)
        if let nested = try container.decodeIfPresent(TravelGuideQuestionDto.self, forKey: .question) {
            self.question = nested
            self.flatQuestion = nil
        } else {
            self.question = nil
            self.flatQuestion = try? TravelGuideQuestionDto(from: decoder)
        }
    }
}

// MARK: - Offline / Unreachable Preview Fallback Data

enum ExploreFallbackData {
    static let continents: [CommunityContinentSummaryDto] = [
        CommunityContinentSummaryDto(code: CommunityContinent.asia.rawValue, nameZh: "亚洲", nameEn: "Asia", communityCount: 5),
        CommunityContinentSummaryDto(code: CommunityContinent.europe.rawValue, nameZh: "欧洲", nameEn: "Europe", communityCount: 2),
        CommunityContinentSummaryDto(code: CommunityContinent.north_america.rawValue, nameZh: "北美", nameEn: "North America", communityCount: 1),
        CommunityContinentSummaryDto(code: CommunityContinent.oceania.rawValue, nameZh: "大洋洲", nameEn: "Oceania", communityCount: 1),
    ]

    static let cities: [CommunityCitySummaryDto] = [
        CommunityCitySummaryDto(nameZh: "宁波", nameEn: "Ningbo", communityCount: 3),
        CommunityCitySummaryDto(nameZh: "上海", nameEn: "Shanghai", communityCount: 1),
        CommunityCitySummaryDto(nameZh: "东京", nameEn: "Tokyo", communityCount: 1),
        CommunityCitySummaryDto(nameZh: "柏林", nameEn: "Berlin", communityCount: 1),
        CommunityCitySummaryDto(nameZh: "伦敦", nameEn: "London", communityCount: 1),
        CommunityCitySummaryDto(nameZh: "加州", nameEn: "California", communityCount: 1),
        CommunityCitySummaryDto(nameZh: "悉尼", nameEn: "Sydney", communityCount: 1),
    ]

    static let communities: [CommunityDto] = [
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111107",
            slug: "ningbo-short-leg-walks",
            continent: CommunityContinent.asia.rawValue,
            countryCode: "CN",
            countryNameZh: "中国",
            countryNameEn: "China",
            nameZh: "宁波短腿遛弯小组",
            nameEn: "Ningbo Short-Leg Dog Walks",
            descriptionZh: "柯基、腊肠、法斗等短腿小狗慢节奏公园散步与东钱湖草坪社交。",
            descriptionEn: "Slow-paced park walks and Dongqian Lake lawn meetups for short-leg pups.",
            flagEmoji: "🇨🇳",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 386,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 14,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-nb-1",
                    titleZh: "鄞州公园草坪短腿慢步局",
                    titleEn: "Yinzhou Park Short-Leg Stroll",
                    dateLabel: "本周六 16:00",
                    locationLabel: "宁波 · 鄞州公园南区草坪",
                    attendeesCount: 26
                ),
            ],
            cityNameZh: "宁波",
            cityNameEn: "Ningbo",
            speciesFocus: "dog",
            interestTags: ["short_leg", "city_walk", "hiking"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111108",
            slug: "ningbo-indoor-cats",
            continent: CommunityContinent.asia.rawValue,
            countryCode: "CN",
            countryNameZh: "中国",
            countryNameEn: "China",
            nameZh: "宁波室内猫咪互助圈",
            nameEn: "Ningbo Indoor Cat Circle",
            descriptionZh: "同城上门喂猫互助、室内丰容玩具测评与老年猫居家护理经验分享。",
            descriptionEn: "Local cat-sitting swaps, indoor enrichment setups, and senior cat care notes.",
            flagEmoji: "🇨🇳",
            accentColorHex: "#556B45",
            coverUrl: nil,
            memberCount: 512,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 21,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-nb-2",
                    titleZh: "南部商务区猫家长茶话交流会",
                    titleEn: "Ningbo Cat Parents Coffee Chat",
                    dateLabel: "本周日 14:30",
                    locationLabel: "宁波 · 南部商务区宠物友好咖啡馆",
                    attendeesCount: 19
                ),
            ],
            cityNameZh: "宁波",
            cityNameEn: "Ningbo",
            speciesFocus: "cat",
            interestTags: ["indoor_cat", "senior_care", "home_care"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111109",
            slug: "ningbo-weekend-pet-trails",
            continent: CommunityContinent.asia.rawValue,
            countryCode: "CN",
            countryNameZh: "中国",
            countryNameEn: "China",
            nameZh: "宁波周末携宠轻徒步",
            nameEn: "Ningbo Weekend Pet Trails",
            descriptionZh: "东钱湖环湖步道、四明山古道轻徒步与宁波宠物友好咖啡小馆约伴。",
            descriptionEn: "Dongqian Lake trails, Siming Mountain light hikes, and pet-friendly cafe hops.",
            flagEmoji: "🇨🇳",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 428,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 16,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-nb-3",
                    titleZh: "东钱湖韩岭老街携宠慢行与咖啡局",
                    titleEn: "Dongqian Lake Trail & Cafe Meetup",
                    dateLabel: "下周六 09:30",
                    locationLabel: "宁波 · 东钱湖韩岭湖畔步道",
                    attendeesCount: 34
                ),
            ],
            cityNameZh: "宁波",
            cityNameEn: "Ningbo",
            speciesFocus: "all",
            interestTags: ["hiking", "cafe_meetup", "weekend_trip"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111101",
            slug: "cn-shanghai",
            continent: CommunityContinent.asia.rawValue,
            countryCode: "CN",
            countryNameZh: "中国",
            countryNameEn: "China",
            nameZh: "上海滨江毛孩子圈",
            nameEn: "Shanghai Riverside Pets",
            descriptionZh: "徐汇滨江日落遛狗、梧桐区宠物友好咖啡馆与周末草坪聚会。",
            descriptionEn: "Xuhui Riverside sunset walks, pet-friendly cafes, and weekend lawn meetups.",
            flagEmoji: "🇨🇳",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 2460,
            isJoined: false,
            upcomingEventCount: 2,
            postCount: 18,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-sh-1",
                    titleZh: "徐汇滨江日落牵绳散步局",
                    titleEn: "Xuhui Riverside Sunset Walk",
                    dateLabel: "本周六 17:00",
                    locationLabel: "上海 · 徐汇滨江滑板公园草坪",
                    attendeesCount: 42
                ),
                CommunityEventDto(
                    id: "evt-sh-2",
                    titleZh: "法租界宠物友好手冲咖啡探店",
                    titleEn: "Pet-Friendly Pour-Over Coffee Hop",
                    dateLabel: "下周日 14:30",
                    locationLabel: "上海 · 安福路梧桐街区",
                    attendeesCount: 28
                ),
            ],
            cityNameZh: "上海",
            cityNameEn: "Shanghai",
            speciesFocus: "all",
            interestTags: ["city_walk", "cafe_meetup"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111102",
            slug: "jp-tokyo",
            continent: CommunityContinent.asia.rawValue,
            countryCode: "JP",
            countryNameZh: "日本",
            countryNameEn: "Japan",
            nameZh: "东京代代木柴犬社",
            nameEn: "Tokyo Yoyogi Pet Club",
            descriptionZh: "代代木公园清晨遛弯、涩谷宠物推车礼仪与柴犬猫猫日常分享。",
            descriptionEn: "Yoyogi Park morning strolls, Shibuya pet cafes, and Shiba daily life.",
            flagEmoji: "🇯🇵",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 1680,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 12,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-tyo-1",
                    titleZh: "代代木公园樱花道晨跑",
                    titleEn: "Yoyogi Park Morning Dog Run",
                    dateLabel: "周日 09:00",
                    locationLabel: "Tokyo · Yoyogi Dog Run",
                    attendeesCount: 35
                ),
            ],
            cityNameZh: "东京",
            cityNameEn: "Tokyo",
            speciesFocus: "all",
            interestTags: ["city_walk", "cafe_meetup"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111103",
            slug: "de-berlin",
            continent: CommunityContinent.europe.rawValue,
            countryCode: "DE",
            countryNameZh: "德国",
            countryNameEn: "Germany",
            nameZh: "柏林森林湖畔犬友会",
            nameEn: "Berlin Grunewald Dog Club",
            descriptionZh: "Grunewald 无牵绳湖畔撒欢、柏林宠物友好地铁攻略与周末森林徒步。",
            descriptionEn: "Off-leash lake swims at Grunewald, transit tips, and weekend forest hikes.",
            flagEmoji: "🇩🇪",
            accentColorHex: "#556B45",
            coverUrl: nil,
            memberCount: 1340,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 9,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-ber-1",
                    titleZh: "Grunewald 湖畔周末森林徒步",
                    titleEn: "Grunewald Lake Forest Hike",
                    dateLabel: "周六 10:30",
                    locationLabel: "Berlin · Grunewaldsee",
                    attendeesCount: 31
                ),
            ],
            cityNameZh: "柏林",
            cityNameEn: "Berlin",
            speciesFocus: "dog",
            interestTags: ["hiking", "weekend_trip"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111104",
            slug: "gb-london",
            continent: CommunityContinent.europe.rawValue,
            countryCode: "GB",
            countryNameZh: "英国",
            countryNameEn: "United Kingdom",
            nameZh: "伦敦海德公园毛孩漫步",
            nameEn: "London Hyde Park Paws",
            descriptionZh: "海德公园与汉普斯特德荒野遛狗路线、伦敦宠物友好小酒馆合集。",
            descriptionEn: "Hyde Park & Hampstead Heath walks plus dog-friendly neighborhood pubs.",
            flagEmoji: "🇬🇧",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 1520,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 11,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-lon-1",
                    titleZh: "汉普斯特德荒野早茶遛狗",
                    titleEn: "Hampstead Heath Morning Walk",
                    dateLabel: "周日 10:00",
                    locationLabel: "London · Hampstead Heath",
                    attendeesCount: 24
                ),
            ],
            cityNameZh: "伦敦",
            cityNameEn: "London",
            speciesFocus: "dog",
            interestTags: ["city_walk", "cafe_meetup"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111105",
            slug: "us-california",
            continent: CommunityContinent.north_america.rawValue,
            countryCode: "US",
            countryNameZh: "美国",
            countryNameEn: "United States",
            nameZh: "加州阳光海滩宠物圈",
            nameEn: "California Coastal Pets",
            descriptionZh: "卡梅尔狗狗海滩冲浪、一号公路自驾住宿与湾区周末野餐。",
            descriptionEn: "Carmel dog beach days, Highway 1 roadtrips, and Bay Area park picnics.",
            flagEmoji: "🇺🇸",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 1940,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 14,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-ca-1",
                    titleZh: "卡梅尔海滩日落追浪局",
                    titleEn: "Carmel Beach Sunset Playdate",
                    dateLabel: "周六 16:00",
                    locationLabel: "California · Carmel Beach",
                    attendeesCount: 39
                ),
            ],
            cityNameZh: "加州",
            cityNameEn: "California",
            speciesFocus: "all",
            interestTags: ["weekend_trip", "hiking"]
        ),
        CommunityDto(
            id: "11111111-1111-4111-8111-111111111106",
            slug: "au-sydney",
            continent: CommunityContinent.oceania.rawValue,
            countryCode: "AU",
            countryNameZh: "澳大利亚",
            countryNameEn: "Australia",
            nameZh: "悉尼海港晨跑宠友社",
            nameEn: "Sydney Harbour Paws",
            descriptionZh: "邦迪海岸步道、悉尼海港草坪野餐与南半球宠物友好咖啡早午餐。",
            descriptionEn: "Coastal trails, harbourside picnics, and pet-friendly brunch spots.",
            flagEmoji: "🇦🇺",
            accentColorHex: "#65734E",
            coverUrl: nil,
            memberCount: 1120,
            isJoined: false,
            upcomingEventCount: 1,
            postCount: 8,
            featuredEvents: [
                CommunityEventDto(
                    id: "evt-syd-1",
                    titleZh: "悉尼海港草坪早午餐聚会",
                    titleEn: "Harbour Park Brunch Meetup",
                    dateLabel: "周日 09:30",
                    locationLabel: "Sydney · Rushcutters Bay Park",
                    attendeesCount: 22
                ),
            ],
            cityNameZh: "悉尼",
            cityNameEn: "Sydney",
            speciesFocus: "all",
            interestTags: ["city_walk", "cafe_meetup"]
        ),
    ]

    static let communitiesResponse = CommunitiesListResponseDto(
        continents: continents,
        cities: cities,
        items: communities
    )

    static let travelGuides: [TravelGuideDto] = [
        TravelGuideDto(
            id: "22222222-2222-4222-8222-222222222201",
            authorPet: TravelGuideAuthorPetDto(
                id: UUID(uuidString: "33333333-3333-4333-8333-333333333301")!,
                nickname: "Mochi",
                avatarUrl: nil,
                avatarColorHex: "#65734E"
            ),
            title: "安吉竹海溪谷轻徒步环线",
            destination: "浙江 · 安吉",
            category: TravelGuideCategory.hiking.rawValue,
            difficulty: TravelGuideDifficulty.easy.rawValue,
            distanceKm: 5.4,
            durationHours: 2.5,
            petTips: "全程树荫覆盖率高，山脚有溪水可踩水降温；建议备折叠水碗与驱虫喷雾，中大型犬同样友好。",
            summary: "从竹林古道起点出发，沿浅溪缓坡而上，中途经过两处观景平台与林间草坪，坡度柔和，非常适合第一次带狗狗体验山地轻徒步。",
            highlights: ["树荫凉爽", "浅溪戏水", "坡度平缓", "大中型犬友好"],
            coverImageUrl: nil,
            startLat: 30.6382,
            startLng: 119.6805,
            leashPolicy: TravelGuideLeashPolicy.mixed.rawValue,
            suitablePetSize: TravelGuidePetSize.largeOk.rawValue,
            photoUrls: [],
            routePoints: [
                WalkRoutePointDto(lat: 30.6382, lng: 119.6805, timestamp: nil),
                WalkRoutePointDto(lat: 30.6401, lng: 119.6834, timestamp: nil),
                WalkRoutePointDto(lat: 30.6428, lng: 119.6869, timestamp: nil),
                WalkRoutePointDto(lat: 30.6455, lng: 119.6896, timestamp: nil),
                WalkRoutePointDto(lat: 30.6472, lng: 119.6862, timestamp: nil),
                WalkRoutePointDto(lat: 30.6456, lng: 119.6821, timestamp: nil),
                WalkRoutePointDto(lat: 30.6422, lng: 119.6798, timestamp: nil),
                WalkRoutePointDto(lat: 30.6389, lng: 119.6802, timestamp: nil),
            ],
            questionCount: 2,
            createdAt: Date().addingTimeInterval(-86400 * 3),
            questions: [
                TravelGuideQuestionDto(
                    id: "q-fallback-1",
                    guideId: "22222222-2222-4222-8222-222222222201",
                    authorUserId: nil,
                    authorPetId: nil,
                    authorPet: TravelGuideAuthorPetDto(
                        id: UUID(uuidString: "33333333-3333-4333-8333-333333333302")!,
                        nickname: "Yuzu",
                        avatarUrl: nil,
                        avatarColorHex: "#C78D4E"
                    ),
                    content: "请问短腿柯基能走完全程吗？中间有没有休息补水点？",
                    createdAt: Date().addingTimeInterval(-3600 * 18)
                ),
            ]
        ),
        TravelGuideDto(
            id: "22222222-2222-4222-8222-222222222202",
            authorPet: TravelGuideAuthorPetDto(
                id: UUID(uuidString: "33333333-3333-4333-8333-333333333303")!,
                nickname: "Biscuit",
                avatarUrl: nil,
                avatarColorHex: "#8B6E4E"
            ),
            title: "莫干山松林草坪过夜露营指南",
            destination: "浙江 · 莫干山",
            category: TravelGuideCategory.camping.rawValue,
            difficulty: TravelGuideDifficulty.easy.rawValue,
            distanceKm: 2.0,
            durationHours: 16.0,
            petTips: "营地有围栏草坪区，夜间山里温差大记得给毛孩子带防潮垫和小毯子；需提前预约宠物营位。",
            summary: "营地三面环山，草坪开阔干净，提供冲洗脚爪区域与基础拾便袋。傍晚落日很出片，适合多宠家庭结伴过夜露营。",
            highlights: ["围栏草坪", "可过夜", "有洗爪区", "营地可停车"],
            coverImageUrl: nil,
            startLat: 30.6088,
            startLng: 119.8631,
            leashPolicy: TravelGuideLeashPolicy.offLeashZone.rawValue,
            suitablePetSize: TravelGuidePetSize.all.rawValue,
            photoUrls: [],
            routePoints: [
                WalkRoutePointDto(lat: 30.6088, lng: 119.8631, timestamp: nil),
                WalkRoutePointDto(lat: 30.6099, lng: 119.8652, timestamp: nil),
                WalkRoutePointDto(lat: 30.6114, lng: 119.8675, timestamp: nil),
                WalkRoutePointDto(lat: 30.6131, lng: 119.8682, timestamp: nil),
                WalkRoutePointDto(lat: 30.6140, lng: 119.8659, timestamp: nil),
                WalkRoutePointDto(lat: 30.6128, lng: 119.8636, timestamp: nil),
                WalkRoutePointDto(lat: 30.6108, lng: 119.8624, timestamp: nil),
                WalkRoutePointDto(lat: 30.6091, lng: 119.8629, timestamp: nil),
            ],
            questionCount: 1,
            createdAt: Date().addingTimeInterval(-86400 * 5),
            questions: []
        ),
        TravelGuideDto(
            id: "22222222-2222-4222-8222-222222222203",
            authorPet: TravelGuideAuthorPetDto(
                id: UUID(uuidString: "33333333-3333-4333-8333-333333333304")!,
                nickname: "Cloud",
                avatarUrl: nil,
                avatarColorHex: "#6A8294"
            ),
            title: "徐汇滨江日落 4 公里城市漫步",
            destination: "上海 · 徐汇滨江",
            category: TravelGuideCategory.citywalk.rawValue,
            difficulty: TravelGuideDifficulty.easy.rawValue,
            distanceKm: 4.2,
            durationHours: 1.5,
            petTips: "全程塑胶与木栈道友好不磨爪，沿途多家咖啡馆有户外宠物座位和免费饮水碗，请全程规范牵绳。",
            summary: "从龙美术馆一路走到滑板公园大草坪，日落时分江风温柔，沿途宠物社交密度高，轻松打卡咖啡与落日大片。",
            highlights: ["江景日落", "咖啡馆友好", "平路无台阶", "推车友好"],
            coverImageUrl: nil,
            startLat: 31.1829,
            startLng: 121.4596,
            leashPolicy: TravelGuideLeashPolicy.onLeash.rawValue,
            suitablePetSize: TravelGuidePetSize.all.rawValue,
            photoUrls: [],
            routePoints: [
                WalkRoutePointDto(lat: 31.1829, lng: 121.4596, timestamp: nil),
                WalkRoutePointDto(lat: 31.1801, lng: 121.4604, timestamp: nil),
                WalkRoutePointDto(lat: 31.1772, lng: 121.4609, timestamp: nil),
                WalkRoutePointDto(lat: 31.1743, lng: 121.4607, timestamp: nil),
                WalkRoutePointDto(lat: 31.1714, lng: 121.4599, timestamp: nil),
                WalkRoutePointDto(lat: 31.1686, lng: 121.4586, timestamp: nil),
                WalkRoutePointDto(lat: 31.1658, lng: 121.4572, timestamp: nil),
                WalkRoutePointDto(lat: 31.1631, lng: 121.4559, timestamp: nil),
            ],
            questionCount: 1,
            createdAt: Date().addingTimeInterval(-86400 * 2),
            questions: []
        ),
        TravelGuideDto(
            id: "22222222-2222-4222-8222-222222222204",
            authorPet: TravelGuideAuthorPetDto(
                id: UUID(uuidString: "33333333-3333-4333-8333-333333333305")!,
                nickname: "Milo",
                avatarUrl: nil,
                avatarColorHex: "#7A8C64"
            ),
            title: "川西小环线携宠自驾 3 日攻略",
            destination: "四川 · 新都桥 & 塔公",
            category: TravelGuideCategory.roadtrip.rawValue,
            difficulty: TravelGuideDifficulty.moderate.rawValue,
            distanceKm: 280.0,
            durationHours: 36.0,
            petTips: "高海拔地区注意放慢节奏避免剧烈奔跑，车内备好便携航空箱/安全带与充足饮用水；优先选择低海拔宠物友好民宿过夜。",
            summary: "沿途串联康定、鱼子西观景台与塔公草原，节奏舒缓，每天车程控制在 3 小时内，兼顾风景与毛孩子舒适度。",
            highlights: ["草原风景", "宠物民宿", "车程适中", "秋季金黄"],
            coverImageUrl: nil,
            startLat: 30.0566,
            startLng: 101.5142,
            leashPolicy: TravelGuideLeashPolicy.mixed.rawValue,
            suitablePetSize: TravelGuidePetSize.largeOk.rawValue,
            photoUrls: [],
            routePoints: [
                WalkRoutePointDto(lat: 30.0566, lng: 101.5142, timestamp: nil),
                WalkRoutePointDto(lat: 30.0884, lng: 101.5295, timestamp: nil),
                WalkRoutePointDto(lat: 30.1252, lng: 101.5418, timestamp: nil),
                WalkRoutePointDto(lat: 30.1680, lng: 101.5564, timestamp: nil),
                WalkRoutePointDto(lat: 30.2145, lng: 101.5640, timestamp: nil),
                WalkRoutePointDto(lat: 30.2582, lng: 101.5512, timestamp: nil),
                WalkRoutePointDto(lat: 30.2968, lng: 101.5358, timestamp: nil),
                WalkRoutePointDto(lat: 30.3185, lng: 101.5224, timestamp: nil),
            ],
            questionCount: 0,
            createdAt: Date().addingTimeInterval(-86400 * 7),
            questions: []
        ),
    ]
}
