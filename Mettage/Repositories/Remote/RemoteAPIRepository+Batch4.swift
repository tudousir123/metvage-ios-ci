import Foundation

extension RemoteAPIRepository {
    // MARK: - Batch 4: Publish Walk as Travel Guide

    func publishWalkAsGuide(walkId: String, dto: PublishWalkAsGuideRequestDto) async throws -> TravelGuideDto {
        try await api.send(
            .json(
                .post,
                "walks/\(walkId.lowercased())/publish-guide",
                body: dto,
                requiresAuth: true
            ),
            as: TravelGuideDto.self
        )
    }

    // MARK: - Batch 4: Pet Mood Kudos

    func fetchPetMoodKudos(petId: UUID) async throws -> PetMoodKudosSummaryDto {
        try await api.send(
            .get("pets/\(petId.uuidString.lowercased())/mood-kudos", requiresAuth: api.token != nil),
            as: PetMoodKudosSummaryDto.self
        )
    }

    func sendPetMoodKudo(
        petId: UUID,
        kind: PetMoodKudoKind,
        fromPetId: UUID? = nil
    ) async throws -> PetMoodKudosSummaryDto {
        let body = SendPetMoodKudoRequestDto(
            kind: kind.rawValue,
            fromPetId: fromPetId?.uuidString.lowercased()
        )
        return try await api.send(
            .json(
                .post,
                "pets/\(petId.uuidString.lowercased())/mood-kudos",
                body: body,
                requiresAuth: true
            ),
            as: PetMoodKudosSummaryDto.self
        )
    }
}
