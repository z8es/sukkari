import Foundation
import Security

/// The API key lives here and nowhere else: not in the code, the settings, the exports or the backups.
enum Keychain {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.z8es.sukkari", kSecAttrAccount as String: name]
    }

    static func read(_ name: String) -> String? {
        var q = query(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String?, for name: String) -> Bool {
        SecItemDelete(query(name) as CFDictionary)
        guard let value, !value.isEmpty else { return true }
        var q = query(name)
        q[kSecValueData as String] = Data(value.utf8)
        // Readable while locked, so the daily review can run in a pocket. Never leaves this phone.
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
