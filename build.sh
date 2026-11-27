#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo "Build requires macOS and Xcode Command Line Tools." >&2; exit 1; fi
if ! xcode-select -p >/dev/null 2>&1; then echo "Run xcode-select --install first." >&2; exit 1; fi
APP="$PWD/build/StageGuard.app"
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -swift-version 5 -O -framework AppKit -framework ApplicationServices -framework CoreGraphics Sources/Policy.swift Sources/MacStage.swift Sources/main.swift -o "$APP/Contents/MacOS/StageGuard"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built: $APP"
echo 'Launch with: open build/StageGuard.app'
