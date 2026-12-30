import Foundation

enum WalkPrivacyDisplayRoute {
    static func source<Point>(
        trimmed: [Point],
        original: [Point],
        privacyRequired: Bool
    ) -> [Point] {
        privacyRequired ? trimmed : original
    }
}
