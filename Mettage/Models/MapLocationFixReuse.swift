import Foundation

enum MapLocationFixReuse {
    static let maxAge: TimeInterval = 30

    static func shouldReuse(existingTimestamp: Date?, now: Date) -> Bool {
        guard let existingTimestamp else { return false }
        return now.timeIntervalSince(existingTimestamp) < maxAge
    }
}
