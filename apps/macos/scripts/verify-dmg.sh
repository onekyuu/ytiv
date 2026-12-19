#!/bin/bash
set -euo pipefail
image=${1:?Pass a DMG path}
[[ -s "$image" ]] || { echo "Missing DMG: $image" >&2; exit 1; }
scripts=$(cd "$(dirname "$0")" && pwd)
mount=$(mktemp -d)
mounted=false
cleanup() {
  if [[ $mounted == true ]]; then hdiutil detach "$mount" -quiet; fi
  rmdir "$mount"
}
trap cleanup EXIT
hdiutil verify "$image" -quiet
hdiutil attach "$image" -readonly -nobrowse -mountpoint "$mount" -quiet
mounted=true
[[ -L "$mount/Applications" && $(readlink "$mount/Applications") == /Applications ]]
app="$mount/Ytiv.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ $(basename "$image") == "Ytiv-$version.dmg" ]]
[[ -s "$mount/安装说明.txt" ]]
bash "$scripts/verify-release.sh" "$app"
[[ -z $(find "$mount" \( -name '*.xctest' -o -name 'settings.json' -o -name 'node_modules' -o -name 'YtivTestPad.app' \) -print -quit) ]]
echo "Verified Ytiv $version in the mounted disk image."
