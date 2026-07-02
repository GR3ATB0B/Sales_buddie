import Foundation
import Security

/// Thin wrapper over the iOS Keychain for storing the Gemini API key.
/// Never store the key in code, `UserDefaults`, or plaintext.
enum KeychainService {

    /// Account identifier for the single secret this app keeps.
    private static let account = "com.example.SalesCoach.geminiAPIKey"
    private static let service = "com.example.SalesCoach"

    enum KeychainError: Error {
        case unexpectedStatus(OSStatus)
    }

    /// Store (or replace) the API key. Passing `nil`/empty deletes it.
    static func saveAPIKey(_ key: String?) throws {
        guard let key, !key.isEmpty else {
            try deleteAPIKey()
            return
        }
        let data = Data(key.utf8)

        // Delete any existing item first so we always insert cleanly.
        try? deleteAPIKey()

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            // Available after first unlock; survives reboots but not restores to a new device.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    /// Read the API key, or `nil` if none is stored.
    static func loadAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        return key
    }

    static func deleteAPIKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static var hasAPIKey: Bool {
        loadAPIKey() != nil
    }
}
