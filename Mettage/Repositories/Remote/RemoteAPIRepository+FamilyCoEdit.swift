import Foundation

extension RemoteAPIRepository {
    // MARK: - Family Co-Edit Invites & Members (Contract 1–5)

    /// 1. Owner invites a family member by email or @handle (`POST /api/v1/pets/:petId/family-invites`).
    func createFamilyInvite(
        petId: UUID,
        memberIdentifier: String
    ) async throws -> FamilyMemberInviteDto {
        let trimmed = memberIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw APIError.server(status: 400, message: "memberIdentifier is required")
        }
        let body = CreateFamilyInviteRequestDto(memberIdentifier: trimmed)
        return try await api.send(
            .json(
                .post,
                "pets/\(petId.uuidString.lowercased())/family-invites",
                body: body,
                requiresAuth: true
            ),
            as: FamilyMemberInviteDto.self
        )
    }

    /// 2. Owner fetches family contributors and invites for a pet (`GET /api/v1/pets/:petId/family-members`).
    func fetchFamilyMembers(petId: UUID) async throws -> FamilyMembersListResponseDto {
        try await api.send(
            .get("pets/\(petId.uuidString.lowercased())/family-members", requiresAuth: true),
            as: FamilyMembersListResponseDto.self
        )
    }

    /// 3. Authenticated user fetches incoming family co-edit invites (`GET /api/v1/family-invites/incoming`).
    func fetchIncomingFamilyInvites() async throws -> IncomingFamilyInvitesResponseDto {
        try await api.send(
            .get("family-invites/incoming", requiresAuth: true),
            as: IncomingFamilyInvitesResponseDto.self
        )
    }

    /// 4. Invitee accepts or declines a pending family invite (`POST /api/v1/family-invites/:inviteId/respond`).
    func respondFamilyInvite(
        inviteId: String,
        action: String
    ) async throws -> FamilyMemberInviteDto {
        let normalizedInviteId = try normalizedFamilyPathSegment(inviteId, fieldName: "inviteId")
        let normalizedAction = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedAction == FamilyInviteRespondAction.accept.rawValue
                || normalizedAction == FamilyInviteRespondAction.decline.rawValue else {
            throw APIError.server(status: 400, message: "action must be accept or decline")
        }
        let body = RespondFamilyInviteRequestDto(action: normalizedAction)
        return try await api.send(
            .json(
                .post,
                "family-invites/\(normalizedInviteId)/respond",
                body: body,
                requiresAuth: true
            ),
            as: FamilyMemberInviteDto.self
        )
    }

    func respondFamilyInvite(
        inviteId: String,
        action: FamilyInviteRespondAction
    ) async throws -> FamilyMemberInviteDto {
        try await respondFamilyInvite(inviteId: inviteId, action: action.rawValue)
    }

    /// 5. Owner revokes an active family contributor or pending invite
    /// (`POST /api/v1/pets/:petId/family-members/:memberUserId/revoke`).
    func revokeFamilyMember(
        petId: UUID,
        memberUserId: Int
    ) async throws -> FamilyMemberInviteDto {
        guard memberUserId > 0 else {
            throw APIError.server(status: 400, message: "Invalid memberUserId")
        }
        return try await api.send(
            .send(
                .post,
                "pets/\(petId.uuidString.lowercased())/family-members/\(memberUserId)/revoke",
                requiresAuth: true
            ),
            as: FamilyMemberInviteDto.self
        )
    }

    // MARK: - Family Co-Edit Album Entries (Contract 6–9)

    /// 6. Fetches paginated family co-edit album entries (`GET /api/v1/pets/:petId/family-album/entries`).
    func fetchFamilyAlbumEntries(
        petId: UUID,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> FamilyAlbumEntriesResponseDto {
        let clampedLimit = min(max(limit, 1), 50)
        var query: [String: String] = ["limit": "\(clampedLimit)"]
        if let trimmedCursor = cursor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedCursor.isEmpty {
            query["cursor"] = trimmedCursor
        }
        return try await api.send(
            .get(
                "pets/\(petId.uuidString.lowercased())/family-album/entries",
                query: query,
                requiresAuth: true
            ),
            as: FamilyAlbumEntriesResponseDto.self
        )
    }

    /// 7. Adds a strictly private family co-edit photo/caption entry (`POST /api/v1/pets/:petId/family-album/entries`).
    /// Visibility is hardcoded to `"private"` at both request DTO and API boundary.
    func createFamilyAlbumEntry(
        petId: UUID,
        caption: String,
        mediaItems: [PostMediaItem],
        takenAt: Date? = nil
    ) async throws -> FamilyAlbumEntryDto {
        guard FamilyCoEditPolicy.canSubmitEntryContent(caption: caption, mediaItems: mediaItems) else {
            throw APIError.server(
                status: 400,
                message: "Caption and mediaItems cannot both be empty, and mediaItems cannot exceed \(FamilyCoEditPolicy.maxMediaItemsPerEntry)"
            )
        }
        let body = CreateFamilyAlbumEntryRequestDto(
            caption: caption,
            mediaItems: mediaItems,
            takenAt: takenAt
        )
        return try await api.send(
            .json(
                .post,
                "pets/\(petId.uuidString.lowercased())/family-album/entries",
                body: body,
                requiresAuth: true
            ),
            as: FamilyAlbumEntryDto.self
        )
    }

    /// 8. Updates the author's own caption while enforcing `"private"` visibility
    /// (`PATCH /api/v1/pets/:petId/family-album/entries/:entryId`).
    func updateFamilyAlbumEntry(
        petId: UUID,
        entryId: String,
        caption: String
    ) async throws -> FamilyAlbumEntryDto {
        let normalizedEntryId = try normalizedFamilyPathSegment(entryId, fieldName: "entryId")
        let body = UpdateFamilyAlbumEntryRequestDto(caption: caption)
        return try await api.send(
            .json(
                .patch,
                "pets/\(petId.uuidString.lowercased())/family-album/entries/\(normalizedEntryId)",
                body: body,
                requiresAuth: true
            ),
            as: FamilyAlbumEntryDto.self
        )
    }

    /// 9. Soft-deletes a family co-edit entry (`DELETE /api/v1/pets/:petId/family-album/entries/:entryId`).
    func deleteFamilyAlbumEntry(
        petId: UUID,
        entryId: String
    ) async throws {
        let normalizedEntryId = try normalizedFamilyPathSegment(entryId, fieldName: "entryId")
        _ = try await api.send(
            .send(
                .delete,
                "pets/\(petId.uuidString.lowercased())/family-album/entries/\(normalizedEntryId)",
                requiresAuth: true
            )
        )
    }

    // MARK: - Path Validation Helper

    private func normalizedFamilyPathSegment(_ raw: String, fieldName: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains("..") else {
            throw APIError.server(status: 400, message: "Invalid \(fieldName)")
        }
        if let uuid = UUID(uuidString: trimmed) {
            return uuid.uuidString.lowercased()
        }
        return trimmed
    }
}
