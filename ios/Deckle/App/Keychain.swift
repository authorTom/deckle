import Foundation
import Security

/// The library password. Readable after the first unlock, so a background
/// refresh can sign in, and never copied to another device in a backup.
enum Keychain {
    private static func query(_ server: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "net.redacre.deckle", kSecAttrAccount as String: server]
    }

    static func password(for server: String) -> String? {
        var q = query(server)
        q[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func set(_ password: String?, for server: String) {
        SecItemDelete(query(server) as CFDictionary)
        guard let password else { return }
        var q = query(server)
        q[kSecValueData as String] = Data(password.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}
