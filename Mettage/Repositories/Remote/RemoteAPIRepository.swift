import Foundation
import SwiftData

/// Extra capabilities exposed by the remote repository for operations that
/// genuinely need to await the server (creation with server-generated ids,
/// and cache refreshes). Views branch on this protocol.
@MainActor
protocol RemoteDataRepository: DataRepository {
    var api: APIClient { get }

    /// Signs in via email/password, caches the user + pets, returns the account.
    func signInRemotely(email: String, password: String) async throws -> UserAccount
    /// Signs in via Sign in with Apple (`POST /auth/apple/login`), caches the user + pets, returns the account.
    func signInWithAppleRemotely(idToken: String, firstName: String?, lastName: String?) async throws -> UserAccount
    /// Registers a new account (backend sends a confirmation email → 204).
    func registerRemotely(email: String, password: String, displayName: String) async throws
    /// Requests a password reset email (`POST /auth/forgot/password` → 204).
    func requestPasswordResetRemotely(email: String) async throws
    /// Confirms a password reset with hash + new password (`POST /auth/reset/password` → 204).
    func confirmPasswordResetRemotely(hash: String, newPassword: String) async throws
    /// Restores the session from Keychain tokens (`GET /auth/me`), returning `nil` if superseded.
    func restoreRemoteSession() async throws -> UserAccount?
    /// Exports the current user's personal data (`GET /users/me/export`) as human-readable JSON data.
    func exportMyDataRemotely() async throws -> Data

    func createPetRemotely(
        ownerId: UUID,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?,
        avatarUrl: String?,
        tags: [String],
        personality: String,
        socialStatus: PetSocialStatus?,
        todayMood: String
    ) async throws -> Pet

    func updatePetMoodRemotely(_ pet: Pet, mood: String) async throws

    func createPostRemotely(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String,
        communityId: String?
    ) async throws -> Post

    /// Pulls feed/discover/own-profile into the SwiftData cache (guest-friendly).
    func refreshAll(activePetId: UUID?, skipUserProfileFetch: Bool) async
    /// Pulls one pet's profile stats + timeline into the cache.
    func refreshTimeline(for petId: UUID, viewerPetId: UUID?) async
    /// Pulls the comment list of one post into the cache.
    func refreshComments(postId: UUID) async

    /// Soft-deletes the current account on the server and clears local credentials/caches.
    func deleteAccountRemotely() async throws
    /// Submits a content safety report (`POST /api/v1/safety/reports`).
    func reportContentRemotely(
        targetType: SafetyReportTargetType,
        targetId: String,
        reason: String,
        details: String?
    ) async throws
    /// Blocks an author (`POST /api/v1/safety/blocks`), hides their content immediately, and refreshes.
    func blockUserRemotely(userUUID: UUID) async throws
    /// Unblocks a previously blocked user (`DELETE /api/v1/safety/blocks/:blockedUserId`).
    func unblockUserRemotely(userUUID: UUID) async throws
    /// Lists blocked user records (`GET /api/v1/safety/blocks`).
    func fetchBlockedUsersRemotely() async throws -> [UserBlockDto]
    /// Clears private cached posts and session-scoped block filters on sign-out / expiration.
    func clearSessionScopedCache()

    // MARK: - Cursor Pagination
    var hasMoreRecommended: Bool { get }
    var hasMoreDiscover: Bool { get }
    func hasMoreTimeline(for petId: UUID) -> Bool
    func loadMoreRecommended(activePetId: UUID?) async
    func loadMoreDiscover(activePetId: UUID?) async
    func loadMoreTimeline(for petId: UUID, viewerPetId: UUID?) async

    // MARK: - Pet deletion & species request
    func deletePetRemotely(_ pet: Pet) async throws
    func requestSpeciesRemotely(speciesName: String, note: String?) async throws -> SpeciesRequestResponseDto

    // MARK: - Map spots & walks
    func fetchMapSpots(
        lat: Double?,
        lng: Double?,
        radiusMeters: Int,
        category: PetSpotCategory?,
        source: String?,
        policyTags: [PetSpotPolicyTag],
        verifiedOnly: Bool?,
        acceptedPetSize: SpotAcceptedPetSize?,
        openArea: SpotOpenArea?,
        limit: Int
    ) async throws -> [PetSpotDto]
    func createMapSpotRemotely(_ dto: CreateMapSpotRequestDto) async throws -> PetSpotDto
    func fetchAdminMapSpots(
        status: AdminSpotStatusFilter,
        verified: AdminSpotVerifiedFilter,
        category: String?,
        query: String?,
        limit: Int,
        cursor: String?
    ) async throws -> AdminMapSpotsResponseDto
    func updateMapSpotVerification(
        spotId: String,
        request: UpdateSpotVerificationRequestDto
    ) async throws -> AdminCuratedSpotDto
    func updateMapSpotStatus(
        spotId: String,
        status: AdminSpotPublishStatus
    ) async throws -> AdminCuratedSpotDto
    func fetchSpotReviews(spotId: String, limit: Int, cursor: String?) async throws -> SpotReviewsResponseDto
    func createSpotReviewRemotely(
        spotId: String,
        rating: Int,
        content: String,
        authorPetId: UUID?,
        photoUrls: [String],
        quickTags: [String]
    ) async throws -> CreateSpotReviewResponseDto
    func createWalkRemotely(_ dto: CreateWalkRequestDto) async throws -> WalkSessionDto
    func fetchWalksRemotely(petId: UUID?) async throws -> [WalkSessionDto]
    func fetchWalkRemotely(id: String) async throws -> WalkSessionDto
    func deleteWalkRemotely(id: String) async throws

    // MARK: - Explore: Global Communities & Travel Guides
    func fetchCommunities(continent: CommunityContinent?) async throws -> CommunitiesListResponseDto
    func fetchCommunityDetail(idOrSlug: String) async throws -> (detail: CommunityDetailResponseDto, posts: [Post])
    func toggleCommunityMembership(communityId: String, joined: Bool?) async throws -> CommunityMembershipResponseDto
    func fetchTravelGuides(
        category: TravelGuideCategory?,
        query: String?,
        limit: Int,
        cursor: String?
    ) async throws -> TravelGuidesResponseDto
    func fetchTravelGuideDetail(id: String) async throws -> TravelGuideDto
    func createTravelGuideRemotely(_ dto: CreateTravelGuideRequestDto) async throws -> TravelGuideDto
    func fetchTravelGuideQuestions(guideId: String, limit: Int, cursor: String?) async throws -> TravelGuideQuestionsResponseDto
    func createTravelGuideQuestionRemotely(
        guideId: String,
        content: String,
        authorPetId: UUID?
    ) async throws -> CreateTravelGuideQuestionResponseDto

    // MARK: - Batch 3: Daily Moments, AI Mood Stickers & Inline Translation
    func fetchTodayTasks() async throws -> DailyTasksTodayDto
    func completeDailyTask(taskKey: String, petId: UUID?) async throws -> DailyTasksTodayDto
    func generatePetAIStickers(petId: UUID, sourceImageUrl: String?, style: String) async throws -> GenerateAIStickersResponseDto
    func translateText(_ text: String, targetLang: AppLanguage) async throws -> TranslateResponseDto

