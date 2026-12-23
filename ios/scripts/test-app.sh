#!/usr/bin/env bash
# Runs the app's UI tests in a simulator, against a real server with a demo
# library. Needs Xcode and Node. Screenshots go to ios/build/screenshots.
#
#   ios/scripts/test-app.sh [iPhone|iPad] [extra xcodebuild arguments]
set -euo pipefail
cd "$(dirname "$0")/../.."

kind="${1:-iPhone}"
shift || true
port="${DECKLE_DEMO_PORT:-8095}"
shots="$PWD/ios/build/screenshots/$kind"
mkdir -p "$shots"

# The newest simulator of that kind.
device="$(xcrun simctl list devices available -j | node -e '
  const { devices } = JSON.parse(require("fs").readFileSync(0))
  const ios = Object.keys(devices).filter((k) => k.includes("iOS")).sort((a, b) => b.localeCompare(a, "en", { numeric: true }))
  const found = ios.flatMap((k) => devices[k]).find((d) => d.name.startsWith(process.argv[1]))
  if (!found) process.exit(1)
  console.log(found.udid)' "$kind")"

node ios/scripts/demo-server.mjs "$port" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for _ in $(seq 100); do
  curl -fs "http://127.0.0.1:$((port + 1))/ready" >/dev/null && break
  sleep 0.2
done

build=(-project ios/Deckle.xcodeproj -scheme Deckle -destination "id=$device" -derivedDataPath ios/build/derived)

# A cold simulator takes minutes to start, so it does that during the build.
xcrun simctl boot "$device" 2>/dev/null || true
xcodebuild build-for-testing -quiet "${build[@]}" "$@"
xcrun simctl bootstatus "$device" >/dev/null
xcrun simctl status_bar "$device" override --time "09:41" --batteryState charged --batteryLevel 100 --cellularBars 4 || true

# TEST_RUNNER_ is how xcodebuild passes a variable on to the tests.
TEST_RUNNER_DECKLE_DEMO_PORT="$port" TEST_RUNNER_DECKLE_SCREENSHOTS="$shots" \
  xcodebuild test-without-building "${build[@]}" "$@"
