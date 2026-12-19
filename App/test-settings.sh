#!/usr/bin/env bash
# Native Foundation / Network tests on a Mac. No requests, profiles, or Keychain writes.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func valid(_ host: String, _ port: String, _ name: String = "", _ password: String = "") -> Bool {
    var form = SettingsForm()
    form.host = host; form.port = port; form.username = name; form.password = password
    return (try? form.validatedEndpoint()) != nil
}
func accepts(_ str: String) -> Bool {
    do { return try SettingsForm.validatedRotation(str) != nil } catch { return false }
}
let cases: [(String, Bool)] = [
    ("DNS", valid("edge.example.invalid", "8080")),
    ("IPv4", valid("192.0.2.1", "1")),
    ("IPv6", valid("[2001:db8::1]", "65535")),
    ("unbracketed IPv6", valid("2001:db8::7", "80")),
    ("brackets only on IPv6", !valid("[edge.example.invalid]", "80")),
    ("basic auth with colon in password", valid("edge.example.invalid", "80", "tester", "part:part")),
    ("reject URL as host", !valid("https://example.invalid", "80")),
    ("reject port in host", !valid("example.invalid:80", "80")),
    ("reject extra separator", !valid("example..invalid", "80")),
    ("reject numeric invalid IPv4", !valid("999.999.999.999", "80")),
    ("reject high port", !valid("host", "65536")),
    ("reject zero port", !valid("host", "0")),
    ("reject missing username", !valid("host", "80", "", "sample")),
    ("reject malformed username", !valid("host", "80", "foo:bar", "sample")),
    ("accept HTTPS GET link", accepts("https://provider.invalid/rotate?token=sample")),
    ("blank link optional", (try? SettingsForm.validatedRotation("   ")) == nil),
    ("reject cleartext token", !accepts("http://provider.invalid/rotate?token=sample")),
    ("reject credentials in URL", !accepts("https://name:password@provider.invalid")),
    ("reject fragment", !accepts("https://provider.invalid/rotate#other")),
    ("reject spaces", !accepts("https://provider.invalid/rotate token")),
    ("reject excessive port", !accepts("https://provider.invalid:99999/rotate"))
]
let failed = cases.filter { !$0.1 }.map { $0.0 }
guard failed.isEmpty else { fatalError("Validation failures: " + failed.joined(separator: ", ")) }
print("\(cases.count) endpoint and URL validation checks passed")
SWIFT
xcrun --sdk macosx swiftc -target "$(uname -m)-apple-macosx14.0" "$root/Shared/ProxyCredentials.swift" "$root/App/Endpoint.swift" "$out/main.swift" -o "$out/check"
"$out/check"
