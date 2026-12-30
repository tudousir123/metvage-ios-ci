import XCTest
import SwiftData
import UIKit
@testable import Mettage

final class InteractivePetDataTests: XCTestCase {
    private let decoder = MettageJSON.makeDecoder()
    private let encoder = MettageJSON.makeEncoder()

    override func tearDown() {
        InteractivePetStubURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - PetDto Decoding

    func testPetDtoBackwardCompatibleDecodingWithoutInteractiveFields() throws {
        let json = """
        {
          "id": "11111111-2222-3333-4444-555555555555",
          "ownerId": 42,
          "nickname": "豆包",
          "species": "dog",
          "breed": "柯基"
        }
        """

        let dto = try decoder.decode(PetDto.self, from: Data(json.utf8))
        XCTAssertEqual(dto.id, UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        XCTAssertEqual(dto.ownerId, 42)
        XCTAssertEqual(dto.nickname, "豆包")
        XCTAssertNil(dto.aiHeroImageUrl)
        XCTAssertNil(dto.aiInteractiveFrames)
        XCTAssertNil(dto.aiInteractiveGeneratedAt)
    }

    func testPetDtoFullDecodingWithInteractiveFields() throws {
        let json = """
        {
          "id": "11111111-2222-3333-4444-555555555555",
          "ownerId": 42,
          "nickname": "豆包",
          "species": "dog",
          "breed": "柯基",
          "aiHeroImageUrl": "/media/local-files/ai-interactive/hero.jpg",
          "aiInteractiveFrames": {
            "idleOpen": "/media/local-files/ai-interactive/idle-open.png",
            "idleBlink": "/media/local-files/ai-interactive/idle-blink.png",
            "pettingHappy": "/media/local-files/ai-interactive/petting-happy.png",
            "eatingTreat": "/media/local-files/ai-interactive/eating-treat.png"
          },
          "aiInteractiveGeneratedAt": "2026-12-05T19:30:00.000Z"
        }
        """

        let dto = try decoder.decode(PetDto.self, from: Data(json.utf8))
        XCTAssertEqual(dto.aiHeroImageUrl, "/media/local-files/ai-interactive/hero.jpg")
        XCTAssertEqual(
            dto.aiInteractiveFrames,
            PetAIInteractiveFrames(
                idleOpen: "/media/local-files/ai-interactive/idle-open.png",
                idleBlink: "/media/local-files/ai-interactive/idle-blink.png",
                pettingHappy: "/media/local-files/ai-interactive/petting-happy.png",
                eatingTreat: "/media/local-files/ai-interactive/eating-treat.png"
            )
        )
        XCTAssertEqual(dto.aiInteractiveFrames?.isComplete, true)
        XCTAssertEqual(
            dto.aiInteractiveGeneratedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-05T19:30:00.000Z")
        )
    }

    // MARK: - GenerateAIInteractivePet DTOs

    func testGenerateAIInteractivePetResponseDecodingFromSpecJSON() throws {
        let json = """
        {
          "petId": "11111111-2222-3333-4444-555555555555",
          "aiHeroImageUrl": "/media/local-files/ai-hero.jpg",
          "aiInteractiveFrames": {
            "idleOpen": "/media/local-files/idle-open.png",
            "idleBlink": "/media/local-files/idle-blink.png",
            "pettingHappy": "/media/local-files/petting-happy.png",
            "eatingTreat": "/media/local-files/eating-treat.png"
          },
          "generatedAt": "2026-12-05T19:30:00.000Z"
        }
        """

        let response = try decoder.decode(GenerateAIInteractivePetResponseDto.self, from: Data(json.utf8))
        XCTAssertEqual(response.petId, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(response.aiHeroImageUrl, "/media/local-files/ai-hero.jpg")
        XCTAssertEqual(response.aiInteractiveFrames.idleOpen, "/media/local-files/idle-open.png")
        XCTAssertEqual(response.aiInteractiveFrames.idleBlink, "/media/local-files/idle-blink.png")
        XCTAssertEqual(response.aiInteractiveFrames.pettingHappy, "/media/local-files/petting-happy.png")
        XCTAssertEqual(response.aiInteractiveFrames.eatingTreat, "/media/local-files/eating-treat.png")
        XCTAssertEqual(
            response.generatedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-05T19:30:00.000Z")
        )
    }

    func testGenerateAIInteractivePetRequestEncoding() throws {
        let dto = GenerateAIInteractivePetRequestDto(
            sourceImageBase64: "abc123",
            sourceImageMimeType: "image/jpeg",
            generateHero: true
        )
        let data = try encoder.encode(dto)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["sourceImageBase64"] as? String, "abc123")
        XCTAssertEqual(object["sourceImageMimeType"] as? String, "image/jpeg")
        XCTAssertEqual(object["generateHero"] as? Bool, true)
    }

    // MARK: - PetAIInteractiveFrames Completeness

    func testPetAIInteractiveFramesIsCompleteValidation() {
        let complete = PetAIInteractiveFrames(
            idleOpen: "/media/a.png",
            idleBlink: "/media/b.png",
            pettingHappy: "/media/c.png",
            eatingTreat: "/media/d.png"
        )
        XCTAssertTrue(complete.isComplete)

        let missingBlink = PetAIInteractiveFrames(
            idleOpen: "/media/a.png",
            idleBlink: "",
            pettingHappy: "/media/c.png",
            eatingTreat: "/media/d.png"
        )
        XCTAssertFalse(missingBlink.isComplete)

        let whitespaceTreat = PetAIInteractiveFrames(
            idleOpen: "/media/a.png",
            idleBlink: "/media/b.png",
            pettingHappy: "/media/c.png",
            eatingTreat: "   \n\t "
        )
        XCTAssertFalse(whitespaceTreat.isComplete)
    }

    // MARK: - MediaURLResolver

    func testMediaURLResolverHandlesAllFormatsAndPreservesQueryStrings() {
        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!
        let apiBaseTrailingSlash = URL(string: "http://127.0.0.1:3000/api/v1/")!

        XCTAssertNil(MediaURLResolver.resolve(nil, apiBaseURL: apiBase))
        XCTAssertNil(MediaURLResolver.resolve("", apiBaseURL: apiBase))
        XCTAssertNil(MediaURLResolver.resolve("   \n ", apiBaseURL: apiBase))

        XCTAssertEqual(
            MediaURLResolver.resolve("https://cdn.example.com/pets/corgi.png?v=2&sig=ok", apiBaseURL: apiBase)?.absoluteString,
            "https://cdn.example.com/pets/corgi.png?v=2&sig=ok"
        )
        XCTAssertEqual(
            MediaURLResolver.resolve("HTTP://198.51.100.10/api/v1/media/local-files/hero.jpg", apiBaseURL: apiBase)?.absoluteString,
            "HTTP://198.51.100.10/api/v1/media/local-files/hero.jpg"
        )

        XCTAssertEqual(
            MediaURLResolver.resolve("/media/local-files/idle-open.png?v=9&fmt=png", apiBaseURL: apiBase)?.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/idle-open.png?v=9&fmt=png"
        )
        XCTAssertEqual(
            MediaURLResolver.resolve("/media/local-files/idle-open.png", apiBaseURL: apiBaseTrailingSlash)?.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/idle-open.png"
        )

        XCTAssertEqual(
            MediaURLResolver.resolve("/api/v1/media/local-files/hero.jpg?variant=full", apiBaseURL: apiBase)?.absoluteString,
            "http://127.0.0.1:3000/api/v1/media/local-files/hero.jpg?variant=full"
        )

        XCTAssertEqual(
            MediaURLResolver.resolve("/uploads/custom/hero.jpg?t=1", apiBaseURL: apiBase)?.absoluteString,
            "http://127.0.0.1:3000/uploads/custom/hero.jpg?t=1"
        )
    }

    // MARK: - PetImageBase64Encoder

    func testPetImageBase64EncoderDownscalesOversizedImageAndProducesValidRawJPEG() throws {
        let oversized = makeSolidImage(size: CGSize(width: 2400, height: 1200))
        let encoded = try XCTUnwrap(PetImageBase64Encoder.encodeJPEG(oversized, maxDimension: 1024, compressionQuality: 0.82))

        XCTAssertFalse(encoded.hasPrefix("data:"), "Must return pure base64 without data: URI prefix")

        let decodedData = try XCTUnwrap(Data(base64Encoded: encoded))
        let decodedImage = try XCTUnwrap(UIImage(data: decodedData))
        let pixelWidth = decodedImage.cgImage?.width ?? Int(decodedImage.size.width * decodedImage.scale)
        let pixelHeight = decodedImage.cgImage?.height ?? Int(decodedImage.size.height * decodedImage.scale)
        XCTAssertEqual(pixelWidth, 1024)
        XCTAssertEqual(pixelHeight, 512)
    }

    func testPetImageBase64EncoderDoesNotUpscaleSmallImage() throws {
        let small = makeSolidImage(size: CGSize(width: 400, height: 300))
        let encoded = try XCTUnwrap(PetImageBase64Encoder.encodeJPEG(small, maxDimension: 1024, compressionQuality: 0.82))
        let decodedData = try XCTUnwrap(Data(base64Encoded: encoded))
        let decodedImage = try XCTUnwrap(UIImage(data: decodedData))
        let pixelWidth = decodedImage.cgImage?.width ?? Int(decodedImage.size.width * decodedImage.scale)
        let pixelHeight = decodedImage.cgImage?.height ?? Int(decodedImage.size.height * decodedImage.scale)
        XCTAssertEqual(pixelWidth, 400)
        XCTAssertEqual(pixelHeight, 300)
    }

    // MARK: - SwiftData Persistence & Repository Integration

    @MainActor
    func testSwiftDataPetRoundTripPersistsInteractiveFields() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Pet.self, configurations: config)
        let context = container.mainContext

        let petId = UUID()
        let ownerId = UUID()
        let generatedAt = try XCTUnwrap(ISO8601DateFormatter.parseFlexible("2026-12-05T19:30:00.000Z"))
        let frames = PetAIInteractiveFrames(
            idleOpen: "/media/local-files/open.png",
            idleBlink: "/media/local-files/blink.png",
            pettingHappy: "/media/local-files/happy.png",
            eatingTreat: "/media/local-files/treat.png"
        )

        let pet = Pet(
            id: petId,
            ownerId: ownerId,
            nickname: "麻薯",
            species: .dog,
            breed: "柯基",
            aiHeroImageUrl: "/media/local-files/hero.jpg",
            aiInteractiveFrames: frames,
            aiInteractiveGeneratedAt: generatedAt
        )
        context.insert(pet)
        try context.save()

        var descriptor = FetchDescriptor<Pet>(predicate: #Predicate { $0.id == petId })
        descriptor.fetchLimit = 1
        let fetched = try XCTUnwrap(try context.fetch(descriptor).first)
        XCTAssertEqual(fetched.aiHeroImageUrl, "/media/local-files/hero.jpg")
        XCTAssertEqual(fetched.aiInteractiveFrames, frames)
        XCTAssertTrue(fetched.hasCompleteAIInteractiveFrames)
        XCTAssertEqual(fetched.aiInteractiveGeneratedAt, generatedAt)
    }

    @MainActor
    func testRemoteAPIRepositoryUpsertPetPersistsAndUpdatesInteractiveFields() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: UserAccount.self, Pet.self, Post.self, Comment.self, FollowRelation.self, LikeRelation.self,
            configurations: config
        )
        let context = container.mainContext
        let apiClient = APIClient(baseURL: URL(string: "http://127.0.0.1:3000/api/v1")!)
        let repo = RemoteAPIRepository(context: context, api: apiClient, session: nil)

