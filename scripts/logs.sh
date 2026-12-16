#!/bin/bash
# logs.sh — stream unified logs for the Goals app, its widget, and chronod
# messages mentioning our bundle ids.
# Predicate (see below): app/widget subsystems, the Goals processes, or
# chronod (the widget daemon) messages containing "com.andrway.goals".
# Extra args are passed through to `log stream`, e.g. scripts/logs.sh --level debug
set -euo pipefail

PREDICATE='(subsystem == "com.andrway.goals") OR (subsystem == "com.andrway.goals.widget") OR (process == "Goals") OR (process == "GoalsWidget") OR ((process == "chronod") AND (eventMessage CONTAINS[c] "com.andrway.goals"))'

echo "==> log stream --style compact --predicate:"
echo "    $PREDICATE" >&2
exec log stream --style compact --predicate "$PREDICATE" "$@"