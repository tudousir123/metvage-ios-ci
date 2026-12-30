import XCTest
import UIKit
import ImageIO
import Nuke
@testable import Mettage

final class ImagePipelinePerformanceTests: XCTestCase {
    private let hkCloudBase = URL(string: "http://198.51.100.10/api/v1")!

    // MARK: - 1. Pipeline Configuration (250MB DataCache, prepareForDisplay, decoding concurrency)

    func testAuthorizedImagePipelineEnables250MBDiskCacheAndPerformanceOptions() {
        let tokenStore = MediaAuthTokenStore(token: "test-jwt")
        let cacheName = "com.mettage.nuke.test.\(UUID().uuidString)"
        let pipeline = AuthorizedImagePipeline.makePipeline(
            apiBaseURL: hkCloudBase,
            tokenStore: tokenStore,
            diskCacheName: cacheName
        )
        defer {
            pipeline.cache.removeAll()
            if let dataCache = pipeline.configuration.dataCache as? DataCache {
                try? FileManager.default.removeItem(at: dataCache.path)
            }
        }

        let dataCache = pipeline.configuration.dataCache as? DataCache
        XCTAssertNotNil(dataCache, "Expected a configured Nuke DataCache")
        XCTAssertEqual(dataCache?.sizeLimit, 250 * 1024 * 1024)
        XCTAssertEqual(pipeline.configuration.dataCachePolicy, .storeAll)
        XCTAssertTrue(pipeline.configuration.isUsingPrepareForDisplay)
        XCTAssertEqual(pipeline.configuration.imageDecodingQueue.maxConcurrentOperationCount, 3)
        XCTAssertEqual(AuthorizedImagePipeline.defaultDiskCacheName, "com.mettage.nuke.datacache")
        XCTAssertEqual(AuthorizedImagePipeline.defaultDiskCacheSizeLimit, 250 * 1024 * 1024)
    }

    // MARK: - 2. Signature-Stripped Stable Cache Keys

