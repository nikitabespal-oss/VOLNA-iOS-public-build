import Darwin
import Foundation
import Network
import NetworkExtension

enum TunnelIssue: LocalizedError {
    case setup, credentials, endpoint, portClosed, pipe, engine, timedOut, stopped, busy

    var errorDescription: String? {
        switch self {
        case .setup: return "Проверь адрес и порт HTTP-прокси."
        case .credentials: return "Не удалось прочитать данные входа. Сохрани профиль заново."
        case .endpoint: return "Не удалось определить адрес прокси."
        case .portClosed: return "Прокси не принял TCP-соединение. Проверь адрес, порт и сеть."
        case .pipe: return "Не удалось открыть пакетный канал iOS."
        case .engine: return "Пакетный движок остановился."
        case .timedOut: return "Туннель не успел запуститься. Проверь адрес и сеть."
        case .stopped: return "Подключение остановлено."
        case .busy: return "Предыдущее подключение ещё не завершено."
        }
    }
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue = DispatchQueue(label: "proxyip.tunnel.lifecycle")
    private let worker = DispatchQueue(label: "proxyip.tunnel.native", qos: .userInitiated)
    private var current: Session?

    private final class Session {
        var start: ((Error?) -> Void)?
        var stops: [() -> Void] = []
        var probe: NWConnection?
        var pipe: PacketPipe?
        var nativeRunning = false
        var stopping = false
        init(_ start: @escaping (Error?) -> Void) { self.start = start }
    }

    override func startTunnel(options: [String : NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        queue.async {
            guard self.current == nil else { completionHandler(TunnelIssue.busy); return }
            let s = Session(completionHandler)
            self.current = s
            do {
                guard let proto = self.protocolConfiguration as? NETunnelProviderProtocol,
                      let dictionary = proto.providerConfiguration else { throw TunnelIssue.setup }
                let endpoint = try Endpoint(config: dictionary)
                self.check(s, endpoint: endpoint, host: endpoint.host, resolved: false)
                self.queue.asyncAfter(deadline: .now() + 16) { [weak self, weak s] in
                    guard let self, let s, self.current === s, s.start != nil, !s.stopping else { return }
                    self.fail(s, .timedOut)
                }
            } catch {
                self.fail(s, (error as? TunnelIssue) ?? .setup)
            }
        }
    }

    private func check(_ s: Session, endpoint: Endpoint, host: String, resolved: Bool) {
        // No external IP check. Only contact the endpoint the owner entered.
        let networkHost = Network.NWEndpoint.Host(host)
        let connection = NWConnection(host: networkHost, port: endpoint.port, using: .tcp)
        s.probe = connection
        connection.stateUpdateHandler = { [weak self, weak s, weak connection] state in
            guard let self, let s, let connection, self.current === s, !s.stopping, s.probe === connection else { return }
            switch state {
            case .ready:
                var ip = Self.numeric(networkHost)
                if case let .hostPort(actual, _)? = connection.currentPath?.remoteEndpoint {
                    ip = Self.numeric(actual) ?? ip
                }
                self.cancelPreflight(s)
                if let ip {
                    self.startNative(s, endpoint: endpoint, numeric: ip)
                } else if !resolved {
                    // Not all path types expose the concrete peer address. In that case resolve on
                    // a utility queue BEFORE installing VPN DNS and re-check the selected numeric endpoint.
                    DispatchQueue.global(qos: .utility).async {
                        let address = Self.resolve(host)
                        self.queue.async {
                            guard self.current === s && !s.stopping else { return }
                            if let address { self.check(s, endpoint: endpoint, host: address, resolved: true) }
                            else { self.fail(s, .endpoint) }
                        }
                    }
                } else { self.fail(s, .endpoint) }
            case .failed, .cancelled: self.fail(s, .portClosed)
            default: break
            }
        }
        connection.start(queue: queue)
    }

    private static func resolve(_ host: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var results: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &results) == 0, let head = results else { return nil }
        defer { freeaddrinfo(head) }
        var cursor: UnsafeMutablePointer<addrinfo>? = head
        while let result = cursor {
            let item = result.pointee
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if (item.ai_family == AF_INET || item.ai_family == AF_INET6),
               getnameinfo(item.ai_addr, item.ai_addrlen, &buffer, socklen_t(NI_MAXHOST), nil, 0, NI_NUMERICHOST) == 0 {
                let text = String(cString: buffer)
                if !text.contains("%") { return text }
            }
            cursor = item.ai_next
        }
        return nil
    }

    private static func numeric(_ host: Network.NWEndpoint.Host) -> String? {
        let bytes: Data
        let family: Int32
        switch host {
        case .ipv4(let a): bytes = a.rawValue; family = AF_INET
        case .ipv6(let a): bytes = a.rawValue; family = AF_INET6
        default: return nil
        }
        var storage = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let ok = bytes.withUnsafeBytes { raw -> Bool in
            guard let p = raw.baseAddress else { return false }
            return inet_ntop(family, p, &storage, socklen_t(INET6_ADDRSTRLEN)) != nil
        }
        return ok ? String(cString: storage) : nil
    }

    private func startNative(_ s: Session, endpoint: Endpoint, numeric: String) {
        do {
            let pipe = try PacketPipe(flow: packetFlow, queue: queue)
            s.pipe = pipe
            let fd = pipe.engineFD
            let command = endpoint.command(numeric: numeric, fd: fd)
            s.nativeRunning = true
            worker.async {
                _ = command.withCString { tun2proxy_run_with_cli_args($0, UInt16(PacketPipe.mtu), false) }
                // Rust has --close-fd-on-drop false: only this code owns this socket, also on parse errors.
                Darwin.close(fd)
                self.queue.async {
                    guard self.current === s else { return }
                    s.nativeRunning = false
                    if s.stopping { self.finish(s) }
                    else { self.fail(s, .engine) }
                }
            }
            pipe.probe(onReady: { [weak self, weak s] in
                guard let self, let s, self.current === s, !s.stopping else { return }
                self.applyRoutes(s, numeric: numeric)
            }, onError: { [weak self, weak s] in
                guard let self, let s, self.current === s, !s.stopping else { return }
                self.fail(s, .pipe)
            })
        } catch { fail(s, .pipe) }
    }

