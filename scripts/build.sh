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
# The configuration just built comes first: a DerivedData path that also holds
# another configuration must not make this line report that other copy.
if [ -d "$DERIVED/Build/Products/$CONFIG/Goals.app" ]; then
  APP="$DERIVED/Build/Products/$CONFIG/Goals.app"
else
  APP="$(find "$DERIVED/Build/Products" -maxdepth 2 -name "Goals.app" -type d 2>/dev/null | head -n 1 || true)"
fi
if [ -n "$APP" ]; then
  echo "APP: $ROOT/$APP"
else
  echo "APP: (not found under $DERIVED/Build/Products)"
fi
echo "exit code: $STATUS (log: $LOG)"
# xcodebuild's RegisterWithLaunchServices step also registers the built copy (and its
# widget) with LaunchServices/PlugInKit. Copies under build/ are never launched or
# used from there (AGENTS.md): scripts/install.sh keeps ~/Applications current, and
# stale build registrations are listed by install.sh / verify.sh with their removal
# command. Informational only.
if [ -n "$APP" ] && [ "$STATUS" -eq 0 ] && command -v pluginkit >/dev/null 2>&1; then
  BUILT_APPEX="$ROOT/$APP/Contents/PlugIns/GoalsWidget.appex"
  if pluginkit -m -D -p com.apple.widgetkit-extension -v 2>/dev/null | grep -qF "$BUILT_APPEX"; then
    echo "note: this build copy is registered with PlugInKit ($BUILT_APPEX); remove with: pluginkit -r \"$BUILT_APPEX\""
  fi
fi
exit "$STATUS"