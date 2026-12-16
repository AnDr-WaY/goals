#!/bin/bash
# build.sh — regenerate the Xcode project and build Goals (app + widget).
# Usage: scripts/build.sh
#   CONFIG=Release scripts/build.sh          # build configuration (default Debug)
#   DERIVED_DATA_PATH=build/DerivedData-x scripts/build.sh
#                                            # where products go (default build/DerivedData)
# Full log: build/logs/build-<timestamp>.log. Prints the tail of the log,
# every error:/warning: line, and the resulting .app path.
# Exit code is xcodebuild's exit code.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-Debug}"
DERIVED="${DERIVED_DATA_PATH:-build/DerivedData}"
mkdir -p build/logs
LOG="build/logs/build-$(date +%Y%m%d-%H%M%S).log"

echo "==> xcodegen generate"
xcodegen generate

echo "==> xcodebuild (${CONFIG}) -> ${DERIVED}"
echo "==> log: ${LOG}"
set +e
xcodebuild -project Goals.xcodeproj -scheme Goals -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED" build >"$LOG" 2>&1
STATUS=$?
set -e

echo "----- tail of log -----"
tail -n 30 "$LOG" || true
echo "----- error:/warning: lines -----"
grep -E "error:|warning:" "$LOG" || echo "(none)"
echo "----- result -----"
APP="$(find "$DERIVED/Build/Products" -maxdepth 2 -name "Goals.app" 2>/dev/null | head -n 1)"
if [ -n "$APP" ]; then
  echo "APP: $ROOT/$APP"
else
  echo "APP: (not found under $DERIVED/Build/Products)"
fi
echo "exit code: $STATUS (log: $LOG)"
exit "$STATUS"