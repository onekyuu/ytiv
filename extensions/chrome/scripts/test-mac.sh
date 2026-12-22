#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mac=../../apps/macos
mkdir -p "$mac/build"
build=(xcodebuild -project "$mac/Ytiv.xcodeproj" -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$mac/build")
if [[ ${1:-} == calendar ]]; then
  : "${YTIV_TEST_CALENDAR:?Name a dedicated test calendar}"
  folder=$(mktemp -d)
  trap 'rm -f "$folder/settings.json" "$folder/intervals.json"; rmdir "$folder"' EXIT
  export TEST_RUNNER_YTIV_PAIR_DIRECTORY="$folder"
  if [[ -n ${YTIV_PAIR_START:-} ]]; then
    export TEST_RUNNER_YTIV_PAIR_START="$YTIV_PAIR_START"
  fi
  TEST_RUNNER_YTIV_TEST_CALENDAR="$YTIV_TEST_CALENDAR" "${build[@]}" -scheme Ytiv test \
    -only-testing:YtivTests/LiveCalendarTests/testTwoCalendarSessionsWithABreak
  if [[ ! -s "$folder/intervals.json" ]]; then
    echo "Two timed events with a break are required." >&2
    exit 1
  fi
  export YTIV_TEST_PAIR=1
  target=AppInterceptionTests/testCalendarPairInMenuAndForeground
  ready='Open local.ytiv.testpad'
  pattern='calendar pair'
  log="$mac/build/calendar-pair.log"
elif [[ ${1:-} == dual ]]; then
  : "${YTIV_EDGE_EXE:?Specify the Microsoft Edge executable}"
  export YTIV_TEST_DUAL=1 TEST_RUNNER_YTIV_TEST_DUAL=1
  target=ProfileWindowTests/testManualWithoutCalendar
  ready='"edgeLastSync" StaticText'
  pattern='manual focus syncs'
  log="$mac/build/dual-connection.log"
elif [[ ${1:-} == connection ]]; then
  export YTIV_TEST_CONNECTION=1 TEST_RUNNER_YTIV_TEST_CONNECTION=1
  target=ProfileWindowTests/testChromeStatusFollowsSyncAndTimeoutWhileSettingsStayOpen
  ready='"chromeLastSync" StaticText'
  pattern='settings show Chrome'
  log="$mac/build/chrome-connection.log"
else
  export YTIV_TEST_CHROME=1 TEST_RUNNER_YTIV_TEST_CHROME=1
  target=ProfileWindowTests/testChromeUnlockPinsTheRequestedSite
  ready='"blockedTarget" StaticText'
  pattern='real native host'
  log="$mac/build/phase7-live.log"
fi
: > "$log"
"${build[@]}" -scheme YtivUI test -only-testing:"YtivUITests/$target" > "$log" 2>&1 &
runner=$!
for i in {1..120}; do
  if grep -Fq "$ready" "$log"; then break; fi
  if ! kill -0 "$runner" 2>/dev/null; then tail -16 "$log"; exit 1; fi
  sleep 1
done
result=0
if grep -Fq "$ready" "$log"; then
  node --test --test-name-pattern="$pattern" tests/chrome.integration.js || result=1
else
  echo "Timed out waiting for Ytiv." >&2
  result=1
fi
wait "$runner" || result=1
tail -14 "$log"
exit "$result"