    // MARK: - Batch 4: Guide Routes & Pet Mood Kudos
    func publishWalkAsGuide(walkId: String, dto: PublishWalkAsGuideRequestDto) async throws -> TravelGuideDto
    func fetchPetMoodKudos(petId: UUID) async throws -> PetMoodKudosSummaryDto
    func sendPetMoodKudo(petId: UUID, kind: PetMoodKudoKind, fromPetId: UUID?) async throws -> PetMoodKudosSummaryDto

    // MARK: - AI Photoreal Interactive Pet
    func generatePetAIInteractivePet(
        petId: UUID,
        sourceImageBase64: String?,
        sourceImageMimeType: String?,
        generateHero: Bool
    ) async throws -> GenerateAIInteractivePetResponseDto

    // MARK: - AI 3D Cartoon Interactive Video Pet
    func generatePetInteractiveVideo(
        petId: UUID,
        sourceImageBase64: String?,
        sourceImageMimeType: String?
    ) async throws -> GenerateAIInteractiveVideoResponseDto
}

extension RemoteDataRepository {
    func refreshAll(activePetId: UUID?) async {
        await refreshAll(activePetId: activePetId, skipUserProfileFetch: false)
    }

    func createPetRemotely(
        ownerId: UUID,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?
    ) async throws -> Pet {
        try await createPetRemotely(
            ownerId: ownerId,
            nickname: nickname,
            species: species,
            breed: breed,
            gender: gender,
            birthday: birthday,
            bio: bio,
            avatarColorHex: avatarColorHex,
            avatarPhotoFilename: avatarPhotoFilename,
            avatarUrl: nil,
            tags: [],
            personality: "",
            socialStatus: nil,
            todayMood: ""
        )
    }

    func fetchMapSpots(
        lat: Double? = nil,
        lng: Double? = nil,
        radiusMeters: Int = 5000,
        category: PetSpotCategory? = nil,
        source: String? = nil,
        policyTags: [PetSpotPolicyTag] = [],
        limit: Int = 50
    ) async throws -> [PetSpotDto] {
        try await fetchMapSpots(
            lat: lat,
            lng: lng,
            radiusMeters: radiusMeters,
            category: category,
            source: source,
            policyTags: policyTags,
            verifiedOnly: nil,
            acceptedPetSize: nil,
            openArea: nil,
            limit: limit
        )
    }

    func fetchSpotReviews(spotId: String) async throws -> SpotReviewsResponseDto {
        try await fetchSpotReviews(spotId: spotId, limit: 20, cursor: nil)
    }

    func fetchAdminMapSpots(
        status: AdminSpotStatusFilter = .all,
        verified: AdminSpotVerifiedFilter = .all,
        category: String? = nil,
        query: String? = nil,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> AdminMapSpotsResponseDto {
        try await fetchAdminMapSpots(
            status: status,
            verified: verified,
            category: category,
            query: query,
            limit: limit,
            cursor: cursor
        )
    }

    func fetchSpotReviews(spotId: String, limit: Int) async throws -> SpotReviewsResponseDto {
        try await fetchSpotReviews(spotId: spotId, limit: limit, cursor: nil)
    }

    func createSpotReviewRemotely(
        spotId: String,
        rating: Int,
        content: String,
        authorPetId: UUID?
    ) async throws -> CreateSpotReviewResponseDto {
        try await createSpotReviewRemotely(
            spotId: spotId,
            rating: rating,
            content: content,
            authorPetId: authorPetId,
            photoUrls: [],
            quickTags: []
        )
    }

    func createPostRemotely(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String
    ) async throws -> Post {
        try await createPostRemotely(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            content: content,
            mediaItems: mediaItems,
            visibility: visibility,
            locationTag: locationTag,
            communityId: nil
        )
    }

    func fetchCommunities() async throws -> CommunitiesListResponseDto {
        try await fetchCommunities(continent: nil)
    }

    func toggleCommunityMembership(communityId: String) async throws -> CommunityMembershipResponseDto {
        try await toggleCommunityMembership(communityId: communityId, joined: nil)
    }

    func fetchTravelGuides(
        category: TravelGuideCategory? = nil,
        query: String? = nil,
        limit: Int = 20
    ) async throws -> TravelGuidesResponseDto {
        try await fetchTravelGuides(category: category, query: query, limit: limit, cursor: nil)
    }

    func fetchTravelGuideQuestions(guideId: String, limit: Int = 20) async throws -> TravelGuideQuestionsResponseDto {
        try await fetchTravelGuideQuestions(guideId: guideId, limit: limit, cursor: nil)
    }

    func completeDailyTask(taskKey: String) async throws -> DailyTasksTodayDto {
        try await completeDailyTask(taskKey: taskKey, petId: nil)
    }

    func generatePetAIStickers(petId: UUID, sourceImageUrl: String? = nil) async throws -> GenerateAIStickersResponseDto {
        try await generatePetAIStickers(petId: petId, sourceImageUrl: sourceImageUrl, style: "cream_journal")
    }

    func sendPetMoodKudo(petId: UUID, kind: PetMoodKudoKind) async throws -> PetMoodKudosSummaryDto {
        try await sendPetMoodKudo(petId: petId, kind: kind, fromPetId: nil)
    }

    func generatePetAIInteractivePet(
        petId: UUID,
        sourceImageBase64: String? = nil,
        sourceImageMimeType: String? = nil
    ) async throws -> GenerateAIInteractivePetResponseDto {
        try await generatePetAIInteractivePet(
            petId: petId,
            sourceImageBase64: sourceImageBase64,
            sourceImageMimeType: sourceImageMimeType,
            generateHero: true
        )
    }

    func generatePetInteractiveVideo(
        petId: UUID,
        sourceImageBase64: String? = nil
    ) async throws -> GenerateAIInteractiveVideoResponseDto {
        try await generatePetInteractiveVideo(
            petId: petId,
            sourceImageBase64: sourceImageBase64,
            sourceImageMimeType: nil
        )
    }
}

/// Cache-style remote repository: conforms to the same synchronous protocol as
/// `LocalSwiftDataRepository`. Reads return the SwiftData cache immediately and
/// trigger background refreshes; writes apply optimistically, call the API, and
/// roll back with a toast on failure.
@MainActor
final class RemoteAPIRepository: RemoteDataRepository {
    let context: ModelContext
    let api: APIClient

    /// Weak to avoid a retain cycle: the session owns nothing here, but the repo
    /// toasts through it. The composition root keeps both alive.
    weak var session: AppSession?

    private let decoder = MettageJSON.makeDecoder()
    var blockedUserIds: Set<UUID> = []

    /// Lightweight in-memory indices for O(1) hot reads (`fetchPet`, `isLiked`, `isFollowing`).
    /// Seeded lazily / on upsert, kept in sync on mutations, and cleared on `clearSessionScopedCache`.
    var petsById: [UUID: Pet] = [:]
    var likedPostIdsByPet: [UUID: Set<UUID>] = [:]
    var followedPetIdsByFollower: [UUID: Set<UUID>] = [:]

    struct FollowPairKey: Hashable {
        let followerPetId: UUID
        let targetPetId: UUID
    }

