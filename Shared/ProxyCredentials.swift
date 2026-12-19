import Foundation
import Security

struct ProxyCredentials: Codable, Equatable {
    let username: String
    let password: String
}

enum VaultError: Error {
    case keychain(OSStatus)
    case invalidData
}

/// Explicit App Group access only for endpoint-specific proxy credentials. Never stores the rotation URL.
enum ProxyCredentialVault {
    static let accessGroup = "group.com.bespal.proxyip"
    private static let service = "com.bespal.proxyip.endpoint.v1"

    static func read(id: String) throws -> ProxyCredentials {
        guard UUID(uuidString: id) != nil,
              let data = try KeychainItem.get(service: service, account: id, group: accessGroup)
        else { throw VaultError.invalidData }
        return try JSONDecoder().decode(ProxyCredentials.self, from: data)
    }

    static func create(_ credentials: ProxyCredentials) throws -> String {
        let id = UUID().uuidString
        try KeychainItem.set(try JSONEncoder().encode(credentials), service: service, account: id,
                             group: accessGroup, accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)
        return id
    }

    static func delete(id: String) throws {
        guard UUID(uuidString: id) != nil else { throw VaultError.invalidData }
        try KeychainItem.delete(service: service, account: id, group: accessGroup)
    }
}

enum KeychainItem {
    private static func query(_ service: String, _ account: String, _ group: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        return query
    }

    static func get(service: String, account: String, group: String?) throws -> Data? {
        var q = query(service, account, group)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
        guard let data = item as? Data else { throw VaultError.invalidData }
        return data
    }

    static func set(_ value: Data, service: String, account: String, group: String?, accessibility: CFString) throws {
        let q = query(service, account, group)
        let attrs: [String: Any] = [kSecValueData as String: value, kSecAttrAccessible as String: accessibility]
        let update = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw VaultError.keychain(update) }
        let status = SecItemAdd(q.merging(attrs) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
    }

    static func delete(service: String, account: String, group: String?) throws {
        let status = SecItemDelete(query(service, account, group) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.keychain(status) }
    }
}
