import XCTest
import SwiftData
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
@testable import Mettage

final class InteractiveCartoonVideoTests: XCTestCase {
    private let decoder = MettageJSON.makeDecoder()
    private let encoder = MettageJSON.makeEncoder()

    override func tearDown() {
        CartoonVideoStubURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - 1. PetAIInteractiveVideos & DTO Coding

    func testPetDtoBackwardCompatibleDecodingWithoutInteractiveVideos() throws {
        let json = """
        {
          "id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
          "ownerId": 42,
          "nickname": "豆包",
          "species": "dog",
          "breed": "柯基"
        }
        """

        let dto = try decoder.decode(PetDto.self, from: Data(json.utf8))
        XCTAssertEqual(dto.id, UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"))
        XCTAssertEqual(dto.ownerId, 42)
        XCTAssertEqual(dto.nickname, "豆包")
        XCTAssertNil(dto.aiInteractiveVideos)
    }

    func testPetDtoFullDecodingWithAIInteractiveVideos() throws {
        let json = """
        {
          "id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
          "ownerId": 42,
          "nickname": "豆包",
          "species": "dog",
          "breed": "柯基",
          "aiInteractiveVideos": {
            "style": "pixar_3d_cartoon",
            "cartoonImageUrl": "/media/local-files/ai-video/cartoon-hero.png",
            "idle": "/media/local-files/ai-video/idle.mp4",
            "pettingHappy": "/media/local-files/ai-video/petting-happy.mp4",
            "eatingTreat": "/media/local-files/ai-video/eating-treat.mp4",
            "generatedAt": "2026-12-06T09:15:30.250Z"
          }
        }
        """

        let dto = try decoder.decode(PetDto.self, from: Data(json.utf8))
        let videos = try XCTUnwrap(dto.aiInteractiveVideos)
        XCTAssertEqual(videos.style, "pixar_3d_cartoon")
        XCTAssertEqual(videos.cartoonImageUrl, "/media/local-files/ai-video/cartoon-hero.png")
        XCTAssertEqual(videos.idle, "/media/local-files/ai-video/idle.mp4")
        XCTAssertEqual(videos.pettingHappy, "/media/local-files/ai-video/petting-happy.mp4")
        XCTAssertEqual(videos.eatingTreat, "/media/local-files/ai-video/eating-treat.mp4")
        XCTAssertTrue(videos.isComplete)
        XCTAssertEqual(
            videos.generatedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-06T09:15:30.250Z")
        )
    }

    func testPetAIInteractiveVideosIsCompleteValidation() {
        let complete = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "/media/local-files/idle.mp4",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        XCTAssertTrue(complete.isComplete)

        let emptyCartoonImage = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "",
            idle: "/media/local-files/idle.mp4",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        XCTAssertFalse(emptyCartoonImage.isComplete)

        let emptyIdle = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "   ",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        XCTAssertFalse(emptyIdle.isComplete)

        let emptyPetting = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "/media/local-files/idle.mp4",
            pettingHappy: "\n\t",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        XCTAssertFalse(emptyPetting.isComplete)

        let emptyTreat = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "/media/local-files/idle.mp4",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: " "
        )
        XCTAssertFalse(emptyTreat.isComplete)
    }

    func testPetAIInteractiveVideosResolvedVideoURLs() throws {
        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!

        let complete = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "/media/local-files/idle.mp4?v=1",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        let resolved = try XCTUnwrap(complete.resolvedVideoURLs(apiBaseURL: apiBase))
        XCTAssertEqual(resolved.style, "3d_cartoon")
        XCTAssertEqual(
            resolved.cartoonImage.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/cartoon.png"
        )
        XCTAssertEqual(
            resolved.idle.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/idle.mp4?v=1"
        )
        XCTAssertEqual(
            resolved.pettingHappy.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/happy.mp4"
        )
        XCTAssertEqual(
            resolved.eatingTreat.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/treat.mp4"
        )

        let incomplete = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "/media/local-files/idle.mp4",
            pettingHappy: "   ",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        XCTAssertNil(incomplete.resolvedVideoURLs(apiBaseURL: apiBase))
    }

    func testGenerateAIInteractiveVideoRequestEncoding() throws {
        let dto = GenerateAIInteractiveVideoRequestDto(
            sourceImageBase64: "ZmFrZS1wZXQtcGhvdG8=",
            sourceImageMimeType: "image/jpeg"
        )

        let data = try encoder.encode(dto)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["sourceImageBase64"] as? String, "ZmFrZS1wZXQtcGhvdG8=")
        XCTAssertEqual(object["sourceImageMimeType"] as? String, "image/jpeg")
    }

