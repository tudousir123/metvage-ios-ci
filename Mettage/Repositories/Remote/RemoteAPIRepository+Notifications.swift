import Foundation
import SwiftData

// MARK: - 404 Fallback Cross-Account / Session Generation Guard

/// Pure guard ensuring HTTP 404 legacy fallbacks (especially write calls such as
/// `markCommentInboxRead`) never execute after an account switch, logout, or session rotation.
enum ActivityNotificationFallbackGuard {
    static func canProceed(
        capturedSessionGen: UInt64,
        currentSessionGen: UInt64,
        capturedAccountId: UUID?,
        currentAccountId: UUID?
    ) -> Bool {
        guard capturedSessionGen == currentSessionGen else { return false }
        guard let capturedAccountId, let currentAccountId else { return false }
        return capturedAccountId == currentAccountId
    }

    static func ensureCanProceed(
        capturedSessionGen: UInt64,
        currentSessionGen: UInt64,
        capturedAccountId: UUID?,
        currentAccountId: UUID?
    ) throws {
        guard canProceed(
            capturedSessionGen: capturedSessionGen,
            currentSessionGen: currentSessionGen,
            capturedAccountId: capturedAccountId,
            currentAccountId: currentAccountId
        ) else {
            throw CancellationError()
        }
    }

    @MainActor
    static func executeWithFallback<T>(
        expectedSessionGen: UInt64? = nil,
        expectedAccountId: UUID? = nil,
        sessionGenProvider: () -> UInt64,
        accountIdProvider: () -> UUID?,
        isNotFoundError: (Error) -> Bool,
        primary: () async throws -> T,
        fallback: () async throws -> T
    ) async throws -> T {
        let capturedSessionGen = expectedSessionGen ?? sessionGenProvider()
        let capturedAccountId = expectedAccountId ?? accountIdProvider()
        if expectedSessionGen != nil || expectedAccountId != nil {
            try ensureCanProceed(
                capturedSessionGen: capturedSessionGen,
                currentSessionGen: sessionGenProvider(),
                capturedAccountId: capturedAccountId,
                currentAccountId: accountIdProvider()
            )
        }
        do {
            return try await primary()
        } catch where isNotFoundError(error) {
            try ensureCanProceed(
                capturedSessionGen: capturedSessionGen,
                currentSessionGen: sessionGenProvider(),
                capturedAccountId: capturedAccountId,
                currentAccountId: accountIdProvider()
            )
            return try await fallback()
        }
    }
}

// MARK: - Target Navigation Resolution & Failure Classification

/// Classifies target post/pet lookup errors so only definite access denials (403/404/410/blocked)
/// prune notifications, whereas transient network or 5xx errors preserve them for retry.
enum ActivityNotificationTargetFailureKind: Equatable, Sendable {
    case inaccessible
    case transient
    case cancelled

    static func classify(error: Error) -> ActivityNotificationTargetFailureKind {
        if error is CancellationError {
            return .cancelled
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return .cancelled
        }
        if let apiError = error as? APIError {
            switch apiError {
            case .server(let status, _):
                if status == 403 || status == 404 || status == 410 {
                    return .inaccessible
                }
                return .transient
            case .unauthorized, .network, .decoding, .invalidURL:
                return .transient
            }
        }
        return .transient
    }
}

enum ActivityNotificationTargetResolution<Target> {
    case resolved(Target)
    case inaccessible
    case transientFailure(String?)
    case cancelled
}

extension RemoteAPIRepository {
    // MARK: - Activity Notifications (GET /api/v1/notifications, /unread-summary & POST /read)

    private nonisolated static func isNotificationEndpointNotFound(_ error: Error) -> Bool {
        if case .server(let status, _) = error as? APIError {
            return status == 404
        }
        return false
    }

