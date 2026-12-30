import Foundation
import Nuke

/// Thread-safe bearer token holder shared between `@MainActor APIClient`
/// and Nuke's background `DataLoading` pipeline.
final class MediaAuthTokenStore: @unchecked Sendable {
    static let shared = MediaAuthTokenStore()

    private let lock = NSLock()
    private var token: String?

    init(token: String? = nil) {
        self.token = token
    }

    var currentToken: String? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    /// Updates the stored token and returns `true` if the value changed.
    @discardableResult
    func update(_ newToken: String?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let normalized = (newToken?.isEmpty == true) ? nil : newToken
        guard token != normalized else { return false }
        token = normalized
        return true
    }

    /// Convenience alias for `update(_:)` used during cold-start preload and token sync.
    @discardableResult
    func setToken(_ newToken: String?) -> Bool {
        update(newToken)
    }
}

/// Tracks the authenticated user boundary for media cache isolation.
/// Normal JWT refreshes for the same user never clear the image cache;
/// only explicit sign-out, account deletion, session expiration, or switching
/// to a different authenticated user triggers `invalidateAction`.
final class MediaCacheInvalidationPolicy: @unchecked Sendable {
    static let shared = MediaCacheInvalidationPolicy()

    private let lock = NSLock()
    private var lastAuthenticatedUserId: String?
    private let invalidateAction: @Sendable () -> Void

    init(
        initialUserId: String? = nil,
        invalidateAction: @escaping @Sendable () -> Void = {
            AuthorizedImagePipeline.invalidateCache()
            PetVideoCacheSessionClear.performClear()
        }
    ) {
        self.lastAuthenticatedUserId = Self.normalize(initialUserId)
        self.invalidateAction = invalidateAction
    }

    var currentUserId: String? {
        lock.lock()
        defer { lock.unlock() }
        return lastAuthenticatedUserId
    }

    /// Seeds the initial authenticated user ID (e.g. from Keychain at cold start)
    /// without triggering cache invalidation.
    func bootstrap(userId: String?) {
        lock.lock()
        lastAuthenticatedUserId = Self.normalize(userId)
        lock.unlock()
    }

    /// Records the active authenticated user after sign-in or session restore.
    /// Invalidates the image cache only if switching from a different user ID.
    @discardableResult
    func recordAuthenticatedUser(id userId: String) -> Bool {
        let normalized = Self.normalize(userId)
        let shouldInvalidate: Bool
        lock.lock()
        if let previous = lastAuthenticatedUserId, let normalized, previous != normalized {
            shouldInvalidate = true
        } else {
            shouldInvalidate = false
        }
        lastAuthenticatedUserId = normalized
        lock.unlock()

        if shouldInvalidate {
            invalidateAction()
        }
        return shouldInvalidate
    }

    /// Invoked on sign-out, account deletion, or session expiration.
    /// Resets the tracked user identity and invalidates cached session media.
    @discardableResult
    func handleSessionEnded() -> Bool {
        lock.lock()
        lastAuthenticatedUserId = nil
        lock.unlock()
        invalidateAction()
        return true
    }