        let petId = "11111111-2222-3333-4444-555555555555"
        let initialJSON = """
        {
          "id": "\(petId)",
          "ownerId": 7,
          "nickname": "豆包",
          "species": "dog"
        }
        """
        let initialDto = try decoder.decode(PetDto.self, from: Data(initialJSON.utf8))
        let inserted = repo.upsertPet(initialDto)
        XCTAssertNil(inserted.aiHeroImageUrl)
        XCTAssertFalse(inserted.hasCompleteAIInteractiveFrames)

        let updatedJSON = """
        {
          "id": "\(petId)",
          "ownerId": 7,
          "nickname": "豆包",
          "species": "dog",
          "aiHeroImageUrl": "/media/local-files/hero-v2.jpg",
          "aiInteractiveFrames": {
            "idleOpen": "/media/local-files/open-v2.png",
            "idleBlink": "/media/local-files/blink-v2.png",
            "pettingHappy": "/media/local-files/happy-v2.png",
            "eatingTreat": "/media/local-files/treat-v2.png"
          },
          "aiInteractiveGeneratedAt": "2026-12-05T20:00:00.000Z"
        }
        """
        let updatedDto = try decoder.decode(PetDto.self, from: Data(updatedJSON.utf8))
        let updated = repo.upsertPet(updatedDto)
        try context.save()