    /// Monotonic version counter incremented on every local follow/unfollow mutation so stale
    /// feed/timeline responses cannot overwrite a newer user action.
    private(set) var followMutationVersion: UInt64 = 0
    private(set) var followCacheResetVersion: UInt64 = 0
    private var followPairMutationVersion: [FollowPairKey: UInt64] = [:]

    /// Optional test hooks to inject SwiftData fetch failures deterministically.
    var likeFetchOverride: ((UUID) throws -> [LikeRelation])?
    var followFetchOverride: ((UUID) throws -> [FollowRelation])?
    var postsFetchOverride: (() throws -> [Post])?

    /// Avoids a redundant `GET /users/me` immediately after `/auth/me` or login.
    static let freshUserProfileTTL: TimeInterval = 15
    var lastUserProfileFetchedAt: Date?
    private let refreshAllGate = RefreshAllGate()

    // Cursor pagination state
    private var recommendedCursor: String?
    private(set) var hasMoreRecommended: Bool = false
    private var isLoadingMoreRecommended: Bool = false

    private var discoverCursor: String?
    private(set) var hasMoreDiscover: Bool = false
    private var isLoadingMoreDiscover: Bool = false

    private var timelineCursors: [UUID: String] = [:]
    private var timelineHasMoreMap: [UUID: Bool] = [:]
    private var loadingTimelineIds: Set<UUID> = []

    init(context: ModelContext, api: APIClient, session: AppSession?) {
        self.context = context
        self.api = api
        self.session = session
    }

    // MARK: - Cache refreshes

    func markUserProfileFresh(at date: Date = Date()) {
        lastUserProfileFetchedAt = date
    }

    func clearUserProfileFreshness() {
        lastUserProfileFetchedAt = nil
    }

    func shouldSkipUserProfileFetch(explicitSkip: Bool, now: Date = Date()) -> Bool {
        if explicitSkip { return true }
        guard let lastFetched = lastUserProfileFetchedAt else { return false }
        return now.timeIntervalSince(lastFetched) < Self.freshUserProfileTTL
    }

    func refreshAll(activePetId: UUID?, skipUserProfileFetch: Bool = false) async {
        await refreshAllGate.run { [self] in
            await refreshAllUngated(
                activePetId: activePetId,
                skipUserProfileFetch: skipUserProfileFetch,
                feedScope: .home
            )
        }
    }

    func refreshFollowing(activePetId: UUID?) async {
        let isAuthed = api.token != nil
        let followingSnapshotVersion = followMutationVersion
        guard let page = await fetchFollowingFeedPage(petId: activePetId, isAuthed: isAuthed),
              let petId = activePetId else { return }
        applyFollowingFeed(
            page,
            petId: petId,
            snapshotVersion: followingSnapshotVersion
        )
        try? context.save()
        session?.notifyPostsChanged()
    }

    private func refreshAllUngated(
        activePetId: UUID?,
        skipUserProfileFetch: Bool,
        feedScope: RefreshAllFeedScope
    ) async {
        let isAuthed = api.token != nil
        let shouldFetchProfile = isAuthed && !shouldSkipUserProfileFetch(explicitSkip: skipUserProfileFetch)
        let followingSnapshotVersion = followMutationVersion
        let capturedAccountId = session?.currentUserId
        let capturedRoleRevision = session?.roleRevision
        let capturedSessionGen = api.sessionGeneration

        // Dispatch independent first-screen endpoints concurrently. Discover and
        // following stay off the home path unless an explicit scope asks for them.
        async let recommendedTask = fetchPage(
            path: "feed/recommended", viewerPetId: activePetId
        )
        async let discoverTask = fetchDiscoverPageIfNeeded(
            feedScope: feedScope, viewerPetId: activePetId, isAuthed: isAuthed
        )
        async let blocksTask = fetchBlocksIfNeeded(isAuthed: isAuthed)
        async let profileTask = fetchUserProfileIfNeeded(shouldFetch: shouldFetchProfile)
        async let followingTask = fetchFollowingFeedPageIfNeeded(
            feedScope: feedScope, petId: activePetId, isAuthed: isAuthed
        )

        // Phase 1: apply the block list before publishing the recommended feed in authenticated
        // mode so blocked authors never flash in the home feed before blocks take effect.
        var didApplyBlocks = false
        if let blocks = await blocksTask,
           api.sessionGeneration == capturedSessionGen,
           session?.currentUserId == capturedAccountId {
            applyBlockedUserList(blocks)
            didApplyBlocks = true
        }

        if let feed = await recommendedTask {
            recommendedCursor = feed.nextCursor
            hasMoreRecommended = feed.hasMore && feed.nextCursor != nil
            let visiblePosts = feed.data.filter { post in
                !blockedUserIds.contains(RemoteIDMapper.userUUID(from: post.authorUserId))
            }
            _ = upsertPosts(visiblePosts, viewerPetId: activePetId)
            try? context.save()
            session?.notifyPostsChanged()
        } else if didApplyBlocks {
            try? context.save()
            session?.notifyPostsChanged()
        }

        // Phase 2: apply remaining concurrent responses as they complete.
        var didMutateSecondary = false
        if let profile = await profileTask {
            if api.sessionGeneration == capturedSessionGen {
                markUserProfileFresh()
            }
            _ = upsertUser(profile)
            if let capturedAccountId,
               let capturedRoleRevision,
               api.sessionGeneration == capturedSessionGen,
               session?.currentUserId == capturedAccountId,
               session?.roleRevision == capturedRoleRevision {
                syncCurrentUserRoleIfMatching(
                    profile,
                    expectedRoleRevision: capturedRoleRevision,
                    expectedSessionGeneration: capturedSessionGen
                )
            }
            if let pets = profile.pets, !pets.isEmpty {
                _ = upsertPets(pets)
            }
            didMutateSecondary = true
        }
        if let followingPage = await followingTask, let petId = activePetId {
            applyFollowingFeed(
                followingPage,
                petId: petId,
                snapshotVersion: followingSnapshotVersion
            )
            didMutateSecondary = true
        }
        if let discover = await discoverTask {
            discoverCursor = discover.posts.nextCursor
            hasMoreDiscover = discover.posts.hasMore && discover.posts.nextCursor != nil
            if !discover.pets.isEmpty {
                _ = upsertPets(discover.pets)
            }
            let visibleDiscoverPosts = discover.posts.data.filter { post in
                !blockedUserIds.contains(RemoteIDMapper.userUUID(from: post.authorUserId))
            }
            _ = upsertPosts(visibleDiscoverPosts, viewerPetId: activePetId)
            didMutateSecondary = true
        }

        if didMutateSecondary {
            try? context.save()
            session?.notifyPetsChanged()
        }
    }

