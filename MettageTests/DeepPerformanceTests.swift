import XCTest
import SwiftData
@testable import Mettage

final class DeepPerformanceTests: XCTestCase {

    // MARK: - Helpers

    @MainActor
    private func makeInMemoryRepository() throws -> (ModelContainer, LocalSwiftDataRepository) {
        let schema = Schema([
            UserAccount.self,
            Pet.self,
            Post.self,
            Comment.self,
            FollowRelation.self,
            LikeRelation.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        return (container, LocalSwiftDataRepository(context: context))
    }

    // MARK: - 1. APIClient Fast-Fail Session Configuration

    func testAPIClientDefaultSessionConfigurationFailsFast() {
        let config = APIClient.makeDefaultSessionConfiguration()

        XCTAssertFalse(
            config.waitsForConnectivity,
            "Default API URLSessionConfiguration must not wait indefinitely for connectivity"
        )
        XCTAssertEqual(
            config.timeoutIntervalForRequest,
            15,
            accuracy: 0.001,
            "Default API request timeout should be 15s for fast failure on poor networks"
        )
        XCTAssertEqual(
            config.timeoutIntervalForResource,
            30,
            accuracy: 0.001,
            "Default API resource timeout should be 30s"
        )
    }

    // MARK: - 2. @Model JSON Cached Properties

    @MainActor
    func testPostMediaItemsCacheConsistencyAndMutation() throws {
        let (container, repo) = try makeInMemoryRepository()
        _ = container

        let userId = UUID()
        let petId = UUID()
        let initialItems: [PostMediaItem] = [
            .remoteURL("https://cdn.example.com/photo-1.jpg", key: "posts/photo-1.jpg", width: 1080, height: 1440),
            .preset("sunny_nap")
        ]

        let post = repo.createPost(
            authorUserId: userId,
            authorPetId: petId,
            linkedPetIds: [petId],
            content: "Cached media items test",
            mediaItems: initialItems,
            visibility: .public,
            locationTag: "Shanghai"
        )

        // Repeated reads return identical decoded values.
        XCTAssertEqual(post.mediaItems, initialItems)
        XCTAssertEqual(post.mediaItems, initialItems)

        // Mutating via setter immediately reflects on subsequent reads.
        let updatedItems: [PostMediaItem] = [
            .localFile("updated-frame.jpg")
        ]
        post.mediaItems = updatedItems
        XCTAssertEqual(post.mediaItems, updatedItems)
        XCTAssertEqual(post.mediaItems, updatedItems)

        // Clearing via setter immediately returns empty.
        post.mediaItems = []
        XCTAssertTrue(post.mediaItems.isEmpty)
        XCTAssertTrue(post.mediaItems.isEmpty)
    }

    @MainActor
    func testPetTagsAndAIMoodStickersCacheConsistencyAndMutation() throws {
        let (container, repo) = try makeInMemoryRepository()
        _ = container

        let ownerId = UUID()
        let pet = repo.createPet(
            ownerId: ownerId,
            nickname: "Mochi",
            species: .cat,
            breed: "Ragdoll",
            gender: .female,
            birthday: nil,
            bio: "Loves naps",
            avatarColorHex: "#E97D3F",
            avatarPhotoFilename: nil,
            avatarUrl: nil,
            tags: [" 干饭王者 ", "社牛本牛", "干饭王者", ""],
            personality: "粘人精",
            socialStatus: .friendlyAll,
            todayMood: "☀️ 开心晒太阳"
        )

        // Tags: repeated reads return consistent normalized values.
        let expectedInitialTags = ["干饭王者", "社牛本牛"]
        XCTAssertEqual(pet.tags, expectedInitialTags)
        XCTAssertEqual(pet.tags, expectedInitialTags)

        // Tags: mutation via setter immediately reflects.
        pet.tags = ["睡神", "安静美宠", "睡神"]
        XCTAssertEqual(pet.tags, ["睡神", "安静美宠"])
        XCTAssertEqual(pet.tags, ["睡神", "安静美宠"])

        pet.tags = []
        XCTAssertTrue(pet.tags.isEmpty)

        // AI mood stickers: initially nil, then set, mutated, and cleared.
        XCTAssertNil(pet.aiMoodStickers)

        let stickersV1 = PetAIMoodStickers(
            happy: "https://cdn.example.com/v1/happy.png",
            sleepy: "https://cdn.example.com/v1/sleepy.png",
            hungry: "https://cdn.example.com/v1/hungry.png",
            playful: "https://cdn.example.com/v1/playful.png"
        )
        pet.aiMoodStickers = stickersV1
        XCTAssertEqual(pet.aiMoodStickers, stickersV1)
        XCTAssertEqual(pet.aiMoodStickers, stickersV1)

        let stickersV2 = PetAIMoodStickers(
            happy: "https://cdn.example.com/v2/happy.png",
            sleepy: "https://cdn.example.com/v2/sleepy.png",
            hungry: "https://cdn.example.com/v2/hungry.png",
            playful: "https://cdn.example.com/v2/playful.png"
        )
        pet.aiMoodStickers = stickersV2
        XCTAssertEqual(pet.aiMoodStickers, stickersV2)
        XCTAssertEqual(pet.aiMoodStickers, stickersV2)

        pet.aiMoodStickers = nil
        XCTAssertNil(pet.aiMoodStickers)
        XCTAssertNil(pet.aiMoodStickers)
    }

    // MARK: - 3. WalkSessionManager Haversine Distance

    @MainActor
    func testWalkSessionManagerHaversineMeters() {
        // Identical coordinates yield 0 meters.
        let zeroDistance = WalkSessionManager.haversineMeters(
            lat1: 31.2304,
            lon1: 121.4737,
            lat2: 31.2304,
            lon2: 121.4737
        )
        XCTAssertEqual(zeroDistance, 0, accuracy: 1e-6)

        // 1 degree of latitude along the equator is ~111,195 meters.
        let oneDegreeLat = WalkSessionManager.haversineMeters(
            lat1: 0.0,
            lon1: 0.0,
            lat2: 1.0,
            lon2: 0.0
        )
        XCTAssertEqual(oneDegreeLat, 111_195, accuracy: 500)

        // 1 degree of longitude along the equator is also ~111,195 meters.
        let oneDegreeLon = WalkSessionManager.haversineMeters(
            lat1: 0.0,
            lon1: 0.0,
            lat2: 0.0,
            lon2: 1.0
        )
        XCTAssertEqual(oneDegreeLon, 111_195, accuracy: 500)
    }

    // MARK: - 4. LocalSwiftDataRepository #Predicate & fetchCount Queries

    @MainActor
    func testLocalSwiftDataRepositoryPredicateAndFetchCountQueries() throws {
        let (container, repo) = try makeInMemoryRepository()
        _ = container

        let ownerId = UUID()
        let petA = repo.createPet(
            ownerId: ownerId,
            nickname: "Mochi",
            species: .cat,
            breed: "Ragdoll",
            gender: .female,
            birthday: nil,
            bio: "",
            avatarColorHex: "#E97D3F",
            avatarPhotoFilename: nil
        )
        let petB = repo.createPet(
            ownerId: ownerId,
            nickname: "Boba",
            species: .dog,
            breed: "Corgi",
            gender: .male,
            birthday: nil,
            bio: "",
            avatarColorHex: "#4F86C6",
            avatarPhotoFilename: nil
        )

        // fetchPet(id:)
        XCTAssertEqual(repo.fetchPet(id: petA.id)?.id, petA.id)
        XCTAssertEqual(repo.fetchPet(id: petA.id)?.nickname, "Mochi")
        XCTAssertEqual(repo.fetchPet(id: petB.id)?.id, petB.id)
        XCTAssertNil(repo.fetchPet(id: UUID()))

        let post1 = repo.createPost(
            authorUserId: ownerId,
            authorPetId: petA.id,
            linkedPetIds: [petA.id],
            content: "Post 1",
            mediaItems: [],
            visibility: .public,
            locationTag: ""
        )
        let post2 = repo.createPost(
            authorUserId: ownerId,
            authorPetId: petB.id,
            linkedPetIds: [petB.id],
            content: "Post 2",
            mediaItems: [],
            visibility: .public,
            locationTag: ""
        )

        // isLiked(postId:by:) & likeCount(postId:)
        XCTAssertFalse(repo.isLiked(postId: post1.id, by: petA.id))
        XCTAssertEqual(repo.likeCount(postId: post1.id), 0)
        XCTAssertEqual(repo.likeCount(postId: post2.id), 0)

        XCTAssertTrue(repo.toggleLike(postId: post1.id, by: petA.id))
        XCTAssertTrue(repo.isLiked(postId: post1.id, by: petA.id))
        XCTAssertFalse(repo.isLiked(postId: post1.id, by: petB.id))
        XCTAssertEqual(repo.likeCount(postId: post1.id), 1)
        XCTAssertEqual(repo.likeCount(postId: post2.id), 0)

        XCTAssertTrue(repo.toggleLike(postId: post1.id, by: petB.id))
        XCTAssertTrue(repo.isLiked(postId: post1.id, by: petB.id))
        XCTAssertEqual(repo.likeCount(postId: post1.id), 2)

        XCTAssertFalse(repo.toggleLike(postId: post1.id, by: petA.id))
        XCTAssertFalse(repo.isLiked(postId: post1.id, by: petA.id))
        XCTAssertEqual(repo.likeCount(postId: post1.id), 1)

        // fetchComments(postId:)
        let c1 = repo.addComment(postId: post1.id, authorUserId: ownerId, authorPetId: petA.id, content: "First comment")
        let c2 = repo.addComment(postId: post1.id, authorUserId: ownerId, authorPetId: petB.id, content: "Second comment")
        _ = repo.addComment(postId: post2.id, authorUserId: ownerId, authorPetId: petA.id, content: "Other post comment")

        let post1Comments = repo.fetchComments(postId: post1.id)
        XCTAssertEqual(post1Comments.map(\.id), [c1.id, c2.id])
        XCTAssertEqual(post1Comments.map(\.content), ["First comment", "Second comment"])

        let post2Comments = repo.fetchComments(postId: post2.id)
        XCTAssertEqual(post2Comments.map(\.content), ["Other post comment"])
        XCTAssertTrue(repo.fetchComments(postId: UUID()).isEmpty)
    }

    // MARK: - 5. Codex Audit Regression Tests (Session, Walk, Follow, Index, Login, Throttle, Cache)

    @MainActor
    func testAPIClientSessionGenerationPreventsCrossAccountRetry() {
        let api = APIClient(baseURL: URL(string: "http://127.0.0.1/api/v1")!)

        api.updateTokens(token: "tok-A", refreshToken: "ref-A")
        let genA = api.sessionGeneration

        // Same session & same token: not refreshed yet, must not retry directly.
        XCTAssertFalse(api.canRetryAfterUnauthorized(sentToken: "tok-A", sentGeneration: genA))

        // Account switch increments sessionGeneration: even though token differs from sentToken,
        // old request from account A MUST NOT replay with account B's token.
        api.updateTokens(token: "tok-B", refreshToken: "ref-B")
        XCTAssertGreaterThan(api.sessionGeneration, genA)
        XCTAssertFalse(api.canRetryAfterUnauthorized(sentToken: "tok-A", sentGeneration: genA))

        // Clearing tokens (logout) also advances generation and disallows retries.
        let genB = api.sessionGeneration
        api.updateTokens(token: nil, refreshToken: nil)
        XCTAssertGreaterThan(api.sessionGeneration, genB)
        XCTAssertFalse(api.canRetryAfterUnauthorized(sentToken: "tok-B", sentGeneration: genB))
    }

    @MainActor
    func testRemoteAPIRepositoryWalkSessionGuardAndUnknownVisibilityFallback() throws {
        let (container, _) = try makeInMemoryRepository()
        let api = APIClient(baseURL: URL(string: "http://127.0.0.1/api/v1")!)
        let session = AppSession()
        let userA = UUID()
        let userB = UUID()
        session.currentUserId = userA
        api.updateTokens(token: "tok-A", refreshToken: "ref-A")
        let genA = api.sessionGeneration

        let repo = RemoteAPIRepository(context: container.mainContext, api: api, session: session)

        // Same user & same session generation -> allowed to persist walk post.
        XCTAssertTrue(
            repo.shouldPersistWalkPostForInitiatingSession(
                initiatingUserId: userA,
                initiatingGeneration: genA
            )
        )

        // Switching user -> blocked.
        session.currentUserId = userB
        XCTAssertFalse(
            repo.shouldPersistWalkPostForInitiatingSession(
                initiatingUserId: userA,
                initiatingGeneration: genA
            )
        )

        // Restoring userId but session generation changed -> still blocked.
        session.currentUserId = userA
        api.updateTokens(token: "tok-A-relogin", refreshToken: "ref-A-relogin")
        XCTAssertFalse(
            repo.shouldPersistWalkPostForInitiatingSession(
                initiatingUserId: userA,
                initiatingGeneration: genA
            )
        )

        // Unknown visibility must fall back conservatively to .private, never .public.
        XCTAssertEqual(
            RemoteAPIRepository.resolveWalkPostVisibility(walkVisibility: "unknown", requestVisibility: "invalid"),
            .private
        )
        XCTAssertEqual(
            RemoteAPIRepository.resolveWalkPostVisibility(walkVisibility: "public", requestVisibility: "private"),
            .public
        )
        XCTAssertEqual(
            RemoteAPIRepository.resolveWalkPostVisibility(walkVisibility: "", requestVisibility: "public"),
            .public
        )
        XCTAssertEqual(
            RemoteAPIRepository.resolveWalkPostVisibility(walkVisibility: "", requestVisibility: "private"),
            .private
        )
    }

    @MainActor
    func testRemoteAPIRepositoryFollowMutationVersionAndFetchFailureIsolation() throws {
        let (container, _) = try makeInMemoryRepository()
        let api = APIClient(baseURL: URL(string: "http://127.0.0.1/api/v1")!)
        let repo = RemoteAPIRepository(context: container.mainContext, api: api, session: nil)

        let petA = UUID()
        let petB = UUID()
        let petC = UUID()

        let snapshotBefore = repo.followMutationVersion
        XCTAssertTrue(repo.canApplyFollowSnapshot(followerPetId: petA, targetPetId: petB, snapshotVersion: snapshotBefore))

        let mutationVersion = repo.recordFollowMutation(followerPetId: petA, targetPetId: petB)
        XCTAssertGreaterThan(mutationVersion, snapshotBefore)
        XCTAssertFalse(
            repo.canApplyFollowSnapshot(followerPetId: petA, targetPetId: petB, snapshotVersion: snapshotBefore),
            "Stale following feed response taken before an unfollow/follow must not overwrite that pair"
        )
        XCTAssertTrue(
            repo.canApplyFollowSnapshot(followerPetId: petA, targetPetId: petC, snapshotVersion: snapshotBefore),
            "Unmodified target pet pair can still accept the snapshot"
        )

        // Clearing in-memory indices advances followCacheResetVersion so pre-reset snapshots
        // cannot pass even after per-pair versions are removed.
        repo.clearInMemoryIndices()
        XCTAssertGreaterThan(repo.followCacheResetVersion, snapshotBefore)
        XCTAssertFalse(
            repo.canApplyFollowSnapshot(followerPetId: petA, targetPetId: petB, snapshotVersion: snapshotBefore)
        )
        XCTAssertFalse(
            repo.canApplyFollowSnapshot(followerPetId: petA, targetPetId: petC, snapshotVersion: snapshotBefore)
        )
        XCTAssertTrue(
            repo.canApplyFollowSnapshot(followerPetId: petA, targetPetId: petC, snapshotVersion: repo.followMutationVersion)
        )

        // Fetch failure must NOT mark in-memory like/follow indexes as loaded.
        struct SimulatedFetchError: Error {}
        repo.likeFetchOverride = { _ in throw SimulatedFetchError() }
        repo.followFetchOverride = { _ in throw SimulatedFetchError() }

        XCTAssertFalse(repo.ensureLikeIndexLoaded(for: petA))
        XCTAssertFalse(repo.isLikeIndexLoaded(for: petA))
        XCTAssertFalse(repo.ensureFollowIndexLoaded(for: petA))
        XCTAssertFalse(repo.isFollowIndexLoaded(for: petA))

        // Once fetch succeeds, indexes transition cleanly to loaded.
        repo.likeFetchOverride = nil
        repo.followFetchOverride = nil
        XCTAssertTrue(repo.ensureLikeIndexLoaded(for: petA))
        XCTAssertTrue(repo.isLikeIndexLoaded(for: petA))
        XCTAssertTrue(repo.ensureFollowIndexLoaded(for: petA))
        XCTAssertTrue(repo.isFollowIndexLoaded(for: petA))
    }

    func testLoginSheetPendingEmailConfirmationErrorMatching() {
        // Explicit email unconfirmed codes/messages -> true.
        XCTAssertTrue(LoginSheetView.isPendingEmailConfirmationError(.server(status: 403, message: "emailNotConfirmed")))
        XCTAssertTrue(LoginSheetView.isPendingEmailConfirmationError(.server(status: 403, message: "EMAIL_NOT_CONFIRMED")))
        XCTAssertTrue(LoginSheetView.isPendingEmailConfirmationError(.server(status: 403, message: "Email not confirmed yet")))
        XCTAssertTrue(LoginSheetView.isPendingEmailConfirmationError(.server(status: 403, message: "邮箱尚未验证，请查收邮件")))

        // Generic 403/422 or generic 'active' errors -> MUST be false so real errors are not swallowed.
        XCTAssertFalse(LoginSheetView.isPendingEmailConfirmationError(.server(status: 403, message: "Account is suspended")))
        XCTAssertFalse(LoginSheetView.isPendingEmailConfirmationError(.server(status: 403, message: "Account is not active")))
        XCTAssertFalse(LoginSheetView.isPendingEmailConfirmationError(.server(status: 422, message: "Invalid email format")))
        XCTAssertFalse(LoginSheetView.isPendingEmailConfirmationError(.unauthorized("Invalid credentials")))
    }

    func testWalkSessionManagerRemainingDraftThrottleDelay() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertEqual(
            WalkSessionManager.remainingDraftThrottleDelay(now: t0, lastPersistedAt: nil, throttleInterval: 20),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            WalkSessionManager.remainingDraftThrottleDelay(
                now: t0.addingTimeInterval(5),
                lastPersistedAt: t0,
                throttleInterval: 20
            ),
            15,
            accuracy: 0.001
        )
        XCTAssertEqual(
            WalkSessionManager.remainingDraftThrottleDelay(
                now: t0.addingTimeInterval(25),
                lastPersistedAt: t0,
                throttleInterval: 20
            ),
            0,
            accuracy: 0.001
        )
    }

    @MainActor
    func testDailyTasksCacheInvalidatesAcrossMidnightWithinTTL() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))

        let fetchedAt = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 23, minute: 59, second: 50))
        )
        let sameDayNow = fetchedAt.addingTimeInterval(9)   // 2026-12-14 23:59:59
        let nextDayNow = fetchedAt.addingTimeInterval(20)  // 2026-12-15 00:00:10 (< 60s TTL, next day)

        let dto = DailyTasksTodayDto(
            dateKey: "2026-12-14",
            totalEnergy: 20,
            totalCareDays: 3,
            title: DailyTaskTitleDto(key: "starter", zh: "新手铲屎官", en: "Starter", ja: "初心者", ko: "초보"),
            nextTitleEnergy: 50,
            items: []
        )
        let entry = DailyTasksCache.Entry(tasks: dto, fetchedAt: fetchedAt)

        XCTAssertTrue(DailyTasksCache.isCacheValid(entry, now: sameDayNow, calendar: calendar, ttl: 60))
        XCTAssertFalse(
            DailyTasksCache.isCacheValid(entry, now: nextDayNow, calendar: calendar, ttl: 60),
            "Cache fetched before midnight must invalidate immediately after midnight even within 60s TTL"
        )
    }
}
