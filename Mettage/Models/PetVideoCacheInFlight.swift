import Foundation

enum PetVideoCacheInFlight {
    static func remaining(afterJoining current: Int) -> Int {
        current == Int.max ? Int.max : max(0, current) + 1
    }

    static func remaining(afterLeaving current: Int) -> Int {
        current <= 0 ? 0 : current - 1
    }

    static func shouldCancel(remaining: Int) -> Bool {
        remaining == 0
    }
}
