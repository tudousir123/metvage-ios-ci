import Foundation
import ImageIO
import UIKit

/// Uploads images straight to Alibaba Cloud OSS via the backend presign flow:
/// `POST /media/presign` → HTTP `PUT` the bytes to the virtual-hosted uploadUrl →
/// hand back a `.remoteURL` PostMediaItem backed by the public cdnUrl.
struct OSSMediaUploader: MediaUploader {
    let api: APIClient
    var scene: String = "post"

    struct UploadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static let uploadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 120
        config.waitsForConnectivity = true
        return URLSession(configuration: config)
    }()

    private func uploadWithSingleRetry(request: URLRequest, payload: Data) async throws -> (Data, URLResponse) {
        var lastError: Error?
        for attempt in 0..<2 {
            do {
                return try await Self.uploadSession.upload(for: request, from: payload)
            } catch {
                lastError = error
                let isRetryable: Bool
                if let urlError = error as? URLError {
                    isRetryable = urlError.code == .timedOut || urlError.code == .networkConnectionLost
                } else {
                    isRetryable = false
                }
                guard isRetryable, attempt == 0 else {
                    throw APIError.network(error)
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        throw APIError.network(lastError ?? URLError(.networkConnectionLost))
    }

    struct PreparedUploadPayload: Sendable {
        let data: Data
        let pixelWidth: Int
        let pixelHeight: Int
    }

    static func maxPixelSize(forScene scene: String) -> Int {
        scene == "avatar" ? 1024 : 2048
    }

    /// Downsamples image bytes off the main thread using ImageIO hardware thumbnailing
    /// (`CGImageSourceCreateThumbnailAtIndex`) with orientation transform applied,
    /// without upscaling images already within `maxPixelSize`.
    static func prepareUploadPayload(
        data: Data,
        maxPixelSize: Int,
        compressionQuality: CGFloat = 0.82
    ) -> PreparedUploadPayload? {
        guard !data.isEmpty else { return nil }
        let clampedLimit = max(64, maxPixelSize)

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) {
            var effectiveMaxPixelSize = clampedLimit
            if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
               let rawWidth = props[kCGImagePropertyPixelWidth] as? Int,
               let rawHeight = props[kCGImagePropertyPixelHeight] as? Int,
               rawWidth > 0, rawHeight > 0 {
                let maxOriginalSide = max(rawWidth, rawHeight)
                effectiveMaxPixelSize = min(maxOriginalSide, clampedLimit)
            }

            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: effectiveMaxPixelSize,
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
               cgImage.width > 0, cgImage.height > 0 {
                let uiImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
                if let jpeg = uiImage.jpegData(compressionQuality: compressionQuality) {
                    return PreparedUploadPayload(
                        data: jpeg,
                        pixelWidth: cgImage.width,
                        pixelHeight: cgImage.height
                    )
                }
            }
        }

        // Fallback if ImageIO couldn't create a thumbnail (e.g. uncommon format decodable only by UIImage)
        guard let fallbackImage = UIImage(data: data),
              fallbackImage.size.width > 0,
              fallbackImage.size.height > 0 else {
            return nil
        }
        return prepareFallbackPayload(
            from: fallbackImage,
            maxPixelSize: clampedLimit,
            compressionQuality: compressionQuality
        )
    }

    /// Scales a `UIImage` proportionally so its longest edge never exceeds `maxPixelSize`
    /// (without upscaling smaller images) and returns the re-encoded JPEG bytes alongside
    /// the scaled pixel dimensions. Returns `nil` if JPEG encoding fails so callers never
    /// upload raw bytes that mismatch the reported dimensions or declared MIME type.
    static func prepareFallbackPayload(
        from fallbackImage: UIImage,
        maxPixelSize: Int,
        compressionQuality: CGFloat = 0.82,
        jpegEncoder: (UIImage, CGFloat) -> Data? = { $0.jpegData(compressionQuality: $1) }
    ) -> PreparedUploadPayload? {
        let clampedLimit = max(64, maxPixelSize)
        let originalPixelWidth = fallbackImage.size.width * fallbackImage.scale
        let originalPixelHeight = fallbackImage.size.height * fallbackImage.scale
        guard originalPixelWidth > 0, originalPixelHeight > 0 else {
            return nil
        }

        let maxSide = max(originalPixelWidth, originalPixelHeight)
        let targetWidth: Int
        let targetHeight: Int
        let outputImage: UIImage

        if maxSide > CGFloat(clampedLimit) {
            let ratio = CGFloat(clampedLimit) / maxSide
            targetWidth = max(1, Int(round(originalPixelWidth * ratio)))
            targetHeight = max(1, Int(round(originalPixelHeight * ratio)))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = false
            let targetSize = CGSize(width: targetWidth, height: targetHeight)
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            outputImage = renderer.image { _ in
                fallbackImage.draw(in: CGRect(origin: .zero, size: targetSize))
            }
        } else {
            targetWidth = max(1, Int(round(originalPixelWidth)))
            targetHeight = max(1, Int(round(originalPixelHeight)))
            outputImage = fallbackImage
        }

        guard let jpeg = jpegEncoder(outputImage, compressionQuality), !jpeg.isEmpty else {
            return nil
        }
        return PreparedUploadPayload(data: jpeg, pixelWidth: targetWidth, pixelHeight: targetHeight)
    }

    /// Downsamples image data to at most `maxPixelSize` on the longest edge and re-encodes as JPEG.
    static func downsampleForUpload(
        data: Data,
        maxPixelSize: Int,
        compressionQuality: CGFloat = 0.82
    ) -> Data {
        prepareUploadPayload(
            data: data,
            maxPixelSize: maxPixelSize,
            compressionQuality: compressionQuality
        )?.data ?? data
    }

    func uploadImageData(_ data: Data) async throws -> PostMediaItem {
        let targetMaxPixelSize = Self.maxPixelSize(forScene: scene)
        let prepared = await Task.detached(priority: .userInitiated) {
            Self.prepareUploadPayload(
                data: data,
                maxPixelSize: targetMaxPixelSize,
                compressionQuality: 0.82
            )
        }.value

        guard let prepared else {
            throw MediaUploadError.invalidImageData
        }

        let payload = prepared.data
        let pixelWidth = prepared.pixelWidth
        let pixelHeight = prepared.pixelHeight

        let presignBody = PresignRequestDto(
            fileName: "upload.jpg",
            mimeType: "image/jpeg",
            fileSize: payload.count,
            scene: scene
        )
        let presign: PresignResponseDto = try await api.send(
            .json(.post, "media/presign", body: presignBody, requiresAuth: true),
            as: PresignResponseDto.self
        )

        guard let uploadURL = URL(string: presign.uploadUrl) else {
            throw UploadError(message: "Invalid upload URL from server")
        }

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await uploadWithSingleRetry(request: request, payload: payload)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw UploadError(message: "OSS upload failed (HTTP \(status))")
        }

        return .remoteURL(
            presign.cdnUrl,
            key: presign.objectKey,
            width: pixelWidth,
            height: pixelHeight
        )
    }
}