        XCTAssertEqual(updated.aiHeroImageUrl, "/media/local-files/hero-v2.jpg")
        XCTAssertTrue(updated.hasCompleteAIInteractiveFrames)
        XCTAssertEqual(updated.aiInteractiveFrames?.eatingTreat, "/media/local-files/treat-v2.png")
        XCTAssertEqual(
            updated.aiInteractiveGeneratedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-05T20:00:00.000Z")
        )
    }

    @MainActor
    func testRemoteAPIRepositoryGenerateAIInteractivePetUsesLowercaseUUIDLongTimeoutAndPersists() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: UserAccount.self, Pet.self, Post.self, Comment.self, FollowRelation.self, LikeRelation.self,
            configurations: config
        )
        let context = container.mainContext

        let petId = UUID()
        let pet = Pet(id: petId, ownerId: UUID(), nickname: "年糕", species: .cat, breed: "银渐层")
        context.insert(pet)
        try context.save()

        let stubConfig = URLSessionConfiguration.ephemeral
        stubConfig.protocolClasses = [InteractivePetStubURLProtocol.self]
        let stubSession = URLSession(configuration: stubConfig)

        let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!
        let apiClient = APIClient(
            baseURL: apiBase,
            urlSession: stubSession,
            longTimeoutSession: stubSession
        )
        apiClient.updateTokens(token: "test-jwt", refreshToken: "test-refresh")

        let repo = RemoteAPIRepository(context: context, api: apiClient, session: nil)

        let expectedPetIdLower = petId.uuidString.lowercased()
        let responseJSON = """
        {
          "petId": "\(expectedPetIdLower)",
          "aiHeroImageUrl": "/media/local-files/ai/hero-cat.jpg",
          "aiInteractiveFrames": {
            "idleOpen": "/media/local-files/ai/cat-open.png",
            "idleBlink": "/media/local-files/ai/cat-blink.png",
            "pettingHappy": "/media/local-files/ai/cat-happy.png",
            "eatingTreat": "/media/local-files/ai/cat-treat.png"
          },
          "generatedAt": "2026-12-05T19:30:00.000Z"
        }
        """

        InteractivePetStubURLProtocol.setHandler { request in
            let http = HTTPURLResponse(
                url: request.url!,
                statusCode: 201,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (http, Data(responseJSON.utf8))
        }

        let response = try await repo.generatePetAIInteractivePet(
            petId: petId,
            sourceImageBase64: "ZmFrZS1qcGVn",
            sourceImageMimeType: "image/jpeg",
            generateHero: true
        )

        let captured = try XCTUnwrap(InteractivePetStubURLProtocol.lastCaptured)
        XCTAssertEqual(captured.method, "POST")
        XCTAssertEqual(
            captured.url?.absoluteString,
            "http://127.0.0.1:3000/api/v1/pets/\(expectedPetIdLower)/ai-interactive-pet"
        )
        XCTAssertEqual(captured.timeoutInterval, 135)
        XCTAssertEqual(captured.authorizationHeader, "Bearer test-jwt")

        let bodyObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(captured.body)) as? [String: Any])
        XCTAssertEqual(bodyObject["sourceImageBase64"] as? String, "ZmFrZS1qcGVn")
        XCTAssertEqual(bodyObject["sourceImageMimeType"] as? String, "image/jpeg")
        XCTAssertEqual(bodyObject["generateHero"] as? Bool, true)

        XCTAssertEqual(response.aiHeroImageUrl, "/media/local-files/ai/hero-cat.jpg")

        let persisted = try XCTUnwrap(repo.fetchPet(id: petId))
        XCTAssertEqual(persisted.aiHeroImageUrl, "/media/local-files/ai/hero-cat.jpg")
        XCTAssertEqual(persisted.aiInteractiveFrames, response.aiInteractiveFrames)
        XCTAssertTrue(persisted.hasCompleteAIInteractiveFrames)
        XCTAssertEqual(
            persisted.aiInteractiveGeneratedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-05T19:30:00.000Z")
        )
    }

    // MARK: - Helpers

    private func makeSolidImage(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }
}

private final class InteractivePetStubURLProtocol: URLProtocol {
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
