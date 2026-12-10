#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
test "$(uname -s)" = Darwin
mkdir -p build
# Do not reuse any prior output or touch the installed candidate.
mkdir -m 700 build/direct-recovery
APP="$PWD/build/direct-recovery/StageGuard Direct Experiment.app"
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -swift-version 5 -D STAGEGUARD_DIRECT_EXPERIMENT \
  -framework AppKit -framework ApplicationServices -framework CoreGraphics \
  Sources/Policy.swift Sources/MacStage.swift Experiments/DirectRecovery/main.swift \
  -o "$APP/Contents/MacOS/DirectRecovery"
cp Experiments/DirectRecovery/Info.plist "$APP/Contents/Info.plist"
echo "Built (not yet development-signed): $APP"
