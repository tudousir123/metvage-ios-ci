import Foundation

enum DailyTasksCacheTTL {
    static let ttl: TimeInterval = 60

    static func isFresh(elapsed: TimeInterval) -> Bool {
        elapsed >= 0 && elapsed < ttl
    }
}
