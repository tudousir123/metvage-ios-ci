import Foundation

struct AppSessionNotifyDomain: OptionSet, Sendable {
    let rawValue: Int

    static let data = Self(rawValue: 1 << 0)
    static let posts = Self(rawValue: 1 << 1)
    static let pets = Self(rawValue: 1 << 2)
    static let likes = Self(rawValue: 1 << 3)
    static let dailyTasks = Self(rawValue: 1 << 4)

    static let like: Self = [.likes]
    static let all: Self = [.data, .posts, .pets, .likes, .dailyTasks]
}
