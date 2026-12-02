#!/bin/bash
# 15a post-restart diagnostic; read-only except normal System Settings navigation.
set -euo pipefail
base=/Users/personal/Downloads/sg14-testbench
app="$base/StageGuardTestbench.app"
exe="$app/Contents/MacOS/StageGuard"
witness=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/StageGuardInputWitness.app
inventory=/tmp/sg14b-reconciled/inventory
sw_vers
sysctl kern.boottime
echo "PROCESS INVENTORY"
pgrep -afil StageGuard || true
if [[ -x "$inventory" ]]; then
    for role in original testbench probe; do
        echo "INVENTORY $role"
        "$inventory" "$role"
    done
else
    echo "Previous inventory helper unavailable"
fi
echo "WITNESS PID 429 (historical report; not assumed live)"
ps -p 429 -o pid=,ppid=,lstart=,comm=,args= || true
if [[ -d "$witness" ]]; then
    echo "WITNESS BUNDLE METADATA"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$witness/Contents/Info.plist" || true
    /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$witness/Contents/Info.plist" || true
    codesign -d -r- "$witness" 2>&1 || true
    codesign --verify --strict "$witness" || true
else
    echo "Reported witness bundle path unavailable"
fi
echo "RELOCATED TESTBENCH ACCESS CHECK"
ls -ld "$base" "$app" "$base/source-manifest" 2>&1 || true
if shasum -a 256 "$base/source-manifest"; then
    echo "MANIFEST READABLE; expected b2f52ba945b3beb800dbf198cd4a2bbe481d12efaac1d630656b4660d57b8cb2"
else
    echo "MANIFEST NOT READABLE; do not interpret as digest mismatch"
fi
if [[ -f "$exe" ]]; then
    shasum -a 256 "$exe" || true
    codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$app" || true
fi
echo "OPENING NORMAL GUEST SETTINGS PANE"
open 'x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders'
echo "DIAGNOSTIC COMPLETE: no StageGuard process or permission changed"
