#!/bin/bash
# Invoke from the designated guest graphical login session only.
set -euo pipefail
cd "$(dirname "$0")/../.."
test "$(uname -s)" = Darwin
test "$#" -eq 4
for n in "$@"; do [[ "$n" =~ ^[1-9][0-9]*$ ]]; done
APP="$PWD/build/direct-recovery/StageGuard Direct Experiment.app"
test -f "$APP/Contents/MacOS/DirectRecovery"
test ! -e "$PWD/build/direct-recovery/attempt.log"
# Existing guest development identity only; no fallback, creation, trust,
# keychain configuration, permission request or installed-bundle modification.
codesign --force --sign 'stageguard local development' "$APP"
codesign --verify --strict --verbose=2 "$APP"
codesign -d --verbose=4 "$APP"
codesign -d -r- "$APP"
# Background LaunchServices launch: select the known Chess fixture within 10 s.
open -g -n "$APP" --args --attempt "$@"
