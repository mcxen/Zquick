import Foundation
import Security

public enum KeychainHelper {
    private static let serviceName = "com.mcxen.zquick.archive-passwords"

    @discardableResult
    public static func savePassword(_ password: String, forActionId actionId: String) -> Bool {
        if password.isEmpty {
            return deletePassword(forActionId: actionId)
        }
        guard let data = password.data(using: .utf8) else {
            return false
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: actionId
        ]

        let statusCheck = SecItemCopyMatching(query as CFDictionary, nil)
        if statusCheck == errSecSuccess {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data
            ]
            return SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary) == errSecSuccess
        } else {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
    }

    public static func loadPassword(forActionId actionId: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: actionId,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public static func hasPassword(forActionId actionId: String) -> Bool {
        guard let pwd = loadPassword(forActionId: actionId) else {
            return false
        }
        return !pwd.isEmpty
    }

    @discardableResult
    public static func deletePassword(forActionId actionId: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: actionId
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