    func testGenerateAIInteractiveVideoResponseDecoding() throws {
        let json = """
        {
          "petId": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
          "aiInteractiveVideos": {
            "style": "3d_cartoon",
            "cartoonImageUrl": "/media/local-files/ai-video/hero.png",
            "idle": "/media/local-files/ai-video/idle.mp4",
            "pettingHappy": "/media/local-files/ai-video/petting.mp4",
            "eatingTreat": "/media/local-files/ai-video/eating.mp4",
            "generatedAt": "2026-12-06T09:20:00.500Z"
          }
        }
        """

        let response = try decoder.decode(GenerateAIInteractiveVideoResponseDto.self, from: Data(json.utf8))
        XCTAssertEqual(response.petId, "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
        XCTAssertEqual(response.aiInteractiveVideos.style, "3d_cartoon")
        XCTAssertEqual(response.aiInteractiveVideos.cartoonImageUrl, "/media/local-files/ai-video/hero.png")
        XCTAssertEqual(response.aiInteractiveVideos.idle, "/media/local-files/ai-video/idle.mp4")
        XCTAssertEqual(response.aiInteractiveVideos.pettingHappy, "/media/local-files/ai-video/petting.mp4")
        XCTAssertEqual(response.aiInteractiveVideos.eatingTreat, "/media/local-files/ai-video/eating.mp4")
        XCTAssertTrue(response.aiInteractiveVideos.isComplete)
        XCTAssertEqual(
            response.aiInteractiveVideos.generatedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-06T09:20:00.500Z")
        )
    }

    // MARK: - 2. SwiftData Pet & RemoteAPIRepository Persistence

    @MainActor
    func testSwiftDataPetRoundTripPersistsAIInteractiveVideos() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Pet.self, configurations: config)
        let context = container.mainContext

