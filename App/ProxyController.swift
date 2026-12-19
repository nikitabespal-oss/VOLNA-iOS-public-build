import Foundation
import Combine
import NetworkExtension

struct AppNotice: Identifiable {
    let id = UUID()
    let text: String
    let failed: Bool
}

@MainActor
final class ProxyController: ObservableObject {
    static let providerID = "com.bespal.proxyip.tunnel"
    @Published private(set) var endpoint: EndpointSettings?
    @Published private(set) var hasLink = false
    @Published private(set) var status: NEVPNStatus = .disconnected
    @Published private(set) var connecting = false
    @Published private(set) var rotating = false
    @Published private(set) var ready = false
    @Published private(set) var notice: AppNotice?
    private var manager: NETunnelProviderManager?
    private var lastRotation: Date?
    private let defaults: UserDefaults
    private let profileKey = "endpoint.v1"
    private let retiredKey = "retiredEndpointIDs.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: profileKey) {
            endpoint = try? JSONDecoder().decode(EndpointSettings.self, from: data)
        }
    }
    var isActive: Bool {
        [.connected, .connecting, .reasserting, .disconnecting].contains(status)
    }
    var statusTitle: String {
        switch status {
        case .connected: return "Подключено"
        case .connecting: return "Подключаемся"
        case .reasserting: return "Восстанавливаем"
        case .disconnecting: return "Отключаемся"
        case .invalid: return "Отключено"
        default: return "Отключено"
        }
    }
    private func systemManager() async throws -> NETunnelProviderManager? {
        let all: [NETunnelProviderManager]? = try await NETunnelProviderManager.loadAllFromPreferences()
        return all?.first {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == Self.providerID
        }
    }
    func bootstrap() async {
        defer { ready = true }
        do {
            hasLink = !(try PrivateRotationVault.get()).isEmpty
        } catch { report(AppProblem.storage) }
        do {
            manager = try await systemManager()
            refreshStatus()
            cleanRetired()
        } catch { report(AppProblem.session) }
    }
    func refreshStatus() {
        let oldStatus = status
        status = manager?.connection.status ?? .disconnected
        guard oldStatus == .connecting || oldStatus == .reasserting,
              status == .disconnected || status == .invalid else { return }
        report(AppProblem.session)
    }
    func settingsForm() throws -> SettingsForm {
        var form = SettingsForm()
        form.host = endpoint?.host ?? ""
        form.port = endpoint.map { String($0.port) } ?? ""
        do {
            if let id = endpoint?.credentialID {
                let credentials = try ProxyCredentialVault.read(id: id)
                form.username = credentials.username
                form.password = credentials.password
            }
            form.rotation = try PrivateRotationVault.get()
        } catch { throw AppProblem.storage }
        return form
    }
    func save(_ form: SettingsForm) throws {
        guard !isActive && !connecting else { throw AppProblem.session }
        let checked = try form.validatedEndpoint()
        let link = try SettingsForm.validatedRotation(form.rotation)?.absoluteString
        let previous = endpoint
        var newID: String?
        var created: String?
        do {
            if let credentials = checked.auth {
                if previous?.host == checked.host, previous?.port == checked.port,
                   let oldID = previous?.credentialID,
                   let old = try? ProxyCredentialVault.read(id: oldID), old == credentials {
                    newID = oldID
                } else {
                    let id = try ProxyCredentialVault.create(credentials)
                    newID = id
                    created = id
                }
            }
            let next = EndpointSettings(host: checked.host, port: checked.port, credentialID: newID)
            let data = try JSONEncoder().encode(next)
            try PrivateRotationVault.save(link)
            defaults.set(data, forKey: profileKey)
            endpoint = next
            hasLink = link != nil
            if let id = previous?.credentialID, id != newID {
                var old = Set(defaults.stringArray(forKey: retiredKey) ?? [])
                old.insert(id)
                defaults.set(Array(old), forKey: retiredKey)
            }
            notice = AppNotice(text: "Настройки сохранены на этом iPhone.", failed: false)
        } catch {
            if let created { try? ProxyCredentialVault.delete(id: created) }
            throw AppProblem.storage
        }
    }
    private func cleanRetired() {
        let inSystem = (manager?.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["credentialID"] as? String
        let old = defaults.stringArray(forKey: retiredKey) ?? []
        let keep = old.filter { id in
            if id == inSystem || id == endpoint?.credentialID { return true }
            do { try ProxyCredentialVault.delete(id: id); return false } catch { return true }
        }
        defaults.set(keep, forKey: retiredKey)
    }
    func toggleConnection() async {
        guard !connecting && ready else { return }
        connecting = true
        defer { connecting = false }
        do {
            manager = try await systemManager()
            refreshStatus()
            if isActive {
                manager?.connection.stopVPNTunnel()
                status = .disconnecting
                return
            }
            guard let endpoint else { throw AppProblem.notConfigured }
            var configuration: [String: Any] = ["host": endpoint.host, "port": endpoint.port]
            if let id = endpoint.credentialID {
                do { _ = try ProxyCredentialVault.read(id: id) } catch { throw AppProblem.storage }
                configuration["credentialID"] = id
            }
            let target = manager ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = Self.providerID
            let displayHost = endpoint.host.contains(":") ? "[\(endpoint.host)]" : endpoint.host
            proto.serverAddress = "\(displayHost):\(endpoint.port)"
            proto.providerConfiguration = configuration
            target.protocolConfiguration = proto
            target.localizedDescription = "Proxy IP"
            target.isEnabled = true
            target.isOnDemandEnabled = false
            try await target.saveToPreferences()
            try await target.loadFromPreferences()
            manager = target
            cleanRetired()
            notice = nil
            try target.connection.startVPNTunnel()
            refreshStatus()
        } catch {
            refreshStatus()
            report((error as? AppProblem) ?? .session)
        }
    }
    func rotate() async {
        guard !rotating && ready else { return }
        if let lastRotation, Date().timeIntervalSince(lastRotation) < 5 {
            notice = AppNotice(text: "Подождите несколько секунд перед повтором.", failed: false)
            return
        }
        rotating = true
        defer { rotating = false }
        do {
            let raw: String
            do { raw = try PrivateRotationVault.get() } catch { throw AppProblem.storage }
            guard let url = try SettingsForm.validatedRotation(raw) else { throw AppProblem.link }
            lastRotation = Date()
            let code = try await ManualRotation.send(to: url)
            notice = AppNotice(text: "Провайдер ответил HTTP \(code). Смена IP не проверялась.", failed: false)
        } catch { report((error as? AppProblem) ?? .rotationNetwork) }
    }
    func report(_ error: AppProblem) {
        notice = AppNotice(text: error.errorDescription ?? "Не удалось выполнить действие.", failed: true)
    }
}