    /// Fetches paginated activity notifications from `GET /api/v1/notifications`.
    /// When `expectedAccountId` or `expectedSessionGen` is provided, verifies account & session
    /// identity BEFORE dispatching the primary request as well as before any HTTP 404 fallback.
    func fetchActivityNotifications(
        category: ActivityNotificationCategory = .all,
        unreadOnly: Bool = false,
        limit: Int = 20,
        cursor: String? = nil,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil
    ) async throws -> ActivityNotificationsFetchResult {
        let clampedLimit = min(max(limit, 1), 50)
        var query: [String: String] = [
            "category": category.rawValue,
            "unreadOnly": unreadOnly ? "true" : "false",
            "limit": "\(clampedLimit)",
        ]
        if let trimmedCursor = cursor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedCursor.isEmpty {
            query["cursor"] = trimmedCursor
        }

        return try await ActivityNotificationFallbackGuard.executeWithFallback(
            expectedSessionGen: expectedSessionGen,
            expectedAccountId: expectedAccountId,
            sessionGenProvider: { self.api.sessionGeneration },
            accountIdProvider: { self.session?.currentUserId },
            isNotFoundError: Self.isNotificationEndpointNotFound,
            primary: {
                let response = try await self.api.send(
                    .get("notifications", query: query, requiresAuth: true),
                    as: ActivityNotificationsResponseDto.self
                )
                return ActivityNotificationsFetchResult(
                    response: response,
                    usedLegacyFallback: false
                )
            },
            fallback: {
                // Legacy server only serves comment inbox notifications.
                if category != .all && category != .comment {
                    let legacySummary = try await self.fetchCommentInbox(limit: 1, cursor: nil, unreadOnly: false)
                    let unread = max(0, legacySummary.unreadCount)
                    let emptyResponse = ActivityNotificationsResponseDto(
                        data: [],
                        unreadCount: unread,
                        countsByCategory: ActivityNotificationCountsDto(comment: unread, like: 0, follow: 0, family: 0),
                        nextCursor: nil,
                        hasMore: false
                    )
                    return ActivityNotificationsFetchResult(
                        response: emptyResponse,
                        usedLegacyFallback: true
                    )
                }

                let legacy = try await self.fetchCommentInbox(
                    limit: clampedLimit,
                    cursor: cursor,
                    unreadOnly: unreadOnly
                )
                return ActivityNotificationsFetchResult(
                    response: ActivityNotificationsResponseDto.fromLegacyCommentInbox(legacy),
                    usedLegacyFallback: true
                )
            }
        )
    }

    /// Fetches lightweight unread summary from `GET /api/v1/notifications/unread-summary`.
    /// When `expectedAccountId` or `expectedSessionGen` is provided, verifies account & session
    /// identity BEFORE dispatching the primary request as well as before any HTTP 404 fallback.
    func fetchActivityUnreadSummary(
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil
    ) async throws -> ActivityUnreadSummaryFetchResult {
        return try await ActivityNotificationFallbackGuard.executeWithFallback(
            expectedSessionGen: expectedSessionGen,
            expectedAccountId: expectedAccountId,
            sessionGenProvider: { self.api.sessionGeneration },
            accountIdProvider: { self.session?.currentUserId },
            isNotFoundError: Self.isNotificationEndpointNotFound,
            primary: {
                let summary = try await self.api.send(
                    .get("notifications/unread-summary", requiresAuth: true),
                    as: ActivityUnreadSummaryDto.self
                )
                return ActivityUnreadSummaryFetchResult(
                    summary: summary,
                    usedLegacyFallback: false
                )
            },
            fallback: {
                let legacy = try await self.fetchCommentInbox(limit: 1, cursor: nil, unreadOnly: false)
                return ActivityUnreadSummaryFetchResult(
                    summary: ActivityUnreadSummaryDto.fromLegacyCommentInbox(legacy),
                    usedLegacyFallback: true
                )
            }
        )
    }

    /// Marks activity notifications read via `POST /api/v1/notifications/read`.
    /// When `expectedAccountId` or `expectedSessionGen` is supplied (captured synchronously on tap),
    /// verifies identity BOTH before the primary write request and before any HTTP 404 fallback so
    /// an account switch during Task scheduling or in-flight execution can never issue a cross-account write.
    func markActivityNotificationsRead(
        _ request: MarkNotificationsReadRequestDto,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil
    ) async throws -> MarkNotificationsReadResponseDto {
        guard request.isValid else {
            return MarkNotificationsReadResponseDto()
        }

        return try await ActivityNotificationFallbackGuard.executeWithFallback(
            expectedSessionGen: expectedSessionGen,
            expectedAccountId: expectedAccountId,
            sessionGenProvider: { self.api.sessionGeneration },
            accountIdProvider: { self.session?.currentUserId },
            isNotFoundError: Self.isNotificationEndpointNotFound,
            primary: {
                try await self.api.send(
                    .json(.post, "notifications/read", body: request, requiresAuth: true),
                    as: MarkNotificationsReadResponseDto.self
                )
            },
            fallback: {
                if request.markAll == true || request.category == ActivityNotificationCategory.comment.rawValue {
                    let legacy = try await self.markCommentInboxRead(markAll: true)
                    return MarkNotificationsReadResponseDto.fromLegacyCommentInboxRead(legacy)
                }
                if let ids = request.notificationIds, !ids.isEmpty {
                    let legacy = try await self.markCommentInboxRead(commentIds: ids)
                    return MarkNotificationsReadResponseDto.fromLegacyCommentInboxRead(legacy)
                }
                let legacySummary = try await self.fetchCommentInbox(limit: 1, cursor: nil, unreadOnly: false)
                let unread = max(0, legacySummary.unreadCount)
                return MarkNotificationsReadResponseDto(
                    updatedCount: 0,
                    unreadCount: unread,
                    countsByCategory: ActivityNotificationCountsDto(comment: unread, like: 0, follow: 0, family: 0)
                )
            }
        )
    }

    // MARK: - Bidirectional Block & Target Resolution Helpers