        let petId = UUID()
        let ownerId = UUID()
        let generatedAt = try XCTUnwrap(ISO8601DateFormatter.parseFlexible("2026-12-06T09:15:30.250Z"))
        let videos = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/ai-video/cartoon.png",
            idle: "/media/local-files/ai-video/idle.mp4",
            pettingHappy: "/media/local-files/ai-video/happy.mp4",
            eatingTreat: "/media/local-files/ai-video/treat.mp4",
            generatedAt: generatedAt
        )

        let pet = Pet(
            id: petId,
            ownerId: ownerId,
            nickname: "麻薯",
            species: .dog,
            breed: "柯基",
            aiInteractiveVideos: videos
        )
        context.insert(pet)
        try context.save()

        var descriptor = FetchDescriptor<Pet>(predicate: #Predicate { $0.id == petId })
        descriptor.fetchLimit = 1
        let fetched = try XCTUnwrap(try context.fetch(descriptor).first)
        XCTAssertNotNil(fetched.aiInteractiveVideosData)
        XCTAssertEqual(fetched.aiInteractiveVideos, videos)
        XCTAssertTrue(fetched.hasCompleteAIInteractiveVideos)

        fetched.aiInteractiveVideos = nil
        try context.save()
        let refetched = try XCTUnwrap(try context.fetch(descriptor).first)
        XCTAssertNil(refetched.aiInteractiveVideosData)
        XCTAssertNil(refetched.aiInteractiveVideos)
        XCTAssertFalse(refetched.hasCompleteAIInteractiveVideos)
    }

    @MainActor
    func testRemoteAPIRepositoryUpsertPetPopulatesAndUpdatesAIInteractiveVideos() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: UserAccount.self, Pet.self, Post.self, Comment.self, FollowRelation.self, LikeRelation.self,
            configurations: config
        )
        let context = container.mainContext
        let apiClient = APIClient(baseURL: URL(string: "http://127.0.0.1:3000/api/v1")!)
        let repo = RemoteAPIRepository(context: context, api: apiClient, session: nil)

        let petIdString = "22222222-3333-4444-5555-666666666666"
        let initialJSON = """
        {
          "id": "\(petIdString)",
          "ownerId": 9,
          "nickname": "团子",
          "species": "cat"
        }
        """
        let initialDto = try decoder.decode(PetDto.self, from: Data(initialJSON.utf8))
        let inserted = repo.upsertPet(initialDto)
        XCTAssertNil(inserted.aiInteractiveVideos)
        XCTAssertFalse(inserted.hasCompleteAIInteractiveVideos)

        let updatedJSON = """
        {
          "id": "\(petIdString)",
          "ownerId": 9,
          "nickname": "团子",
          "species": "cat",
          "aiInteractiveVideos": {
            "style": "3d_cartoon",
            "cartoonImageUrl": "/media/local-files/ai-video/tuanzi-hero.png",
            "idle": "/media/local-files/ai-video/tuanzi-idle.mp4",
            "pettingHappy": "/media/local-files/ai-video/tuanzi-happy.mp4",
            "eatingTreat": "/media/local-files/ai-video/tuanzi-treat.mp4",
            "generatedAt": "2026-12-06T09:30:00.125Z"
          }
        }
        """
        let updatedDto = try decoder.decode(PetDto.self, from: Data(updatedJSON.utf8))
        let updated = repo.upsertPet(updatedDto)
        try context.save()

        XCTAssertTrue(updated.hasCompleteAIInteractiveVideos)
        XCTAssertEqual(updated.aiInteractiveVideos?.style, "3d_cartoon")
        XCTAssertEqual(updated.aiInteractiveVideos?.idle, "/media/local-files/ai-video/tuanzi-idle.mp4")
        XCTAssertEqual(updated.aiInteractiveVideos?.eatingTreat, "/media/local-files/ai-video/tuanzi-treat.mp4")
        XCTAssertEqual(
            updated.aiInteractiveVideos?.generatedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-06T09:30:00.125Z")
        )
    }

    @MainActor
    func testRemoteAPIRepositoryGeneratePetInteractiveVideoSendsLongTimeoutPostAndPersists() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: UserAccount.self, Pet.self, Post.self, Comment.self, FollowRelation.self, LikeRelation.self,
            configurations: config
        )
        let context = container.mainContext

        let petId = UUID()
        let expectedPetIdLower = petId.uuidString.lowercased()
        let pet = Pet(id: petId, ownerId: UUID(), nickname: "年糕", species: .cat, breed: "银渐层")
        context.insert(pet)
        try context.save()

        let stubConfig = URLSessionConfiguration.ephemeral
        stubConfig.protocolClasses = [CartoonVideoStubURLProtocol.self]
        let stubSession = URLSession(configuration: stubConfig)

        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!
        let apiClient = APIClient(
            baseURL: apiBase,
            urlSession: stubSession,
            longTimeoutSession: stubSession
        )
        apiClient.updateTokens(token: "cartoon-jwt-token", refreshToken: "cartoon-refresh-token")

        let repo = RemoteAPIRepository(context: context, api: apiClient, session: nil)

        let responseJSON = """
        {
          "petId": "\(expectedPetIdLower)",
          "aiInteractiveVideos": {
            "style": "3d_cartoon",
            "cartoonImageUrl": "/media/local-files/ai-video/cat-cartoon.png",
            "idle": "/media/local-files/ai-video/cat-idle.mp4",
            "pettingHappy": "/media/local-files/ai-video/cat-happy.mp4",
            "eatingTreat": "/media/local-files/ai-video/cat-treat.mp4",
            "generatedAt": "2026-12-06T09:35:00.000Z"
          }
        }
        """

        CartoonVideoStubURLProtocol.setHandler { request in
            let http = HTTPURLResponse(
                url: request.url!,
                statusCode: 201,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (http, Data(responseJSON.utf8))
        }

        let response = try await repo.generatePetInteractiveVideo(
            petId: petId,
            sourceImageBase64: "ZmFrZS1jYXQtanBlZw==",
            sourceImageMimeType: "image/jpeg"
        )

        let captured = try XCTUnwrap(CartoonVideoStubURLProtocol.lastCaptured)
        XCTAssertEqual(captured.method, "POST")
        XCTAssertEqual(
            captured.url?.path,
            "/api/v1/pets/\(expectedPetIdLower)/ai-interactive-video"
        )
        XCTAssertEqual(captured.authorizationHeader, "Bearer cartoon-jwt-token")
        XCTAssertGreaterThanOrEqual(captured.timeoutInterval, 180)

        let bodyObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(captured.body)) as? [String: Any])
        XCTAssertEqual(bodyObject["sourceImageBase64"] as? String, "ZmFrZS1jYXQtanBlZw==")
        XCTAssertEqual(bodyObject["sourceImageMimeType"] as? String, "image/jpeg")

        XCTAssertEqual(response.petId, expectedPetIdLower)
        XCTAssertTrue(response.aiInteractiveVideos.isComplete)

        let persisted = try XCTUnwrap(repo.fetchPet(id: petId))
        XCTAssertEqual(persisted.aiInteractiveVideos, response.aiInteractiveVideos)
        XCTAssertTrue(persisted.hasCompleteAIInteractiveVideos)
    }

    // MARK: - 3. Render Priority (PetHeroRenderPriority.resolve)

    func testPetHeroRenderPriorityPrefersCartoonVideoOverPhotoFrames() throws {
        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!
        let completeVideos = makeSampleCompleteVideos()
        let completeFrames = makeSampleCompleteFrames()

        let target = PetHeroRenderPriority.resolve(
            videos: completeVideos,
            frames: completeFrames,
            apiBaseURL: apiBase
        )

        let expectedVideoURLs = try XCTUnwrap(completeVideos.resolvedVideoURLs(apiBaseURL: apiBase))
        XCTAssertEqual(target, .cartoonVideo(expectedVideoURLs))
    }

    func testPetHeroRenderPriorityFallsBackToPhotoFramesWhenVideosIncompleteOrNil() throws {
        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!
        let completeFrames = makeSampleCompleteFrames()
        let expectedFrameURLs = try XCTUnwrap(completeFrames.resolvedFrameURLs(apiBaseURL: apiBase))

        let nilVideosTarget = PetHeroRenderPriority.resolve(
            videos: nil,
            frames: completeFrames,
            apiBaseURL: apiBase
        )
        XCTAssertEqual(nilVideosTarget, .photoFrames(expectedFrameURLs))

        let incompleteVideos = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/cartoon.png",
            idle: "",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        let incompleteVideosTarget = PetHeroRenderPriority.resolve(
            videos: incompleteVideos,
            frames: completeFrames,
            apiBaseURL: apiBase
        )
        XCTAssertEqual(incompleteVideosTarget, .photoFrames(expectedFrameURLs))
    }

    func testPetHeroRenderPriorityFallsBackToRiveWhenVideosAndFramesUnavailable() {
        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!

        XCTAssertEqual(
            PetHeroRenderPriority.resolve(videos: nil, frames: nil, apiBaseURL: apiBase),
            .riveFallback
        )

        let incompleteVideos = PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: " ",
            idle: "/media/local-files/idle.mp4",
            pettingHappy: "/media/local-files/happy.mp4",
            eatingTreat: "/media/local-files/treat.mp4"
        )
        let incompleteFrames = PetAIInteractiveFrames(
            idleOpen: "/media/local-files/open.png",
            idleBlink: "",
            pettingHappy: "/media/local-files/happy.png",
            eatingTreat: "/media/local-files/treat.png"
        )
        XCTAssertEqual(
            PetHeroRenderPriority.resolve(
                videos: incompleteVideos,
                frames: incompleteFrames,
                apiBaseURL: apiBase
            ),
            .riveFallback
        )
    }

    // MARK: - 4. State Machine (InteractiveCartoonVideoStateMachine)

    @MainActor
    func testStateMachineInitialState() {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 2.0)
        defer { sm.stop() }

        XCTAssertEqual(sm.activeClip, .idle)
        XCTAssertNil(sm.speechBubbleText)
        XCTAssertFalse(sm.isPaused)
    }

    @MainActor
    func testStateMachinePatTransitionsToPettingHappyAndReturnsToIdle() {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 5.0)
        defer { sm.stop() }

        let initialToken = sm.interactionToken
        sm.trigger(.pat, petName: "豆包", species: .dog, language: .zhHans)

        XCTAssertEqual(sm.activeClip, .pettingHappy)
        XCTAssertNotEqual(sm.interactionToken, initialToken)
        XCTAssertFalse((sm.speechBubbleText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        sm.handleActionClipDidFinish()
        XCTAssertEqual(sm.activeClip, .idle)
    }

    @MainActor
    func testStateMachineHugTransitionsToPettingHappyAndReturnsToIdle() {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 5.0)
        defer { sm.stop() }

        sm.trigger(.hug, petName: "麻薯", species: .cat, language: .en)

        XCTAssertEqual(sm.activeClip, .pettingHappy)
        XCTAssertFalse((sm.speechBubbleText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        sm.handleActionClipDidFinish()
        XCTAssertEqual(sm.activeClip, .idle)
    }

    @MainActor
    func testStateMachineTreatTransitionsToEatingTreatWithSpeciesAwareBubble() throws {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 5.0)
        defer { sm.stop() }

        sm.trigger(.treat, petName: "豆包", species: .dog, language: .zhHans)
        XCTAssertEqual(sm.activeClip, .eatingTreat)
        let dogBubble = try XCTUnwrap(sm.speechBubbleText)
        XCTAssertFalse(dogBubble.isEmpty)
        XCTAssertTrue(dogBubble.contains("骨头"), "Expected dog treat bubble copy, got: \(dogBubble)")

        sm.handleActionClipDidFinish()
        XCTAssertEqual(sm.activeClip, .idle)

        sm.trigger(.treat, petName: "团子", species: .cat, language: .zhHans)
        XCTAssertEqual(sm.activeClip, .eatingTreat)
        let catBubble = try XCTUnwrap(sm.speechBubbleText)
        XCTAssertFalse(catBubble.isEmpty)
        XCTAssertTrue(catBubble.contains("鱼干"), "Expected cat treat bubble copy, got: \(catBubble)")
        XCTAssertNotEqual(dogBubble, catBubble)

        sm.handleActionClipDidFinish()
        XCTAssertEqual(sm.activeClip, .idle)
    }

    @MainActor
    func testStateMachinePauseUpdatesStateAndIgnoresTriggersWhilePaused() {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 5.0)
        defer { sm.stop() }

        XCTAssertFalse(sm.isPaused)

        sm.setPaused(true)
        XCTAssertTrue(sm.isPaused)

        sm.trigger(.pat, petName: "豆包", species: .dog, language: .zhHans)
        XCTAssertEqual(sm.activeClip, .idle)
        XCTAssertNil(sm.speechBubbleText)

        sm.setPaused(false)
        XCTAssertFalse(sm.isPaused)

        sm.trigger(.pat, petName: "豆包", species: .dog, language: .zhHans)
        XCTAssertEqual(sm.activeClip, .pettingHappy)
        XCTAssertNotNil(sm.speechBubbleText)
    }

    @MainActor
    func testStateMachineIgnoresStaleActionFinishTokenAfterRapidRetrigger() {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 5.0)
        defer { sm.stop() }

        sm.trigger(.pat, petName: "豆包", species: .dog, language: .zhHans)
        let token1 = sm.interactionToken
        XCTAssertEqual(sm.activeClip, .pettingHappy)

        sm.trigger(.treat, petName: "豆包", species: .dog, language: .zhHans)
        let token2 = sm.interactionToken
        XCTAssertNotEqual(token1, token2)
        XCTAssertEqual(sm.activeClip, .eatingTreat)

        // Stale completion callback from the superseded `.pat` clip must be ignored
        sm.handleActionClipDidFinish(for: token1)
        XCTAssertEqual(sm.activeClip, .eatingTreat)

        // Matching completion callback for the active `.treat` clip returns to `.idle`
        sm.handleActionClipDidFinish(for: token2)
        XCTAssertEqual(sm.activeClip, .idle)
    }

    @MainActor
    func testStateMachineResetClearsActiveClipAndSpeechBubble() {
        let sm = InteractiveCartoonVideoStateMachine(bubbleDuration: 5.0)
        defer { sm.stop() }

        sm.trigger(.pat, petName: "豆包", species: .dog, language: .zhHans)
        let previousToken = sm.interactionToken
        XCTAssertEqual(sm.activeClip, .pettingHappy)
        XCTAssertNotNil(sm.speechBubbleText)

        sm.reset()
        XCTAssertEqual(sm.activeClip, .idle)
        XCTAssertNil(sm.speechBubbleText)
        XCTAssertNotEqual(sm.interactionToken, previousToken)
    }

    // MARK: - 5. Chroma-Key Matting (AdaptiveChromaKeyMatte)

    func testAdaptiveChromaKeyMatteRemovesGreenBackdropAndPreservesOrangeAndWhitePaws() throws {
        let width = 128
        let height = 128
        let buffer = try makeSyntheticPetBGRAPixelBuffer(width: width, height: height)

        let backdrop = AdaptiveChromaKeyMatte.sampleCornerBackdrop(inBGRA: buffer)
        XCTAssertTrue(AdaptiveChromaKeyMatte.isGreenScreenBackdrop(backdrop))

        AdaptiveChromaKeyMatte.applyMatteInPlace(toBGRA: buffer)

        let cornerCoords = [(2, 2), (125, 2), (2, 125), (125, 125)]
        for (x, y) in cornerCoords {
            let alpha = readBGRAAlpha(in: buffer, x: x, y: y)
            XCTAssertEqual(alpha, 0, "Corner (\(x), \(y)) should be fully transparent after chroma-key matte")
        }

        // Centered 48x64 block spans x: [40, 88), y: [32, 96)
        // Upper body y: [32, 80) is warm orange; lower paws y: [80, 96) are white.
        let centerOrangeAlpha = readBGRAAlpha(in: buffer, x: 64, y: 56)
        XCTAssertEqual(centerOrangeAlpha, 255, "Center orange fur pixel must remain fully opaque")

        let whitePawAlpha = readBGRAAlpha(in: buffer, x: 64, y: 88)
        XCTAssertEqual(whitePawAlpha, 255, "White paw pixel must remain fully opaque")
    }

    func testAdaptiveChromaKeyMatteBoundingBoxAndGroundedCropRect() throws {
        let width = 128
        let height = 128
        let buffer = try makeSyntheticPetBGRAPixelBuffer(width: width, height: height)
        AdaptiveChromaKeyMatte.applyMatteInPlace(toBGRA: buffer)

        let box = try XCTUnwrap(AdaptiveChromaKeyMatte.foregroundBoundingBox(inBGRA: buffer))
        XCTAssertEqual(box.origin.x, 40, accuracy: 1)
        XCTAssertEqual(box.origin.y, 32, accuracy: 1)
        XCTAssertEqual(box.width, 48, accuracy: 2)
        XCTAssertEqual(box.height, 64, accuracy: 2)

        let cropRect = AdaptiveChromaKeyMatte.computeGroundedCropRect(
            foregroundBox: box,
            frameSize: CGSize(width: width, height: height)
        )

        XCTAssertEqual(Int(cropRect.width) % 2, 0, "Crop width must be even for HEVC encoding")
        XCTAssertEqual(Int(cropRect.height) % 2, 0, "Crop height must be even for HEVC encoding")
        XCTAssertEqual(Int(cropRect.origin.x) % 2, 0, "Crop origin.x must be even")
        XCTAssertEqual(Int(cropRect.origin.y) % 2, 0, "Crop origin.y must be even")
        XCTAssertGreaterThanOrEqual(cropRect.minX, 0)
        XCTAssertGreaterThanOrEqual(cropRect.minY, 0)
        XCTAssertLessThanOrEqual(cropRect.maxX, CGFloat(width))
        XCTAssertLessThanOrEqual(cropRect.maxY, CGFloat(height))
        XCTAssertTrue(cropRect.contains(box), "Crop rect \(cropRect) should contain foreground box \(box)")

        let topMargin = box.minY - cropRect.minY
        let bottomMargin = cropRect.maxY - box.maxY
        XCTAssertGreaterThan(
            topMargin,
            bottomMargin,
            "Grounded crop must keep a tighter bottom margin (\(bottomMargin)) than top margin (\(topMargin))"
        )
        XCTAssertLessThanOrEqual(bottomMargin, 4, "Paws should stay tightly grounded near the bottom edge")
    }

    // MARK: - 6. End-to-End PetVideoAlphaCache Transcode & Cache Hit

    func testPetVideoAlphaCacheTranscodesGreenScreenMP4ToTransparentMovAndHitsCache() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("InteractiveCartoonVideoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let inputMP4URL = tempDir.appendingPathComponent("synthetic_green_screen.mp4")
        try await writeSyntheticGreenScreenMP4(
            to: inputMP4URL,
            width: 160,
            height: 120,
            frameCount: 6
        )

        let cacheDir = tempDir.appendingPathComponent("AlphaCache", isDirectory: true)
        let cache = PetVideoAlphaCache(cacheDirectory: cacheDir)

        let cachedBefore = await cache.cachedMovURL(for: inputMP4URL)
        XCTAssertNil(cachedBefore)

        let movURL = try await cache.prepareTransparentMov(for: inputMP4URL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: movURL.path))
        XCTAssertEqual(movURL.pathExtension.lowercased(), "mov")

        let attributes = try FileManager.default.attributesOfItem(atPath: movURL.path)
        let fileSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        XCTAssertGreaterThan(fileSize, 1024, "Transcoded HEVC-with-Alpha MOV should be > 1024 bytes")

        let cachedAfter = await cache.cachedMovURL(for: inputMP4URL)
        XCTAssertEqual(cachedAfter, movURL, "Second lookup must hit the on-disk cache")

        // Decode frame 0 from the transparent .mov and verify alpha preservation.
        let asset = AVURLAsset(url: movURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let cgImage = try await generator.image(at: .zero).image
        let imgW = cgImage.width
        let imgH = cgImage.height
        XCTAssertGreaterThan(imgW, 16)
        XCTAssertGreaterThan(imgH, 16)

        var rgba = [UInt8](repeating: 0, count: imgW * imgH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = try XCTUnwrap(
            CGContext(
                data: &rgba,
                width: imgW,
                height: imgH,
                bitsPerComponent: 8,
                bytesPerRow: imgW * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        ctx.clear(CGRect(x: 0, y: 0, width: imgW, height: imgH))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: imgW, height: imgH))

        let cornerAlpha = rgba[(2 * imgW + 2) * 4 + 3]
        let centerAlpha = rgba[((imgH / 2) * imgW + (imgW / 2)) * 4 + 3]

        XCTAssertLessThan(cornerAlpha, 20, "Corner pixel in transcoded MOV must be transparent (alpha=\(cornerAlpha))")
        XCTAssertGreaterThan(centerAlpha, 200, "Center orange foreground pixel in transcoded MOV must be opaque (alpha=\(centerAlpha))")
    }

    func testPetVideoAlphaCacheScaledOutputSizeCapsAtMaxDimensionWithEvenAspectRatio() {
        XCTAssertEqual(PetVideoAlphaCache.maxOutputDimension, 512)

        // Already within 512px: kept unchanged
        let small = PetVideoAlphaCache.scaledOutputSize(for: CGSize(width: 300, height: 200))
        XCTAssertEqual(small, CGSize(width: 300, height: 200))

        let exactBoundary = PetVideoAlphaCache.scaledOutputSize(for: CGSize(width: 512, height: 384))
        XCTAssertEqual(exactBoundary, CGSize(width: 512, height: 384))

        // Landscape > 512px: scales down preserving aspect ratio with even dimensions
        let landscape = PetVideoAlphaCache.scaledOutputSize(for: CGSize(width: 800, height: 600))
        XCTAssertEqual(landscape, CGSize(width: 512, height: 384))

        let realisticCrop = PetVideoAlphaCache.scaledOutputSize(for: CGSize(width: 728, height: 690))
        XCTAssertLessThanOrEqual(realisticCrop.width, 512)
        XCTAssertLessThanOrEqual(realisticCrop.height, 512)
        XCTAssertGreaterThanOrEqual(realisticCrop.width, 64)
        XCTAssertGreaterThanOrEqual(realisticCrop.height, 64)
        XCTAssertEqual(Int(realisticCrop.width) % 2, 0)
        XCTAssertEqual(Int(realisticCrop.height) % 2, 0)
        XCTAssertEqual(realisticCrop.width / realisticCrop.height, 728.0 / 690.0, accuracy: 0.02)

        // Portrait > 512px
        let portrait = PetVideoAlphaCache.scaledOutputSize(for: CGSize(width: 600, height: 1200))
        XCTAssertEqual(portrait, CGSize(width: 256, height: 512))

        // Extreme narrow aspect ratio still clamps minimum side to >= 64 even
        let narrow = PetVideoAlphaCache.scaledOutputSize(for: CGSize(width: 1200, height: 100))
        XCTAssertEqual(narrow.width, 512)
        XCTAssertEqual(narrow.height, 64)

        // Cache version prefix bumped to v2_
        let filename = PetVideoAlphaCache.cacheFilename(for: URL(string: "https://example.com/idle.mp4")!)
        XCTAssertTrue(filename.hasPrefix("v2_"))
        XCTAssertTrue(filename.hasSuffix(".mov"))
    }

    func testPetVideoAlphaCacheDownscalesLargeGreenScreenMP4To512MaxAndPreservesAlpha() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("InteractiveCartoonVideoScaleTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let inputMP4URL = tempDir.appendingPathComponent("large_green_screen_800x600.mp4")
        try await writeSyntheticGreenScreenMP4(
            to: inputMP4URL,
            width: 800,
            height: 600,
            frameCount: 4,
            foregroundSize: CGSize(width: 480, height: 420)
        )

        let cacheDir = tempDir.appendingPathComponent("AlphaCache", isDirectory: true)
        let cache = PetVideoAlphaCache(cacheDirectory: cacheDir)

        let movURL = try await cache.prepareTransparentMov(for: inputMP4URL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: movURL.path))
        XCTAssertTrue(movURL.lastPathComponent.hasPrefix("v2_"))

        let asset = AVURLAsset(url: movURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let videoTrack = try XCTUnwrap(tracks.first)
        let naturalSize = try await videoTrack.load(.naturalSize)

        XCTAssertLessThanOrEqual(naturalSize.width, 512, "Output width must be capped at <= 512px (got \(naturalSize.width))")
        XCTAssertLessThanOrEqual(naturalSize.height, 512, "Output height must be capped at <= 512px (got \(naturalSize.height))")
        XCTAssertGreaterThanOrEqual(naturalSize.width, 64)
        XCTAssertGreaterThanOrEqual(naturalSize.height, 64)
        XCTAssertEqual(Int(naturalSize.width) % 2, 0)
        XCTAssertEqual(Int(naturalSize.height) % 2, 0)
        XCTAssertEqual(max(naturalSize.width, naturalSize.height), 512, accuracy: 2)

        // Decode frame 0 and verify clean alpha preservation after downscale + matte
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let cgImage = try await generator.image(at: .zero).image
        let imgW = cgImage.width
        let imgH = cgImage.height
        XCTAssertLessThanOrEqual(imgW, 512)
        XCTAssertLessThanOrEqual(imgH, 512)

        var rgba = [UInt8](repeating: 0, count: imgW * imgH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = try XCTUnwrap(
            CGContext(
                data: &rgba,
                width: imgW,
                height: imgH,
                bitsPerComponent: 8,
                bytesPerRow: imgW * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        ctx.clear(CGRect(x: 0, y: 0, width: imgW, height: imgH))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: imgW, height: imgH))

        let cornerAlpha = rgba[(2 * imgW + 2) * 4 + 3]
        let centerAlpha = rgba[((imgH / 2) * imgW + (imgW / 2)) * 4 + 3]

        XCTAssertLessThan(cornerAlpha, 20, "Corner pixel in downscaled MOV must be transparent (alpha=\(cornerAlpha))")
        XCTAssertGreaterThan(centerAlpha, 200, "Center orange foreground pixel in downscaled MOV must be opaque (alpha=\(centerAlpha))")
    }

    // MARK: - Helpers

    private func makeSampleCompleteVideos() -> PetAIInteractiveVideos {
        PetAIInteractiveVideos(
            style: "3d_cartoon",
            cartoonImageUrl: "/media/local-files/ai-video/cartoon.png",
            idle: "/media/local-files/ai-video/idle.mp4",
            pettingHappy: "/media/local-files/ai-video/petting-happy.mp4",
            eatingTreat: "/media/local-files/ai-video/eating-treat.mp4"
        )
    }

    private func makeSampleCompleteFrames() -> PetAIInteractiveFrames {
        PetAIInteractiveFrames(
            idleOpen: "/media/local-files/ai-frames/idle-open.png",
            idleBlink: "/media/local-files/ai-frames/idle-blink.png",
            pettingHappy: "/media/local-files/ai-frames/petting-happy.png",
            eatingTreat: "/media/local-files/ai-frames/eating-treat.png"
        )
    }

    /// Creates a `128x128` BGRA pixel buffer with `#00FF00` background and a centered `48x64`
    /// block (`x: 40..<88`, `y: 32..<96`): warm orange body on top (`y: 32..<80`) and white paws (`y: 80..<96`).
    private func makeSyntheticPetBGRAPixelBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let buffer = try XCTUnwrap(pixelBuffer)

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        let blockW = 48
        let blockH = 64
        let minX = (width - blockW) / 2
        let maxX = minX + blockW
        let minY = (height - blockH) / 2
        let maxY = minY + blockH
        let pawStartY = maxY - 16

        for y in 0..<height {
            let row = ptr.advanced(by: y * bytesPerRow)
            for x in 0..<width {
                let px = x * 4
                if x >= minX && x < maxX && y >= minY && y < maxY {
                    if y >= pawStartY {
                        // White paws (BGRA)
                        row[px] = 250
                        row[px + 1] = 250
                        row[px + 2] = 250
                        row[px + 3] = 255
                    } else {
                        // Warm orange fur (BGRA: B=46, G=138, R=242, A=255)
                        row[px] = 46
                        row[px + 1] = 138
                        row[px + 2] = 242
                        row[px + 3] = 255
                    }
                } else {
                    // Pure green screen #00FF00 (BGRA: B=0, G=255, R=0, A=255)
                    row[px] = 0
                    row[px + 1] = 255
                    row[px + 2] = 0
                    row[px + 3] = 255
                }
            }
        }

        return buffer
    }

    private func readBGRAAlpha(in buffer: CVPixelBuffer, x: Int, y: Int) -> UInt8 {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let ptr = base.assumingMemoryBound(to: UInt8.self)
        return ptr[y * bytesPerRow + x * 4 + 3]
    }

    /// Synthesizes a compact H.264 `.mp4` with a pure `#00FF00` green-screen background and a
    /// centered warm orange block (default `56x56`) for deterministic end-to-end transcoding tests.
    private func writeSyntheticGreenScreenMP4(
        to outputURL: URL,
        width: Int,
        height: Int,
        frameCount: Int,
        foregroundSize: CGSize = CGSize(width: 56, height: 56)
    ) async throws {
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let sourceAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: sourceAttrs
        )

        XCTAssertTrue(writer.canAdd(writerInput))
        writer.add(writerInput)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        let fgW = min(width, max(8, Int(foregroundSize.width)))
        let fgH = min(height, max(8, Int(foregroundSize.height)))
        let minX = (width - fgW) / 2
        let maxX = minX + fgW
        let minY = (height - fgH) / 2
        let maxY = minY + fgH

        for frameIndex in 0..<frameCount {
            while !writerInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }

            var pixelBuffer: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool {
                CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
            }
            if pixelBuffer == nil {
                CVPixelBufferCreate(
                    kCFAllocatorDefault,
                    width,
                    height,
                    kCVPixelFormatType_32BGRA,
                    sourceAttrs as CFDictionary,
                    &pixelBuffer
                )
            }
            let buffer = try XCTUnwrap(pixelBuffer)

            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
                let ptr = base.assumingMemoryBound(to: UInt8.self)
                for y in 0..<height {
                    let row = ptr.advanced(by: y * bytesPerRow)
                    for x in 0..<width {
                        let px = x * 4
                        if x >= minX && x < maxX && y >= minY && y < maxY {
                            // Warm orange with mild spatial/temporal variation so HEVC bitstream stays realistic
                            let rVal = UInt8(225 + ((x + frameIndex * 3) % 25))
                            let gVal = UInt8(105 + ((y + frameIndex * 5) % 40))
                            let bVal = UInt8(25 + ((x + y) % 25))
                            row[px] = bVal
                            row[px + 1] = gVal
                            row[px + 2] = rVal
                            row[px + 3] = 255
                        } else {
                            // Pure green screen #00FF00 (BGRA)
                            row[px] = 0
                            row[px + 1] = 255
                            row[px + 2] = 0
                            row[px + 3] = 255
                        }
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])

            let pts = CMTime(value: CMTimeValue(frameIndex), timescale: 24)
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: pts))
        }

        writerInput.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "Synthetic MP4 writer failed: \(writer.error?.localizedDescription ?? "unknown")")
    }
}

// MARK: - Isolated URLProtocol Stub

private final class CartoonVideoStubURLProtocol: URLProtocol {
    struct CapturedRequest: Sendable {
        let url: URL?
        let method: String?
        let timeoutInterval: TimeInterval
        let authorizationHeader: String?
        let body: Data?
    }

    private static let lock = NSLock()
    private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private static var captured: CapturedRequest?

    static var lastCaptured: CapturedRequest? {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    static func setHandler(_ block: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handler = block
        captured = nil
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        captured = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let bodyData = readBody(from: request)
        let snapshot = CapturedRequest(
            url: request.url,
            method: request.httpMethod,
            timeoutInterval: request.timeoutInterval,
            authorizationHeader: request.value(forHTTPHeaderField: "Authorization"),
            body: bodyData
        )

        Self.lock.lock()
        Self.captured = snapshot
        let currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data
    }
}