    func refreshTimeline(for petId: UUID, viewerPetId: UUID?) async {
        let isAuthed = api.token != nil
        let followSnapshotVersion = followMutationVersion
        var profileQuery: [String: String] = [:]
        if let viewerPetId {
            profileQuery["viewerPetId"] = viewerPetId.uuidString
        }
        var timelineQuery = ["visibility": "all", "limit": "40"]
        if let viewerPetId {
            timelineQuery["viewerPetId"] = viewerPetId.uuidString
        }

        async let petTask: PetDto? = try? api.send(
            .get("pets/\(petId.uuidString)", query: profileQuery, requiresAuth: isAuthed),
            as: PetDto.self
        )
        async let timelineTask: CursorPage<HydratedPostDto>? = try? api.send(
            .get("pets/\(petId.uuidString)/timeline", query: timelineQuery, requiresAuth: isAuthed),
            as: CursorPage<HydratedPostDto>.self
        )

        var didMutate = false
        var didUpsertPet = false
        var didUpsertPosts = false
        if let petDto = await petTask {
            _ = upsertPet(petDto)
            if let viewer = viewerPetId,
               let isFollowing = petDto.isFollowing,
               viewer != petId,
               canApplyFollowSnapshot(
                   followerPetId: viewer,
                   targetPetId: petId,
                   snapshotVersion: followSnapshotVersion
               ) {
                syncFollowRelation(followerPetId: viewer, targetPetId: petId, following: isFollowing)
            }
            didMutate = true
            didUpsertPet = true
        }
        if let page = await timelineTask {
            timelineCursors[petId] = page.nextCursor
            timelineHasMoreMap[petId] = page.hasMore && page.nextCursor != nil
            _ = upsertPosts(page.data, viewerPetId: viewerPetId)
            didMutate = true
            didUpsertPosts = true
        }

        if didMutate {
            try? context.save()
            if didUpsertPosts {
                session?.notifyPostsChanged()
            }
            if didUpsertPet {
                session?.notifyPetsChanged()
            }
        }
    }

    func refreshComments(postId: UUID) async {
        let isAuthed = api.token != nil
        if let page: CursorPage<CommentDto> = try? await api.send(
            .get("posts/\(postId.uuidString)/comments", query: ["limit": "50"], requiresAuth: isAuthed),
            as: CursorPage<CommentDto>.self
        ) {
            _ = upsertComments(page.data, postId: postId)
            try? context.save()
            session?.notifyPostsChanged()
        }
    }

    private func fetchDiscoverPageIfNeeded(
        feedScope: RefreshAllFeedScope,
        viewerPetId: UUID?,
        isAuthed: Bool
    ) async -> DiscoverDto? {
        guard feedScope.discover else { return nil }
        return await fetchDiscoverPage(viewerPetId: viewerPetId, isAuthed: isAuthed)
    }

    private func fetchDiscoverPage(viewerPetId: UUID?, isAuthed: Bool) async -> DiscoverDto? {
        try? await api.send(
            .get("discover", query: queryWithViewer(["limit": "20"], viewer: viewerPetId), requiresAuth: isAuthed),
            as: DiscoverDto.self
        )
    }

    private func fetchBlocksIfNeeded(isAuthed: Bool) async -> [UserBlockDto]? {
        guard isAuthed else { return nil }
        return try? await api.send(.get("safety/blocks", requiresAuth: true), as: [UserBlockDto].self)
    }

    private func fetchUserProfileIfNeeded(shouldFetch: Bool) async -> UserDto? {
        guard shouldFetch else { return nil }
        return try? await api.send(.get("users/me", requiresAuth: true), as: UserDto.self)
    }

    private func fetchFollowingFeedPageIfNeeded(
        feedScope: RefreshAllFeedScope,
        petId: UUID?,
        isAuthed: Bool
    ) async -> CursorPage<HydratedPostDto>? {
        guard feedScope.following else { return nil }
        return await fetchFollowingFeedPage(petId: petId, isAuthed: isAuthed)
    }

    private func fetchFollowingFeedPage(petId: UUID?, isAuthed: Bool) async -> CursorPage<HydratedPostDto>? {
        guard isAuthed, let petId else { return nil }
        return try? await api.send(
            .get("feed/following", query: ["petId": petId.uuidString, "limit": "40", "viewerPetId": petId.uuidString], requiresAuth: true),
            as: CursorPage<HydratedPostDto>.self
        )
    }

    func applyFollowingFeed(
        _ page: CursorPage<HydratedPostDto>,
        petId: UUID,
        snapshotVersion: UInt64
    ) {
        let visiblePosts = page.data.filter { post in
            !blockedUserIds.contains(RemoteIDMapper.userUUID(from: post.authorUserId))
        }
        _ = upsertPosts(visiblePosts, viewerPetId: petId)
        // Rebuild the viewer's follow graph from the authors present in the feed in O(N),
        // skipping any author whose follow state changed after this feed request was dispatched.
        let authorIds = Set(visiblePosts.map(\.authorPetId)).filter { targetId in
            canApplyFollowSnapshot(
                followerPetId: petId,
                targetPetId: targetId,
                snapshotVersion: snapshotVersion
            )
        }
        syncFollowRelations(followerPetId: petId, targetPetIds: authorIds, following: true)
    }

    @discardableResult
    func recordFollowMutation(followerPetId: UUID, targetPetId: UUID) -> UInt64 {
        followMutationVersion &+= 1
        let version = followMutationVersion
        followPairMutationVersion[FollowPairKey(followerPetId: followerPetId, targetPetId: targetPetId)] = version
        return version
    }

    func canApplyFollowSnapshot(
        followerPetId: UUID,
        targetPetId: UUID,
        snapshotVersion: UInt64
    ) -> Bool {
        guard snapshotVersion >= followCacheResetVersion else {
            return false
        }
        let pairVersion = followPairMutationVersion[
            FollowPairKey(followerPetId: followerPetId, targetPetId: targetPetId)
        ] ?? 0
        return pairVersion <= snapshotVersion
    }

    /// Executes async work over `items` with at most `maxConcurrent` in-flight tasks while
    /// preserving the original input ordering in the returned array.
    nonisolated static func runBoundedConcurrent<Input: Sendable, Output: Sendable>(
        maxConcurrent: Int,
        items: [Input],
        work: @escaping @Sendable (Input) async throws -> Output
    ) async throws -> [Output] {
        guard !items.isEmpty else { return [] }
        let limit = max(1, maxConcurrent)
        var results = Array<Output?>(repeating: nil, count: items.count)

        try await withThrowingTaskGroup(of: (Int, Output).self) { group in
            var nextIndex = 0
            let initialCount = min(limit, items.count)
            for _ in 0..<initialCount {
                let index = nextIndex
                let item = items[index]
                nextIndex += 1
                group.addTask {
                    (index, try await work(item))
                }
            }

            while let (completedIndex, output) = try await group.next() {
                results[completedIndex] = output
                if nextIndex < items.count {
                    let index = nextIndex
                    let item = items[index]
                    nextIndex += 1
                    group.addTask {
                        (index, try await work(item))
                    }
                }
            }
        }

        return results.compactMap { $0 }
    }

    private func fetchPage(path: String, viewerPetId: UUID?) async -> CursorPage<HydratedPostDto>? {
        try? await api.send(
            .get(path, query: queryWithViewer(["limit": "40"], viewer: viewerPetId), requiresAuth: api.token != nil),
            as: CursorPage<HydratedPostDto>.self
        )
    }

    private func queryWithViewer(_ base: [String: String], viewer petId: UUID?) -> [String: String] {
        guard let petId else { return base }
        var query = base
        query["viewerPetId"] = petId.uuidString
        return query
    }