    func testPipelineDelegateStripsOSSSignatureParamsAndPreservesStableBusinessQueries() {
        let tokenStore = MediaAuthTokenStore()
        let cacheName = "com.mettage.nuke.cachekey.\(UUID().uuidString)"
        let pipeline = AuthorizedImagePipeline.makePipeline(
            apiBaseURL: hkCloudBase,
            tokenStore: tokenStore,
            diskCacheName: cacheName
        )
        defer {
            pipeline.cache.removeAll()
            if let dataCache = pipeline.configuration.dataCache as? DataCache {
                try? FileManager.default.removeItem(at: dataCache.path)
            }
        }

        // OSS V1 re-signed URLs with swapped parameter ordering & mixed case
        let v1SignedA = URL(
            string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/post-media/cat.jpg?x-oss-process=image/resize,w_720&Expires=1700000100&OSSAccessKeyId=DUMMYKEYAAA&Signature=sigAAA&variant=thumb"
        )!
        let v1SignedB = URL(
            string: "https://SAMPLE-MEDIA.oss-cn-hangzhou.aliyuncs.com:443/post-media/cat.jpg?signature=sigBBB&expires=1700000900&ossaccesskeyid=DUMMYKEYBBB&security-token=sts-123&variant=thumb&x-oss-process=image/resize,w_720"
        )!

        // OSS V4 signed URLs
        let v4SignedA = URL(
            string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/post-media/cat.jpg?variant=thumb&x-oss-process=image/resize,w_720&x-oss-signature=aaaa&x-oss-credential=credA&x-oss-date=20261207T010000Z&x-oss-expires=600&x-oss-additional-headers=host&x-oss-signature-version=OSS4-HMAC-SHA256"
        )!

        let reqA = ImageRequest(url: v1SignedA, userInfo: [.thumbnailKey: MettageImageRole.feedCard.thumbnailOptions])
        let reqB = ImageRequest(url: v1SignedB, userInfo: [.thumbnailKey: MettageImageRole.feedCard.thumbnailOptions])
        let reqV4 = ImageRequest(url: v4SignedA, userInfo: [.thumbnailKey: MettageImageRole.feedCard.thumbnailOptions])

        let keyA = pipeline.cache.makeDataCacheKey(for: reqA)
        let keyB = pipeline.cache.makeDataCacheKey(for: reqB)
        let keyV4 = pipeline.cache.makeDataCacheKey(for: reqV4)

        XCTAssertEqual(keyA, keyB)
        XCTAssertEqual(keyA, keyV4)
        XCTAssertTrue(keyA.contains("variant=thumb"))
        XCTAssertTrue(keyA.contains("x-oss-process=image/resize,w_720"))
        XCTAssertFalse(keyA.contains("Signature="))
        XCTAssertFalse(keyA.contains("Expires="))
        XCTAssertFalse(keyA.contains("x-oss-signature"))
        XCTAssertFalse(keyA.contains("security-token"))

        // Memory cache keys also match across re-signed URLs
        XCTAssertEqual(
            pipeline.cache.makeImageCacheKey(for: reqA),
            pipeline.cache.makeImageCacheKey(for: reqB)
        )

        // Different thumbnail roles MUST NOT collide
        let reqAvatar = ImageRequest(url: v1SignedA, userInfo: [.thumbnailKey: MettageImageRole.avatarSmall.thumbnailOptions])
        let reqDetail = ImageRequest(url: v1SignedA, userInfo: [.thumbnailKey: MettageImageRole.detail.thumbnailOptions])
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: reqAvatar),
            pipeline.cache.makeDataCacheKey(for: reqA)
        )
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: reqDetail),
            pipeline.cache.makeDataCacheKey(for: reqA)
        )
        XCTAssertNotEqual(
            pipeline.cache.makeImageCacheKey(for: reqAvatar),
            pipeline.cache.makeImageCacheKey(for: reqA)
        )

        // End-to-end disk cache hit across re-signed URLs
        let payload = Data("fake-webp-bytes".utf8)
        pipeline.cache.storeCachedData(payload, for: reqA)
        XCTAssertEqual(pipeline.cache.cachedData(for: reqB), payload)
        XCTAssertEqual(pipeline.cache.cachedData(for: reqV4), payload)

        // Non-OSS third-party URLs with generic signature/expires MUST NOT be stripped
        let thirdPartyA = URL(string: "https://cdn.example.com/photo.jpg?signature=sig1&expires=1700000100")!
        let thirdPartyB = URL(string: "https://cdn.example.com/photo.jpg?signature=sig2&expires=1700000900")!
        XCTAssertFalse(AuthorizedMediaRequestPolicy.isSignedAlibabaOSSURL(thirdPartyA))
        XCTAssertNil(AuthorizedImagePipelineDelegate.normalizedCacheKeyURLString(for: thirdPartyA))
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: ImageRequest(url: thirdPartyA)),
            pipeline.cache.makeDataCacheKey(for: ImageRequest(url: thirdPartyB))
        )

        // Custom domain with explicit OSS signature params IS recognized as signed OSS
        let customOSS = URL(string: "https://media.mettage.com/cat.jpg?OSSAccessKeyId=DUMMYKEY&Expires=1700000100&Signature=abc&variant=thumb")!
        XCTAssertTrue(AuthorizedMediaRequestPolicy.isSignedAlibabaOSSURL(customOSS))
        XCTAssertEqual(
            AuthorizedImagePipelineDelegate.normalizedCacheKeyURLString(for: customOSS),
            "https://media.mettage.com/cat.jpg?variant=thumb"
        )
    }

    // MARK: - 3. thumbnailURL(for:maxWidth:) Rules

    func testThumbnailURLForSameOriginPublicOSSAndSignedOSS() {
        let policy = AuthorizedMediaRequestPolicy(apiBaseURL: hkCloudBase)

        let postURL = URL(string: "http://198.51.100.10/api/v1/media/post-files/2026/a.jpg")!
        XCTAssertEqual(
            policy.thumbnailURL(for: postURL).absoluteString,
            "http://198.51.100.10/api/v1/media/post-files/2026/a.jpg?variant=thumb"
        )

        let localURL = URL(string: "http://198.51.100.10/api/v1/media/local-files/stickers/happy.png")!
        XCTAssertEqual(
            policy.thumbnailURL(for: localURL).absoluteString,
            "http://198.51.100.10/api/v1/media/local-files/stickers/happy.png?variant=thumb"
        )

        let publicOSS = URL(string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/avatars/pet.jpg")!
        XCTAssertEqual(
            policy.thumbnailURL(for: publicOSS, maxWidth: 256).absoluteString,
            "https://sample-media.oss-cn-hangzhou.aliyuncs.com/avatars/pet.jpg?x-oss-process=image/auto-orient,1/resize,w_256,m_lfit/format,webp/quality,q_80"
        )

        // Already has x-oss-process -> do not double-append
        let alreadyProcessed = URL(string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/avatars/pet.jpg?x-oss-process=image/resize,w_100")!
        XCTAssertEqual(policy.thumbnailURL(for: alreadyProcessed, maxWidth: 256), alreadyProcessed)

        // Signed OSS URL -> must NOT tamper with query
        let signedOSS = URL(string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/private/pet.jpg?Expires=1800000000&OSSAccessKeyId=DUMMYKEY&Signature=xyz")!
        XCTAssertEqual(policy.thumbnailURL(for: signedOSS, maxWidth: 256), signedOSS)

        // Videos -> untouched
        let ossVideo = URL(string: "https://sample-media.oss-cn-hangzhou.aliyuncs.com/pet/idle.mp4")!
        let localVideo = URL(string: "http://198.51.100.10/api/v1/media/local-files/ai-interactive-pet/idle.mov")!
        XCTAssertEqual(policy.thumbnailURL(for: ossVideo, maxWidth: 256), ossVideo)
        XCTAssertEqual(policy.thumbnailURL(for: localVideo, maxWidth: 256), localVideo)
    }

    // MARK: - 4. Token Refresh Preserves Cache; Sign-Out / User Switch Invalidates Cache

    @MainActor
    func testTokenRefreshDoesNotInvalidateCacheWhileLogoutAndUserSwitchDo() {
        final class Counter: @unchecked Sendable {
            var invalidationCount = 0
        }
        let counter = Counter()
        let policy = MediaCacheInvalidationPolicy(
            initialUserId: "42",
            invalidateAction: { counter.invalidationCount += 1 }
        )
        let tokenStore = MediaAuthTokenStore(token: "jwt-v1")
        let api = APIClient(baseURL: hkCloudBase)
        api.onTokenChanged = { newToken in
            tokenStore.setToken(newToken)
        }

        // Cold-start session restore for the same user -> NO invalidation
        XCTAssertFalse(policy.recordAuthenticatedUser(id: "42"))
        XCTAssertEqual(counter.invalidationCount, 0)

        // Normal JWT refresh (v1 -> v2 -> v3) -> updates token store, NO invalidation
        api.updateTokens(token: "jwt-v2", refreshToken: "refresh-v2")
        XCTAssertEqual(tokenStore.currentToken, "jwt-v2")
        XCTAssertEqual(counter.invalidationCount, 0)

        api.updateTokens(token: "jwt-v3", refreshToken: "refresh-v3")
        XCTAssertEqual(tokenStore.currentToken, "jwt-v3")
        XCTAssertEqual(counter.invalidationCount, 0)

        // Switching directly to a different userId -> MUST invalidate
        XCTAssertTrue(policy.recordAuthenticatedUser(id: "99"))
        XCTAssertEqual(counter.invalidationCount, 1)
        XCTAssertEqual(policy.currentUserId, "99")

        // Same user re-auth -> NO invalidation
        XCTAssertFalse(policy.recordAuthenticatedUser(id: "99"))
        XCTAssertEqual(counter.invalidationCount, 1)

        // Explicit sign-out / delete account / session expiration -> MUST invalidate
        XCTAssertTrue(policy.handleSessionEnded())
        XCTAssertEqual(counter.invalidationCount, 2)
        XCTAssertNil(policy.currentUserId)

        // Logging in after guest mode -> NO extra invalidation (already cleared on sign-out)
        XCTAssertFalse(policy.recordAuthenticatedUser(id: "100"))
        XCTAssertEqual(counter.invalidationCount, 2)
    }

    // MARK: - 5. MettageImageRequestBuilder Roles & URL Resolution

    func testMettageImageRequestBuilderRoleTiersAndProgressivePreview() {
        let sameOriginPost = "http://198.51.100.10/api/v1/media/post-files/2026/photo.jpg"
        let publicOSS = "https://sample-media.oss-cn-hangzhou.aliyuncs.com/avatars/milo.jpg"

        let expectedPixels: [(MettageImageRole, Int, Bool)] = [
            (.avatarSmall, 96, true),
            (.avatarLarge, 256, true),
            (.thumbnail, 240, true),
            (.gridTile, 480, true),
            (.feedCard, 720, true),
            (.detail, 1200, false),
            (.fullScreen, 2048, false),
        ]

        for (role, expectedPx, expectsThumb) in expectedPixels {
            XCTAssertEqual(role.targetPixelSize, expectedPx)
            XCTAssertEqual(role.prefersThumbnailURL, expectsThumb)

            let postReq = MettageImageRequestBuilder.request(for: sameOriginPost, role: role, apiBaseURL: hkCloudBase)
            XCTAssertNotNil(postReq)
            XCTAssertNotNil(postReq?.userInfo[.thumbnailKey] as? ImageRequest.ThumbnailOptions)
            let postURLString = postReq?.url?.absoluteString ?? ""
            XCTAssertEqual(postURLString.contains("variant=thumb"), expectsThumb, "Role \(role) post URL mismatch: \(postURLString)")

            let ossReq = MettageImageRequestBuilder.request(for: publicOSS, role: role, apiBaseURL: hkCloudBase)
            let ossURLString = ossReq?.url?.absoluteString ?? ""
            if expectsThumb {
                XCTAssertTrue(ossURLString.contains("resize,w_\(expectedPx),m_lfit/format,webp/quality,q_80"), "Role \(role) OSS URL: \(ossURLString)")
            } else {
                XCTAssertEqual(ossURLString, publicOSS)
            }

            let previewReq = MettageImageRequestBuilder.progressiveThumbnailRequest(for: sameOriginPost, role: role, apiBaseURL: hkCloudBase)
            if role == .detail || role == .fullScreen {
                XCTAssertEqual(
                    previewReq?.url?.absoluteString,
                    "http://198.51.100.10/api/v1/media/post-files/2026/photo.jpg?variant=thumb"
                )
            } else {
                XCTAssertNil(previewReq)
            }
        }

        // Supports file:// URLs and relative local filenames via MediaStorage
        let fileURLString = "file:///tmp/sample-local.jpg"
        let fileReq = MettageImageRequestBuilder.request(for: fileURLString, role: .gridTile, apiBaseURL: hkCloudBase)
        XCTAssertEqual(fileReq?.url?.absoluteString, fileURLString)
        XCTAssertNil(MettageImageRequestBuilder.progressiveThumbnailRequest(for: fileURLString, role: .fullScreen, apiBaseURL: hkCloudBase))

        let relativeReq = MettageImageRequestBuilder.request(for: "draft-123.jpg", role: .thumbnail, apiBaseURL: hkCloudBase)
        XCTAssertEqual(relativeReq?.url?.isFileURL, true)
        XCTAssertEqual(relativeReq?.url?.lastPathComponent, "draft-123.jpg")
        XCTAssertNil(MettageImageRequestBuilder.request(for: "   ", role: .feedCard, apiBaseURL: hkCloudBase))
    }

    // MARK: - 6. Upload Downsampling & MediaStorage Caching

    func testOSSMediaUploaderDownsamples4000x3000ForAvatarAndPostWithoutUpscalingSmallImages() throws {
        let largeJPEG = try makeTestJPEG(width: 4000, height: 3000)

        // Avatar scene -> max 1024px
        XCTAssertEqual(OSSMediaUploader.maxPixelSize(forScene: "avatar"), 1024)
        let avatarData = OSSMediaUploader.downsampleForUpload(
            data: largeJPEG,
            maxPixelSize: 1024,
            compressionQuality: 0.82
        )
        let avatarSize = try XCTUnwrap(pixelDimensions(of: avatarData))
        XCTAssertLessThanOrEqual(max(avatarSize.width, avatarSize.height), 1024)
        XCTAssertEqual(avatarSize.width, 1024, accuracy: 2)
        XCTAssertEqual(avatarSize.height, 768, accuracy: 2)

        // Post scene -> max 2048px
        XCTAssertEqual(OSSMediaUploader.maxPixelSize(forScene: "post"), 2048)
        let postData = OSSMediaUploader.downsampleForUpload(
            data: largeJPEG,
            maxPixelSize: 2048,
            compressionQuality: 0.82
        )
        let postSize = try XCTUnwrap(pixelDimensions(of: postData))
        XCTAssertLessThanOrEqual(max(postSize.width, postSize.height), 2048)
        XCTAssertEqual(postSize.width, 2048, accuracy: 2)
        XCTAssertEqual(postSize.height, 1536, accuracy: 2)

        // Small image (320x240) must NOT be upscaled to 1024
        let smallJPEG = try makeTestJPEG(width: 320, height: 240)
        let smallResult = OSSMediaUploader.downsampleForUpload(
            data: smallJPEG,
            maxPixelSize: 1024,
            compressionQuality: 0.82
        )
        let smallSize = try XCTUnwrap(pixelDimensions(of: smallResult))
        XCTAssertEqual(smallSize.width, 320, accuracy: 2)
        XCTAssertEqual(smallSize.height, 240, accuracy: 2)

        // UIImage fallback branch must also scale proportionally to clampedLimit
        let largeUIImage = try XCTUnwrap(UIImage(data: largeJPEG))
        let fallbackAvatar = try XCTUnwrap(
            OSSMediaUploader.prepareFallbackPayload(from: largeUIImage, maxPixelSize: 1024)
        )
        XCTAssertEqual(fallbackAvatar.pixelWidth, 1024)
        XCTAssertEqual(fallbackAvatar.pixelHeight, 768)
        let fallbackAvatarSize = try XCTUnwrap(pixelDimensions(of: fallbackAvatar.data))
        XCTAssertEqual(fallbackAvatarSize.width, 1024, accuracy: 2)
        XCTAssertEqual(fallbackAvatarSize.height, 768, accuracy: 2)

        let smallUIImage = try XCTUnwrap(UIImage(data: smallJPEG))
        let fallbackSmall = try XCTUnwrap(
            OSSMediaUploader.prepareFallbackPayload(from: smallUIImage, maxPixelSize: 1024)
        )
        XCTAssertEqual(fallbackSmall.pixelWidth, 320)
        XCTAssertEqual(fallbackSmall.pixelHeight, 240)

        // JPEG encoding failure must return nil instead of falling back to mismatched original bytes
        XCTAssertNil(
            OSSMediaUploader.prepareFallbackPayload(
                from: largeUIImage,
                maxPixelSize: 1024,
                jpegEncoder: { _, _ in nil }
            )
        )
        XCTAssertNil(
            OSSMediaUploader.prepareFallbackPayload(
                from: largeUIImage,
                maxPixelSize: 1024,
                jpegEncoder: { _, _ in Data() }
            )
        )
    }

    func testPetTimelineMediaGalleryIndexClamping() {
        XCTAssertEqual(PetTimelineMediaGalleryHelper.clampedIndex(0, itemCount: 0), 0)
        XCTAssertEqual(PetTimelineMediaGalleryHelper.clampedIndex(2, itemCount: 0), 0)
        XCTAssertEqual(PetTimelineMediaGalleryHelper.clampedIndex(-1, itemCount: 3), 0)
        XCTAssertEqual(PetTimelineMediaGalleryHelper.clampedIndex(1, itemCount: 3), 1)
        XCTAssertEqual(PetTimelineMediaGalleryHelper.clampedIndex(4, itemCount: 2), 1)
        XCTAssertEqual(PetTimelineMediaGalleryHelper.clampedIndex(2, itemCount: 1), 0)
    }

    func testMediaStorageFileURLAsyncSaveAndBoundedCache() async throws {
        XCTAssertNil(MediaStorage.fileURL(for: ""))
        XCTAssertNil(MediaStorage.fileURL(for: "https://example.com/a.jpg"))
        XCTAssertEqual(MediaStorage.fileURL(for: "file:///tmp/a.jpg")?.path, "/tmp/a.jpg")
        XCTAssertEqual(MediaStorage.fileURL(for: "local-photo.jpg")?.lastPathComponent, "local-photo.jpg")

        let sourceJPEG = try makeTestJPEG(width: 2400, height: 1800)
        let savedFilename = await MediaStorage.saveImageDataAsync(sourceJPEG, maxPixelSize: 1024)
        let filename = try XCTUnwrap(savedFilename)
        defer { MediaStorage.removeImage(filename: filename) }

        // First load hits the populated NSCache; after clearing memory cache, reloads from disk
        let cachedImage = try XCTUnwrap(MediaStorage.loadImage(filename: filename))
        XCTAssertLessThanOrEqual(max(cachedImage.size.width * cachedImage.scale, cachedImage.size.height * cachedImage.scale), 1024)

        MediaStorage.clearMemoryCache()
        let diskImage = try XCTUnwrap(MediaStorage.loadImage(filename: filename))
        XCTAssertLessThanOrEqual(max(diskImage.size.width * diskImage.scale, diskImage.size.height * diskImage.scale), 1024)

        MediaStorage.removeImage(filename: filename)
        XCTAssertNil(MediaStorage.loadImage(filename: filename))
    }

    // MARK: - Helpers

    private func makeTestJPEG(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { ctx in
            UIColor(red: 0.39, green: 0.45, blue: 0.30, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.85))
    }

    private func pixelDimensions(of data: Data) -> (width: Double, height: Double)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Double,
              let height = props[kCGImagePropertyPixelHeight] as? Double else {
            return nil
        }
        return (width, height)
    }
}
