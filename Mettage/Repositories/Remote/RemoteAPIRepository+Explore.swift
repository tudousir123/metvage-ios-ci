import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Explore: Global Pet Communities

    func fetchCommunities(
        continent: CommunityContinent? = nil
    ) async throws -> CommunitiesListResponseDto {
        var query: [String: String] = [:]
        if let continent {
            query["continent"] = continent.rawValue
        }
        return try await api.send(
            .get("communities", query: query, requiresAuth: api.token != nil),
            as: CommunitiesListResponseDto.self
        )
    }

    func fetchCommunityDetail(
        idOrSlug: String
    ) async throws -> (detail: CommunityDetailResponseDto, posts: [Post]) {
        let normalizedKey = idOrSlug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let detail: CommunityDetailResponseDto = try await api.send(
            .get("communities/\(normalizedKey)", requiresAuth: api.token != nil),
            as: CommunityDetailResponseDto.self
        )
        let viewerPetId = session?.activePetId
        let posts = detail.posts.map { upsertPost($0, viewerPetId: viewerPetId) }
        try? context.save()
        return (detail, posts)
    }

    func toggleCommunityMembership(
        communityId: String,
        joined: Bool? = nil
    ) async throws -> CommunityMembershipResponseDto {
        let body = CommunityMembershipRequestDto(joined: joined)
        return try await api.send(
            .json(.post, "communities/\(communityId.lowercased())/membership", body: body, requiresAuth: true),
            as: CommunityMembershipResponseDto.self
        )
    }

    // MARK: - Explore: Pet Travel Guides & Q&A

    func fetchTravelGuides(
        category: TravelGuideCategory? = nil,
        query searchQuery: String? = nil,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> TravelGuidesResponseDto {
        var params: [String: String] = [
            "limit": String(min(50, max(1, limit))),
        ]
        if let category {
            params["category"] = category.rawValue
        }
        if let trimmedQuery = searchQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmedQuery.isEmpty {
            params["q"] = trimmedQuery
        }
        if let cursor, !cursor.isEmpty {
            params["cursor"] = cursor
        }
        return try await api.send(
            .get("travel-guides", query: params, requiresAuth: api.token != nil),
            as: TravelGuidesResponseDto.self
        )
    }

    func fetchTravelGuideDetail(id: String) async throws -> TravelGuideDto {
        try await api.send(
            .get("travel-guides/\(id.lowercased())", requiresAuth: api.token != nil),
            as: TravelGuideDto.self
        )
    }

    func createTravelGuideRemotely(_ dto: CreateTravelGuideRequestDto) async throws -> TravelGuideDto {
        try await api.send(
            .json(.post, "travel-guides", body: dto, requiresAuth: true),
            as: TravelGuideDto.self
        )
    }

    func fetchTravelGuideQuestions(
        guideId: String,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> TravelGuideQuestionsResponseDto {
        var params: [String: String] = [
            "limit": String(min(50, max(1, limit))),
        ]
        if let cursor, !cursor.isEmpty {
            params["cursor"] = cursor
        }
        return try await api.send(
            .get("travel-guides/\(guideId.lowercased())/questions", query: params, requiresAuth: api.token != nil),
            as: TravelGuideQuestionsResponseDto.self
        )
    }

    func createTravelGuideQuestionRemotely(
        guideId: String,
        content: String,
        authorPetId: UUID?
    ) async throws -> CreateTravelGuideQuestionResponseDto {
        let body = CreateTravelGuideQuestionRequestDto(
            content: content.trimmingCharacters(in: .whitespacesAndNewlines),
            authorPetId: authorPetId?.uuidString.lowercased()
        )
        return try await api.send(
            .json(.post, "travel-guides/\(guideId.lowercased())/questions", body: body, requiresAuth: true),
            as: CreateTravelGuideQuestionResponseDto.self
        )
    }
}
