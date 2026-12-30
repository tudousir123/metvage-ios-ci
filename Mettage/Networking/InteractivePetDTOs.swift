import Foundation

// MARK: - AI Photoreal Interactive Pet

struct GenerateAIInteractivePetRequestDto: Encodable {
    let sourceImageBase64: String?
    let sourceImageMimeType: String?
    let generateHero: Bool

    init(
        sourceImageBase64: String? = nil,
        sourceImageMimeType: String? = nil,
        generateHero: Bool = true
    ) {
        self.sourceImageBase64 = sourceImageBase64
        self.sourceImageMimeType = sourceImageMimeType
        self.generateHero = generateHero
    }
}

struct GenerateAIInteractivePetResponseDto: Decodable, Equatable {
    let petId: String
    let aiHeroImageUrl: String?
    let aiInteractiveFrames: PetAIInteractiveFrames
    let generatedAt: Date?
}

// MARK: - AI 3D Cartoon Interactive Video Pet

struct GenerateAIInteractiveVideoRequestDto: Encodable {
    let sourceImageBase64: String?
    let sourceImageMimeType: String?

    init(
        sourceImageBase64: String? = nil,
        sourceImageMimeType: String? = nil
    ) {
        self.sourceImageBase64 = sourceImageBase64
        self.sourceImageMimeType = sourceImageMimeType
    }
}

struct GenerateAIInteractiveVideoResponseDto: Decodable, Equatable {
    let petId: String
    let aiInteractiveVideos: PetAIInteractiveVideos
}
