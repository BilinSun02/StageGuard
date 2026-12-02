#!/bin/bash
# Read-only witness characterization. Never launch or signal the witness.
set -euo pipefail
root=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445
app="$root/build/StageGuardInputWitness.app"
exe="$app/Contents/MacOS/StageGuardInputWitness"
[[ -f "$exe" ]] || { echo "WITNESS BLOCKED: executable unavailable"; exit 2; }
codesign --verify --strict "$app"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist"
echo "WITNESS PROCESS INVENTORY"
pgrep -afil StageGuard || true
echo "WITNESS SOURCE REFERENCES (local checkout, excluding generated files)"
find "$root" -maxdepth 4 \( -name build -o -name .git -o -name .build \) -prune -o -type f \( -name '*.swift' -o -name '*.sh' -o -name '*.md' -o -name '*.plist' \) -print0 |
  xargs -0 grep -nE 'StageGuardInputWitness|local\.stageguard\.inputwitness' | head -n 80 || true
echo "WITNESS EMBEDDED DIAGNOSTIC STRINGS"
LC_ALL=C /usr/bin/strings -a "$exe" | grep -Ei 'witness|paused|observe|listen.only|CGEventTap|CGEventPost|AXUIElement|LaunchAgent|\.log|--status|--control' | head -n 100 || true
echo "WITNESS IMPORTED SYMBOLS (capabilities, not proof of behavior)"
/usr/bin/nm -u "$exe" 2>/dev/null | grep -Ei 'CGEvent|AXUIElement|IOHID|NSWorkspace|FileHandle' | head -n 80 || true
echo "WITNESS LOG FILE NAMES ONLY"
if [[ -d "$HOME/Library/Logs" ]]; then
    find "$HOME/Library/Logs" -maxdepth 2 -type f \( -iname '*stageguard*' -o -iname '*witness*' \) -print
fi
echo "WITNESS DISCOVERY COMPLETE: no process or permission changed"
