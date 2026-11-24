import Foundation
import Security

// MARK: - Keychain

/// 读取 DeepSeek API Key（保存过的优先，否则用内置默认）
enum KeychainManager {
    private static let service = "com.zh.hi.trans.ios"

    static func read(key: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.readFailed(status)
        }
        return String(data: data, encoding: .utf8)
    }

    enum KeychainError: LocalizedError {
        case readFailed(OSStatus)

        var errorDescription: String? {
            switch self {
            case .readFailed(let s): return "Keychain 读取失败 (\(s))"
            }
        }
    }
}

// MARK: - App Config

enum AppConfig {
    /// 内置默认 Key：装上就能用
    static let defaultAPIKey = "sk-224ada715ec249d39341e02497b18a1d"

    private static let keychainKey = "deepseek_api_key"

    /// 当前生效的 Key：Keychain 里保存过的优先，否则用内置默认
    static var apiKey: String {
        if let saved = try? KeychainManager.read(key: keychainKey), !saved.isEmpty {
            return saved
        }
        return defaultAPIKey
    }
}
