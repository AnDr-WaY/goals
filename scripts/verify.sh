#!/bin/bash
# verify.sh - post-build verification for the Goals app and GoalsWidget extension.
#
# Usage:
#   scripts/verify.sh
#
# Runs read-only checks and prints one PASS / FAIL / WARN line per check.
# Exits non-zero when any check FAILs. Step 6 (logs) is informational only
# and never FAILs. Nothing is installed, registered or started by this script.
#
# Steps:
#   1. swift test in Packages/GoalsCore and Packages/WidgetViews
#      (scratch path .build-verify inside each package)
#   2. scripts/build.sh with DERIVED_DATA_PATH=build/DerivedData-verify;
#      Goals.app must exist and embed Contents/PlugIns/GoalsWidget.appex
#   3. Entitlements of the appex: FAIL if com.apple.security.app-sandbox is
#      present; the signing identifier (codesign -dv) is printed
#   4. AppIntents metadata: FAIL if no Metadata.appintents exists in the appex
#   5. Registration: pluginkit lists com.andrway.goals.widget (WARN if the
#      app was not installed/registered yet - see scripts/install.sh)
#   6. Informational logs of the last 10 minutes (log show): GoalsWidget
#      process lines, chronod lines mentioning com.andrway.goals, and
#      sandbox deny lines mentioning goals.json. Counts + first 10 lines.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PASS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0

# Prints a PASS line and bumps the PASS counter.
pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf 'PASS: %s\n' "$*"
}

# Prints a FAIL line and bumps the FAIL counter.
fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf 'FAIL: %s\n' "$*"
}

# Prints a WARN line and bumps the WARN counter.
warn() {
  WARN_COUNT=$((WARN_COUNT + 1))
  printf 'WARN: %s\n' "$*"
}

# Prints an informational line (never affects the exit code).
info() {
  printf 'INFO: %s\n' "$*"
}

TMP_VERIFY="$(mktemp -d)"
trap 'rm -rf "$TMP_VERIFY"' EXIT

echo "=== Step 1/6: swift test (GoalsCore, WidgetViews) ==="
for pkg in GoalsCore WidgetViews; do
  pkg_log="$TMP_VERIFY/swifttest-$pkg.log"
  set +e
  (cd "Packages/$pkg" && swift test --scratch-path .build-verify) >"$pkg_log" 2>&1
  pkg_status=$?
  set -e
  if [ "$pkg_status" -eq 0 ]; then
    pass "step 1: swift test Packages/$pkg passed (--scratch-path .build-verify)"
  else
    fail "step 1: swift test Packages/$pkg failed (exit $pkg_status)"
  fi
  grep -E "Executed [0-9]+ tests|error:" "$pkg_log" | tail -n 5 || true
  if [ "$pkg_status" -ne 0 ]; then
    tail -n 30 "$pkg_log" || true
  fi
done

echo "=== Step 2/6: scripts/build.sh (DERIVED_DATA_PATH=build/DerivedData-verify) ==="
build_log="$TMP_VERIFY/build.log"
set +e
DERIVED_DATA_PATH=build/DerivedData-verify scripts/build.sh >"$build_log" 2>&1
build_status=$?
set -e
tail -n 30 "$build_log" || true

APP=""
if [ -d "build/DerivedData-verify/Build/Products" ]; then
  APP="$(find build/DerivedData-verify/Build/Products -maxdepth 2 -name 'Goals.app' -type d 2>/dev/null | head -n 1 || true)"
fi
APPEX=""
if [ -n "$APP" ]; then
  APPEX="$APP/Contents/PlugIns/GoalsWidget.appex"
fi

if [ "$build_status" -ne 0 ]; then
  fail "step 2: scripts/build.sh failed (exit $build_status)"
elif [ -z "$APP" ]; then
  fail "step 2: Goals.app not found under build/DerivedData-verify/Build/Products"
elif [ ! -d "$APPEX" ]; then
  fail "step 2: GoalsWidget.appex missing at $APPEX"
else
  pass "step 2: build succeeded, Goals.app embeds GoalsWidget.appex ($APPEX)"
fi

echo "=== Step 3/6: appex entitlements (no app sandbox) ==="
if [ -z "$APPEX" ] || [ ! -d "$APPEX" ]; then
  fail "step 3: cannot check entitlements - appex missing (see step 2)"
