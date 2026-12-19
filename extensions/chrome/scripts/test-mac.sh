#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export YTIV_TEST_CHROME=1
mac=../../apps/macos
log="$mac/build/phase7-live.log"
mkdir -p "$mac/build"
: > "$log"
TEST_RUNNER_YTIV_TEST_CHROME=1 xcodebuild -project "$mac/Ytiv.xcodeproj" -scheme YtivUI \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$mac/build" test \
  -only-testing:YtivUITests/ProfileWindowTests/testChromeUnlockPinsTheRequestedSite > "$log" 2>&1 &
runner=$!
for i in {1..120}; do
  if grep -q '"blockedTarget" StaticText' "$log"; then break; fi
  if ! kill -0 "$runner" 2>/dev/null; then tail -16 "$log"; exit 1; fi
  sleep 1
done
result=0
node --test --test-name-pattern="real native host" tests/chrome.integration.js || result=1
wait "$runner" || result=1
tail -14 "$log"
exit "$result"
