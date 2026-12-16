#!/bin/bash
# install.sh — copy the built Goals.app to ~/Applications and register it
# (and its WidgetKit extension) with LaunchServices, then poll pluginkit.
# Usage: scripts/install.sh [path-to-built-app]
# Default source is build/DerivedData/Build/Products/Debug/Goals.app
# (falls back to the most recently modified Goals.app anywhere under build/).
# Never uses sudo/killall; quitting a running instance is best-effort via
# AppleScript (waited for, up to 5 s). Exit 1 if the widget is not discovered
# within 15 s. Never launches anything from build/: use scripts/open.sh after.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ "${1:-}" != "" ]; then
  SRC="$1"
elif [ -d "build/DerivedData/Build/Products/Debug/Goals.app" ]; then
  SRC="build/DerivedData/Build/Products/Debug/Goals.app"
else
  # Most recently modified copy (newest build), not whatever find lists first.
  SRC="$(find build -maxdepth 6 -name "Goals.app" -type d -exec stat -f '%m%t%N' {} + 2>/dev/null | sort -rn | head -n 1 | cut -f2- || true)"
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
# Let it finish quitting (willTerminate flushes pending edits) before its bundle is
# replaced under it; never killed, only waited for.
for _ in $(seq 1 20); do
  pgrep -xq Goals 2>/dev/null || break
  sleep 0.25
done
if pgrep -xq Goals 2>/dev/null; then
  echo "WARNING: Goals is still running 5 s after the quit request; replacing its bundle anyway"
fi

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
  # Every xcodebuild registers its own copy (build/DerivedData-*), and PlugInKit
  # resolves by registration time: stale copies compete with (and can supersede) the
  # installed one. List them with the removal command; nothing is removed here.
  OTHERS="$(pluginkit -m -D -p com.apple.widgetkit-extension -v 2>/dev/null | grep -F "com.andrway.goals.widget" | grep -v -F "$DEST/Contents/PlugIns/GoalsWidget.appex" || true)"
  if [ -n "$OTHERS" ]; then
    echo "WARNING: other registrations of com.andrway.goals.widget exist (stale build copies?):"
    echo "$OTHERS" | sed 's/^/  /'
    echo "  remove each with: pluginkit -r <Path>"
  fi
else
  echo "NOT FOUND com.andrway.goals.widget (pluginkit did not list it within 15 s)"
  exit 1
fi

echo ""
echo "Next manual steps:"
echo "  1. Open the app:        scripts/open.sh   (or: open -a ~/Applications/Goals.app)"
echo "  2. Add the widget:      right-click the desktop -> Edit Widgets... -> search for «Цели» and add it"
echo "  3. Follow logs if needed: scripts/logs.sh"