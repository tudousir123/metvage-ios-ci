import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - AI Photoreal Interactive Pet

    func generatePetAIInteractivePet(
        petId: UUID,
        sourceImageBase64: String? = nil,
        sourceImageMimeType: String? = nil,
        generateHero: Bool = true
    ) async throws -> GenerateAIInteractivePetResponseDto {
        let trimmedBase64 = sourceImageBase64?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedBase64 = (trimmedBase64?.isEmpty == false) ? trimmedBase64 : nil
        let trimmedMime = sourceImageMimeType?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedMime: String?
        if normalizedBase64 != nil {
            normalizedMime = (trimmedMime?.isEmpty == false) ? trimmedMime : "image/jpeg"
        } else {
            normalizedMime = nil
        }

        let body = GenerateAIInteractivePetRequestDto(
            sourceImageBase64: normalizedBase64,
            sourceImageMimeType: normalizedMime,
            generateHero: generateHero
        )

        let response: GenerateAIInteractivePetResponseDto = try await api.send(
            .json(
                .post,
                "pets/\(petId.uuidString.lowercased())/ai-interactive-pet",
                body: body,
                requiresAuth: true,
                timeoutInterval: 135
            ),
            as: GenerateAIInteractivePetResponseDto.self
        )

        if let pet = fetchPet(id: petId) {
            if let heroUrl = response.aiHeroImageUrl {
                pet.aiHeroImageUrl = heroUrl
            }
            pet.aiInteractiveFrames = response.aiInteractiveFrames
            pet.aiInteractiveGeneratedAt = response.generatedAt ?? Date()
            try? context.save()
            session?.notifyPetsChanged()
        }

        return response
    }

    // MARK: - AI 3D Cartoon Interactive Video Pet

    func generatePetInteractiveVideo(
        petId: UUID,
        sourceImageBase64: String? = nil,
        sourceImageMimeType: String? = nil
    ) async throws -> GenerateAIInteractiveVideoResponseDto {
        let trimmedBase64 = sourceImageBase64?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedBase64 = (trimmedBase64?.isEmpty == false) ? trimmedBase64 : nil
        let trimmedMime = sourceImageMimeType?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedMime: String?
        if normalizedBase64 != nil {
            normalizedMime = (trimmedMime?.isEmpty == false) ? trimmedMime : "image/jpeg"
        } else {
            normalizedMime = nil
        }

        let body = GenerateAIInteractiveVideoRequestDto(
            sourceImageBase64: normalizedBase64,
            sourceImageMimeType: normalizedMime
        )

        let response: GenerateAIInteractiveVideoResponseDto = try await api.send(
            .json(
                .post,
                "pets/\(petId.uuidString.lowercased())/ai-interactive-video",
                body: body,
                requiresAuth: true,
                timeoutInterval: 180
            ),
            as: GenerateAIInteractiveVideoResponseDto.self
        )

        if let pet = fetchPet(id: petId) {
            pet.aiInteractiveVideos = response.aiInteractiveVideos
            try? context.save()
            session?.notifyPetsChanged()
        }

        return response
    }
}
