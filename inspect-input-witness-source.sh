#!/bin/bash
# Read-only local source characterization. Do not run witness or read event log contents.
set -euo pipefail
root=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445
source="$root/tools/InputWitness.swift"
app="$root/build/StageGuardInputWitness.app"
exe="$app/Contents/MacOS/StageGuardInputWitness"
[[ -f "$source" && -f "$exe" ]] || { echo "WITNESS SOURCE BLOCKED: expected file missing"; exit 2; }
echo "SOURCE SHA256"
shasum -a 256 "$source"
echo "SOURCE GIT BLOB"
git hash-object "$source"
echo "SOURCE LINE COUNT"
wc -l "$source"
echo "LOCAL WITNESS SOURCE (first 240 lines; no runtime input data)"
sed -n '1,240p' "$source"
echo "BUNDLE ID AND SIGNATURE"
 /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist"
codesign --verify --strict "$app"
codesign -d -r- "$app" 2>&1
echo "CURRENT PROCESS INVENTORY"
pgrep -afil StageGuard || true
echo "LOG METADATA ONLY"
if [[ -f "$HOME/Library/Logs/StageGuardInputWitness.log" ]]; then
    stat -f 'size=%z modified=%Sm' "$HOME/Library/Logs/StageGuardInputWitness.log"
fi
echo "SOURCE INSPECTION COMPLETE: no launch, signal, input-log read or permission change"
