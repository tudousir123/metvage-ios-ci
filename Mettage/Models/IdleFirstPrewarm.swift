import Foundation

@MainActor
public enum IdleFirstPrewarm {
    public struct Item<Clip: Sendable, Location: Sendable>: Sendable {
        public let clip: Clip
        public let remoteURL: Location
        public let cachedURL: Location?

        public init(clip: Clip, remoteURL: Location, cachedURL: Location?) {
            self.clip = clip
            self.remoteURL = remoteURL
            self.cachedURL = cachedURL
        }
    }

    public static func run<Clip: Sendable, Location: Sendable>(
        idle: Item<Clip, Location>,
        actions: [Item<Clip, Location>],
        prepare: @escaping @Sendable (Location) async throws -> Location?,
        deliver: @escaping @MainActor (Clip, Location?) -> Void
    ) async {
        guard !Task.isCancelled else { return }
        let idleURL: Location?
        if let cached = idle.cachedURL {
            idleURL = cached
        } else {
            idleURL = try? await prepare(idle.remoteURL)
        }
        guard !Task.isCancelled else { return }
        deliver(idle.clip, idleURL) // Including nil; actions start only AFTER this.
        guard !Task.isCancelled else { return }

        await withTaskGroup(of: (Clip, Location?)?.self) { group in
            for action in actions {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    break
                }
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    let result: Location?
                    if let cached = action.cachedURL {
                        result = cached
                    } else {
                        result = try? await prepare(action.remoteURL)
                    }
                    guard !Task.isCancelled else { return nil }
                    return (action.clip, result)
                }
            }
            for await result in group {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    break
                }
                if let (clip, url) = result {
                    guard !Task.isCancelled else {
                        group.cancelAll()
                        break
                    }
                    deliver(clip, url) // One failed action does not hide another.
                }
            }
        }
    }
}