    // MARK: - Cursor pagination loaders

    func hasMoreTimeline(for petId: UUID) -> Bool {
        timelineHasMoreMap[petId] ?? false
    }

    func loadMoreRecommended(activePetId: UUID?) async {
        guard hasMoreRecommended, !isLoadingMoreRecommended, let cursor = recommendedCursor else { return }
        isLoadingMoreRecommended = true
        defer { isLoadingMoreRecommended = false }

        var query = queryWithViewer(["limit": "20", "cursor": cursor], viewer: activePetId)
        if query["limit"] == nil { query["limit"] = "20" }
        guard let page: CursorPage<HydratedPostDto> = try? await api.send(
            .get("feed/recommended", query: query, requiresAuth: api.token != nil),
            as: CursorPage<HydratedPostDto>.self
        ) else { return }

        recommendedCursor = page.nextCursor
        hasMoreRecommended = page.hasMore && page.nextCursor != nil
        _ = upsertPosts(page.data, viewerPetId: activePetId)
        try? context.save()
        session?.notifyPostsChanged()
    }

    func loadMoreDiscover(activePetId: UUID?) async {
        guard hasMoreDiscover, !isLoadingMoreDiscover, let cursor = discoverCursor else { return }
        isLoadingMoreDiscover = true
        defer { isLoadingMoreDiscover = false }

        let query = queryWithViewer(["limit": "20", "cursor": cursor], viewer: activePetId)
        guard let discover: DiscoverDto = try? await api.send(
            .get("discover", query: query, requiresAuth: api.token != nil),
            as: DiscoverDto.self
        ) else { return }

        discoverCursor = discover.posts.nextCursor
        hasMoreDiscover = discover.posts.hasMore && discover.posts.nextCursor != nil
        if !discover.pets.isEmpty {
            _ = upsertPets(discover.pets)
        }
        _ = upsertPosts(discover.posts.data, viewerPetId: activePetId)
        try? context.save()
        session?.notifyPostsChanged()
        if !discover.pets.isEmpty {
            session?.notifyPetsChanged()
        }
    }

    func loadMoreTimeline(for petId: UUID, viewerPetId: UUID?) async {
        guard hasMoreTimeline(for: petId),
              !loadingTimelineIds.contains(petId),
              let cursor = timelineCursors[petId] else { return }
        loadingTimelineIds.insert(petId)
        defer { loadingTimelineIds.remove(petId) }

        var timelineQuery = ["visibility": "all", "limit": "20", "cursor": cursor]
        if let viewerPetId {
            timelineQuery["viewerPetId"] = viewerPetId.uuidString
        }
        guard let page: CursorPage<HydratedPostDto> = try? await api.send(
            .get("pets/\(petId.uuidString)/timeline", query: timelineQuery, requiresAuth: api.token != nil),
            as: CursorPage<HydratedPostDto>.self
        ) else { return }

        timelineCursors[petId] = page.nextCursor
        timelineHasMoreMap[petId] = page.hasMore && page.nextCursor != nil
        _ = upsertPosts(page.data, viewerPetId: viewerPetId)
        try? context.save()
        session?.notifyPostsChanged()
    }

    // MARK: - Upserts

    /// Updates the in-memory session role only when `dto` corresponds to the currently signed-in user
    /// and (when provided) the captured role revision and API session generation still match.
    /// Prevents unrelated user DTOs or stale `/users/me` responses arriving after a 403 revocation
    /// from overwriting or restoring the active session's role.
    @discardableResult
    func syncCurrentUserRoleIfMatching(
        _ dto: UserDto,
        expectedRoleRevision: Int? = nil,
        expectedSessionGeneration: UInt64? = nil
    ) -> Bool {
        if let expectedSessionGeneration, api.sessionGeneration != expectedSessionGeneration {
            return false
        }
        let uuid = RemoteIDMapper.userUUID(from: dto.id)
        guard let session, session.currentUserId == uuid else { return false }
        return session.updateCurrentUserRole(
            roleId: dto.role?.id,
            forAccountId: uuid,
            expectedRoleRevision: expectedRoleRevision
        )
    }

    @discardableResult
    func upsertUser(_ dto: UserDto) -> UserAccount {
        let uuid = RemoteIDMapper.userUUID(from: dto.id)
        if let existing = fetchAccount(id: uuid) {
            existing.displayName = dto.displayName ?? existing.displayName
            existing.handle = dto.handle ?? existing.handle
            existing.emailOrPhone = dto.email ?? existing.emailOrPhone
            existing.regionTag = dto.region ?? existing.regionTag
            return existing
        }
        let account = UserAccount(
            id: uuid,
            displayName: dto.displayName ?? (dto.firstName ?? "Pet Parent"),
            handle: dto.handle ?? "@petlover",
            emailOrPhone: dto.email ?? "",
            regionTag: dto.region ?? "CN / EU",
            createdAt: Date()
        )
        context.insert(account)
        return account
    }

    @discardableResult
    func upsertPet(_ dto: PetDto) -> Pet {
        if let existing = fetchPet(id: dto.id) {
            applyPetFields(of: dto, to: existing)
            petsById[existing.id] = existing
            return existing
        }
        let pet = makePet(from: dto)
        context.insert(pet)
        petsById[pet.id] = pet
        return pet
    }

    /// Batch O(N) pet upsert: pre-fetches existing pets once when any DTO id is absent from `petsById`.
    @discardableResult
    func upsertPets(_ dtos: [PetDto]) -> [Pet] {
        guard !dtos.isEmpty else { return [] }
        let needsFetch = dtos.contains { dto in
            guard let cached = petsById[dto.id] else { return true }
            return cached.isDeleted || cached.modelContext == nil
        }
        if needsFetch {
            let existingPets = (try? context.fetch(FetchDescriptor<Pet>())) ?? []
            for pet in existingPets {
                petsById[pet.id] = pet
            }
        }

        var result: [Pet] = []
        result.reserveCapacity(dtos.count)
        for dto in dtos {
            if let existing = petsById[dto.id], !existing.isDeleted, existing.modelContext != nil {
                applyPetFields(of: dto, to: existing)
                result.append(existing)
            } else {
                let pet = makePet(from: dto)
                context.insert(pet)
                petsById[pet.id] = pet
                result.append(pet)
            }
        }
        return result
    }

    private func makePet(from dto: PetDto) -> Pet {
        Pet(
            id: dto.id,
            ownerId: RemoteIDMapper.userUUID(from: dto.ownerId),
            nickname: dto.nickname,
            species: PetSpecies(rawValue: dto.species) ?? .cat,
            breed: dto.breed ?? "",
            gender: PetGender(rawValue: dto.gender ?? "") ?? .unspecified,
            birthday: dto.birthday,
            bio: dto.bio ?? "",
            avatarColorHex: dto.avatarColorHex ?? "#E97D3F",
            avatarPhotoFilename: nil,
            avatarUrl: dto.avatarUrl,
            remoteFollowerCount: dto.followerCount,
            remoteFollowingCount: dto.followingCount,
            tags: dto.tags ?? [],
            personality: dto.personality ?? "",
            socialStatus: dto.socialStatus.flatMap { PetSocialStatus(rawValue: $0) },
            todayMood: dto.todayMood ?? "",
            todayMoodUpdatedAt: dto.todayMoodUpdatedAt,
            aiMoodStickers: dto.aiMoodStickers,
            aiAvatarStyle: dto.aiAvatarStyle,
            aiGeneratedAt: dto.aiGeneratedAt,
            aiHeroImageUrl: dto.aiHeroImageUrl,
            aiInteractiveFrames: dto.aiInteractiveFrames,
            aiInteractiveGeneratedAt: dto.aiInteractiveGeneratedAt,
            aiInteractiveVideos: dto.aiInteractiveVideos,
            createdAt: dto.createdAt ?? Date()
        )
    }

