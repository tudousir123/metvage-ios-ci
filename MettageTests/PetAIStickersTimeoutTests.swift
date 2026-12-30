import Foundation
import SwiftData
import XCTest
@testable import Mettage

@MainActor
final class PetAIStickersTimeoutTests: XCTestCase {
    override func tearDown() {
        StickerTimeoutStubURLProtocol.reset()
        super.tearDown()
    }

    func testGeneratePetAIStickersUsesLongTimeoutAuthLowercaseIdAndDoesNotRetry() async throws {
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
        stubConfig.protocolClasses = [StickerTimeoutStubURLProtocol.self]
        let stubSession = URLSession(configuration: stubConfig)
        defer { stubSession.invalidateAndCancel() }

        let apiClient = APIClient(
            baseURL: URL(string: "http://127.0.0.1:3000/api/v1")!,
            urlSession: stubSession,
            longTimeoutSession: stubSession
        )
        apiClient.updateTokens(token: "sticker-jwt", refreshToken: "sticker-refresh")

        let repo = RemoteAPIRepository(context: context, api: apiClient, session: nil)
        let expectedPetIdLower = petId.uuidString.lowercased()
        let responseJSON = """
        {
          "petId": "\(expectedPetIdLower)",
          "style": "cream_journal",
          "stickers": {
            "happy": "/media/stickers/happy.png",
            "sleepy": "/media/stickers/sleepy.png",
            "hungry": "/media/stickers/hungry.png",
            "playful": "/media/stickers/playful.png"
          },
          "generatedAt": "2026-12-26T16:00:00.000Z"
        }
        """

        StickerTimeoutStubURLProtocol.setHandler { request in
            let http = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (http, Data(responseJSON.utf8))
        }

        let response = try await repo.generatePetAIStickers(
            petId: petId,
            sourceImageUrl: "https://example.test/pet.jpg",
            style: "cream_journal"
        )

        XCTAssertEqual(StickerTimeoutStubURLProtocol.requestCount, 1)
        let captured = try XCTUnwrap(StickerTimeoutStubURLProtocol.lastCaptured)
        XCTAssertEqual(captured.method, "POST")
        XCTAssertEqual(
            captured.url?.absoluteString,
            "http://127.0.0.1:3000/api/v1/pets/\(expectedPetIdLower)/ai-stickers"
        )
        XCTAssertEqual(captured.timeoutInterval, 135)
        XCTAssertEqual(captured.authorizationHeader, "Bearer sticker-jwt")

        let bodyObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(captured.body)) as? [String: Any])
        XCTAssertEqual(bodyObject["sourceImageUrl"] as? String, "https://example.test/pet.jpg")
        XCTAssertEqual(bodyObject["style"] as? String, "cream_journal")

        XCTAssertEqual(response.style, "cream_journal")
        XCTAssertEqual(response.stickers.happy, "/media/stickers/happy.png")

        let persisted = try XCTUnwrap(repo.fetchPet(id: petId))
        XCTAssertEqual(persisted.aiMoodStickers, response.stickers)
        XCTAssertEqual(persisted.aiAvatarStyle, "cream_journal")
        XCTAssertEqual(
            persisted.aiGeneratedAt,
            ISO8601DateFormatter.parseFlexible("2026-12-26T16:00:00.000Z")
        )
    }
}

private final class StickerTimeoutStubURLProtocol: URLProtocol {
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
    private static var count = 0

    static var lastCaptured: CapturedRequest? {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    static func setHandler(_ block: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handler = block
        captured = nil
        count = 0
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        captured = nil
        count = 0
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
        Self.count += 1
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
