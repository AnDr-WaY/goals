#!/bin/bash
# open.sh — open the installed Goals app, then trigger its editor deep link.
# Assumes scripts/install.sh has placed the app in ~/Applications.
set -euo pipefail

open -a "$HOME/Applications/Goals.app"
open "goals://editor"