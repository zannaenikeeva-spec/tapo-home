import Foundation
import Security

enum SharedDefaults {
    static let group = "group.com.zhanna.tapohome.test1"
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }
}

/// Кеш останнього успішного знімка: віджет покаже його, якщо мережі немає.
enum SnapshotStore {
    private static let key = "snapshot_v1"

    static func load() -> HomeSnapshot? {
        guard let data = SharedDefaults.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HomeSnapshot.self, from: data)
    }

    static func save(_ snapshot: HomeSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            SharedDefaults.defaults.set(data, forKey: key)
        }
    }
}

/// Keychain зі спільною групою: застосунок і віджет бачать одні й ті самі дані входу.
enum KeychainStore {
    private static var group: String? {
        Bundle.main.object(forInfoDictionaryKey: "KeychainGroup") as? String
    }

    private static func baseQuery(_ key: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        if let g = group { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func set(_ value: String, for key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
        var q = baseQuery(key)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        var q = baseQuery(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
    }
}
