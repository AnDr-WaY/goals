#!/bin/bash
# install.sh — copy the built Goals.app to ~/Applications and register it
# (and its WidgetKit extension) with LaunchServices, then poll pluginkit.
# Usage: scripts/install.sh [path-to-built-app]
# Default source is build/DerivedData/Build/Products/Debug/Goals.app
# (falls back to the newest Goals.app anywhere under build/).
# Never uses sudo/killall; quitting a running instance is best-effort via
# AppleScript. Exit 1 if the widget is not discovered within 15 s.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ "${1:-}" != "" ]; then
  SRC="$1"
elif [ -d "build/DerivedData/Build/Products/Debug/Goals.app" ]; then
  SRC="build/DerivedData/Build/Products/Debug/Goals.app"
else
  SRC="$(find build -maxdepth 6 -name "Goals.app" -type d 2>/dev/null | head -n 1)"
fi
if [ -z "${SRC:-}" ] || [ ! -d "$SRC" ]; then
  echo "install.sh: built app not found (looked in build/, arg: ${1:-none}). Run scripts/build.sh first." >&2
  exit 1
fi

DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Goals.app"
mkdir -p "$DEST_DIR"

echo "==> quitting a running instance (best-effort)"
osascript -e 'quit app id "com.andrway.goals"' >/dev/null 2>&1 || true

echo "==> ditto $SRC -> $DEST"
rm -rf "$DEST"
ditto "$SRC" "$DEST"

echo "==> registering with LaunchServices"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$DEST"

echo "==> polling pluginkit for com.andrway.goals.widget (up to 15 s)"
FOUND=""
for _ in $(seq 1 15); do
  LINE="$(pluginkit -m -p com.apple.widgetkit-extension -v 2>/dev/null | grep "com.andrway.goals.widget" || true)"
  if [ -n "$LINE" ]; then
    FOUND="$LINE"
    break
  fi
  sleep 1
done

if [ -n "$FOUND" ]; then
  echo "FOUND com.andrway.goals.widget"
  echo "$FOUND"
else
  echo "NOT FOUND com.andrway.goals.widget (pluginkit did not list it within 15 s)"
  exit 1
fi

echo ""
echo "Next manual steps:"
echo "  1. Open the app:        scripts/open.sh   (or: open -a ~/Applications/Goals.app)"
echo "  2. Add the widget:      right-click the desktop -> Edit Widgets... -> search for «Цели» and add it"
echo "  3. Follow logs if needed: scripts/logs.sh"