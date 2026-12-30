import Foundation
import ImageIO
import CoreGraphics

/// Downsamples picker photos with ImageIO thumbnails so a large original is never fully decoded.
enum PetPhotoThumbnail {
    static func decode(_ data: Data, maxPixelSize: Int = 1024) -> CGImage? {
        guard !data.isEmpty, maxPixelSize > 0 else { return nil }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(
            data as CFData, sourceOptions as CFDictionary
        ), CGImageSourceGetCount(source) > 0 else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixelSize, 1024),
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0, thumbnailOptions as CFDictionary
        )
    }
}