    private func applyPetFields(of dto: PetDto, to pet: Pet) {
        pet.nickname = dto.nickname
        pet.species = PetSpecies(rawValue: dto.species) ?? pet.species
        pet.breed = dto.breed ?? pet.breed
        pet.gender = PetGender(rawValue: dto.gender ?? "") ?? pet.gender
        pet.birthday = dto.birthday ?? pet.birthday
        pet.bio = dto.bio ?? pet.bio
        pet.avatarColorHex = dto.avatarColorHex ?? pet.avatarColorHex
        if let avatarUrl = dto.avatarUrl {
            pet.avatarUrl = avatarUrl
        }
        if let tags = dto.tags {
            pet.tags = tags
        }
        if let personality = dto.personality {
            pet.personality = personality
        }
        if let socialStatus = dto.socialStatus {
            pet.socialStatusRaw = socialStatus
        }
        if let todayMood = dto.todayMood {
            pet.todayMood = todayMood
        }
        if let todayMoodUpdatedAt = dto.todayMoodUpdatedAt {
            pet.todayMoodUpdatedAt = todayMoodUpdatedAt
        }
        if let aiMoodStickers = dto.aiMoodStickers {
            pet.aiMoodStickers = aiMoodStickers
        }
        if let aiAvatarStyle = dto.aiAvatarStyle {
            pet.aiAvatarStyle = aiAvatarStyle
        }
        if let aiGeneratedAt = dto.aiGeneratedAt {
            pet.aiGeneratedAt = aiGeneratedAt
        }
        if let aiHeroImageUrl = dto.aiHeroImageUrl {
            pet.aiHeroImageUrl = aiHeroImageUrl
        }
        if let aiInteractiveFrames = dto.aiInteractiveFrames {
            pet.aiInteractiveFrames = aiInteractiveFrames
        }
        if let aiInteractiveGeneratedAt = dto.aiInteractiveGeneratedAt {
            pet.aiInteractiveGeneratedAt = aiInteractiveGeneratedAt
        }
        if let aiInteractiveVideos = dto.aiInteractiveVideos {
            pet.aiInteractiveVideos = aiInteractiveVideos
        }
        if let followerCount = dto.followerCount {
            pet.remoteFollowerCount = followerCount
        }
        if let followingCount = dto.followingCount {
            pet.remoteFollowingCount = followingCount
        }
    }

    @discardableResult
    func upsertPost(_ dto: HydratedPostDto, viewerPetId: UUID? = nil) -> Post {
        if let authorPet = dto.authorPet {
            _ = upsertPet(authorPet)
        }
        let mediaItems = makePostMediaItems(from: dto.mediaItems)

        if let existing = fetchPost(id: dto.id) {
            applyPostFields(of: dto, mediaItems: mediaItems, to: existing)
            if let isLiked = dto.isLiked, let viewerPetId {
                syncLikeRelation(postId: dto.id, petId: viewerPetId, liked: isLiked)
            }
            return existing
        }

        let post = makePost(from: dto, mediaItems: mediaItems)
        context.insert(post)
        if let isLiked = dto.isLiked, let viewerPetId {
            syncLikeRelation(postId: dto.id, petId: viewerPetId, liked: isLiked)
        }
        return post
    }

