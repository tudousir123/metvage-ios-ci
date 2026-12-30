import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Comment Inbox (GET /interactions/inbox/comments & POST /read)

    func fetchCommentInbox(
        limit: Int = 20,
        cursor: String? = nil,
        unreadOnly: Bool = false
    ) async throws -> CommentInboxResponseDTO {
        let clampedLimit = min(max(limit, 1), 50)
        var query: [String: String] = [
            "limit": "\(clampedLimit)",
            "unreadOnly": unreadOnly ? "true" : "false",
        ]
        if let trimmedCursor = cursor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedCursor.isEmpty {
            query["cursor"] = trimmedCursor
        }
        return try await api.send(
            .get("interactions/inbox/comments", query: query, requiresAuth: true),
            as: CommentInboxResponseDTO.self
        )
    }

    func markCommentInboxRead(
        commentIds: [String]? = nil,
        postId: String? = nil,
        markAll: Bool? = nil
    ) async throws -> MarkCommentInboxReadResponseDTO {
        let normalizedCommentIds: [String]? = commentIds.flatMap { ids in
            let cleaned = ids
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return cleaned.isEmpty ? nil : cleaned
        }
        let normalizedPostId: String? = postId
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .flatMap { $0.isEmpty ? nil : $0 }
        let normalizedMarkAll: Bool? = (markAll == true) ? true : nil

        guard normalizedCommentIds != nil || normalizedPostId != nil || normalizedMarkAll != nil else {
            return MarkCommentInboxReadResponseDTO(updatedCount: 0, unreadCount: 0)
        }

        let body = MarkCommentInboxReadRequestDTO(
            commentIds: normalizedCommentIds,
            postId: normalizedPostId,
            markAll: normalizedMarkAll
        )
        return try await api.send(
            .json(.post, "interactions/inbox/comments/read", body: body, requiresAuth: true),
            as: MarkCommentInboxReadResponseDTO.self
        )
    }

    // MARK: - Original Post Resolution & Access Guard

    /// Fetches a single post from `GET /api/v1/posts/:postId`, verifies viewer access,
    /// and upserts it into the local SwiftData cache. Returns `nil` and purges stale cache
    /// when the post is deleted, private to another user, or authored by a blocked user.
    func fetchPostDetail(postId: UUID, viewerPetId: UUID? = nil) async -> Post? {
        var query: [String: String] = [:]
        if let viewerPetId {
            query["viewerPetId"] = viewerPetId.uuidString
        }

        do {
            let dto: HydratedPostDto = try await api.send(
                .get("posts/\(postId.uuidString.lowercased())", query: query, requiresAuth: api.token != nil),
                as: HydratedPostDto.self
            )
            let authorUserUUID = RemoteIDMapper.userUUID(from: dto.authorUserId)
            let viewerUserId = session?.currentUserId
            let isLoggedIn = session?.isLoggedIn == true
            let visibilityRaw = dto.visibility ?? PostVisibility.public.rawValue
            let canAccess = CommentOriginalPostAccess.canOpenOriginalPost(
                postExists: true,
                visibilityRawValue: visibilityRaw,
                viewerIsOwner: viewerUserId != nil && viewerUserId == authorUserUUID,
                viewerIsLoggedIn: isLoggedIn,
                postAuthorBlocked: blockedUserIds.contains(authorUserUUID),
                commentAuthorBlocked: false,
                sessionEnded: !isLoggedIn
            )
            guard canAccess else {
                purgeInaccessibleCachedPost(postId: postId)
                return nil
            }
            let post = upsertPost(dto, viewerPetId: viewerPetId)
            try? context.save()
            session?.notifyPostsChanged()
            return post
        } catch let apiError as APIError {
            if case .server(let status, _) = apiError, status == 403 || status == 404 {
                purgeInaccessibleCachedPost(postId: postId)
            }
            return nil
        } catch {
            return nil
        }
    }

    /// Checks whether a cached commenter pet belongs to a blocked user.
    func isCommentInboxItemBlocked(_ item: CommentInboxItemDTO) -> Bool {
        guard !blockedUserIds.isEmpty else { return false }
        if let commenterPetUUID = item.commenterPetUUID,
           let pet = fetchPet(id: commenterPetUUID),
           blockedUserIds.contains(pet.ownerId) {
            return true
        }
        if let postUUID = item.postUUID,
           let post = fetchPost(id: postUUID),
           blockedUserIds.contains(post.authorUserId) {
            return true
        }
        return false
    }

    /// Always revalidates the target post against `GET /api/v1/posts/:postId` before opening
    /// from the comment inbox so posts deleted or made private on another device cannot open
    /// via stale local SwiftData cache. Purges local cache and toasts "原帖已不可访问" on denial.
    func ensurePostForCommentInbox(
        postId: UUID,
        viewerPetId: UUID? = nil,
        showUnavailableToast: Bool = true
    ) async -> Post? {
        guard let session, session.isLoggedIn else {
            return nil
        }

        if let fetched = await fetchPostDetail(postId: postId, viewerPetId: viewerPetId) {
            return fetched
        }

        if showUnavailableToast {
            session.showToast(
                icon: "lock.slash",
                text: session.t("原帖已不可访问", "Original post is no longer accessible"),
                tint: Theme.accentHeart
            )
        }
        return nil
    }

    func ensurePostForCommentInbox(
        postIdString: String,
        viewerPetId: UUID? = nil,
        showUnavailableToast: Bool = true
    ) async -> Post? {
        let trimmed = postIdString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let postId = UUID(uuidString: trimmed) else {
            if showUnavailableToast, let session {
                session.showToast(
                    icon: "lock.slash",
                    text: session.t("原帖已不可访问", "Original post is no longer accessible"),
                    tint: Theme.accentHeart
                )
            }
            return nil
        }
        return await ensurePostForCommentInbox(
            postId: postId,
            viewerPetId: viewerPetId,
            showUnavailableToast: showUnavailableToast
        )
    }

    private func purgeInaccessibleCachedPost(postId: UUID) {
        let targetPostId = postId
        let commentDescriptor = FetchDescriptor<Comment>(
            predicate: #Predicate { $0.postId == targetPostId }
        )
        let cachedComments = (try? context.fetch(commentDescriptor)) ?? []
        var didMutate = false
        for comment in cachedComments {
            context.delete(comment)
            didMutate = true
        }
        for like in fetchLikes(postId: postId) {
            context.delete(like)
            didMutate = true
        }
        removePostFromLikeIndex(postId)
        if let post = fetchPost(id: postId) {
            context.delete(post)
            didMutate = true
        }
        if didMutate {
            try? context.save()
            session?.notifyPostsChanged()
        }
    }
}
