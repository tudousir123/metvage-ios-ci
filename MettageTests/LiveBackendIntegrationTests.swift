import XCTest
import SwiftData
import UIKit
import Nuke
@testable import Mettage

/// Live integration tests executed inside the iOS Simulator against the local NestJS backend
/// (`http://127.0.0.1:3000/api/v1`). Gated behind `METTAGE_LIVE_E2E=1` so offline `xcodebuild test`
/// stays deterministic and fast.
@MainActor
final class LiveBackendIntegrationTests: XCTestCase {
    private var isLiveEnabled: Bool {
        ProcessInfo.processInfo.environment["METTAGE_LIVE_E2E"] == "1"
    }

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            UserAccount.self,
            Pet.self,
            Post.self,
            Comment.self,
            FollowRelation.self,
            LikeRelation.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func makeTinyJPEG() throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16))
        let image = renderer.image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
    }

    func testPrivateMediaNukePipelineAndSafetyFlow() async throws {
        try XCTSkipUnless(isLiveEnabled, "Set TEST_RUNNER_METTAGE_LIVE_E2E=1 to run live backend E2E")

        let tokenStore = MediaAuthTokenStore()
        AuthorizedImagePipeline.installShared(apiBaseURL: AppConfig.apiBaseURL, tokenStore: tokenStore)

        let api = APIClient(baseURL: AppConfig.apiBaseURL)
        api.onTokenChanged = { newToken in
            if tokenStore.update(newToken) {
                AuthorizedImagePipeline.invalidateCache()
            }
        }

        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = AppSession()
        let repo = RemoteAPIRepository(context: context, api: api, session: session)

        // 1. Sign in with seeded demo account and hydrate pets via GET /users/me
        let account = try await repo.signInRemotely(email: "xiaoman@mettage.app", password: "secret")
        await repo.refreshAll(activePetId: nil)
        let myPets = repo.fetchPets(ownerId: account.id)
        let activePet = try XCTUnwrap(myPets.first, "Seeded demo user should have at least one pet")
        session.currentUserId = account.id
        session.activePetId = activePet.id

        // 2. Upload image & create a private post
        let uploader = OSSMediaUploader(api: api, scene: "post")
        let uploadedItem = try await uploader.uploadImageData(try makeTinyJPEG())
        let mediaURL = try XCTUnwrap(URL(string: uploadedItem.value))
        XCTAssertTrue(
            mediaURL.path.contains("/media/post-files/"),
            "Expected post media URL to route through /media/post-files/, got: \(mediaURL.absoluteString)"
        )

        let privatePost = try await repo.createPostRemotely(
            authorUserId: account.id,
            authorPetId: activePet.id,
            linkedPetIds: [activePet.id],
            content: "[iOS E2E] private media auth check",
            mediaItems: [uploadedItem],
            visibility: .private,
            locationTag: "Simulator"
        )
        let privatePostId = privatePost.id.uuidString
        let savedToken = try XCTUnwrap(api.token)
        let savedRefresh = try XCTUnwrap(api.refreshToken)
        var postDeletedOnServer = false

        do {
            // 3. Author loads private post image via Nuke ImagePipeline.shared -> succeeds
            let loadedImage = try await ImagePipeline.shared.image(for: mediaURL)
            XCTAssertGreaterThan(loadedImage.size.width, 0)

            // 4. Sign out / clear token -> cache invalidated, Nuke fetch MUST fail (403/401)
            api.updateTokens(token: nil, refreshToken: nil)

            do {
                _ = try await ImagePipeline.shared.image(for: mediaURL)
                XCTFail("Expected private image load without token to fail, but it succeeded (possible stale cache or missing auth check)")
            } catch {
                // Expected: HTTP 403/401 rejection
            }

            // Restore token and delete the temporary private post synchronously before continuing
            api.updateTokens(token: savedToken, refreshToken: savedRefresh)
            _ = try await api.send(.send(.delete, "posts/\(privatePostId)", requiresAuth: true))
            postDeletedOnServer = true
        } catch {
            if !postDeletedOnServer {
                api.updateTokens(token: savedToken, refreshToken: savedRefresh)
                _ = try? await api.send(.send(.delete, "posts/\(privatePostId)", requiresAuth: true))
            }
            throw error
        }

        // 5. Refresh feed to find another user's post for report + block/unblock check
        await repo.refreshAll(activePetId: activePet.id)
        let otherPost = try XCTUnwrap(
            repo.fetchPublicPosts().first(where: { $0.authorUserId != account.id }),
            "Expected at least one public post from another user in feed"
        )
        let otherAuthorId = otherPost.authorUserId
        let otherServerId = try XCTUnwrap(RemoteIDMapper.serverUserId(from: otherAuthorId))

        // Report post (POST /api/v1/safety/reports -> 201)
        try await repo.reportContentRemotely(
            targetType: .post,
            targetId: otherPost.id.uuidString,
            reason: "spam",
            details: "iOS simulator E2E verification"
        )

        // Block author (POST /api/v1/safety/blocks -> 201) and verify immediate local hiding
        try await repo.blockUserRemotely(userUUID: otherAuthorId)
        XCTAssertFalse(
            repo.fetchPublicPosts().contains(where: { $0.authorUserId == otherAuthorId }),
            "Blocked author's posts must be hidden immediately"
        )

        // List blocks (GET /api/v1/safety/blocks -> 200)
        let blocks = try await repo.fetchBlockedUsersRemotely()
        XCTAssertTrue(blocks.contains(where: { $0.blockedUserId == otherServerId }))

        // Unblock author (DELETE /api/v1/safety/blocks/:id -> 204)
        try await repo.unblockUserRemotely(userUUID: otherAuthorId)
        let blocksAfter = try await repo.fetchBlockedUsersRemotely()
        XCTAssertFalse(blocksAfter.contains(where: { $0.blockedUserId == otherServerId }))
    }

    func testAccountDeletionClearsKeychainAndRevokesToken() async throws {
        try XCTSkipUnless(isLiveEnabled, "Set TEST_RUNNER_METTAGE_LIVE_E2E=1 to run live backend E2E")
        guard let email = ProcessInfo.processInfo.environment["METTAGE_DISPOSABLE_EMAIL"],
              let password = ProcessInfo.processInfo.environment["METTAGE_DISPOSABLE_PASSWORD"],
              !email.isEmpty, !password.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_METTAGE_DISPOSABLE_EMAIL / PASSWORD for disposable account deletion E2E")
        }

        let api = APIClient(baseURL: AppConfig.apiBaseURL)
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = AppSession()
        let repo = RemoteAPIRepository(context: context, api: api, session: session)

        let account = try await repo.signInRemotely(email: email, password: password)
        session.currentUserId = account.id
        let oldToken = try XCTUnwrap(api.token)
        XCTAssertNotNil(KeychainStore().readString(forKey: KeychainStore.Key.token))

        // Delete account (DELETE /api/v1/users/me -> 204)
        try await session.deleteAccount(repo: repo)

        XCTAssertNil(session.currentUserId)
        XCTAssertNil(api.token)
        XCTAssertNil(KeychainStore().readString(forKey: KeychainStore.Key.token))

        // Verify old token is now rejected with 401
        var request = URLRequest(url: AppConfig.apiBaseURL.appendingPathComponent("users/me"))
        request.setValue("Bearer \(oldToken)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 401)
    }

    func testMapSpotsWalksSpeciesRequestAndDeletePetFlow() async throws {
        try XCTSkipUnless(isLiveEnabled, "Set TEST_RUNNER_METTAGE_LIVE_E2E=1 to run live backend E2E")

        let api = APIClient(baseURL: AppConfig.apiBaseURL)
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = AppSession()
        let repo = RemoteAPIRepository(context: context, api: api, session: session)

        // 1. Register & sign in a fresh temporary user so seeded accounts/pets are never touched
        let suffix = UUID().uuidString.lowercased()
        let email = "e2e-\(suffix)@mettage.app"
        let password = "E2ePass!\(suffix.prefix(6))"
        try await repo.registerRemotely(
            email: email,
            password: password,
            displayName: "E2E Temp User"
        )
        let signedInAccount = try await repo.signInRemotely(email: email, password: password)
        let accountId = signedInAccount.id
        session.currentUserId = accountId

        var createdWalkId: String?
        var walkDeleted = false

        do {
            // 2. Create a temporary pet and capture pure value-type petId: UUID
            let createdPet = try await repo.createPetRemotely(
                ownerId: accountId,
                nickname: "E2E Temp Pet",
                species: .dog,
                breed: "Corgi",
                gender: .male,
                birthday: nil,
                bio: "Temporary pet for live E2E",
                avatarColorHex: "#FF9F43",
                avatarPhotoFilename: nil
            )
            let petId = createdPet.id
            session.activePetId = petId

            // 3. Map spots: create & fetch
            let spotLat = 31.2304
            let spotLng = 121.4737
            let spotName = "E2E Pet Park \(suffix.prefix(8))"
            let spotRequest = CreateMapSpotRequestDto(
                name: spotName,
                category: PetSpotCategory.park.rawValue,
                latitude: spotLat,
                longitude: spotLng,
                address: "100 E2E Test Road",
                city: "Shanghai",
                petFriendlyNotes: "Water bowls available",
                tags: ["e2e", "park"]
            )
            let createdSpot = try await repo.createMapSpotRemotely(spotRequest)
            XCTAssertEqual(createdSpot.name, spotName)
            XCTAssertEqual(createdSpot.category, PetSpotCategory.park.rawValue)

            let fetchedSpots = try await repo.fetchMapSpots(
                lat: spotLat,
                lng: spotLng,
                radiusMeters: 5000,
                category: .park,
                limit: 100
            )
            XCTAssertTrue(
                fetchedSpots.contains(where: { $0.id == createdSpot.id }),
                "Expected created map spot \(createdSpot.id) in fetchMapSpots response"
            )

            // 4. Walks: create ~1070m non-collinear zigzag route with trimHomePrivacy + createPost, list, and delete
            let walkEnd = Date()
            let walkStart = walkEnd.addingTimeInterval(-600)
            let routePoints: [WalkRoutePointDto] = (0...10).map { step in
                let lngOffset = step.isMultiple(of: 2) ? 0.0 : 0.0004
                return WalkRoutePointDto(
                    lat: spotLat + Double(step) * 0.0009,
                    lng: spotLng + lngOffset,
                    timestamp: ISO8601DateFormatter.withFractional.string(
                        from: walkStart.addingTimeInterval(Double(step) * 60)
                    )
                )
            }
            let walkRequest = CreateWalkRequestDto(
                petIds: [petId],
                startedAt: walkStart,
                endedAt: walkEnd,
                distanceMeters: 1070,
                durationSeconds: 600,
                visibility: PostVisibility.public.rawValue,
                trimHomePrivacy: true,
                routePoints: routePoints,
                photoSpots: nil,
                caption: "[iOS E2E] ~1000m walk",
                createPost: true
            )
            let createdWalk = try await repo.createWalkRemotely(walkRequest)
            createdWalkId = createdWalk.id
            XCTAssertNotNil(createdWalk.postId, "Expected createWalkRemotely(createPost: true) to return non-nil postId")
            let createdAuthorCount = createdWalk.routePoints?.count ?? 0
            XCTAssertGreaterThanOrEqual(createdAuthorCount, 3, "Author createWalk response should preserve non-collinear routePoints")
            if let publicPoints = createdWalk.publicRoutePoints {
                XCTAssertLessThan(publicPoints.count, createdAuthorCount, "Public preview points should be privacy-trimmed")
            }

            let fetchedAuthorWalk = try await repo.fetchWalkRemotely(id: createdWalk.id)
            XCTAssertEqual(fetchedAuthorWalk.id, createdWalk.id)
            let authorCount = try XCTUnwrap(fetchedAuthorWalk.routePoints?.count, "Author should receive full routePoints")
            XCTAssertGreaterThanOrEqual(authorCount, 3, "Author should receive non-collinear routePoints")
            if let publicPoints = fetchedAuthorWalk.publicRoutePoints {
                XCTAssertLessThan(publicPoints.count, authorCount, "Author GET /walks/:id should include trimmed publicRoutePoints")
            }

            let guestApi = APIClient(baseURL: AppConfig.apiBaseURL)
            let guestWalk: WalkSessionDto = try await guestApi.send(.get("walks/\(createdWalk.id)", requiresAuth: false), as: WalkSessionDto.self)
            let guestPoints = try XCTUnwrap(guestWalk.routePoints, "Guest GET /walks/:id should return trimmed routePoints")
            XCTAssertLessThan(guestPoints.count, authorCount, "Guest GET /walks/:id must only receive privacy-trimmed routePoints")

            let walksForPet = try await repo.fetchWalksRemotely(petId: petId)
            XCTAssertTrue(
                walksForPet.contains(where: { $0.id == createdWalk.id }),
                "Expected created walk \(createdWalk.id) in fetchWalksRemotely(petId:) response"
            )

            try await repo.deleteWalkRemotely(id: createdWalk.id)
            walkDeleted = true

            // 5. Species request
            let speciesResponse = try await repo.requestSpeciesRemotely(
                speciesName: "水豚",
                note: "E2E test"
            )
            XCTAssertFalse(speciesResponse.id.isEmpty, "Expected non-empty species request id")
            XCTAssertEqual(speciesResponse.status, "pending")

            // 6. Delete pet and verify removal from local cache and server
            let petToDelete = try XCTUnwrap(repo.fetchPet(id: petId))
            try await repo.deletePetRemotely(petToDelete)

            XCTAssertNil(repo.fetchPet(id: petId), "Deleted pet must be removed from local cache")
            XCTAssertFalse(
                repo.fetchPets(ownerId: accountId).contains(where: { $0.id == petId }),
                "Deleted pet must not remain in owner's local pet list"
            )

            do {
                let _: PetDto = try await api.send(.get("pets/\(petId.uuidString.lowercased())", requiresAuth: true), as: PetDto.self)
                XCTFail("Expected GET pets/\(petId.uuidString.lowercased()) to fail after pet deletion")
            } catch {
                // Expected: server rejects GET for deleted pet
            }

            let me: UserDto = try await api.send(.get("users/me", requiresAuth: true), as: UserDto.self)
            XCTAssertFalse(
                (me.pets ?? []).contains(where: { $0.id == petId }),
                "Deleted pet must no longer appear in GET /users/me"
            )

            // 7. Synchronously clean up temporary user before returning
            try? await repo.deleteAccountRemotely()
        } catch {
            if let walkId = createdWalkId, !walkDeleted {
                try? await repo.deleteWalkRemotely(id: walkId)
            }
            try? await repo.deleteAccountRemotely()
            throw error
        }
    }

    @MainActor
    func testForgotPasswordAndGDPRExportFlow() async throws {
        try XCTSkipUnless(isLiveEnabled, "Set TEST_RUNNER_METTAGE_LIVE_E2E=1 to run live backend E2E")

        let api = APIClient(baseURL: AppConfig.apiBaseURL)
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = AppSession()
        let repo = RemoteAPIRepository(context: context, api: api, session: session)

        // 1. Sign in with seeded demo account
        let account = try await repo.signInRemotely(email: "xiaoman@mettage.app", password: "secret")
        session.currentUserId = account.id

        // 2. Request password reset (POST /api/v1/auth/forgot/password -> 204)
        try await repo.requestPasswordResetRemotely(email: "xiaoman@mettage.app")

        // 3. Export GDPR personal data (GET /api/v1/users/me/export -> 200 JSON)
        let exportData = try await repo.exportMyDataRemotely()
        XCTAssertFalse(exportData.isEmpty, "Exported GDPR data must not be empty")

        let parsed = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: exportData) as? [String: Any],
            "Exported GDPR data must be a valid JSON object"
        )

        let expectedKeys = [
            "exportedAt",
            "user",
            "pets",
            "posts",
            "walks",
            "blocks",
            "speciesRequests",
        ]
        for key in expectedKeys {
            XCTAssertNotNil(parsed[key], "Exported GDPR JSON missing required key: \(key)")
        }

        let jsonString = try XCTUnwrap(String(data: exportData, encoding: .utf8))
        XCTAssertFalse(jsonString.contains("\"password\""), "Exported JSON must not leak password field")
        XCTAssertFalse(jsonString.contains("\"previousPassword\""), "Exported JSON must not leak previousPassword field")
        XCTAssertFalse(jsonString.contains("\"refreshToken\""), "Exported JSON must not leak refreshToken field")
    }

    @MainActor
    func testBatch1HotelReviewsAndPetProfileExtensionsFlow() async throws {
        try XCTSkipUnless(isLiveEnabled, "Set TEST_RUNNER_METTAGE_LIVE_E2E=1 to run live backend E2E")

        let api = APIClient(baseURL: AppConfig.apiBaseURL)
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = AppSession()
        let repo = RemoteAPIRepository(context: context, api: api, session: session)

        // 1. Register & sign in a fresh temporary user so seeded accounts/pets are untouched
        let suffix = UUID().uuidString.lowercased()
        let email = "e2e-batch1-\(suffix)@mettage.app"
        let password = "E2ePass!\(suffix.prefix(6))"
        try await repo.registerRemotely(
            email: email,
            password: password,
            displayName: "Batch1 铲屎官"
        )
        let account = try await repo.signInRemotely(email: email, password: password)
        let accountId = account.id
        session.currentUserId = accountId

        do {
            // 2. Create pet with Batch 1 extended fields and verify server round-trip
            let createdPet = try await repo.createPetRemotely(
                ownerId: accountId,
                nickname: "奶茶联调",
                species: .dog,
                breed: "柯基",
                gender: .female,
                birthday: nil,
                bio: "爱交朋友的短腿",
                avatarColorHex: "#65734E",
                avatarPhotoFilename: nil,
                avatarUrl: nil,
                tags: ["干饭王", "草坪狂奔"],
                personality: "社牛",
                socialStatus: .friendlyAll,
                todayMood: "开心晒太阳"
            )
            let petId = createdPet.id
            session.activePetId = petId

            let serverPet: PetDto = try await api.send(
                .get("pets/\(petId.uuidString.lowercased())", requiresAuth: true),
                as: PetDto.self
            )
            XCTAssertEqual(serverPet.tags ?? [], ["干饭王", "草坪狂奔"])
            XCTAssertEqual(serverPet.personality, "社牛")
            XCTAssertEqual(serverPet.socialStatus, PetSocialStatus.friendlyAll.rawValue)
            XCTAssertEqual(serverPet.todayMood, "开心晒太阳")
            XCTAssertNotNil(serverPet.todayMoodUpdatedAt)

            // 3. Update todayMood via updatePetMoodRemotely and verify server persistence
            try await repo.updatePetMoodRemotely(createdPet, mood: "想出去玩")
            let updatedPet: PetDto = try await api.send(
                .get("pets/\(petId.uuidString.lowercased())", requiresAuth: true),
                as: PetDto.self
            )
            XCTAssertEqual(updatedPet.todayMood, "想出去玩")
            XCTAssertNotNil(updatedPet.todayMoodUpdatedAt)

            // 4. Fetch seeded pet-friendly hotel spots (category=hotel)
            let hotelSpots = try await repo.fetchMapSpots(category: .hotel, limit: 20)
            XCTAssertGreaterThanOrEqual(hotelSpots.count, 2, "Expected at least 2 seeded hotel spots")
            let targetHotel = try XCTUnwrap(hotelSpots.first)

            // 5. Submit a UGC hotel spot and verify creator sees it immediately
            let ugcHotelName = "E2E 宠物友好酒店 \(suffix.prefix(6))"
            let createdHotel = try await repo.createMapSpotRemotely(
                CreateMapSpotRequestDto(
                    name: ugcHotelName,
                    category: PetSpotCategory.hotel.rawValue,
                    latitude: 31.221,
                    longitude: 121.455,
                    address: "上海市徐汇区测试路 88 号",
                    city: "上海",
                    petFriendlyNotes: "提供宠物床垫与欢迎零食",
                    tags: ["pet-friendly-hotel", "e2e"]
                )
            )
            XCTAssertEqual(createdHotel.category, PetSpotCategory.hotel.rawValue)
            let hotelSpotsAfterCreate = try await repo.fetchMapSpots(category: .hotel, limit: 50)
            XCTAssertTrue(
                hotelSpotsAfterCreate.contains(where: { $0.id == createdHotel.id }),
                "Creator should immediately see newly submitted hotel spot"
            )

            // 6. Write and read real spot review with authorPetId
            let reviewContent = "房间很干净，狗狗草坪超大，前台送了小零食（E2E \(suffix.prefix(6))）"
            let reviewResp = try await repo.createSpotReviewRemotely(
                spotId: targetHotel.id,
                rating: 5,
                content: reviewContent,
                authorPetId: petId
            )
            let createdReview = try XCTUnwrap(reviewResp.resolvedReview, "Expected created review payload")
            XCTAssertEqual(createdReview.rating, 5)
            XCTAssertEqual(createdReview.content, reviewContent)
            XCTAssertEqual(createdReview.authorPet?.nickname, "奶茶联调")
            if let summary = reviewResp.summary {
                XCTAssertGreaterThanOrEqual(summary.reviewCount, 1)
                XCTAssertNotNil(summary.averageRating)
            }

            let fetchedReviews = try await repo.fetchSpotReviews(spotId: targetHotel.id, limit: 20)
            XCTAssertGreaterThanOrEqual(fetchedReviews.summary.reviewCount, 1)
            XCTAssertTrue(
                fetchedReviews.data.contains(where: { $0.id == createdReview.id && $0.authorPet?.nickname == "奶茶联调" }),
                "Expected newly created review with authorPet in GET /map/spots/:spotId/reviews"
            )

            // 7. Clean up temporary user synchronously (cascades temp pet & review)
            try? await repo.deleteAccountRemotely()
        } catch {
            try? await repo.deleteAccountRemotely()
            throw error
        }
    }
}