    /// Batch O(N) post upsert: pre-fetches existing posts and viewer likes once before looping.
    @discardableResult
    func upsertPosts(_ dtos: [HydratedPostDto], viewerPetId: UUID? = nil) -> [Post] {
        guard !dtos.isEmpty else { return [] }

        let authorPets = dtos.compactMap(\.authorPet)
        if !authorPets.isEmpty {
            _ = upsertPets(authorPets)
        }

        let existingPosts: [Post]
        do {
            existingPosts = try fetchAllPostsThrowing()
        } catch {
            // Query failed: do not treat all posts as missing and duplicate existing rows.
            return []
        }
        var postsById = Dictionary(existingPosts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var likesByPostId: [UUID: LikeRelation]? = nil
        if let viewerPetId {
            do {
                let viewerLikes = try fetchLikesThrowing(likerPetId: viewerPetId)
                let mapped = Dictionary(viewerLikes.map { ($0.postId, $0) }, uniquingKeysWith: { first, _ in first })
                likesByPostId = mapped
                if likedPostIdsByPet[viewerPetId] == nil {
                    likedPostIdsByPet[viewerPetId] = Set(mapped.keys)
                }
            } catch {
                // Keep like index unloaded (nil) and skip mutating like relations on query failure.
                likesByPostId = nil
            }
        }

        var result: [Post] = []
        result.reserveCapacity(dtos.count)
        for dto in dtos {
            let mediaItems = makePostMediaItems(from: dto.mediaItems)
            let post: Post
            if let existing = postsById[dto.id] {
                applyPostFields(of: dto, mediaItems: mediaItems, to: existing)
                post = existing
            } else {
                let created = makePost(from: dto, mediaItems: mediaItems)
                context.insert(created)
                postsById[created.id] = created
                post = created
            }

            if let isLiked = dto.isLiked, let viewerPetId, var loadedLikes = likesByPostId {
                if isLiked, loadedLikes[dto.id] == nil {
                    let relation = LikeRelation(postId: dto.id, likerPetId: viewerPetId)
                    context.insert(relation)
                    loadedLikes[dto.id] = relation
                } else if !isLiked, let existingLike = loadedLikes.removeValue(forKey: dto.id) {
                    context.delete(existingLike)
                }
                likesByPostId = loadedLikes
                setLikeIndex(postId: dto.id, petId: viewerPetId, liked: isLiked)
            }

            result.append(post)
        }
        return result
    }

    private func makePostMediaItems(from dtos: [PostMediaItemDto]?) -> [PostMediaItem] {
        (dtos ?? []).map { item in
            PostMediaItem(
                id: item.id,
                kind: PostMediaItem.Kind(rawValue: item.kind) ?? .remoteURL,
                value: item.value,
                key: item.key,
                width: item.width,
                height: item.height
            )
        }
    }

    private func applyPostFields(of dto: HydratedPostDto, mediaItems: [PostMediaItem], to existing: Post) {
        existing.authorUserId = RemoteIDMapper.userUUID(from: dto.authorUserId)
        existing.authorPetId = dto.authorPetId
        existing.linkedPetIds = dto.linkedPetIds ?? existing.linkedPetIds
        existing.content = dto.content ?? existing.content
        if !mediaItems.isEmpty {
            existing.mediaItems = mediaItems
        }
        existing.visibility = PostVisibility(rawValue: dto.visibility ?? "") ?? existing.visibility
        existing.locationTag = dto.locationTag ?? existing.locationTag
        existing.remoteLikeCount = dto.likeCount ?? existing.remoteLikeCount
        existing.remoteCommentCount = dto.commentCount ?? existing.remoteCommentCount
        existing.createdAt = dto.createdAt ?? existing.createdAt
        existing.updatedAt = dto.updatedAt ?? existing.updatedAt
    }

    private func makePost(from dto: HydratedPostDto, mediaItems: [PostMediaItem]) -> Post {
        Post(
            id: dto.id,
            authorUserId: RemoteIDMapper.userUUID(from: dto.authorUserId),
            authorPetId: dto.authorPetId,
            linkedPetIds: dto.linkedPetIds ?? [dto.authorPetId],
            content: dto.content ?? "",
            mediaItems: mediaItems,
            visibility: PostVisibility(rawValue: dto.visibility ?? "") ?? .public,
            locationTag: dto.locationTag ?? "",
            remoteLikeCount: dto.likeCount,
            remoteCommentCount: dto.commentCount,
            createdAt: dto.createdAt ?? Date(),
            updatedAt: dto.updatedAt ?? Date()
        )
    }

    @discardableResult
    func upsertComment(_ dto: CommentDto) -> Comment {
        if let authorPet = dto.authorPet {
            _ = upsertPet(authorPet)
        }
        if let existingComment = fetchComment(id: dto.id) {
            existingComment.content = dto.content ?? existingComment.content
            existingComment.createdAt = dto.createdAt ?? existingComment.createdAt
            return existingComment
        }
        let comment = Comment(
            id: dto.id,
            postId: dto.postId,
            authorUserId: RemoteIDMapper.userUUID(from: dto.authorUserId),
            authorPetId: dto.authorPetId,
            content: dto.content ?? "",
            createdAt: dto.createdAt ?? Date()
        )
        context.insert(comment)
        return comment
    }

    /// Batch O(N) comment upsert: pre-fetches existing comments for `postId` once before looping.
    @discardableResult
    func upsertComments(_ dtos: [CommentDto], postId: UUID) -> [Comment] {
        guard !dtos.isEmpty else { return [] }

        let authorPets = dtos.compactMap(\.authorPet)
        if !authorPets.isEmpty {
            _ = upsertPets(authorPets)
        }

        let targetPostId = postId
        let descriptor = FetchDescriptor<Comment>(
            predicate: #Predicate { $0.postId == targetPostId }
        )
        let existingComments = (try? context.fetch(descriptor)) ?? []
        var commentsById = Dictionary(existingComments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var result: [Comment] = []
        result.reserveCapacity(dtos.count)
        for dto in dtos {
            if let existing = commentsById[dto.id] {
                existing.content = dto.content ?? existing.content
                existing.createdAt = dto.createdAt ?? existing.createdAt
                result.append(existing)
            } else {
                let comment = Comment(
                    id: dto.id,
                    postId: dto.postId,
                    authorUserId: RemoteIDMapper.userUUID(from: dto.authorUserId),
                    authorPetId: dto.authorPetId,
                    content: dto.content ?? "",
                    createdAt: dto.createdAt ?? Date()
                )
                context.insert(comment)
                commentsById[comment.id] = comment
                result.append(comment)
            }
        }
        return result
    }

    // MARK: - In-memory index helpers

    func isLikeIndexLoaded(for petId: UUID) -> Bool {
        likedPostIdsByPet[petId] != nil
    }

    func isFollowIndexLoaded(for followerPetId: UUID) -> Bool {
        followedPetIdsByFollower[followerPetId] != nil
    }

    @discardableResult
    func ensureLikeIndexLoaded(for petId: UUID) -> Bool {
        guard likedPostIdsByPet[petId] == nil else { return true }
        do {
            let likes = try fetchLikesThrowing(likerPetId: petId)
            likedPostIdsByPet[petId] = Set(likes.map(\.postId))
            return true
        } catch {
            // Keep index unloaded (nil) so subsequent reads can retry after transient query errors.
            return false
        }
    }

    func setLikeIndex(postId: UUID, petId: UUID, liked: Bool) {
        guard likedPostIdsByPet[petId] != nil else { return }
        if liked {
            likedPostIdsByPet[petId]?.insert(postId)
        } else {
            likedPostIdsByPet[petId]?.remove(postId)
        }
    }

    func removePostFromLikeIndex(_ postId: UUID) {
        for key in Array(likedPostIdsByPet.keys) {
            likedPostIdsByPet[key]?.remove(postId)
        }
    }

    @discardableResult
    func ensureFollowIndexLoaded(for followerPetId: UUID) -> Bool {
        guard followedPetIdsByFollower[followerPetId] == nil else { return true }
        do {
            let follows = try fetchFollowsThrowing(followerPetId: followerPetId)
            followedPetIdsByFollower[followerPetId] = Set(follows.map(\.targetPetId))
            return true
        } catch {
            // Keep index unloaded (nil) so subsequent reads can retry after transient query errors.
            return false
        }
    }

    func setFollowIndex(followerPetId: UUID, targetPetId: UUID, following: Bool) {
        guard followedPetIdsByFollower[followerPetId] != nil else { return }
        if following {
            followedPetIdsByFollower[followerPetId]?.insert(targetPetId)
        } else {
            followedPetIdsByFollower[followerPetId]?.remove(targetPetId)
        }
    }

    func removePetFromIndices(_ petId: UUID) {
        petsById.removeValue(forKey: petId)
        likedPostIdsByPet.removeValue(forKey: petId)
        followedPetIdsByFollower.removeValue(forKey: petId)
        for key in Array(followedPetIdsByFollower.keys) {
            followedPetIdsByFollower[key]?.remove(petId)
        }
    }

    func clearInMemoryIndices() {
        petsById.removeAll()
        likedPostIdsByPet.removeAll()
        followedPetIdsByFollower.removeAll()
        followMutationVersion &+= 1
        followCacheResetVersion = followMutationVersion
        followPairMutationVersion.removeAll()
    }

    private func fetchAllPostsThrowing() throws -> [Post] {
        if let override = postsFetchOverride {
            return try override()
        }
        return try context.fetch(FetchDescriptor<Post>())
    }

    private func fetchLikesThrowing(likerPetId: UUID) throws -> [LikeRelation] {
        if let override = likeFetchOverride {
            return try override(likerPetId)
        }
        let targetPetId = likerPetId
        let descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.likerPetId == targetPetId }
        )
        return try context.fetch(descriptor)
    }

