import Foundation
import UIKit

/// Four aligned transparent PNG sprite frames for an AI-generated photoreal interactive pet.
struct PetAIInteractiveFrames: Codable, Equatable, Hashable, Sendable {
    let idleOpen: String
    let idleBlink: String
    let pettingHappy: String
    let eatingTreat: String

    var isComplete: Bool {
        ![idleOpen, idleBlink, pettingHappy, eatingTreat].contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// Resolves absolute, `/api/...`, `/media/...`, and root-relative media paths against the active API base URL.
enum MediaURLResolver {
    static func resolve(_ raw: String?, apiBaseURL: URL = AppConfig.apiBaseURL) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }

        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            return URL(string: trimmed)
        }

        guard trimmed.hasPrefix("/"),
              let baseComponents = URLComponents(url: apiBaseURL, resolvingAgainstBaseURL: false),
              let scheme = baseComponents.scheme, !scheme.isEmpty,
              let host = baseComponents.host, !host.isEmpty else {
            return nil
        }

        var originComponents = URLComponents()
        originComponents.scheme = scheme
        originComponents.host = host
        originComponents.port = baseComponents.port
        guard let originString = originComponents.string, !originString.isEmpty else {
            return nil
        }

        if lowered.hasPrefix("/api/") {
            return URL(string: originString + trimmed)
        }

        if lowered.hasPrefix("/media/") {
            var basePath = baseComponents.path
            while basePath.hasSuffix("/") {
                basePath.removeLast()
            }
            return URL(string: originString + basePath + trimmed)
        }

        return URL(string: originString + trimmed)
    }
}

/// Downscales pet photos while preserving aspect ratio and encodes them as raw JPEG base64 strings.
enum PetImageBase64Encoder {
    static func encodeJPEG(
        _ image: UIImage,
        maxDimension: CGFloat = 1024,
        compressionQuality: CGFloat = 0.82
    ) -> String? {
        guard image.size.width > 0, image.size.height > 0, maxDimension > 0 else {
            return nil
        }

        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longestSide = max(pixelWidth, pixelHeight)
        let quality = min(max(compressionQuality, 0), 1)

        let preparedImage: UIImage
        if longestSide > maxDimension {
            let ratio = maxDimension / longestSide
            let targetSize = CGSize(
                width: max(1, (pixelWidth * ratio).rounded()),
                height: max(1, (pixelHeight * ratio).rounded())
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            preparedImage = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
        } else {
            preparedImage = image
        }

        return preparedImage.jpegData(compressionQuality: quality)?.base64EncodedString()
    }
}
