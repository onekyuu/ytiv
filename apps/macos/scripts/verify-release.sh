#!/bin/bash
set -euo pipefail

app=${1:?Pass the path to Ytiv.app}
info="$app/Contents/Info.plist"
read_plist() { plutil -extract "$1" raw "$info"; }
fail() { echo "Release check failed: $*" >&2; exit 1; }
[[ $(read_plist CFBundleIdentifier) == local.ytiv.mac ]] || fail "bundle ID"
if [[ -n "${YTIV_RELEASE:-}${YTIV_GOOGLE_CLIENT_ID:-}${YTIV_GOOGLE_CLIENT_SECRET:-}" ]]; then
  node "$(dirname "$0")/../../../.github/scripts/artifacts.mjs" google mac
  [[ $(read_plist YtivGoogleClientID) == "${YTIV_GOOGLE_CLIENT_ID:-}" ]] ||
    fail "macOS YTIV_GOOGLE_CLIENT_ID does not match the application"
  [[ $(read_plist YtivGoogleClientSecret) == "${YTIV_GOOGLE_CLIENT_SECRET:-}" ]] ||
    fail "macOS YTIV_GOOGLE_CLIENT_SECRET does not match the application"
fi
[[ $(read_plist CFBundleShortVersionString) =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version"
[[ $(read_plist CFBundleVersion) =~ ^[1-9][0-9]*$ ]] || fail "build number"
[[ -n $(read_plist NSCalendarsFullAccessUsageDescription) ]] || fail "calendar permission text"
[[ $(read_plist LSMinimumSystemVersion) == 14.0 ]] || fail "deployment target"
verify_universal() {
  local archs
  archs=" $(lipo -archs "$1") "
  [[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]] || fail "missing universal architecture"
}
verify_universal "$app/Contents/MacOS/Ytiv"
icon=$(read_plist CFBundleIconFile) || fail "missing app icon"
[[ -s "$app/Contents/Resources/${icon%.icns}.icns" ]] || fail "icon file"

host="$app/Contents/Helpers/YtivHost"
[[ -x "$host" ]] || fail "missing executable YtivHost"
verify_universal "$host"
identity=$(cat "$(dirname "$0")/signing.sha1")
[[ $identity =~ ^[0-9A-F]{40}$ ]] || fail "invalid signing certificate fingerprint"
requirement="certificate leaf = H\"$identity\""
codesign --verify --strict --all-architectures -R="identifier local.ytiv.mac.host and $requirement" "$host"
codesign --verify --strict --all-architectures --deep -R="identifier local.ytiv.mac and $requirement" "$app"
if env -u YTIV_GOOGLE_CLIENT_SECRET "$host" chrome-extension://untrusted/ </dev/null; then fail "invalid origin accepted"; fi

extension="$app/Contents/Resources/ChromeExtension"
for file in manifest.json popup.html popup.js worker.js blocked.html blocked.css icon-32.png icon-64.png icon-128.png blocked.js handshake.js native.js sites.js protocol.js; do
  [[ -s "$extension/$file" ]] || fail "missing bundled Chrome file: $file"
done
[[ $(plutil -extract manifest_version raw "$extension/manifest.json") == 3 ]] || fail "Chrome manifest"
if [[ -n "${YTIV_RELEASE:-}" ]]; then
  node "$(dirname "$0")/../../../.github/scripts/artifacts.mjs" extension "$extension"
  [[ $(read_plist CFBundleShortVersionString) == "${YTIV_BASE:?}" ]] || fail "release version"
  [[ $(read_plist CFBundleVersion) == "${YTIV_BUILD:?}" ]] || fail "release build number"
fi
[[ $(plutil -extract version raw "$extension/manifest.json") == "${YTIV_NUMERIC:-$(read_plist CFBundleShortVersionString)}" ]] || fail "extension version"
