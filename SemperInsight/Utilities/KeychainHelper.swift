import Foundation
import Security

enum KeychainError: LocalizedError {
    case saveFailed(OSStatus)
    case readFailed(OSStatus)
    case deleteFailed(OSStatus)
    case dataConversionFailed

    var errorDescription: String? {
        switch self {
        case .saveFailed(let status): "Failed to save to Keychain (status: \(status))"
        case .readFailed(let status): "Failed to read from Keychain (status: \(status))"
        case .deleteFailed(let status): "Failed to delete from Keychain (status: \(status))"
        case .dataConversionFailed: "Failed to convert Keychain data"
        }
    }
}

struct KeychainHelper {
    private static let service = "com.semperdigitalsolutions.SemperInsight"

    // MARK: - API Key Convenience

    static func saveAPIKey(_ key: String, for provider: AIProviderType) throws {
        guard let data = key.data(using: .utf8) else {
            throw KeychainError.dataConversionFailed
        }
        try save(account: "api-key-\(provider.rawValue)", data: data)
    }

    static func getAPIKey(for provider: AIProviderType) -> String? {
        guard let data = try? read(account: "api-key-\(provider.rawValue)"),
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        return key.isEmpty ? nil : key
    }

    static func deleteAPIKey(for provider: AIProviderType) throws {
        try delete(account: "api-key-\(provider.rawValue)")
    }

    // MARK: - Core Keychain Operations

    static func save(account: String, data: Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
        ]

        // Try to add; if duplicate, update instead
        let status = SecItemAdd(query as CFDictionary, nil)

        if status == errSecDuplicateItem {
            let updateQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
            let updateAttributes: [String: Any] = [
                kSecValueData as String: data,
            ]
            let updateStatus = SecItemUpdate(updateQuery as CFDictionary, updateAttributes as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw KeychainError.saveFailed(updateStatus)
            }
        } else if status != errSecSuccess {
            throw KeychainError.saveFailed(status)
        }
    }

    static func read(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }

        guard status == errSecSuccess else {
            throw KeychainError.readFailed(status)
        }

        return result as? Data
    }

    static func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }
}
