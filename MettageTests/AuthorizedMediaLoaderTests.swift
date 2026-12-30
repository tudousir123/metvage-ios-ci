import XCTest
import Nuke
@testable import Mettage

final class AuthorizedMediaLoaderTests: XCTestCase {
    private let apiBase = URL(string: "http://127.0.0.1:3000/api/v1")!

    func testPolicyAttachesBearerForSameOriginPostAndLocalFiles() {
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: apiBase)

        let postFileURL = URL(string: "http://127.0.0.1:3000/api/v1/media/post-files/post-media/2026/12/sample.jpg")!
        let localFileURL = URL(string: "http://127.0.0.1:3000/api/v1/media/local-files/avatars/pet.jpg")!

        XCTAssertTrue(policy.shouldAttachBearerToken(for: postFileURL))
        XCTAssertTrue(policy.shouldAttachBearerToken(for: localFileURL))

        let postReq = policy.authorizedRequest(from: URLRequest(url: postFileURL), token: "jwt-abc")
        XCTAssertEqual(postReq.value(forHTTPHeaderField: "Authorization"), "Bearer jwt-abc")
        XCTAssertEqual(postReq.cachePolicy, .reloadIgnoringLocalCacheData)

        let strippedReq = policy.authorizedRequest(from: postReq, token: nil)
        XCTAssertNil(strippedReq.value(forHTTPHeaderField: "Authorization"))
    }

    func testPolicyNeverLeaksBearerToExternalOrMismatchedOrigins() {
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: apiBase)

        let blockedURLs = [
            URL(string: "https://sample-media-dev.oss-cn-hangzhou.aliyuncs.com/avatars/cat.jpg")!,
            URL(string: "https://evil.example.com/api/v1/media/post-files/leak.jpg")!,
            URL(string: "http://127.0.0.1:3001/api/v1/media/post-files/wrong-port.jpg")!,
            URL(string: "https://127.0.0.1:3000/api/v1/media/post-files/wrong-scheme.jpg")!,
            URL(string: "http://127.0.0.1:3000/api/v1/feed/recommended")!,
        ]

        for url in blockedURLs {
            XCTAssertFalse(policy.shouldAttachBearerToken(for: url), "Should not attach token to \(url)")
            let req = policy.authorizedRequest(from: URLRequest(url: url), token: "secret-jwt")
            XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"), "Leaked token to \(url)")
        }
    }

    func testTokenStoreTracksChangesAndClears() {
        let store = MediaAuthTokenStore()
        XCTAssertNil(store.currentToken)
        XCTAssertFalse(store.update(nil))
        XCTAssertFalse(store.update(""))
        XCTAssertTrue(store.update("token-1"))
        XCTAssertEqual(store.currentToken, "token-1")
        XCTAssertFalse(store.update("token-1"))
        XCTAssertTrue(store.update("token-2"))
        XCTAssertEqual(store.currentToken, "token-2")
        XCTAssertTrue(store.update(nil))
        XCTAssertNil(store.currentToken)
    }

    func testAuthorizedMediaDataLoaderInjectsAndRemovesHeader() {
        final class RecordingDataLoader: DataLoading, @unchecked Sendable {
            private let lock = NSLock()
            private var requests: [URLRequest] = []

            var capturedRequests: [URLRequest] {
                lock.lock()
                defer { lock.unlock() }
                return requests
            }

            func loadData(
                with request: URLRequest,
                didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
                completion: @escaping @Sendable (Error?) -> Void
            ) -> any Cancellable {
                lock.lock()
                requests.append(request)
                lock.unlock()
                completion(nil)
                return DummyCancellable()
            }
        }

        final class DummyCancellable: Cancellable {
            func cancel() {}
        }

        let recorder = RecordingDataLoader()
        let store = MediaAuthTokenStore(token: "user-a-token")
        let loader = AuthorizedMediaDataLoader(apiBaseURL: apiBase, tokenStore: store, underlying: recorder)

        let privateURL = URL(string: "http://127.0.0.1:3000/api/v1/media/post-files/post-media/1.jpg")!
        let externalURL = URL(string: "https://cdn.example.com/public.jpg")!

        _ = loader.loadData(with: URLRequest(url: privateURL), didReceiveData: { _, _ in }, completion: { _ in })
        _ = loader.loadData(with: URLRequest(url: externalURL), didReceiveData: { _, _ in }, completion: { _ in })
        store.update(nil)
        _ = loader.loadData(with: URLRequest(url: privateURL), didReceiveData: { _, _ in }, completion: { _ in })

        let captured = recorder.capturedRequests
        XCTAssertEqual(captured.count, 3)
        XCTAssertEqual(captured[0].value(forHTTPHeaderField: "Authorization"), "Bearer user-a-token")
        XCTAssertNil(captured[1].value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(captured[2].value(forHTTPHeaderField: "Authorization"))
    }

    func testPolicyAttachesBearerForHongKongCloudSameOriginAndBlocksExternalDomains() {
        let hkCloudBase = URL(string: "http://198.51.100.10/api/v1")!
        XCTAssertEqual(AppConfig.defaultCloudAPIBaseURL, hkCloudBase)
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: hkCloudBase)

        let allowedURLs = [
            URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/2026/12/private.jpg")!,
            URL(string: "http://198.51.100.10:80/api/v1/media/post-files/post-media/2026/12/private-explicit-port.jpg")!,
            URL(string: "http://198.51.100.10/api/v1/media/local-files/avatars/pet.jpg")!,
        ]
        for url in allowedURLs {
            XCTAssertTrue(policy.shouldAttachBearerToken(for: url), "Expected Bearer injection for \(url)")
            let req = policy.authorizedRequest(from: URLRequest(url: url), token: "hk-jwt-token")
            XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer hk-jwt-token")
            XCTAssertEqual(req.cachePolicy, .reloadIgnoringLocalCacheData)
        }

        let blockedURLs = [
            URL(string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/avatars/cat.jpg")!,
            URL(string: "https://sample-private.oss-cn-hangzhou.aliyuncs.com/post-media/private.jpg")!,
            URL(string: "https://198.51.100.10/api/v1/media/post-files/wrong-scheme.jpg")!,
            URL(string: "http://198.51.100.10:3000/api/v1/media/post-files/wrong-port.jpg")!,
            URL(string: "http://127.0.0.1:3000/api/v1/media/post-files/local-mismatch.jpg")!,
            URL(string: "https://evil.example.com/api/v1/media/post-files/leak.jpg")!,
            URL(string: "http://198.51.100.10/api/v1/map/spots")!,
        ]
        for url in blockedURLs {
            XCTAssertFalse(policy.shouldAttachBearerToken(for: url), "Must not attach token to \(url)")
            let req = policy.authorizedRequest(from: URLRequest(url: url), token: "hk-jwt-token")
            XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"), "Leaked token to \(url)")
        }
    }

    func testCrossOriginRedirectForciblyStripsAuthorizationViaPolicyAndDelegate() {
        let hkCloudBase = URL(string: "http://198.51.100.10/api/v1")!
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: hkCloudBase)
        let store = MediaAuthTokenStore(token: "hk-secret-jwt")

        let sourceURL = URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/2026/12/private.jpg?variant=thumb")!
        let ossTargetURL = URL(string: "https://sample-private.oss-cn-hangzhou.aliyuncs.com/post-media/2026/12/private.jpg?x-oss-process=image/resize,w_720&Expires=1799999999&Signature=abc")!

        var redirectRequest = URLRequest(url: ossTargetURL)
        redirectRequest.setValue("Bearer hk-secret-jwt", forHTTPHeaderField: "Authorization")
        redirectRequest.setValue("image/*", forHTTPHeaderField: "Accept")

        // 1. Direct policy verification
        let policySanitized = policy.sanitizedRedirectRequest(from: redirectRequest, token: store.currentToken)
        XCTAssertEqual(policySanitized.url, ossTargetURL)
        XCTAssertNil(policySanitized.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(policySanitized.value(forHTTPHeaderField: "Accept"), "image/*")

        // 2. Direct URLSessionTaskDelegate.willPerformHTTPRedirection invocation
        let delegate = AuthorizedMediaRedirectDelegate(policy: policy, tokenStore: store)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: sourceURL)
        let redirectResponse = HTTPURLResponse(
            url: sourceURL,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": ossTargetURL.absoluteString]
        )!

        var resolvedRequest: URLRequest?
        let exp = expectation(description: "willPerformHTTPRedirection completion")
        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: redirectResponse,
            newRequest: redirectRequest
        ) { nextRequest in
            resolvedRequest = nextRequest
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(resolvedRequest?.url, ossTargetURL)
        XCTAssertNil(resolvedRequest?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(resolvedRequest?.value(forHTTPHeaderField: "Accept"), "image/*")
    }

    func testSameOriginRedirectPreservesAuthorizationAndStripsWhenLoggedOutOrUnprotected() {
        let hkCloudBase = URL(string: "http://198.51.100.10/api/v1")!
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: hkCloudBase)
        let store = MediaAuthTokenStore(token: "hk-secret-jwt")
        let delegate = AuthorizedMediaRedirectDelegate(policy: policy, tokenStore: store)

        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        let sourceURL = URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/old.jpg")!
        let sameOriginProtectedURL = URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/new.jpg?variant=thumb")!
        let sameOriginUnprotectedURL = URL(string: "http://198.51.100.10/api/v1/feed/recommended")!

        let task = session.dataTask(with: sourceURL)
        let redirectResponse = HTTPURLResponse(
            url: sourceURL,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": sameOriginProtectedURL.absoluteString]
        )!

        // Same-origin protected target attaches Bearer token
        var sameOriginRequest = URLRequest(url: sameOriginProtectedURL)
        var resolvedProtected: URLRequest?
        let protectedExp = expectation(description: "same-origin protected redirect")
        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: redirectResponse,
            newRequest: sameOriginRequest
        ) { nextRequest in
            resolvedProtected = nextRequest
            protectedExp.fulfill()
        }
        wait(for: [protectedExp], timeout: 1.0)
        XCTAssertEqual(resolvedProtected?.value(forHTTPHeaderField: "Authorization"), "Bearer hk-secret-jwt")
        XCTAssertEqual(resolvedProtected?.cachePolicy, .reloadIgnoringLocalCacheData)

        // Logged out strips even on same-origin protected target
        store.update(nil)
        sameOriginRequest.setValue("Bearer stale-jwt", forHTTPHeaderField: "Authorization")
        var resolvedLoggedOut: URLRequest?
        let loggedOutExp = expectation(description: "same-origin logged-out redirect")
        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: redirectResponse,
            newRequest: sameOriginRequest
        ) { nextRequest in
            resolvedLoggedOut = nextRequest
            loggedOutExp.fulfill()
        }
        wait(for: [loggedOutExp], timeout: 1.0)
        XCTAssertNil(resolvedLoggedOut?.value(forHTTPHeaderField: "Authorization"))

        // Same-origin non-protected path strips Authorization even when logged in
        store.update("hk-secret-jwt")
        var unprotectedRequest = URLRequest(url: sameOriginUnprotectedURL)
        unprotectedRequest.setValue("Bearer hk-secret-jwt", forHTTPHeaderField: "Authorization")
        let sanitizedUnprotected = policy.sanitizedRedirectRequest(from: unprotectedRequest, token: store.currentToken)
        XCTAssertNil(sanitizedUnprotected.value(forHTTPHeaderField: "Authorization"))
    }

    func testThumbnailURLHelperRewritesOnlySameOriginPostFiles() {
        let hkCloudBase = URL(string: "http://198.51.100.10/api/v1")!
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: hkCloudBase)

        let postFileURL = URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/2026/12/sample.jpg")!
        let thumbURL = policy.thumbnailURL(for: postFileURL)
        XCTAssertEqual(
            thumbURL.absoluteString,
            "http://198.51.100.10/api/v1/media/post-files/post-media/2026/12/sample.jpg?variant=thumb"
        )
        // Static convenience matches instance method
        XCTAssertEqual(
            AuthorizedMediaRequestPolicy.thumbnailURL(for: postFileURL, apiBaseURL: hkCloudBase),
            thumbURL
        )

        // Idempotent when variant=thumb is already set
        XCTAssertEqual(policy.thumbnailURL(for: thumbURL), thumbURL)

        // Preserves existing query params when appending
        let withExtraQuery = URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/sample.jpg?foo=bar")!
        let withExtraThumb = policy.thumbnailURL(for: withExtraQuery)
        let extraItems = URLComponents(url: withExtraThumb, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(extraItems, [
            URLQueryItem(name: "foo", value: "bar"),
            URLQueryItem(name: "variant", value: "thumb"),
        ])

        // Replaces existing non-thumb variant while preserving other query params
        let withFullVariant = URL(string: "http://198.51.100.10/api/v1/media/post-files/post-media/sample.jpg?foo=bar&variant=full&baz=1")!
        let replacedThumb = policy.thumbnailURL(for: withFullVariant)
        let replacedItems = URLComponents(url: replacedThumb, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(replacedItems, [
            URLQueryItem(name: "foo", value: "bar"),
            URLQueryItem(name: "variant", value: "thumb"),
            URLQueryItem(name: "baz", value: "1"),
        ])

        // Same-origin /media/local-files/ image URLs also receive variant=thumb
        let localFileURL = URL(string: "http://198.51.100.10/api/v1/media/local-files/avatars/pet.jpg")!
        XCTAssertEqual(
            policy.thumbnailURL(for: localFileURL).absoluteString,
            "http://198.51.100.10/api/v1/media/local-files/avatars/pet.jpg?variant=thumb"
        )

        // Unsigned public OSS image URL receives x-oss-process WebP resize
        let publicOSSURL = URL(string: "https://sample-private.oss-cn-hangzhou.aliyuncs.com/post-media/sample.jpg")!
        XCTAssertEqual(
            policy.thumbnailURL(for: publicOSSURL, maxWidth: 480).absoluteString,
            "https://sample-private.oss-cn-hangzhou.aliyuncs.com/post-media/sample.jpg?x-oss-process=image/auto-orient,1/resize,w_480,m_lfit/format,webp/quality,q_80"
        )

        // Signed OSS URLs, videos, mismatched origins, non-OSS external CDNs, and non-media endpoints stay untouched
        let untouchedURLs = [
            URL(string: "https://sample-private.oss-cn-hangzhou.aliyuncs.com/post-media/sample.jpg?Expires=1799999999&OSSAccessKeyId=DUMMYKEY&Signature=abc")!,
            URL(string: "https://sample-private.oss-cn-hangzhou.aliyuncs.com/post-media/sample.jpg?x-oss-signature=xyz&x-oss-date=20261207T000000Z")!,
            URL(string: "https://sample-private.oss-cn-hangzhou.aliyuncs.com/videos/clip.mp4")!,
            URL(string: "http://198.51.100.10/api/v1/media/local-files/ai-interactive-pet/idle.mp4")!,
            URL(string: "https://cdn.example.com/api/v1/media/post-files/sample.jpg")!,
            URL(string: "https://198.51.100.10/api/v1/media/post-files/wrong-scheme.jpg")!,
            URL(string: "http://198.51.100.10:3000/api/v1/media/post-files/wrong-port.jpg")!,
            URL(string: "http://198.51.100.10/api/v1/feed/recommended")!,
        ]
        for url in untouchedURLs {
            XCTAssertEqual(policy.thumbnailURL(for: url), url, "Must not rewrite \(url)")
        }
    }

    func testRemoteIDMapperRoundTripsServerUserIds() {
        for id in [1, 2, 42, 999_999] {
            let uuid = RemoteIDMapper.userUUID(from: id)
            XCTAssertEqual(RemoteIDMapper.userUUID(from: id), uuid)
            XCTAssertEqual(RemoteIDMapper.serverUserId(from: uuid), id)
        }
        XCTAssertNil(RemoteIDMapper.serverUserId(from: UUID()))
    }
}
