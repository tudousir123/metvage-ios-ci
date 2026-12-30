import Foundation

/// Resolved absolute URLs for an AI-generated 3D cartoon interactive video pet.
struct InteractiveCartoonVideoURLs: Equatable, Hashable, Sendable {
    let style: String
    let cartoonImage: URL
    let idle: URL
    let pettingHappy: URL
    let eatingTreat: URL
}

/// Persisted metadata and media URL strings for a pet's 3D cartoon interactive videos.
struct PetAIInteractiveVideos: Codable, Equatable, Hashable, Sendable {
    let style: String
    let cartoonImageUrl: String
    let idle: String
    let pettingHappy: String
    let eatingTreat: String
    let generatedAt: Date?

    init(
        style: String,
        cartoonImageUrl: String,
        idle: String,
        pettingHappy: String,
        eatingTreat: String,
        generatedAt: Date? = nil
    ) {
        self.style = style
        self.cartoonImageUrl = cartoonImageUrl
        self.idle = idle
        self.pettingHappy = pettingHappy
        self.eatingTreat = eatingTreat
        self.generatedAt = generatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case style
        case cartoonImageUrl
        case idle
        case pettingHappy
        case eatingTreat
        case generatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        style = try container.decode(String.self, forKey: .style)
        cartoonImageUrl = try container.decode(String.self, forKey: .cartoonImageUrl)
        idle = try container.decode(String.self, forKey: .idle)
        pettingHappy = try container.decode(String.self, forKey: .pettingHappy)
        eatingTreat = try container.decode(String.self, forKey: .eatingTreat)

        if container.contains(.generatedAt), !(try container.decodeNil(forKey: .generatedAt)) {
            if let decodedDate = try? container.decode(Date.self, forKey: .generatedAt) {
                generatedAt = decodedDate
            } else if let rawString = try? container.decode(String.self, forKey: .generatedAt) {
                let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
                generatedAt = trimmed.isEmpty ? nil : ISO8601DateFormatter.parseFlexible(trimmed)
            } else {
                generatedAt = nil
            }
        } else {
            generatedAt = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(style, forKey: .style)
        try container.encode(cartoonImageUrl, forKey: .cartoonImageUrl)
        try container.encode(idle, forKey: .idle)
        try container.encode(pettingHappy, forKey: .pettingHappy)
        try container.encode(eatingTreat, forKey: .eatingTreat)
        try container.encodeIfPresent(generatedAt, forKey: .generatedAt)
    }

    var isComplete: Bool {
        ![cartoonImageUrl, idle, pettingHappy, eatingTreat].contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func resolvedVideoURLs(apiBaseURL: URL = AppConfig.apiBaseURL) -> InteractiveCartoonVideoURLs? {
        guard isComplete,
              let cartoonImage = MediaURLResolver.resolve(cartoonImageUrl, apiBaseURL: apiBaseURL),
              let idleURL = MediaURLResolver.resolve(idle, apiBaseURL: apiBaseURL),
              let pettingHappyURL = MediaURLResolver.resolve(pettingHappy, apiBaseURL: apiBaseURL),
              let eatingTreatURL = MediaURLResolver.resolve(eatingTreat, apiBaseURL: apiBaseURL) else {
            return nil
        }
        return InteractiveCartoonVideoURLs(
            style: style,
            cartoonImage: cartoonImage,
            idle: idleURL,
            pettingHappy: pettingHappyURL,
            eatingTreat: eatingTreatURL
        )
    }
}