else
  ent_file="$TMP_VERIFY/entitlements.txt"
  codesign -d --entitlements - "$APPEX" >"$ent_file" 2>&1 || true
  cat "$ent_file" || true
  if grep -q 'com.apple.security.app-sandbox' "$ent_file"; then
    fail "step 3: com.apple.security.app-sandbox entitlement present in GoalsWidget.appex"
  else
    pass "step 3: no com.apple.security.app-sandbox entitlement in GoalsWidget.appex"
  fi
  identifier_line="$(codesign -dv "$APPEX" 2>&1 | grep '^Identifier=' | head -n 1 || true)"
  if [ -n "$identifier_line" ]; then
    info "step 3: $identifier_line"
  else
    warn "step 3: could not read Identifier via codesign -dv"
  fi
fi

echo "=== Step 4/6: AppIntents metadata in appex ==="
if [ -z "$APPEX" ] || [ ! -d "$APPEX" ]; then
  fail "step 4: cannot check Metadata.appintents - appex missing (see step 2)"
else
  metadata_path="$(find "$APPEX" -name 'Metadata.appintents' 2>/dev/null | head -n 1 || true)"
  if [ -n "$metadata_path" ]; then
    pass "step 4: Metadata.appintents found at $metadata_path"
  else
    fail "step 4: no Metadata.appintents inside $APPEX"
  fi
fi

echo "=== Step 5/6: widget registration (pluginkit) ==="
plugin_line="$(pluginkit -m -p com.apple.widgetkit-extension -v 2>/dev/null | grep 'com.andrway.goals.widget' | head -n 1 || true)"
if [ -n "$plugin_line" ]; then
  pass "step 5: pluginkit lists com.andrway.goals.widget: $plugin_line"
else
  warn "step 5: com.andrway.goals.widget not registered yet - run scripts/install.sh"
fi

echo "=== Step 6/6: recent logs (informational, last 10 minutes) ==="

# 6a: lines from the widget extension process itself.
raw_a="$TMP_VERIFY/log-goalswidget.raw"
filtered_a="$TMP_VERIFY/log-goalswidget.txt"
log show --last 10m --predicate 'process == "GoalsWidget"' --style compact >"$raw_a" 2>/dev/null || true
grep -v -e '^Filtering the log data' -e '^Timestamp' "$raw_a" >"$filtered_a" || true
count_a="$(wc -l <"$filtered_a" | tr -d ' ')"
info "step 6a: process == GoalsWidget lines in last 10m: $count_a"
head -n 10 "$filtered_a" || true

# 6b: chronod lines mentioning our bundle id (timeline/session activity).
raw_b="$TMP_VERIFY/log-chronod.raw"
filtered_b="$TMP_VERIFY/log-chronod.txt"
log show --last 10m --predicate 'process == "chronod" AND eventMessage CONTAINS "com.andrway.goals"' --style compact >"$raw_b" 2>/dev/null || true
grep -v -e '^Filtering the log data' -e '^Timestamp' "$raw_b" >"$filtered_b" || true
count_b="$(wc -l <"$filtered_b" | tr -d ' ')"
info "step 6b: chronod lines containing com.andrway.goals in last 10m: $count_b"
head -n 10 "$filtered_b" || true

# 6c: sandbox deny lines mentioning the shared store file.
raw_c="$TMP_VERIFY/log-sandbox.raw"
filtered_c="$TMP_VERIFY/log-sandbox.txt"
log show --last 10m --predicate 'eventMessage CONTAINS "deny(1)" AND eventMessage CONTAINS "goals.json"' --style compact >"$raw_c" 2>/dev/null || true
grep -v -e '^Filtering the log data' -e '^Timestamp' "$raw_c" >"$filtered_c" || true
count_c="$(wc -l <"$filtered_c" | tr -d ' ')"
info "step 6c: sandbox deny lines containing goals.json in last 10m: $count_c"
head -n 10 "$filtered_c" || true

printf 'SUMMARY: PASS=%s FAIL=%s WARN=%s\n' "$PASS_COUNT" "$FAIL_COUNT" "$WARN_COUNT"
if [ "$FAIL_COUNT" -gt 0 ]; then
  exit 1
fi
exit 0