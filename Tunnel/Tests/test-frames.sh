#!/usr/bin/env bash
# Real packet-format tests; no entitlement, user profile, proxy, DNS, or external traffic.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$here/../PacketPipe.swift" "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'

enum TunnelIssue: Error { case pipe }

extension PacketPipe {
    static func testFrames() {
        var passed = 0
        func test(_ condition: Bool, _ why: String) {
            guard condition else { fatalError("Frame check failed: " + why) }
            passed += 1
        }
        let query = probePacket(0x217B)
        test(permits(query, family: AF_INET), "local bootstrap DNS A allowed")
        test(query.count == Int(query[3]), "IPv4 length")
        test(query.count - 20 == Int(query[25]), "UDP length")
        var sum = stride(from: 0, to: 20, by: 2).reduce(0) { $0 + 256 * Int(query[$1]) + Int(query[$1+1]) }
        while sum > 65535 { sum = (sum & 65535) + (sum >> 16) }
        test(sum == 65535, "IPv4 header checksum")
        test(!isProbeReply(query, nonce: 0x217B), "own query cannot report ready")
        var answer = query
        answer.replaceSubrange(12..<20, with: [10,77,0,1,10,77,0,2])
        answer.replaceSubrange(20..<24, with: [0,53,0xcf,9])
        answer[30] = 0x81; answer[31] = 0x80; answer[35] = 1
        test(isProbeReply(answer, nonce: 0x217B), "matching local A response")
        test(!isProbeReply(answer, nonce: 0x217C), "wrong transaction")
        answer[31] = 0x82
        test(!isProbeReply(answer, nonce: 0x217B), "resolver failure")
        var v4 = query
        v4[19] = 53
        test(!permits(v4, family: AF_INET), "no external UDP DNS")
        v4 = query; v4[22] = 1; v4[23] = 187
        test(!permits(v4, family: AF_INET), "no UDP 443")
        v4 = query; v4[9] = 6
        test(permits(v4, family: AF_INET), "IPv4 TCP")
        v4[6] = 0x20
        test(!permits(v4, family: AF_INET), "no fragments")
        var v6 = Data(repeating: 0, count: 60)
        v6[0] = 0x60; v6[6] = 6
        test(permits(v6, family: AF_INET6), "IPv6 TCP")
        test(!permits(v6, family: AF_INET), "wrong family")
        v6[6] = 17
        test(!permits(v6, family: AF_INET6), "no UDP direct over IPv6")
        test(!permits(Data(), family: AF_INET), "empty frame")
        test(!permits(Data([0x45]), family: AF_INET), "truncated frame")
        print("\(passed) packet-format and traffic-policy checks passed")
    }
}
PacketPipe.testFrames()
SWIFT
xcrun --sdk macosx swiftc -swift-version 5 -framework NetworkExtension "$work/main.swift" -o "$work/check"
"$work/check"
