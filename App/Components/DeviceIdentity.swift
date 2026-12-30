import Foundation
import Security

/// Persistent per-device identifier ("HWID") kept in the iOS Keychain.
/// Falls back to UserDefaults only if Keychain access is unavailable.
enum DeviceIdentity {
    private static let service = "com.ffeflin.pereval.device_hwid"
    private static let account = "device_hwid"
    private static let defaultsKey = "pereval.deviceHWID"

    static func currentHWID() -> String {
        if let existing = readKeychain(), UUID(uuidString: existing) != nil {
            return existing
        }
        if let saved = UserDefaults.standard.string(forKey: defaultsKey), UUID(uuidString: saved) != nil {
            _ = save(saved)
            return saved
        }
        let generated = UUID().uuidString
        _ = save(generated)
        return generated
    }

    @discardableResult
    static func save(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UUID(uuidString: value) != nil else { return false }

        UserDefaults.standard.set(value, forKey: defaultsKey)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let data = Data(value.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    private static func readKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
