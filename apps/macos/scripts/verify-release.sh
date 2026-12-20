#!/bin/bash
set -euo pipefail

app=${1:?Pass the path to Ytiv.app}
info="$app/Contents/Info.plist"
read_plist() { plutil -extract "$1" raw "$info"; }
fail() { echo "Release check failed: $*" >&2; exit 1; }
[[ $(read_plist CFBundleIdentifier) == local.ytiv.mac ]] || fail "bundle ID"
[[ $(read_plist CFBundleShortVersionString) =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version"
[[ $(read_plist CFBundleVersion) =~ ^[1-9][0-9]*$ ]] || fail "build number"
[[ -n $(read_plist NSCalendarsFullAccessUsageDescription) ]] || fail "calendar permission text"
[[ $(read_plist LSMinimumSystemVersion) == 14.0 ]] || fail "deployment target"
lipo "$app/Contents/MacOS/Ytiv" -verify_arch arm64 x86_64
icon=$(read_plist CFBundleIconFile) || fail "missing app icon"
[[ -s "$app/Contents/Resources/${icon%.icns}.icns" ]] || fail "icon file"

host="$app/Contents/Helpers/YtivHost"
[[ -x "$host" ]] || fail "missing executable YtivHost"
lipo "$host" -verify_arch arm64 x86_64
codesign --verify --strict "$host"
codesign --verify --strict --deep "$app"
if "$host" chrome-extension://untrusted/ </dev/null; then fail "invalid origin accepted"; fi

extension="$app/Contents/Resources/ChromeExtension"
for file in manifest.json popup.html popup.js worker.js blocked.html blocked.css icon-32.png icon-64.png icon-128.png blocked.js handshake.js native.js sites.js protocol.js; do
  [[ -s "$extension/$file" ]] || fail "missing bundled Chrome file: $file"
done
[[ $(plutil -extract manifest_version raw "$extension/manifest.json") == 3 ]] || fail "Chrome manifest"
if [[ -n "${YTIV_RELEASE:-}" ]]; then
  node "$(dirname "$0")/../../../.github/scripts/artifacts.mjs" extension "$extension"
  codesign -dv "$app" 2>&1 | grep '^Signature=adhoc$' || fail "unexpected signing identity"
  [[ $(read_plist CFBundleShortVersionString) == "${YTIV_BASE:?}" ]] || fail "release version"
  [[ $(read_plist CFBundleVersion) == "${YTIV_BUILD:?}" ]] || fail "release build number"
fi
[[ $(plutil -extract version raw "$extension/manifest.json") == "${YTIV_NUMERIC:-$(read_plist CFBundleShortVersionString)}" ]] || fail "extension version"
