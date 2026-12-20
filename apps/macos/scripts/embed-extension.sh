#!/bin/bash
set -euo pipefail
chrome="$SRCROOT/../../extensions/chrome"
output="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/ChromeExtension"
# Debug builds can still run the Mac client before the first npm build.
if [[ ! -f "$chrome/dist/manifest.json" ]]; then
  if [[ "$CONFIGURATION" == Debug ]]; then exit 0; fi
  echo "error: Build extensions/chrome using npm ci and npm run build first." >&2
  exit 1
fi
mkdir -p "$output"
# Copy only the published assets and compiled modules, never stale files from dist.
for file in manifest.json popup.html blocked.html blocked.css icon-32.png icon-64.png icon-128.png; do
  /usr/bin/install -m 644 "$chrome/dist/$file" "$output/$file"
done
for source in "$chrome"/src/*.ts; do
  name=$(basename "$source" .ts)
  /usr/bin/install -m 644 "$chrome/dist/$name.js" "$output/$name.js"
done
