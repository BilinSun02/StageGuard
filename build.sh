#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo "Build requires macOS and Xcode Command Line Tools." >&2; exit 1; fi
if ! xcode-select -p >/dev/null 2>&1; then echo "Run xcode-select --install first." >&2; exit 1; fi
APP="$PWD/build/StageGuard.app"
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -swift-version 5 -O -framework AppKit -framework ApplicationServices -framework CoreGraphics Sources/Policy.swift Sources/MacStage.swift Sources/main.swift -o "$APP/Contents/MacOS/StageGuard"
cp Info.plist "$APP/Contents/Info.plist"
# Use a persistent local code-signing identity when explicitly supplied.
# An invalid identity fails the build; never silently fall back to ad-hoc signing.
SIGN_IDENTITY="${STAGEGUARD_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Built: $APP"
echo 'Launch with: open build/StageGuard.app'