    private func applyRoutes(_ s: Session, numeric: String) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: numeric)
        let ipv4 = NEIPv4Settings(addresses: [PacketPipe.local], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        let ipv6 = NEIPv6Settings(addresses: ["fd1b:59de:49ba::2"], networkPrefixLengths: [126])
        ipv6.includedRoutes = [NEIPv6Route.default()]
        settings.ipv4Settings = ipv4
        settings.ipv6Settings = ipv6
        settings.mtu = NSNumber(value: PacketPipe.mtu)
        let dns = NEDNSSettings(servers: [PacketPipe.dns])
        dns.matchDomains = [""]
        settings.dnsSettings = dns
        setTunnelNetworkSettings(settings) { error in
            self.queue.async {
                guard self.current === s, !s.stopping, let done = s.start else { return }
                guard error == nil, s.nativeRunning else { self.fail(s, .pipe); return }
                s.pipe?.beginForwarding()
                s.start = nil
                done(nil)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.async {
            guard let s = self.current else { completionHandler(); return }
            s.stops.append(completionHandler)
            guard !s.stopping else { return }
            s.stopping = true
            let start = s.start
            s.start = nil
            start?(TunnelIssue.stopped)
            self.teardown(s)
        }
    }

    private func cancelPreflight(_ s: Session) {
        s.probe?.stateUpdateHandler = nil
        s.probe?.cancel()
        s.probe = nil
    }

    private func fail(_ s: Session, _ error: TunnelIssue) {
        guard current === s, !s.stopping else { return }
        s.stopping = true
        if let done = s.start { s.start = nil; done(error) }
        else { cancelTunnelWithError(error) }
        teardown(s)
    }

    private func teardown(_ s: Session) {
        cancelPreflight(s)
        s.pipe?.shutdown()
        if s.nativeRunning { signalStop(s) } else { finish(s) }
    }

    private func signalStop(_ s: Session) {
        guard current === s, s.stopping, s.nativeRunning else { return }
        // Stop can race the native library registering its cancel token. Retry only until registered.
        if tun2proxy_stop() != 0 {
            queue.asyncAfter(deadline: .now() + .milliseconds(50)) { self.signalStop(s) }
        }
    }

    private func finish(_ s: Session) {
        guard current === s, !s.nativeRunning else { return }
        s.pipe?.shutdown()
        s.pipe = nil
        current = nil
        let stops = s.stops
        s.stops = []
        stops.forEach { $0() }
    }
}

private struct Endpoint {
    let host: String
    let port: Network.NWEndpoint.Port
    private let userInfo: String

    init(config: [String: Any]) throws {
        guard var h = config["host"] as? String, let p = config["port"] as? Int,
              (1...65535).contains(p), let port = Network.NWEndpoint.Port(rawValue: UInt16(p)) else { throw TunnelIssue.setup }
        if h.hasPrefix("[") && h.hasSuffix("]") {
            h = String(h.dropFirst().dropLast())
            guard IPv6Address(h) != nil else { throw TunnelIssue.setup }
        }
        guard !h.isEmpty, h.utf8.count <= 253, !h.contains("%") else { throw TunnelIssue.setup }
        if IPv6Address(h) == nil && IPv4Address(h) == nil {
            let valid = h.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
                !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-"
                    && label.utf8.allSatisfy { Self.letterDigit($0) || $0 == 45 }
            }
            let numericDotted = h.contains(".") && h.utf8.allSatisfy { (48...57).contains($0) || $0 == 46 }
            guard valid && !numericDotted else { throw TunnelIssue.setup }
        }
        self.host = h
        self.port = port
        if config["credentialID"] != nil {
            guard let id = config["credentialID"] as? String, UUID(uuidString: id) != nil,
                  let c = try? ProxyCredentialVault.read(id: id),
                  !c.username.contains(":"), Self.validSecret(c.username, maxBytes: 1024), Self.validSecret(c.password, maxBytes: 4096)
            else { throw TunnelIssue.credentials }
            userInfo = Self.escape(c.username) + ":" + Self.escape(c.password) + "@"
        } else { userInfo = "" }
    }

    func command(numeric: String, fd: Int32) -> String {
        let address = numeric.contains(":") ? "[" + numeric + "]" : numeric
        // Everything interpolated is numeric or RFC3986-unreserved/percent encoded. Never log this string.
        return "t2p --proxy 'http://" + userInfo + address + ":\(port.rawValue)' --tun-fd \(fd) "
            + "--close-fd-on-drop false -6 --dns virtual --virtual-dns-pool 198.18.0.0/15 "
            + "--dns-addr 1.1.1.1 --verbosity off --max-sessions 128"
    }

    private static func validSecret(_ s: String, maxBytes: Int) -> Bool {
        !s.isEmpty && s.utf8.count <= maxBytes && !s.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    private static func letterDigit(_ c: UInt8) -> Bool {
        (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c)
    }

    private static func escape(_ value: String) -> String {
        var result: [UInt8] = []
        let hex = Array("0123456789ABCDEF".utf8)
        for c in value.utf8 {
            if letterDigit(c) || [45,46,95,126].contains(c) { result.append(c) }
            else { result += [37, hex[Int(c >> 4)], hex[Int(c & 15)]] }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
