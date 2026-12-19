#!/usr/bin/env bash
# Run from macOS to generate the Xcode project; neither Apple nor proxy credentials are needed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .tools Vendor
get_zip() {
  local url="$1" digest="$2" cache="$3"
  if [[ ! -f "$cache" ]] || ! printf '%s  %s\n' "$digest" "$cache" | shasum -a 256 -c - >/dev/null 2>&1; then
    curl --proto '=https' --proto-redir '=https' --tlsv1.2 --fail --location --silent --show-error --retry 3 "$url" -o "${cache}.partial"
    printf '%s  %s\n' "$digest" "${cache}.partial" | shasum -a 256 -c -
    mv "${cache}.partial" "$cache"
  fi
}
get_zip https://github.com/tun2proxy/tun2proxy/releases/download/v0.8.10/tun2proxy-aarch64-apple-ios-xcframework.zip 001d30d06ce5f5af300fd72d8a0dd5d1622017f49f2239031acc9e7655cc2a99 .tools/tun2proxy-0.8.10.zip
get_zip https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73 .tools/xcodegen-2.44.1.zip
unzip -oq .tools/tun2proxy-0.8.10.zip -d Vendor
unzip -oq .tools/xcodegen-2.44.1.zip -d .tools
.tools/xcodegen/bin/xcodegen generate --spec project.yml
