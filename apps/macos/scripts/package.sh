#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
identity=$(cat scripts/signing.sha1)
if ! security find-identity -p codesigning | grep -F " $identity " >/dev/null; then
  echo "Missing Ytiv signing identity in Keychain. See docs/macos-development.md." >&2
  exit 1
fi
node ../../.github/scripts/artifacts.mjs google mac
chrome=../../extensions/chrome
output="$PWD/build/distribution"
mkdir -p "$output"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [[ ! -x "$chrome/node_modules/.bin/tsc" ]]; then
  env -u YTIV_GOOGLE_CLIENT_SECRET npm --prefix "$chrome" ci --ignore-scripts --no-audit --no-fund
fi
env -u YTIV_GOOGLE_CLIENT_SECRET npm --prefix "$chrome" test
version_settings=()
if [[ -n "${YTIV_RELEASE:-}" ]]; then
  version_settings=("MARKETING_VERSION=${YTIV_BASE:?}" "CURRENT_PROJECT_VERSION=${YTIV_BUILD:?}")
fi
xcodebuild -quiet -project Ytiv.xcodeproj -scheme Ytiv -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$work/DerivedData" \
  "YTIV_GOOGLE_CLIENT_ID=${YTIV_GOOGLE_CLIENT_ID:-}" \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' CODE_SIGNING_ALLOWED=NO ${version_settings[@]+"${version_settings[@]}"} build

stage="$work/image"
app="$stage/Ytiv.app"
mkdir "$stage"
ditto --norsrc "$work/DerivedData/Build/Products/Release/Ytiv.app" "$app"
codesign --force --timestamp=none --sign "$identity" --identifier local.ytiv.mac.host \
  "$app/Contents/Helpers/YtivHost"
codesign --force --timestamp=none --sign "$identity" "$app"
ln -s /Applications "$stage/Applications"
cp scripts/安装说明.txt "$stage/"
bash scripts/verify-release.sh "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
name="Ytiv-$version.dmg"
hdiutil create -quiet -volname "Ytiv $version" -srcfolder "$stage" \
  -fs HFS+ -format UDZO "$work/$name"
bash scripts/verify-dmg.sh "$work/$name"
mv -f "$work/$name" "$output/$name"
(cd "$output" && shasum -a 256 "$name" > "$name.sha256")
echo "DMG: $output/$name"
