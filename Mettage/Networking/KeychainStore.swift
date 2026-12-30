import Foundation
import Security

/// Minimal generic-password Keychain wrapper for auth token persistence.
struct KeychainStore {
    let service: String = "com.mettage.app.auth"

    enum Key {
        static let token = "auth.token"
        static let refreshToken = "auth.refreshToken"
        static let userId = "auth.userId"
    }

    func save(_ value: String, forKey key: String) {
        save(Data(value.utf8), forKey: key)
    }

    func save(_ data: Data, forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        let attributesToUpdate: [String: Any] = [kSecValueData as String: data]
        let addQuery = query.merging([kSecValueData as String: data]) { _, new in new }

        let status = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if status == errSecItemNotFound {
            _ = SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    func readData(forKey key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    func readString(forKey key: String) -> String? {
        guard let data = readData(forKey: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        _ = SecItemDelete(query as CFDictionary)
    }

    func deleteAll() {
        delete(forKey: Key.token)
        delete(forKey: Key.refreshToken)
        delete(forKey: Key.userId)
    }
}
