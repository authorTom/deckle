#!/usr/bin/env bash
# Runs DeckleKit's tests against a real Deckle server with a throwaway library.
# Needs Node (for the server) and Swift. Extra arguments go to `swift test`.
set -euo pipefail
cd "$(dirname "$0")/../.."

library="$(mktemp -d)"
port="${DECKLE_TEST_PORT:-8099}"
export DECKLE_TEST_URL="http://127.0.0.1:$port" DECKLE_TEST_PASSWORD="test-password"

PORT="$port" DECKLE_SERVER_LIBRARY=true DECKLE_LIBRARY_DIR="$library" \
  DECKLE_LIBRARY_NAME="DeckleKit tests" DECKLE_PASSWORD="$DECKLE_TEST_PASSWORD" \
  node server/index.mjs >"$library.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true; rm -rf "$library" "$library.log"' EXIT

for _ in $(seq 50); do
  curl -fs "$DECKLE_TEST_URL/api/server-library" >/dev/null && break
  sleep 0.2
done

${SWIFT_TEST:-swift test --package-path ios/DeckleKit} "$@"
