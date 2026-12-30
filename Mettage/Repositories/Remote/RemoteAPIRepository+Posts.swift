import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Posts (cache reads)

    func fetchPublicPosts() -> [Post] {
        let publicRaw = PostVisibility.public.rawValue
        let descriptor = FetchDescriptor<Post>(
            predicate: #Predicate { $0.visibilityRaw == publicRaw },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let posts = (try? context.fetch(descriptor)) ?? []
        guard !blockedUserIds.isEmpty else { return posts }
        return posts.filter { !blockedUserIds.contains($0.authorUserId) }
    }

    func fetchFollowingPosts(followerPetId: UUID) -> [Post] {
        ensureFollowIndexLoaded(for: followerPetId)
        guard let targets = followedPetIdsByFollower[followerPetId], !targets.isEmpty else {
            return []
        }
        return fetchPublicPosts().filter { targets.contains($0.authorPetId) }
    }

    func fetchTimelinePosts(for petId: UUID, includePrivate: Bool) -> [Post] {
        let candidates = includePrivate ? fetchAllPosts() : fetchPublicPosts()
        return candidates.filter { $0.linkedPetIds.contains(petId) }
    }

    private func fetchAllPosts() -> [Post] {
        let descriptor = FetchDescriptor<Post>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let posts = (try? context.fetch(descriptor)) ?? []
        guard !blockedUserIds.isEmpty else { return posts }
        return posts.filter { !blockedUserIds.contains($0.authorUserId) }
    }

    // MARK: - Posts (sync surface: optimistic edit/unlink/delete; creation via createPostRemotely)

    func createPost(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String
    ) -> Post {
        // Remote mode uses createPostRemotely; this satisfies the protocol.
        let normalizedLinked = linkedPetIds.isEmpty ? [authorPetId] : linkedPetIds
        let post = Post(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: normalizedLinked,
            content: content,
            mediaItems: mediaItems,
            visibility: visibility,
            locationTag: locationTag
        )
        context.insert(post)
        try? context.save()
        return post
    }

    func createPostRemotely(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String,
        communityId: String? = nil
    ) async throws -> Post {
        try await createPostRemotely(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            content: content,
            mediaItems: mediaItems,
            visibility: visibility,
            locationTag: locationTag,
            communityId: communityId,
            idempotencyKey: nil
        )
    }

    func createPostRemotely(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String,
        communityId: String? = nil,
        idempotencyKey: String?
    ) async throws -> Post {
        var normalizedLinked = linkedPetIds.isEmpty ? [authorPetId] : linkedPetIds
        if !normalizedLinked.contains(authorPetId) {
            normalizedLinked.append(authorPetId)
        }
        var body = CreatePostRequestDto(authorPetId: authorPetId)
        body.linkedPetIds = normalizedLinked
        body.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        body.visibility = visibility.rawValue
        body.locationTag = locationTag.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedCommunityId = communityId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmedCommunityId.isEmpty {
            body.communityId = trimmedCommunityId.lowercased()
        }
        body.mediaItems = mediaItems.map { item in
            PostMediaItemDto(id: item.id, kind: item.kind.rawValue, value: item.value, key: item.key, width: item.width, height: item.height)
        }

        var extraHeaders: [String: String] = [:]
        if let rawKey = idempotencyKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           PostPublishIdempotency.isValidHeaderValue(rawKey) {
            extraHeaders["Idempotency-Key"] = rawKey
        }

        let dto: HydratedPostDto = try await api.send(
            .json(.post, "posts", body: body, requiresAuth: true, extraHeaders: extraHeaders),
            as: HydratedPostDto.self
        )
        let post = upsertPost(dto)
        try? context.save()
        session?.notifyPostsChanged()
        return post
    }

    func updatePost(
        _ post: Post,
        content: String,
        visibility: PostVisibility,
        linkedPetIds: [UUID],
        locationTag: String
    ) {
        let snapshot = PostSnapshot(post: post)
        post.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        post.visibility = visibility
        post.linkedPetIds = linkedPetIds
        post.locationTag = locationTag.trimmingCharacters(in: .whitespacesAndNewlines)
        post.updatedAt = Date()
        try? context.save()
        session?.notifyPostsChanged()

        Task { [weak self] in
            guard let self else { return }
            var body = UpdatePostRequestDto()
            body.content = post.content
            body.visibility = visibility.rawValue
            body.linkedPetIds = linkedPetIds
            body.locationTag = post.locationTag
            body.mediaItems = post.mediaItems.map { item in
                PostMediaItemDto(id: item.id, kind: item.kind.rawValue, value: item.value, key: item.key, width: item.width, height: item.height)
            }
            do {
                _ = try await self.api.send(.json(.patch, "posts/\(post.id.uuidString)", body: body, requiresAuth: true))
            } catch {
                await MainActor.run {
                    snapshot.restore(into: post)
                    self.reportError(error)
                }
            }
        }
    }

    func unlinkPet(_ petId: UUID, from post: Post) {
        post.linkedPetIds.removeAll { $0 == petId }
        post.updatedAt = Date()
        try? context.save()
        session?.notifyPostsChanged()

        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.api.send(.send(.delete, "posts/\(post.id.uuidString)/pets/\(petId.uuidString)", requiresAuth: true))
            } catch {
                await MainActor.run {
                    if !post.linkedPetIds.contains(petId) {
                        post.linkedPetIds.append(petId)
                    }
                    self.reportError(error)
                }
            }
        }
    }

    func deletePost(_ post: Post) {
        let snapshot = PostSnapshot(post: post)
        let postId = post.id
        for comment in fetchComments(postId: postId) {
            context.delete(comment)
        }
        for like in fetchLikes(postId: postId) {
            context.delete(like)
        }
        removePostFromLikeIndex(postId)
        context.delete(post)
        try? context.save()
        session?.notifyPostsChanged()

        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.api.send(.send(.delete, "posts/\(postId.uuidString)", requiresAuth: true))
            } catch {
                await MainActor.run {
                    _ = snapshot.reInsert(into: self.context)
                    self.reportError(error)
                }
            }
        }
    }

    // MARK: - Comments (cache reads & optimistic insert)

    func fetchComments(postId: UUID) -> [Comment] {
        let targetPostId = postId
        let descriptor = FetchDescriptor<Comment>(
            predicate: #Predicate { $0.postId == targetPostId },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        let comments = (try? context.fetch(descriptor)) ?? []
        let authorAllowed = comments.filter { !blockedUserIds.contains($0.authorUserId) }
        let original = fetchPost(id: targetPostId)
        let viewerUserId = session?.currentUserId
        let loggedIn = session?.isLoggedIn == true
        // Live public posts stay readable while logged out. Logout leftovers
        // are removed by removeCommentsWithoutCachedPosts, not this query.
        let viewingPublic = original?.visibility == .public
        return authorAllowed.filter { comment in
            CommentOriginalPostAccess.canOpenOriginalPost(
                postExists: original != nil,
                visibilityRawValue: original?.visibility.rawValue ?? "",
                viewerIsOwner: viewerUserId != nil && original?.authorUserId == viewerUserId,
                viewerIsLoggedIn: loggedIn || viewingPublic,
                postAuthorBlocked: original.map { blockedUserIds.contains($0.authorUserId) } ?? false,
                commentAuthorBlocked: blockedUserIds.contains(comment.authorUserId),
                sessionEnded: false
            )
        }
    }

    func addComment(postId: UUID, authorUserId: UUID, authorPetId: UUID, content: String) -> Comment {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let optimistic = Comment(
            postId: postId,
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            content: trimmed
        )
        context.insert(optimistic)
        if let post = fetchPost(id: postId), let cached = post.remoteCommentCount {
            post.remoteCommentCount = cached + 1
        }
        try? context.save()
        session?.notifyPostsChanged()

        Task { [weak self] in
            guard let self else { return }
            do {
                let body = CreateCommentRequestDto(petId: authorPetId, content: trimmed)
                let dto: CommentDto = try await self.api.send(
                    .json(.post, "posts/\(postId.uuidString)/comments", body: body, requiresAuth: true),
                    as: CommentDto.self
                )
                await MainActor.run {
                    self.context.delete(optimistic)
                    _ = self.upsertComment(dto)
                    try? self.context.save()
                    self.session?.notifyPostsChanged()
                }
            } catch {
                await MainActor.run {
                    self.context.delete(optimistic)
                    if let post = self.fetchPost(id: postId), let cached = post.remoteCommentCount {
                        post.remoteCommentCount = max(0, cached - 1)
                    }
                    try? self.context.save()
                    self.session?.notifyPostsChanged()
                    self.reportError(error)
                }
            }
        }
        return optimistic
    }

    // MARK: - Likes (optimistic)

    func isLiked(postId: UUID, by petId: UUID) -> Bool {
        ensureLikeIndexLoaded(for: petId)
        return likedPostIdsByPet[petId]?.contains(postId) ?? false
    }

    func likeCount(postId: UUID) -> Int {
        if let post = fetchPost(id: postId), let cached = post.remoteLikeCount {
            return cached
        }
        return fetchLikeCount(postId: postId)
    }

    @discardableResult
    func toggleLike(postId: UUID, by petId: UUID) -> Bool {
        let existing = fetchLikeRelation(postId: postId, petId: petId)
        let post = fetchPost(id: postId)
        let willLike = existing == nil

        if let existing {
            context.delete(existing)
        } else {
            context.insert(LikeRelation(postId: postId, likerPetId: petId))
        }
        setLikeIndex(postId: postId, petId: petId, liked: willLike)
        if let post, let cached = post.remoteLikeCount {
            post.remoteLikeCount = max(0, cached + (willLike ? 1 : -1))
        }
        try? context.save()
        session?.notifyLikesChanged()

        Task { [weak self] in
            guard let self else { return }
            do {
                let body = ToggleLikeRequestDto(petId: petId)
                let response: ToggleLikeResponseDto = try await self.api.send(
                    .json(.post, "posts/\(postId.uuidString)/like", body: body, requiresAuth: true),
                    as: ToggleLikeResponseDto.self
                )
                await MainActor.run {
                    self.applyServerLikeState(postId: postId, petId: petId, response: response)
                }
            } catch {
                await MainActor.run {
                    self.rollbackLike(postId: postId, petId: petId, intended: willLike)
                    self.reportError(error)
                }
            }
        }
        return willLike
    }

    private func applyServerLikeState(postId: UUID, petId: UUID, response: ToggleLikeResponseDto) {
        let existing = fetchLikeRelation(postId: postId, petId: petId)
        if response.liked, existing == nil {
            context.insert(LikeRelation(postId: postId, likerPetId: petId))
        } else if !response.liked, let existing {
            context.delete(existing)
        }
        setLikeIndex(postId: postId, petId: petId, liked: response.liked)
        if let post = fetchPost(id: postId) {
            post.remoteLikeCount = response.likeCount
        }
        try? context.save()
        session?.notifyLikesChanged()
    }

    private func rollbackLike(postId: UUID, petId: UUID, intended: Bool) {
        let existing = fetchLikeRelation(postId: postId, petId: petId)
        if intended, let existing {
            context.delete(existing)
        } else if !intended, existing == nil {
            context.insert(LikeRelation(postId: postId, likerPetId: petId))
        }
        setLikeIndex(postId: postId, petId: petId, liked: !intended)
        if let post = fetchPost(id: postId), let cached = post.remoteLikeCount {
            post.remoteLikeCount = max(0, cached + (intended ? -1 : 1))
        }
        try? context.save()
        session?.notifyLikesChanged()
    }
}

extension RemoteDataRepository {
    func createPostRemotely(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String,
        communityId: String? = nil,
        idempotencyKey: String?
    ) async throws -> Post {
        if let concrete = self as? RemoteAPIRepository {
            return try await concrete.createPostRemotely(
                authorUserId: authorUserId,
                authorPetId: authorPetId,
                linkedPetIds: linkedPetIds,
                content: content,
                mediaItems: mediaItems,
                visibility: visibility,
                locationTag: locationTag,
                communityId: communityId,
                idempotencyKey: idempotencyKey
            )
        }
        return try await createPostRemotely(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            content: content,
            mediaItems: mediaItems,
            visibility: visibility,
            locationTag: locationTag,
            communityId: communityId
        )
    }
}
