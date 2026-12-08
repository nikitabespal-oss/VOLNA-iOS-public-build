import Foundation
import Security

struct AuthTokens: Codable, Sendable {
    let accessToken: String
    let refreshToken: String?
    let expiresAt: Date?
}

@MainActor protocol TokenStorage {
    func read() throws -> AuthTokens?
    func save(_ tokens: AuthTokens) throws
    func clear() throws
}

@MainActor struct KeychainTokenStorage: TokenStorage {
    func read() throws -> AuthTokens? { try SessionVault.read() }
    func save(_ tokens: AuthTokens) throws { try SessionVault.save(tokens) }
    func clear() throws { try SessionVault.clear() }
}

enum SessionVault {
    private static let service = "com.bespal.volna.session"
    static func read() throws -> AuthTokens? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw VaultError.failed }
        return try JSONDecoder().decode(AuthTokens.self, from: data)
    }
    static func save(_ tokens: AuthTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = base
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw VaultError.failed }
        } else if status != errSecSuccess { throw VaultError.failed }
    }
    static func clear() throws {
        let status = SecItemDelete(base as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.failed }
    }
    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "yandex"]
    }
    enum VaultError: LocalizedError {
        case failed
        var errorDescription: String? { "Не удалось получить доступ к защищённому хранилищу iPhone." }
    }
}