    private static func normalize(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

extension PetVideoCacheSessionClear {
    static func performClear() {
        Task { await PetVideoAlphaCache.shared.clearCache() }
    }
}

/// Pure same-origin & protected-path policy for attaching Bearer tokens to media requests.
/// Strictly restricts token injection to backend-hosted `/media/post-files/` and `/media/local-files/`
/// endpoints so credentials are never leaked to external OSS, CDN, or third-party domains.
struct AuthorizedMediaRequestPolicy: Sendable {
    let apiBaseURL: URL

    init(apiBaseURL: URL = AppConfig.apiBaseURL) {
        self.apiBaseURL = apiBaseURL
    }

    func shouldAttachBearerToken(for url: URL) -> Bool {
        guard isSameOrigin(url, as: apiBaseURL) else {
            return false
        }
        let basePath = normalizedBasePath(apiBaseURL.path)
        let targetPath = url.path
        let protectedPrefixes = [
            "\(basePath)/media/post-files/",
            "\(basePath)/media/local-files/",
        ]
        return protectedPrefixes.contains { targetPath.hasPrefix($0) }
    }

    static func shouldAttachBearerToken(for url: URL, apiBaseURL: URL = AppConfig.apiBaseURL) -> Bool {
        AuthorizedMediaRequestPolicy(apiBaseURL: apiBaseURL).shouldAttachBearerToken(for: url)
    }

    /// OSS-specific signature query parameter names (lowercased) that unambiguously identify
    /// an Alibaba Cloud OSS signed URL even behind a custom domain.
    static let ossSpecificSignatureQueryNames: Set<String> = [
        "ossaccesskeyid",
        "x-oss-signature",
        "x-oss-credential",
        "x-oss-date",
        "x-oss-expires",
        "x-oss-additional-headers",
        "x-oss-signature-version",
        "x-oss-security-token",
        "x-oss-signature-nonce",
    ]

    /// Volatile query parameter names used by OSS V1/V2/V4 signed URLs (lowercased).
    static let volatileSignatureQueryNames: Set<String> = [
        "expires",
        "ossaccesskeyid",
        "signature",
        "security-token",
        "x-oss-signature",
        "x-oss-credential",
        "x-oss-date",
        "x-oss-expires",
        "x-oss-additional-headers",
        "x-oss-signature-version",
        "x-oss-security-token",
        "x-oss-signature-nonce",
    ]

    private static let nonThumbnailPathExtensions: Set<String> = [
        "mp4", "mov", "m4v", "webm", "avi", "mkv",
        "riv", "json", "txt", "pdf", "zip",
    ]

    func isProtectedPostFileURL(_ url: URL) -> Bool {
        guard isSameOrigin(url, as: apiBaseURL) else {
            return false
        }
        let basePath = normalizedBasePath(apiBaseURL.path)
        return url.path.hasPrefix("\(basePath)/media/post-files/")
    }

    func isProtectedLocalFileURL(_ url: URL) -> Bool {
        guard isSameOrigin(url, as: apiBaseURL) else {
            return false
        }
        let basePath = normalizedBasePath(apiBaseURL.path)
        return url.path.hasPrefix("\(basePath)/media/local-files/")
    }

    static func hasVolatileSignatureQuery(in queryItems: [URLQueryItem]?) -> Bool {
        guard let queryItems, !queryItems.isEmpty else { return false }
        return queryItems.contains { volatileSignatureQueryNames.contains($0.name.lowercased()) }
    }

    static func isPublicAlibabaOSSHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return host.hasSuffix(".aliyuncs.com")
    }

    /// Returns `true` only for confirmed Alibaba Cloud OSS signed URLs (either `.aliyuncs.com`
    /// carrying volatile signature params, or any host carrying unambiguous `OSSAccessKeyId` /
    /// `x-oss-*` signature params). Non-OSS third-party URLs with generic `signature`/`expires`
    /// query parameters return `false` so their cache keys are never stripped.
    static func isSignedAlibabaOSSURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              !queryItems.isEmpty else {
            return false
        }
        let loweredNames = Set(queryItems.map { $0.name.lowercased() })
        if !loweredNames.isDisjoint(with: ossSpecificSignatureQueryNames) {
            return true
        }
        if isPublicAlibabaOSSHost(components.host),
           !loweredNames.isDisjoint(with: volatileSignatureQueryNames) {
            return true
        }
        return false
    }

