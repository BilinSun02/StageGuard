#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then echo "Witness requires macOS." >&2; exit 1; fi
APP="$PWD/build/StageGuardInputWitness.app"
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -swift-version 5 -O -framework AppKit Tools/InputWitness.swift -o "$APP/Contents/MacOS/StageGuardInputWitness"
cp Tools/InputWitness-Info.plist "$APP/Contents/Info.plist"
# Separate disposable app. No TCC grants, no modification of StageGuard signing.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built: $APP"