    /// Evaluates whether an activity notification originates from a locally blocked user.
    func isActivityNotificationBlocked(_ item: ActivityNotificationItemDto) -> Bool {
        guard !blockedUserIds.isEmpty else { return false }

        if let actorUUID = item.actorUserUUID, blockedUserIds.contains(actorUUID) {
            return true
        }
        if let petUUID = item.petUUID,
           let pet = fetchPet(id: petUUID),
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

    /// Revalidates a target post for notification navigation and cleanly distinguishes
    /// definite access denial (403/404/410/private/blocked) from transient network or 5xx errors.
    func resolvePostForNotification(
        postIdString: String,
        viewerPetId: UUID? = nil
    ) async -> ActivityNotificationTargetResolution<Post> {
        let trimmed = postIdString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let postId = UUID(uuidString: trimmed) else {
            return .inaccessible
        }
        guard let session, session.isLoggedIn else {
            return .cancelled
        }

        let capturedSessionGen = api.sessionGeneration
        let capturedAccountId = session.currentUserId

        var query: [String: String] = [:]
        if let viewerPetId {
            query["viewerPetId"] = viewerPetId.uuidString.lowercased()
        }

        do {
            let dto: HydratedPostDto = try await api.send(
                .get("posts/\(postId.uuidString.lowercased())", query: query, requiresAuth: api.token != nil),
                as: HydratedPostDto.self
            )
            guard ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: capturedSessionGen,
                currentSessionGen: api.sessionGeneration,
                capturedAccountId: capturedAccountId,
                currentAccountId: self.session?.currentUserId
            ) else {
                return .cancelled
            }

            let authorUserUUID = RemoteIDMapper.userUUID(from: dto.authorUserId)
            let viewerUserId = self.session?.currentUserId
            let isLoggedIn = self.session?.isLoggedIn == true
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
                purgeLocalCachedPostForNotification(postId: postId)
                return .inaccessible
            }
            let post = upsertPost(dto, viewerPetId: viewerPetId)
            try? context.save()
            self.session?.notifyPostsChanged()
            return .resolved(post)
        } catch {
            guard ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: capturedSessionGen,
                currentSessionGen: api.sessionGeneration,
                capturedAccountId: capturedAccountId,
                currentAccountId: self.session?.currentUserId
            ) else {
                return .cancelled
            }
            switch ActivityNotificationTargetFailureKind.classify(error: error) {
            case .inaccessible:
                purgeLocalCachedPostForNotification(postId: postId)
                return .inaccessible
            case .cancelled:
                return .cancelled
            case .transient:
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                return .transientFailure(message)
            }
        }
    }

    /// Resolves a target pet for follow/family notifications and distinguishes
    /// definite access denial (403/404/410/blocked) from transient network or 5xx errors.
    func resolvePetForNotification(petId: UUID) async -> ActivityNotificationTargetResolution<Pet> {
        guard let session, session.isLoggedIn else {
            return .cancelled
        }
        if let cached = fetchPet(id: petId) {
            guard !blockedUserIds.contains(cached.ownerId) else { return .inaccessible }
            return .resolved(cached)
        }

        let capturedSessionGen = api.sessionGeneration
        let capturedAccountId = session.currentUserId

        var query: [String: String] = [:]
        if let viewerPetId = session.activePetId {
            query["viewerPetId"] = viewerPetId.uuidString.lowercased()
        }

        do {
            let dto: PetDto = try await api.send(
                .get("pets/\(petId.uuidString.lowercased())", query: query, requiresAuth: api.token != nil),
                as: PetDto.self
            )
            guard ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: capturedSessionGen,
                currentSessionGen: api.sessionGeneration,
                capturedAccountId: capturedAccountId,
                currentAccountId: self.session?.currentUserId
            ) else {
                return .cancelled
            }
            let ownerUUID = RemoteIDMapper.userUUID(from: dto.ownerId)
            guard !blockedUserIds.contains(ownerUUID) else {
                return .inaccessible
            }
            let pet = upsertPet(dto)
            try? context.save()
            self.session?.notifyPetsChanged()
            return .resolved(pet)
        } catch {
            guard ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: capturedSessionGen,
                currentSessionGen: api.sessionGeneration,
                capturedAccountId: capturedAccountId,
                currentAccountId: self.session?.currentUserId
            ) else {
                return .cancelled
            }
            switch ActivityNotificationTargetFailureKind.classify(error: error) {
            case .inaccessible:
                return .inaccessible
            case .cancelled:
                return .cancelled
            case .transient:
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                return .transientFailure(message)
            }
        }
    }

    func ensurePetForNotification(petId: UUID) async -> Pet? {
        if case .resolved(let pet) = await resolvePetForNotification(petId: petId) {
            return pet
        }
        return nil
    }

    func ensurePetForNotification(petIdString: String) async -> Pet? {
        let trimmed = petIdString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let petId = UUID(uuidString: trimmed) else { return nil }
        return await ensurePetForNotification(petId: petId)
    }

    private func purgeLocalCachedPostForNotification(postId: UUID) {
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
