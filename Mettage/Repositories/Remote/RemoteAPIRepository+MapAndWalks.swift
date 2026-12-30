import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Map spots & Walks

    func fetchMapSpots(
        lat: Double? = nil,
        lng: Double? = nil,
        radiusMeters: Int = 5000,
        category: PetSpotCategory? = nil,
        source: String? = nil,
        policyTags: [PetSpotPolicyTag] = [],
        verifiedOnly: Bool? = nil,
        acceptedPetSize: SpotAcceptedPetSize? = nil,
        openArea: SpotOpenArea? = nil,
        limit: Int = 50
    ) async throws -> [PetSpotDto] {
        var query: [String: String] = [
            "radiusMeters": String(min(50000, max(500, radiusMeters))),
            "limit": String(min(100, max(1, limit))),
        ]
        if let lat, let lng {
            query["lat"] = String(lat)
            query["lng"] = String(lng)
        }
        if let category {
            query["category"] = category.rawValue
        }
        if let source {
            query["source"] = source
        }
        if !policyTags.isEmpty {
            query["policyTags"] = policyTags.map(\.rawValue).joined(separator: ",")
        }
        let verificationQuery = SpotVerificationFilter(
            verifiedOnly: verifiedOnly == true,
            acceptedPetSize: acceptedPetSize,
            openArea: openArea
        ).queryParameters()
        for (key, value) in verificationQuery {
            query[key] = value
        }
        let response: MapSpotsResponseDto = try await api.send(
            .get("map/spots", query: query, requiresAuth: api.token != nil),
            as: MapSpotsResponseDto.self
        )
        return response.items
    }

    func createMapSpotRemotely(_ dto: CreateMapSpotRequestDto) async throws -> PetSpotDto {
        try await api.send(
            .json(.post, "map/spots", body: dto, requiresAuth: true),
            as: PetSpotDto.self
        )
    }

    func fetchAdminMapSpots(
        status: AdminSpotStatusFilter = .all,
        verified: AdminSpotVerifiedFilter = .all,
        category: String? = nil,
        query: String? = nil,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> AdminMapSpotsResponseDto {
        var params: [String: String] = [
            "status": status.rawValue,
            "verified": verified.rawValue,
            "limit": String(min(50, max(1, limit))),
        ]
        if let category = category?.trimmingCharacters(in: .whitespacesAndNewlines), !category.isEmpty {
            params["category"] = category
        }
        if let query = query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            params["q"] = String(query.prefix(80))
        }
        if let cursor, !cursor.isEmpty {
            params["cursor"] = cursor
        }
        return try await api.send(
            .get("map/spots/admin", query: params, requiresAuth: true),
            as: AdminMapSpotsResponseDto.self
        )
    }

    func updateMapSpotVerification(
        spotId: String,
        request: UpdateSpotVerificationRequestDto
    ) async throws -> AdminCuratedSpotDto {
        let normalizedSpotId = spotId.lowercased()
        return try await api.send(
            .json(.patch, "map/spots/\(normalizedSpotId)/verification", body: request, requiresAuth: true),
            as: AdminCuratedSpotDto.self
        )
    }

    func updateMapSpotStatus(
        spotId: String,
        status: AdminSpotPublishStatus
    ) async throws -> AdminCuratedSpotDto {
        let normalizedSpotId = spotId.lowercased()
        let body = UpdateSpotStatusRequestDto(status: status)
        return try await api.send(
            .json(.patch, "map/spots/\(normalizedSpotId)/status", body: body, requiresAuth: true),
            as: AdminCuratedSpotDto.self
        )
    }

    func fetchSpotReviews(
        spotId: String,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> SpotReviewsResponseDto {
        var query: [String: String] = [
            "limit": String(min(50, max(1, limit))),
        ]
        if let cursor, !cursor.isEmpty {
            query["cursor"] = cursor
        }
        return try await api.send(
            .get("map/spots/\(spotId)/reviews", query: query, requiresAuth: api.token != nil),
            as: SpotReviewsResponseDto.self
        )
    }

    func createSpotReviewRemotely(
        spotId: String,
        rating: Int,
        content: String,
        authorPetId: UUID?,
        photoUrls: [String] = [],
        quickTags: [String] = []
    ) async throws -> CreateSpotReviewResponseDto {
        let body = CreateSpotReviewRequestDto(
            rating: min(5, max(1, rating)),
            content: content.trimmingCharacters(in: .whitespacesAndNewlines),
            authorPetId: authorPetId?.uuidString.lowercased(),
            photoUrls: photoUrls.isEmpty ? nil : photoUrls,
            quickTags: quickTags.isEmpty ? nil : quickTags
        )
        return try await api.send(
            .json(.post, "map/spots/\(spotId)/reviews", body: body, requiresAuth: true),
            as: CreateSpotReviewResponseDto.self
        )
    }

    func createWalkRemotely(_ dto: CreateWalkRequestDto) async throws -> WalkSessionDto {
        let initiatingUserId = session?.currentUserId
        let initiatingGeneration = api.sessionGeneration
        let initiatingPetId = session?.activePetId

        let result: WalkSessionDto = try await api.send(
            .json(.post, "walks", body: dto, requiresAuth: true),
            as: WalkSessionDto.self
        )
        if dto.createPost {
            guard shouldPersistWalkPostForInitiatingSession(
                initiatingUserId: initiatingUserId,
                initiatingGeneration: initiatingGeneration
            ), let authorUserId = initiatingUserId else {
                return result
            }
            persistLocalWalkPostIfNeeded(
                walk: result,
                request: dto,
                authorUserId: authorUserId,
                fallbackPetId: initiatingPetId
            )
            let activePetId = initiatingPetId
            Task { [weak self] in
                guard let self,
                      self.shouldPersistWalkPostForInitiatingSession(
                          initiatingUserId: authorUserId,
                          initiatingGeneration: initiatingGeneration
                      ) else {
                    return
                }
                await self.refreshAll(activePetId: activePetId, skipUserProfileFetch: true)
            }
        }
        return result
    }

    func shouldPersistWalkPostForInitiatingSession(
        initiatingUserId: UUID?,
        initiatingGeneration: UInt64
    ) -> Bool {
        guard let initiatingUserId,
              session?.currentUserId == initiatingUserId,
              api.sessionGeneration == initiatingGeneration else {
            return false
        }
        return true
    }

    static func resolveWalkPostVisibility(
        walkVisibility: String,
        requestVisibility: String
    ) -> PostVisibility {
        PostVisibility(rawValue: walkVisibility)
            ?? PostVisibility(rawValue: requestVisibility)
            ?? .private
    }

    func persistLocalWalkPostIfNeeded(
        walk: WalkSessionDto,
        request: CreateWalkRequestDto,
        authorUserId: UUID,
        fallbackPetId: UUID?
    ) {
        guard let postId = walk.postId,
              let authorPetId = walk.petIds.first ?? request.petIds.first ?? fallbackPetId else {
            session?.notifyPostsChanged()
            return
        }

        if fetchPost(id: postId) == nil {
            let linkedPetIds = walk.petIds.isEmpty ? (request.petIds.isEmpty ? [authorPetId] : request.petIds) : walk.petIds
            let rawCaption = (walk.caption ?? request.caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let photoSpots = walk.photoSpots ?? request.photoSpots ?? []
            let mediaItems = photoSpots.map { spot in
                PostMediaItem.remoteURL(spot.mediaUrl, key: spot.objectKey)
            }
            let visibility = Self.resolveWalkPostVisibility(
                walkVisibility: walk.visibility,
                requestVisibility: request.visibility
            )
            let timestamp = walk.createdAt ?? walk.endedAt ?? Date()

            let post = Post(
                id: postId,
                authorUserId: authorUserId,
                authorPetId: authorPetId,
                linkedPetIds: linkedPetIds,
                content: rawCaption,
                mediaItems: mediaItems,
                visibility: visibility,
                locationTag: "",
                remoteLikeCount: 0,
                remoteCommentCount: 0,
                createdAt: timestamp,
                updatedAt: timestamp
            )
            context.insert(post)
            try? context.save()
        }
        session?.notifyPostsChanged()
    }

    func fetchWalksRemotely(petId: UUID? = nil) async throws -> [WalkSessionDto] {
        var query: [String: String] = [:]
        if let petId {
            query["petId"] = petId.uuidString.lowercased()
        }
        let response: WalkSessionsResponseDto = try await api.send(
            .get("walks", query: query, requiresAuth: true),
            as: WalkSessionsResponseDto.self
        )
        return response.items
    }

    func fetchWalkRemotely(id: String) async throws -> WalkSessionDto {
        try await api.send(
            .get("walks/\(id)", requiresAuth: api.token != nil),
            as: WalkSessionDto.self
        )
    }

    func deleteWalkRemotely(id: String) async throws {
        _ = try await api.send(.send(.delete, "walks/\(id)", requiresAuth: true))
    }
}
