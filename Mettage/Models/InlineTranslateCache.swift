import Foundation

actor InlineTranslateCache {
    struct Key: Hashable, Sendable {
        let source: String
        let language: String
    }

    static let capacity = 200
    static let shared = InlineTranslateCache()

    static func key(source: String, language: String) -> Key {
        Key(source: source, language: language)
    }

    private var values: [Key: String] = [:]
    private var recency: [Key] = []

    func get(_ key: Key) -> String? {
        guard let value = values[key] else { return nil }
        touch(key)
        return value
    }

    func set(_ key: Key, value: String) {
        values[key] = value
        touch(key)
        if recency.count > Self.capacity {
            values.removeValue(forKey: recency.removeFirst())
        }
    }

    private func touch(_ key: Key) {
        if let index = recency.firstIndex(of: key) {
            recency.remove(at: index)
        }
        recency.append(key)
    }
}
