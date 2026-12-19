import Darwin
import Foundation
import NetworkExtension

/// All instance methods and descriptor events run on the provider's serial queue.
/// No private NetworkExtension file descriptors: one SOCK_DGRAM message == one raw IP packet.
final class PacketPipe {
    static let mtu = 1400
    static let local = "10.77.0.2"
    static let dns = "10.77.0.1"
    private let queue: DispatchQueue
    private let flow: NEPacketTunnelFlow
    private let fd: Int32
    let engineFD: Int32
    private var reader: DispatchSourceRead?
    private var active = true
    private var forwarding = false
    private let nonce = UInt16.random(in: 1...UInt16.max)
    private var ready: (() -> Void)?
    private var failure: (() -> Void)?
    private var buffer = [UInt8](repeating: 0, count: 65536)

    init(flow: NEPacketTunnelFlow, queue: DispatchQueue) throws {
        self.flow = flow
        self.queue = queue
        var fds = [Int32](repeating: -1, count: 2)
        guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &fds) == 0 else { throw TunnelIssue.pipe }
        fd = fds[0]
        engineFD = fds[1]
        // The native engine borrows engineFD; the provider closes it only after the C call returns.
        // Set both ends nonblocking for Darwin kqueue/Tokio. Do not rely on a child inheriting them.
        for socket in fds {
            let flags = fcntl(socket, F_GETFL, 0)
            var one: Int32 = 1
            guard flags >= 0, fcntl(socket, F_SETFL, flags | O_NONBLOCK) == 0,
                  fcntl(socket, F_SETFD, FD_CLOEXEC) == 0,
                  setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
                for socket in fds { Darwin.close(socket) }
                throw TunnelIssue.pipe
            }
        }
        // Bursts, especially from TCP, need more space than the Darwin UNIX-dgram default.
        var size: Int32 = 256 * 1024
        for socket in fds {
            _ = setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
            _ = setsockopt(socket, SOL_SOCKET, SO_SNDBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        }
    }

    /// The reserved-name A query is answered entirely inside the native virtual resolver.
    func probe(onReady: @escaping () -> Void, onError: @escaping () -> Void) {
        ready = onReady
        failure = onError
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let retainedFD = fd
        source.setCancelHandler { Darwin.close(retainedFD) }
        source.setEventHandler { [weak self] in self?.drain() }
        reader = source
        source.resume()
        if !sendPacket(Self.probePacket(nonce)) { onError() }
    }

    func beginForwarding() {
        guard active && !forwarding else { return }
        forwarding = true
        readFromSystem()
    }

    func shutdown() {
        guard active else { return }
        active = false
        forwarding = false
        ready = nil
        failure = nil
        if let source = reader { source.cancel(); reader = nil }
        else { Darwin.close(fd) }
    }

    private func sendPacket(_ packet: Data) -> Bool {
        guard active, !packet.isEmpty else { return false }
        let length = packet.withUnsafeBytes { bytes -> Int in
            guard let base = bytes.baseAddress else { return -1 }
            while true {
                let sent = Darwin.send(fd, base, bytes.count, 0)
                if sent >= 0 || errno != EINTR { return sent }
            }
        }
        if length == packet.count { return true }
        // Backpressure is normal on a datagram device; drop a packet and let TCP retransmit.
        if length < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == ENOBUFS) { return false }
        failure?()
        return false
    }

    private func readFromSystem() {
        guard active && forwarding else { return }
        flow.readPackets { [weak self] packets, protocols in
            guard let self else { return }
            self.queue.async {
                guard self.active && self.forwarding else { return }
                for (packet, proto) in zip(packets, protocols) {
                    if packet.count <= Self.mtu && Self.permits(packet, family: proto.int32Value) {
                        _ = self.sendPacket(packet)
                    }
                }
                self.readFromSystem()
            }
        }
    }

    private func drain() {
        guard active else { return }
        var packets = [Data]()
        var families = [NSNumber]()
        // Bound each turn so a busy tunnel cannot starve lifecycle events.
        let descriptor = fd
        for _ in 0..<64 {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                Darwin.recv(descriptor, raw.baseAddress!, raw.count, 0)
            }
            if count < 0 && errno == EINTR { continue }
            if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) { break }
            guard count > 0 else { failure?(); return }
            let packet = Data(buffer[0..<count])
            if let callback = ready, Self.isProbeReply(packet, nonce: nonce) {
                ready = nil
                callback()
            } else if forwarding, count <= Self.mtu {
                let version = buffer[0] >> 4
                guard version == 4 || version == 6 else { continue }
                packets.append(packet)
                families.append(NSNumber(value: version == 4 ? AF_INET : AF_INET6))
            }
        }
        if !packets.isEmpty && !flow.writePackets(packets, withProtocols: families) { failure?() }
    }

    /// Only TCP and DNS to this tunnel's resolver have a transport in this HTTP-only client.
    /// No raw upstream UDP, fragment forwarding, external DNS bypass, or QUIC fallback.
    static func permits(_ p: Data, family: Int32) -> Bool {
        guard let first = p.first else { return false }
        if family == AF_INET, first >> 4 == 4, p.count >= 20 {
            let h = Int(first & 15) * 4
            guard h >= 20, p.count >= h, (Int(p[6]) << 8 | Int(p[7])) & 0x3fff == 0 else { return false }
            if p[9] == 6 { return p.count >= h + 20 }
            return p[9] == 17 && p.count >= h + 8 && p[h+2] == 0 && p[h+3] == 53
                && p[16] == 10 && p[17] == 77 && p[18] == 0 && p[19] == 1
        }
        // IPv6 TCP with no extension chain is supported. Anything else fails closed.
        return family == AF_INET6 && first >> 4 == 6 && p.count >= 60 && p[6] == 6
    }

    private static func probePacket(_ id: UInt16) -> Data {
        // IPv4 10.77.0.2:53001 -> 10.77.0.1:53, standard UDP A query; IPv4 UDP checksum 0 is legal.
        var payload: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xff), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 7]
        payload.append(contentsOf: "startup".utf8)
        payload.append(7)
        payload.append(contentsOf: "invalid".utf8)
        payload.append(contentsOf: [0, 0, 1, 0, 1])
        let n = 20 + 8 + payload.count
        var ip: [UInt8] = [0x45, 0, 0, UInt8(n), 0x01, 0, 0x40, 0, 64, 17, 0, 0, 10, 77, 0, 2, 10, 77, 0, 1]
        var sum = stride(from: 0, to: 20, by: 2).reduce(0) { $0 + Int(ip[$1]) * 256 + Int(ip[$1+1]) }
        while sum > 65535 { sum = (sum & 65535) + (sum >> 16) }
        sum = ~sum & 65535
        ip[10] = UInt8(sum >> 8)
        ip[11] = UInt8(sum & 255)
        return Data(ip + [0xcf, 0x09, 0, 53, 0, UInt8(8 + payload.count), 0, 0] + payload)
    }

    private static func isProbeReply(_ p: Data, nonce: UInt16) -> Bool {
        guard p.count >= 40, p[0] >> 4 == 4, p[9] == 17, p[12...19].elementsEqual([10,77,0,1,10,77,0,2]) else { return false }
        let h = Int(p[0] & 15) * 4
        guard h >= 20, p.count >= h + 20 else { return false }
        return p[h] == 0 && p[h+1] == 53 && p[h+2] == 0xcf && p[h+3] == 9
            && p[h+8] == UInt8(nonce >> 8) && p[h+9] == UInt8(nonce & 255)
            && p[h+10] & 0x80 != 0 && p[h+11] & 15 == 0 && (p[h+14] != 0 || p[h+15] != 0)
    }
}
