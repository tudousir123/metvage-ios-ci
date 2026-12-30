import CryptoKit
import Foundation

enum PetVideoCacheKey {
    private static let volatileNames: Set<String> = [
        "ossaccesskeyid", "expires", "signature", "security-token",
        "x-oss-signature", "x-oss-expires", "x-oss-credential",
        "x-oss-date", "x-oss-signature-version", "x-oss-security-token",
        "x-oss-additional-headers", "x-oss-signature-nonce"
    ]

    private static let ossSpecificSignatureNames: Set<String> = [
        "ossaccesskeyid",
        "x-oss-signature", "x-oss-credential", "x-oss-date", "x-oss-expires",
        "x-oss-additional-headers", "x-oss-signature-version",
        "x-oss-security-token", "x-oss-signature-nonce"
    ]

    static func normalizedString(for url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return url.absoluteString }

        let host = (components.host ?? "").lowercased()
        let ossHost = (host.hasSuffix(".aliyuncs.com") ||
                       host.hasSuffix(".aliyuncs.com.cn")) &&
            host.split(separator: ".").contains { $0 == "oss" || $0.hasPrefix("oss-") }
        let ossQuery = items.contains {
            ossSpecificSignatureNames.contains($0.name.lowercased())
        }
        guard ossHost || ossQuery else { return url.absoluteString }

        let kept = items.filter { !volatileNames.contains($0.name.lowercased()) }
            .sorted {
                if $0.name != $1.name { return $0.name < $1.name }
                return ($0.value ?? "") < ($1.value ?? "")
            }
        components.queryItems = kept.isEmpty ? nil : kept
        return components.string ?? url.absoluteString
    }

    static func filename(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(normalizedString(for: url).utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "v2_\(hex).mov"
    }
}
