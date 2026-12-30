import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Batch 3: Daily Moments / Tasks

    func fetchTodayTasks() async throws -> DailyTasksTodayDto {
        try await fetchTodayTasks(petId: nil)
    }

    func fetchTodayTasks(petId: UUID?) async throws -> DailyTasksTodayDto {
        var query: [String: String] = [:]
        if let petId {
            query["petId"] = petId.uuidString.lowercased()
        }
        return try await api.send(
            .get("tasks/today", query: query, requiresAuth: true),
            as: DailyTasksTodayDto.self
        )
    }

    func completeDailyTask(taskKey: String, petId: UUID? = nil) async throws -> DailyTasksTodayDto {
        let normalizedKey = taskKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = CompleteDailyTaskRequestDto(petId: petId?.uuidString.lowercased())
        return try await api.send(
            .json(.post, "tasks/\(normalizedKey)/complete", body: body, requiresAuth: true),
            as: DailyTasksTodayDto.self
        )
    }

    func skipDailyTask(taskKey: String, petId: UUID? = nil) async throws -> DailyTasksTodayDto {
        let normalizedKey = taskKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = SkipDailyTaskRequestDto(petId: petId?.uuidString.lowercased())
        return try await api.send(
            .json(.post, "tasks/\(normalizedKey)/skip", body: body, requiresAuth: true),
            as: DailyTasksTodayDto.self
        )
    }

    // MARK: - Batch 3: AI Pet Mood Stickers

    func generatePetAIStickers(
        petId: UUID,
        sourceImageUrl: String? = nil,
        style: String = "cream_journal"
    ) async throws -> GenerateAIStickersResponseDto {
        let trimmedSource = sourceImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = GenerateAIStickersRequestDto(
            sourceImageUrl: (trimmedSource?.isEmpty == false) ? trimmedSource : nil,
            style: style
        )
        let response: GenerateAIStickersResponseDto = try await api.send(
            .json(
                .post,
                "pets/\(petId.uuidString.lowercased())/ai-stickers",
                body: body,
                requiresAuth: true,
                timeoutInterval: 135
            ),
            as: GenerateAIStickersResponseDto.self
        )

        if let pet = fetchPet(id: petId) {
            pet.aiMoodStickers = response.stickers
            pet.aiAvatarStyle = response.style
            pet.aiGeneratedAt = response.generatedAt ?? Date()
            try? context.save()
            session?.notifyPetsChanged()
        }

        return response
    }

    // MARK: - Batch 3: Inline Translation

    func translateText(_ text: String, targetLang: AppLanguage) async throws -> TranslateResponseDto {
        let body = TranslateRequestDto(
            text: text,
            targetLang: targetLang.apiTargetCode
        )
        return try await api.send(
            .json(.post, "translate", body: body, requiresAuth: api.token != nil),
            as: TranslateResponseDto.self
        )
    }
}

extension RemoteDataRepository {
    func fetchTodayTasks(petId: UUID?) async throws -> DailyTasksTodayDto {
        if let concrete = self as? RemoteAPIRepository {
            return try await concrete.fetchTodayTasks(petId: petId)
        }
        guard let petId else {
            return try await fetchTodayTasks()
        }
        return try await api.send(
            .get("tasks/today", query: ["petId": petId.uuidString.lowercased()], requiresAuth: true),
            as: DailyTasksTodayDto.self
        )
    }

    func skipDailyTask(taskKey: String, petId: UUID? = nil) async throws -> DailyTasksTodayDto {
        if let concrete = self as? RemoteAPIRepository {
            return try await concrete.skipDailyTask(taskKey: taskKey, petId: petId)
        }
        let normalizedKey = taskKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = SkipDailyTaskRequestDto(petId: petId?.uuidString.lowercased())
        return try await api.send(
            .json(.post, "tasks/\(normalizedKey)/skip", body: body, requiresAuth: true),
            as: DailyTasksTodayDto.self
        )
    }
}
