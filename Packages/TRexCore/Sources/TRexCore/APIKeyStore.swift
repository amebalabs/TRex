import Foundation
import Security

/// Which LLM feature a credential or model belongs to.
///
/// API keys and model names are stored per feature *and* provider, so a key entered for
/// one provider is never sent to another and a model name never carries over to a
/// provider that does not know it (issue #120).
public enum LLMFeature: String, CaseIterable, Sendable {
    case ocr
    case postProcess
}

public enum APIKeyStoreError: Error, LocalizedError, Equatable {
    case keychain(OSStatus)

    public var errorDescription: String? {
        switch self {
        case let .keychain(status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
            return "Keychain error \(status): \(message)"
        }
    }
}

/// Keychain-backed storage for LLM API keys: one generic-password item per feature and
/// provider, in the user's login keychain under `service`.
///
/// Keys used to live in the shared preferences file, readable by any process that can
/// read that file. The keychain limits access to this app.
public struct APIKeyStore: Sendable {
    public static let defaultService = "com.ameba.TRex.LLMAPIKeys"

    public let service: String

    public init(service: String = APIKeyStore.defaultService) {
        self.service = service
    }

    /// The keychain account for a feature/provider pair, e.g. `ocr.OpenAI`.
    static func account(feature: LLMFeature, provider: String) -> String {
        "\(feature.rawValue).\(provider)"
    }

    /// The stored key, or nil when none is stored for this feature and provider.
    public func key(feature: LLMFeature, provider: String) throws -> String? {
        var query = baseQuery(feature: feature, provider: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw APIKeyStoreError.keychain(status)
        }
    }

    /// Store `key` for a feature and provider. An empty key removes the stored item.
    public func setKey(_ key: String, feature: LLMFeature, provider: String) throws {
        guard !key.isEmpty else {
            try removeKey(feature: feature, provider: provider)
            return
        }

        let data = Data(key.utf8)
        let query = baseQuery(feature: feature, provider: provider)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw APIKeyStoreError.keychain(status)
        }
    }

    public func removeKey(feature: LLMFeature, provider: String) throws {
        let status = SecItemDelete(baseQuery(feature: feature, provider: provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw APIKeyStoreError.keychain(status)
        }
    }

    /// Remove every key stored under this service.
    public func removeAll() throws {
        // Without an explicit match limit the login keychain deletes only the first match.
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw APIKeyStoreError.keychain(status)
        }
    }

    private func baseQuery(feature: LLMFeature, provider: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account(feature: feature, provider: provider),
        ]
    }
}