    /// Rewrites:
    /// 1. Same-origin `/media/post-files/` and `/media/local-files/` image URLs to request `?variant=thumb`;
    /// 2. Unsigned public Alibaba Cloud OSS (`.aliyuncs.com`) image URLs (without existing `x-oss-process`)
    ///    to append `x-oss-process=image/auto-orient,1/resize,w_<maxWidth>,m_lfit/format,webp/quality,q_80`.
    /// Signed OSS URLs, videos/non-image assets, mismatched origins, and non-media endpoints are never modified.
    func thumbnailURL(for url: URL, maxWidth: Int = 720) -> URL {
        let ext = url.pathExtension.lowercased()
        guard !Self.nonThumbnailPathExtensions.contains(ext) else {
            return url
        }

        if isProtectedPostFileURL(url) || isProtectedLocalFileURL(url) {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                return url
            }
            var queryItems = components.queryItems ?? []
            if let existingIndex = queryItems.firstIndex(where: { $0.name == "variant" }) {
                if queryItems[existingIndex].value == "thumb",
                   queryItems.filter({ $0.name == "variant" }).count == 1 {
                    return url
                }
                queryItems.removeAll { $0.name == "variant" }
                queryItems.insert(URLQueryItem(name: "variant", value: "thumb"), at: existingIndex)
            } else {
                queryItems.append(URLQueryItem(name: "variant", value: "thumb"))
            }
            components.queryItems = queryItems
            return components.url ?? url
        }

        // Public unsigned OSS direct image URL -> append WebP resize process parameter.
        guard Self.isPublicAlibabaOSSHost(url.host),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        let existingItems = components.queryItems ?? []
        // Never mutate signed URLs (would invalidate the OSS signature) or existing x-oss-process transforms.
        if Self.hasVolatileSignatureQuery(in: existingItems) {
            return url
        }
        if existingItems.contains(where: { $0.name.lowercased() == "x-oss-process" }) {
            return url
        }

