import Foundation
import Security
import Network

enum AppProblem: LocalizedError {
    case host, port, credentials, link, notConfigured, storage, session, rotationDenied(Int), rotationNetwork, transport
    var errorDescription: String? {
        switch self {
        case .host: return "Введите IP или домен прокси без http://, порта и пути."
        case .port: return "Порт должен быть числом от 1 до 65535."
        case .credentials: return "Для авторизации нужны и логин, и пароль. В логине не должно быть двоеточия."
        case .link: return "Нужна полная HTTPS-ссылка от провайдера без логина, пароля и # в адресе."
        case .notConfigured: return "Сначала укажите адрес и порт прокси."
        case .storage: return "Не удалось открыть хранилище iPhone. Разблокируйте устройство и проверьте подпись приложения."
        case .session: return "Не удалось включить подключение. Проверьте разрешение на VPN, подпись расширения и настройки прокси."
        case .rotationDenied(let code): return "Провайдер ответил HTTP \(code). Проверьте ссылку и лимит смены адреса."
        case .rotationNetwork: return "Ответ не получен. Перед повтором проверьте состояние у провайдера: запрос мог успеть дойти."
        case .transport: return "Провайдер перенаправил запрос. Вставьте конечную HTTPS-ссылку."
        }
    }
}

struct EndpointSettings: Codable, Equatable {
    var host: String
    var port: Int
    var credentialID: String?
}

struct SettingsForm: Identifiable {
    let id = UUID()
    var host = ""
    var port = ""
    var username = ""
    var password = ""
    var rotation = ""

    func validatedEndpoint() throws -> (host: String, port: Int, auth: ProxyCredentials?) {
        var hostname = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let bracketed = hostname.hasPrefix("[") && hostname.hasSuffix("]")
        if bracketed { hostname = String(hostname.dropFirst().dropLast()) }
        guard !bracketed || IPv6Address(hostname) != nil else { throw AppProblem.host }
        let allowed: (Character) -> Bool = { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        let labels = hostname.split(separator: ".", omittingEmptySubsequences: false)
        let dnsName = !hostname.isEmpty && hostname.utf8.count <= 253 && labels.allSatisfy {
            !$0.isEmpty && $0.utf8.count <= 63 && $0.first != "-" && $0.last != "-" && $0.allSatisfy(allowed)
        }
        let ipLiteral = IPv4Address(hostname) != nil || (!hostname.contains("%") && IPv6Address(hostname) != nil)
        let dottedNumeric = hostname.contains(".") && hostname.allSatisfy { $0.isNumber || $0 == "." }
        guard ipLiteral || (dnsName && !dottedNumeric) else { throw AppProblem.host }
        let portText = port.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !portText.isEmpty, portText.allSatisfy({ $0.isASCII && $0.isNumber }),
              let number = Int(portText), (1...65535).contains(number) else { throw AppProblem.port }
        let auth: ProxyCredentials?
        if username.isEmpty && password.isEmpty { auth = nil }
        else {
            guard !username.isEmpty, !password.isEmpty, !username.contains(":"),
                  username.utf8.count <= 1024, password.utf8.count <= 4096,
                  !username.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                  !password.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { throw AppProblem.credentials }
            auth = ProxyCredentials(username: username, password: password)
        }
        return (hostname, number, auth)
    }

    static func validatedRotation(_ raw: String) throws -> URL? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        guard value.utf8.count <= 8192, !value.contains("\\"),
              !value.unicodeScalars.contains(where: CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains),
              let components = URLComponents(string: value), components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil, components.fragment == nil,
              (components.port.map { (1...65535).contains($0) } ?? true),
              let url = components.url else { throw AppProblem.link }
        return url
    }
}

enum PrivateRotationVault {
    private static let service = "com.bespal.proxyip.private.rotation"
    private static let account = "manual-url"
    static func get() throws -> String {
        guard let data = try KeychainItem.get(service: service, account: account, group: nil) else { return "" }
        guard let raw = String(data: data, encoding: .utf8) else { throw VaultError.invalidData }
        return raw
    }
    static func save(_ value: String?) throws {
        if let value {
            try KeychainItem.set(Data(value.utf8), service: service, account: account, group: nil,
                                 accessibility: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        } else { try KeychainItem.delete(service: service, account: account, group: nil) }
    }
}
