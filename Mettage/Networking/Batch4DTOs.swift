import Foundation

// MARK: - Batch 4: Pet Mood Kudos

enum PetMoodKudoKind: String, CaseIterable, Identifiable, Codable {
    case pat = "pat"
    case treat = "treat"
    case hug = "hug"

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .pat: return "✋"
        case .treat: return "🦴"
        case .hug: return "🫶"
        }
    }

    @MainActor
    func label(session: AppSession) -> String {
        switch self {
        case .pat:
            return session.t(zh: "摸摸头", en: "Pat", ja: "なでなで", ko: "쓰담쓰담")
        case .treat:
            return session.t(zh: "递零食", en: "Treat", ja: "おやつ", ko: "간식 주기")
        case .hug:
            return session.t(zh: "贴贴", en: "Snuggle", ja: "ぎゅっ", ko: "꼬옥")
        }
    }
}

struct PetMoodKudoCountsDto: Decodable, Equatable {
    let pat: Int
    let treat: Int
    let hug: Int

    init(pat: Int = 0, treat: Int = 0, hug: Int = 0) {
        self.pat = pat
        self.treat = treat
        self.hug = hug
    }

    private enum CodingKeys: String, CodingKey {
        case pat, treat, hug
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pat = try container.decodeIfPresent(Int.self, forKey: .pat) ?? 0
        treat = try container.decodeIfPresent(Int.self, forKey: .treat) ?? 0
        hug = try container.decodeIfPresent(Int.self, forKey: .hug) ?? 0
    }

    func count(for kind: PetMoodKudoKind) -> Int {
        switch kind {
        case .pat: return pat
        case .treat: return treat
        case .hug: return hug
        }
    }

    var total: Int {
        pat + treat + hug
    }
}

struct PetMoodKudoSenderDto: Decodable, Identifiable, Equatable {
    let petId: UUID?
    let nickname: String
    let avatarUrl: String?
    let avatarColorHex: String?
    let kind: String
    let createdAt: Date?

    var id: String {
        "\(petId?.uuidString ?? nickname)-\(kind)-\(createdAt?.timeIntervalSince1970 ?? 0)"
    }

    init(
        petId: UUID? = nil,
        nickname: String,
        avatarUrl: String? = nil,
        avatarColorHex: String? = nil,
        kind: String,
        createdAt: Date? = nil
    ) {
        self.petId = petId
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.avatarColorHex = avatarColorHex
        self.kind = kind
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case petId, nickname, avatarUrl, avatarColorHex, kind, createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        petId = try container.decodeIfPresent(UUID.self, forKey: .petId)
        nickname = try container.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        avatarUrl = try container.decodeIfPresent(String.self, forKey: .avatarUrl)
        avatarColorHex = try container.decodeIfPresent(String.self, forKey: .avatarColorHex)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? PetMoodKudoKind.pat.rawValue
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

struct PetMoodKudosSummaryDto: Decodable, Equatable {
    let dateKey: String
    let counts: PetMoodKudoCountsDto
    let mySentKinds: [String]
    let recentSenders: [PetMoodKudoSenderDto]

    init(
        dateKey: String = "",
        counts: PetMoodKudoCountsDto = PetMoodKudoCountsDto(),
        mySentKinds: [String] = [],
        recentSenders: [PetMoodKudoSenderDto] = []
    ) {
        self.dateKey = dateKey
        self.counts = counts
        self.mySentKinds = mySentKinds
        self.recentSenders = recentSenders
    }

    private enum CodingKeys: String, CodingKey {
        case dateKey, counts, mySentKinds, recentSenders
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dateKey = try container.decodeIfPresent(String.self, forKey: .dateKey) ?? ""
        counts = try container.decodeIfPresent(PetMoodKudoCountsDto.self, forKey: .counts) ?? PetMoodKudoCountsDto()
        mySentKinds = try container.decodeIfPresent([String].self, forKey: .mySentKinds) ?? []
        recentSenders = try container.decodeIfPresent([PetMoodKudoSenderDto].self, forKey: .recentSenders) ?? []
    }
}

struct SendPetMoodKudoRequestDto: Encodable {
    let kind: String
    let fromPetId: String?

    init(kind: String, fromPetId: String? = nil) {
        self.kind = kind
        self.fromPetId = fromPetId?.lowercased()
    }
}
