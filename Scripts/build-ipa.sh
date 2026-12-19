#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/prepare.sh
output="$(mktemp -d)"
trap 'rm -rf "$output"' EXIT
xcodebuild -project ProxyIP.xcodeproj -scheme ProxyIP -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$output/DerivedData" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO build
app="$output/DerivedData/Build/Products/Release-iphoneos/ProxyIP.app"
mkdir -p "$output/Payload" out
ditto "$app" "$output/Payload/ProxyIP.app"
(cd "$output" && COPYFILE_DISABLE=1 /usr/bin/zip -q -X -r artifact.ipa Payload)
python3 Scripts/verify-ipa.py "$output/artifact.ipa" --require-mach-tools
mv "$output/artifact.ipa" out/ProxyIP-0.1.0-unsigned.ipa
(cd out && shasum -a 256 ProxyIP-0.1.0-unsigned.ipa > ProxyIP-0.1.0-unsigned.ipa.sha256)