    private func fetchFollowsThrowing(followerPetId: UUID) throws -> [FollowRelation] {
        if let override = followFetchOverride {
            return try override(followerPetId)
        }
        let targetFollowerId = followerPetId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetFollowerId }
        )
        return try context.fetch(descriptor)
    }

    // MARK: - Relation & entity predicate helpers

    func fetchLikeRelation(postId: UUID, petId: UUID) -> LikeRelation? {
        let targetPostId = postId
        let targetPetId = petId
        var descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == targetPostId && $0.likerPetId == targetPetId }
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func fetchLikes(postId: UUID) -> [LikeRelation] {
        let targetPostId = postId
        let descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == targetPostId }
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchLikes(likerPetId: UUID) -> [LikeRelation] {
        let targetPetId = likerPetId
        let descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.likerPetId == targetPetId }
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchLikeCount(postId: UUID) -> Int {
        let targetPostId = postId
        let descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == targetPostId }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    func fetchFollowRelation(followerPetId: UUID, targetPetId: UUID) -> FollowRelation? {
        let targetFollowerId = followerPetId
        let targetId = targetPetId
        var descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetFollowerId && $0.targetPetId == targetId }
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func fetchFollows(involving petId: UUID) -> [FollowRelation] {
        let targetPetId = petId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetPetId || $0.targetPetId == targetPetId }
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchFollowerCount(of petId: UUID) -> Int {
        let targetId = petId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.targetPetId == targetId }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    func fetchFollowingCount(of petId: UUID) -> Int {
        let targetId = petId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetId }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    private func syncLikeRelation(postId: UUID, petId: UUID, liked: Bool) {
        let existing = fetchLikeRelation(postId: postId, petId: petId)
        if liked, existing == nil {
            context.insert(LikeRelation(postId: postId, likerPetId: petId))
        } else if !liked, let existing {
            context.delete(existing)
        }
        setLikeIndex(postId: postId, petId: petId, liked: liked)
    }

    private func syncFollowRelation(followerPetId: UUID, targetPetId: UUID, following: Bool) {
        let existing = fetchFollowRelation(followerPetId: followerPetId, targetPetId: targetPetId)
        if following, existing == nil {
            context.insert(FollowRelation(followerPetId: followerPetId, targetPetId: targetPetId))
        } else if !following, let existing {
            context.delete(existing)
        }
        setFollowIndex(followerPetId: followerPetId, targetPetId: targetPetId, following: following)
    }

    /// Batch O(N) follow relation sync: pre-fetches existing follows for `followerPetId` once.
    func syncFollowRelations(followerPetId: UUID, targetPetIds: Set<UUID>, following: Bool) {
        let validTargets = targetPetIds.filter { $0 != followerPetId }
        guard !validTargets.isEmpty else { return }

        let existingFollows: [FollowRelation]
        do {
            existingFollows = try fetchFollowsThrowing(followerPetId: followerPetId)
        } catch {
            // Query failed: avoid treating all relations as absent and avoid poisoning the index.
            return
        }

        var existingByTarget = Dictionary(existingFollows.map { ($0.targetPetId, $0) }, uniquingKeysWith: { first, _ in first })
        if followedPetIdsByFollower[followerPetId] == nil {
            followedPetIdsByFollower[followerPetId] = Set(existingByTarget.keys)
        }

        for targetId in validTargets {
            if following, existingByTarget[targetId] == nil {
                let relation = FollowRelation(followerPetId: followerPetId, targetPetId: targetId)
                context.insert(relation)
                existingByTarget[targetId] = relation
            } else if !following, let existing = existingByTarget.removeValue(forKey: targetId) {
                context.delete(existing)
            }
            setFollowIndex(followerPetId: followerPetId, targetPetId: targetId, following: following)
        }
    }

    func fetchComment(id: UUID) -> Comment? {
        let targetId = id
        var descriptor = FetchDescriptor<Comment>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func fetchPost(id: UUID) -> Post? {
        let targetId = id
        var descriptor = FetchDescriptor<Post>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    // MARK: - Error surface

    func reportError(_ error: Error) {
        guard let session else { return }
        let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
        session.showToast(
            icon: "wifi.exclamationmark",
            text: session.t("同步失败：\(message)", "Sync failed: \(message)"),
            tint: Theme.accentHeart
        )
    }
}

// MARK: - Snapshots for optimistic rollback

struct PetSnapshot {
    let nickname: String
    let speciesRaw: String
    let breed: String
    let genderRaw: String
    let birthday: Date?
    let bio: String
    let avatarColorHex: String
    let avatarPhotoFilename: String?
    let avatarUrl: String?
    let tagsData: Data
    let personality: String
    let socialStatusRaw: String
    let todayMood: String
    let todayMoodUpdatedAt: Date?

    init(pet: Pet) {
        nickname = pet.nickname
        speciesRaw = pet.speciesRaw
        breed = pet.breed
        genderRaw = pet.genderRaw
        birthday = pet.birthday
        bio = pet.bio
        avatarColorHex = pet.avatarColorHex
        avatarPhotoFilename = pet.avatarPhotoFilename
        avatarUrl = pet.avatarUrl
        tagsData = pet.tagsData
        personality = pet.personality
        socialStatusRaw = pet.socialStatusRaw
        todayMood = pet.todayMood
        todayMoodUpdatedAt = pet.todayMoodUpdatedAt
    }

    func restore(into pet: Pet, context: ModelContext) {
        pet.nickname = nickname
        pet.speciesRaw = speciesRaw
        pet.breed = breed
        pet.genderRaw = genderRaw
        pet.birthday = birthday
        pet.bio = bio
        pet.avatarColorHex = avatarColorHex
        pet.avatarPhotoFilename = avatarPhotoFilename
        pet.avatarUrl = avatarUrl
        pet.tagsData = tagsData
        pet.personality = personality
        pet.socialStatusRaw = socialStatusRaw
        pet.todayMood = todayMood
        pet.todayMoodUpdatedAt = todayMoodUpdatedAt
        try? context.save()
    }
}

struct PostSnapshot {
    let id: UUID
    let authorUserId: UUID
    let authorPetId: UUID
    let linkedPetIds: [UUID]
    let content: String
    let mediaItemsData: Data
    let visibilityRaw: String
    let locationTag: String
    let remoteLikeCount: Int?
    let remoteCommentCount: Int?
    let createdAt: Date
    let updatedAt: Date

    init(post: Post) {
        id = post.id
        authorUserId = post.authorUserId
        authorPetId = post.authorPetId
        linkedPetIds = post.linkedPetIds
        content = post.content
        mediaItemsData = post.mediaItemsData
        visibilityRaw = post.visibilityRaw
        locationTag = post.locationTag
        remoteLikeCount = post.remoteLikeCount
        remoteCommentCount = post.remoteCommentCount
        createdAt = post.createdAt
        updatedAt = post.updatedAt
    }

    @discardableResult
    func reInsert(into context: ModelContext) -> Post {
        // Keep the same id: the server still owns this post, only the local
        // delete failed, and cached relations reference this id.
        let post = Post(
            id: id,
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            content: content,
            mediaItems: (try? JSONDecoder().decode([PostMediaItem].self, from: mediaItemsData)) ?? [],
            visibility: PostVisibility(rawValue: visibilityRaw) ?? .public,
            locationTag: locationTag,
            remoteLikeCount: remoteLikeCount,
            remoteCommentCount: remoteCommentCount,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
        context.insert(post)
        try? context.save()
        return post
    }

    func restore(into post: Post) {
        post.content = content
        post.linkedPetIds = linkedPetIds
        post.visibilityRaw = visibilityRaw
        post.locationTag = locationTag
        post.updatedAt = updatedAt
    }
}