        let clampedWidth = max(64, min(maxWidth, 4096))
        var queryItems = existingItems
        queryItems.append(
            URLQueryItem(
                name: "x-oss-process",
                value: "image/auto-orient,1/resize,w_\(clampedWidth),m_lfit/format,webp/quality,q_80"
            )
        )
        components.queryItems = queryItems
        return components.url ?? url
    }

    static func thumbnailURL(
        for url: URL,
        maxWidth: Int = 720,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> URL {
        AuthorizedMediaRequestPolicy(apiBaseURL: apiBaseURL).thumbnailURL(for: url, maxWidth: maxWidth)
    }

    func authorizedRequest(from request: URLRequest, token: String?) -> URLRequest {
        guard let url = request.url, shouldAttachBearerToken(for: url) else {
            return request
        }
        var copy = request
        copy.cachePolicy = .reloadIgnoringLocalCacheData
        if let token, !token.isEmpty {
            copy.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else {
            copy.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        return copy
    }

    /// Sanitizes an HTTP redirect request: forcibly strips `Authorization` whenever the
    /// redirect target is not a same-origin protected endpoint (e.g. 302 from backend to OSS),
    /// and attaches/refreshes the Bearer token only if the target remains same-origin protected.
    func sanitizedRedirectRequest(from newRequest: URLRequest, token: String?) -> URLRequest {
        var copy = newRequest
        guard let url = newRequest.url, shouldAttachBearerToken(for: url) else {
            copy.setValue(nil, forHTTPHeaderField: "Authorization")
            return copy
        }
        copy.cachePolicy = .reloadIgnoringLocalCacheData
        if let token, !token.isEmpty {
            copy.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else {
            copy.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        return copy
    }

    private func isSameOrigin(_ lhs: URL, as rhs: URL) -> Bool {
        guard let lhsScheme = lhs.scheme?.lowercased(),
              let rhsScheme = rhs.scheme?.lowercased(),
              lhsScheme == rhsScheme,
              let lhsHost = lhs.host?.lowercased(),
              let rhsHost = rhs.host?.lowercased(),
              !lhsHost.isEmpty,
              lhsHost == rhsHost else {
            return false
        }
        let lhsPort = lhs.port ?? Self.defaultPort(for: lhsScheme)
        let rhsPort = rhs.port ?? Self.defaultPort(for: rhsScheme)
        return lhsPort == rhsPort
    }

    private func normalizedBasePath(_ path: String) -> String {
        var trimmed = path
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    private static func defaultPort(for scheme: String) -> Int? {
        switch scheme {
        case "http": return 80
        case "https": return 443
        default: return nil
        }
    }
}

/// `URLSessionDataDelegate` & `URLSessionTaskDelegate` that enforces cross-origin
/// `Authorization` header stripping on HTTP 3xx redirects and dispatches task callbacks
/// to registered `AuthorizedURLSessionDataLoader` handlers.
final class AuthorizedMediaRedirectDelegate: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    struct TaskHandler: @unchecked Sendable {
        let didReceiveData: @Sendable (Data, URLResponse) -> Void
        let completion: @Sendable (Error?) -> Void
    }

    private let policy: AuthorizedMediaRequestPolicy
    private let tokenStore: MediaAuthTokenStore
    private let validate: @Sendable (URLResponse) -> Error?
    private let lock = NSLock()
    private var handlers: [Int: TaskHandler] = [:]

    init(
        policy: AuthorizedMediaRequestPolicy,
        tokenStore: MediaAuthTokenStore,
        validate: @escaping @Sendable (URLResponse) -> Error? = DataLoader.validate
    ) {
        self.policy = policy
        self.tokenStore = tokenStore
        self.validate = validate
    }

    func register(handler: TaskHandler, for task: URLSessionTask) {
        lock.lock()
        handlers[task.taskIdentifier] = handler
        lock.unlock()
    }

    private func handler(for task: URLSessionTask) -> TaskHandler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[task.taskIdentifier]
    }

    private func removeHandler(for task: URLSessionTask) -> TaskHandler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers.removeValue(forKey: task.taskIdentifier)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let sanitized = policy.sanitizedRedirectRequest(from: request, token: tokenStore.currentToken)
        completionHandler(sanitized)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard handler(for: dataTask) != nil else {
            completionHandler(.cancel)
            return
        }
        if let error = validate(response) {
            if let removed = removeHandler(for: dataTask) {
                removed.completion(error)
            }
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let handler = handler(for: dataTask), let response = dataTask.response else {
            return
        }
        handler.didReceiveData(data, response)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let handler = removeHandler(for: task) else {
            return
        }
        handler.completion(error)
    }
}

/// Lightweight Nuke `DataLoading` backed by an ephemeral `URLSession` with
/// `AuthorizedMediaRedirectDelegate`, ensuring `willPerformHTTPRedirection` is always
/// invoked on real 302 redirects so `Authorization` headers are never leaked cross-origin.
final class AuthorizedURLSessionDataLoader: DataLoading, @unchecked Sendable {
    private let session: URLSession
    private let redirectDelegate: AuthorizedMediaRedirectDelegate

    init(
        policy: AuthorizedMediaRequestPolicy,
        tokenStore: MediaAuthTokenStore,
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        let delegate = AuthorizedMediaRedirectDelegate(policy: policy, tokenStore: tokenStore)
        self.redirectDelegate = delegate
        let configured = AuthorizedMediaLoaderTimeout.apply(to: configuration)
        self.session = URLSession(configuration: configured, delegate: delegate, delegateQueue: nil)
        self.session.sessionDescription = "Mettage Authorized Media URLSession"
    }

    deinit {
        session.invalidateAndCancel()
    }

    func loadData(
        with request: URLRequest,
        didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
        completion: @escaping @Sendable (Error?) -> Void
    ) -> any Cancellable {
        let task = session.dataTask(with: request)
        redirectDelegate.register(
            handler: .init(didReceiveData: didReceiveData, completion: completion),
            for: task
        )
        task.resume()
        return TaskCancellable(task: task)
    }

    private final class TaskCancellable: Cancellable, @unchecked Sendable {
        private let task: URLSessionDataTask

        init(task: URLSessionDataTask) {
            self.task = task
        }

        func cancel() {
            task.cancel()
        }
    }
}

/// Nuke `DataLoading` wrapper that injects the active Bearer token for same-origin
/// protected post-media endpoints while passing all other URLs through untouched.
final class AuthorizedMediaDataLoader: DataLoading, @unchecked Sendable {
    private let underlying: any DataLoading
    private let policy: AuthorizedMediaRequestPolicy
    private let tokenStore: MediaAuthTokenStore

    init(
        apiBaseURL: URL = AppConfig.apiBaseURL,
        tokenStore: MediaAuthTokenStore,
        underlying: (any DataLoading)? = nil
    ) {
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: apiBaseURL)
        self.policy = policy
        self.tokenStore = tokenStore
        self.underlying = underlying ?? AuthorizedURLSessionDataLoader(
            policy: policy,
            tokenStore: tokenStore
        )
    }

    func loadData(
        with request: URLRequest,
        didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
        completion: @escaping @Sendable (Error?) -> Void
    ) -> any Cancellable {
        let finalRequest = policy.authorizedRequest(from: request, token: tokenStore.currentToken)
        return underlying.loadData(
            with: finalRequest,
            didReceiveData: didReceiveData,
            completion: completion
        )
    }
}

/// Nuke `ImagePipelineDelegate` that strips volatile OSS signature query parameters
/// when deriving memory and disk cache keys, while preserving scheme, host, path,
/// sorted stable business query parameters (`variant`, `x-oss-process`, etc.),
/// scale, `ThumbnailOptions`, and `ImageProcessors` so re-signed URLs achieve 100%
/// cache hits without colliding across thumbnail sizes or processors.
final class AuthorizedImagePipelineDelegate: ImagePipelineDelegate, Sendable {
    /// Returns a normalized URL cache key string with volatile OSS signature parameters stripped,
    /// or `nil` when the URL is not a confirmed Alibaba Cloud OSS signed URL (letting Nuke use its default key).
    static func normalizedCacheKeyURLString(for url: URL) -> String? {
        guard AuthorizedMediaRequestPolicy.isSignedAlibabaOSSURL(url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        if let scheme = components.scheme?.lowercased() {
            components.scheme = scheme
            if (scheme == "http" && components.port == 80) ||
               (scheme == "https" && components.port == 443) {
                components.port = nil
            }
        }
        if let host = components.host?.lowercased() {
            components.host = host
        }

        let stableItems = (components.queryItems ?? [])
            .filter { !AuthorizedMediaRequestPolicy.volatileSignatureQueryNames.contains($0.name.lowercased()) }
            .sorted { lhs, rhs in
                if lhs.name != rhs.name {
                    return lhs.name < rhs.name
                }
                return (lhs.value ?? "") < (rhs.value ?? "")
            }

        components.queryItems = stableItems.isEmpty ? nil : stableItems
        components.fragment = nil
        return components.url?.absoluteString ?? components.string
    }

    func cacheKey(for request: ImageRequest, pipeline: ImagePipeline) -> String? {
        guard let url = request.url,
              let normalizedBase = Self.normalizedCacheKeyURLString(for: url) else {
            return nil
        }

        var key = normalizedBase
        if let scale = (request.userInfo[.scaleKey] as? NSNumber)?.floatValue {
            key += "|scale:\(scale)"
        }
        if let thumbnail = request.userInfo[.thumbnailKey] as? ImageRequest.ThumbnailOptions {
            key += "|thumb:\(String(describing: thumbnail))"
        }
        if !request.processors.isEmpty {
            key += "|proc:\(ImageProcessors.Composition(request.processors).identifier)"
        }
        return key
    }
}

/// Configures `ImagePipeline.shared` with authenticated media loading, 250MB disk caching,
/// background `preparingForDisplay()` decompression, and signature-stripped cache keys.
enum AuthorizedImagePipeline {
    static let defaultDiskCacheName = "com.mettage.nuke.datacache"
    static let defaultDiskCacheSizeLimit = 250 * 1024 * 1024 // 250 MB

    static func makePipeline(
        apiBaseURL: URL = AppConfig.apiBaseURL,
        tokenStore: MediaAuthTokenStore,
        diskCacheName: String = defaultDiskCacheName,
        diskCacheSizeLimit: Int = defaultDiskCacheSizeLimit
    ) -> ImagePipeline {
        var configuration = ImagePipeline.Configuration()
        configuration.dataLoader = AuthorizedMediaDataLoader(
            apiBaseURL: apiBaseURL,
            tokenStore: tokenStore
        )
        if let dataCache = try? DataCache(name: diskCacheName) {
            dataCache.sizeLimit = diskCacheSizeLimit
            configuration.dataCache = dataCache
        }
        configuration.dataCachePolicy = .storeAll
        configuration.isUsingPrepareForDisplay = true
        configuration.imageDecodingQueue.maxConcurrentOperationCount = 3

        return ImagePipeline(
            configuration: configuration,
            delegate: AuthorizedImagePipelineDelegate()
        )
    }

    static func installShared(
        apiBaseURL: URL = AppConfig.apiBaseURL,
        tokenStore: MediaAuthTokenStore
    ) {
        ImagePipeline.shared = makePipeline(
            apiBaseURL: apiBaseURL,
            tokenStore: tokenStore
        )
    }

    static func invalidateCache() {
        ImagePipeline.shared.cache.removeAll()
        URLCache.shared.removeAllCachedResponses()
    }
}

enum AuthorizedMediaDownloaderError: Error, LocalizedError, Equatable {
    case invalidHTTPStatus(Int)
    case emptyDownload

    var errorDescription: String? {
        switch self {
        case .invalidHTTPStatus(let status):
            return "Media download failed with HTTP status \(status)."
        case .emptyDownload:
            return "Downloaded media file is empty."
        }
    }
}

/// Downloads protected or external media (such as 3D cartoon interactive MP4 clips)
/// to a dedicated temporary `.mp4` file while enforcing the same-origin Bearer token
/// policy and stripping `Authorization` headers across cross-origin redirects.
enum AuthorizedMediaDownloader {
    private static let sharedDownloadSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 90
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = true
        let session = URLSession(configuration: configuration)
        session.sessionDescription = "Mettage Authorized Media Download URLSession"
        return session
    }()

    private final class DownloadRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let policy: AuthorizedMediaRequestPolicy
        private let tokenStore: MediaAuthTokenStore

        init(policy: AuthorizedMediaRequestPolicy, tokenStore: MediaAuthTokenStore) {
            self.policy = policy
            self.tokenStore = tokenStore
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            let sanitized = policy.sanitizedRedirectRequest(from: request, token: tokenStore.currentToken)
            completionHandler(sanitized)
        }
    }

    static func downloadToTemporaryFile(
        from url: URL,
        tokenStore: MediaAuthTokenStore = .shared,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) async throws -> URL {
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: apiBaseURL)
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request = policy.authorizedRequest(from: request, token: tokenStore.currentToken)

        let redirectDelegate = DownloadRedirectDelegate(policy: policy, tokenStore: tokenStore)
        let (tempLocation, response) = try await sharedDownloadSession.download(
            for: request,
            delegate: redirectDelegate
        )
        guard let http = response as? HTTPURLResponse else {
            try? FileManager.default.removeItem(at: tempLocation)
            throw AuthorizedMediaDownloaderError.invalidHTTPStatus(-1)
        }
        guard (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: tempLocation)
            throw AuthorizedMediaDownloaderError.invalidHTTPStatus(http.statusCode)
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: tempLocation.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize > 0 else {
            try? FileManager.default.removeItem(at: tempLocation)
            throw AuthorizedMediaDownloaderError.emptyDownload
        }

        let fileManager = FileManager.default
        let destinationDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("MettageMediaDownloads", isDirectory: true)
        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        let destinationURL = destinationDirectory
            .appendingPathComponent(UUID().uuidString.lowercased())
            .appendingPathExtension("mp4")

        if fileManager.fileExists(atPath: destinationURL.path) {
            try? fileManager.removeItem(at: destinationURL)
        }
        do {
            try fileManager.moveItem(at: tempLocation, to: destinationURL)
        } catch {
            try fileManager.copyItem(at: tempLocation, to: destinationURL)
            try? fileManager.removeItem(at: tempLocation)
        }

        return destinationURL
    }
}
