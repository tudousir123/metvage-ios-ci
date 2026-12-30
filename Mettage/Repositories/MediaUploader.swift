import Foundation
import UIKit

/// OSS-ready media upload abstraction.
/// V1 stores compressed JPEGs locally; V2 swaps in `OSSMediaUploader` (STS / presigned PUT URL -> CDN URL).
protocol MediaUploader {
    func uploadImageData(_ data: Data) async throws -> PostMediaItem
}

enum MediaUploadError: Error {
    case invalidImageData
    case writeFailed
}

struct LocalMediaUploader: MediaUploader {
    func uploadImageData(_ data: Data) async throws -> PostMediaItem {
        guard let filename = MediaStorage.saveImageData(data) else {
            throw MediaUploadError.writeFailed
        }
        return .localFile(filename)
    }
}
