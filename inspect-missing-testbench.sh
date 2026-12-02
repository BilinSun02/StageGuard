#!/bin/bash
# 15a incident: read-only guest inventory and bundle discovery. No launch or termination.
set -euo pipefail
inventory=/tmp/sg14b-reconciled/inventory
expected=/private/tmp/sg14-testbench/StageGuardTestbench.app
hash=9e1bae699b694c333ddb48bb19fb432bb2968f91b48228d463608dc194a91b94
req='=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"'
echo "GUEST OS"; sw_vers
[[ -x "$inventory" ]] || { echo "DISCOVERY BLOCKED: inventory helper missing"; exit 2; }
for role in original testbench probe; do
    echo "INVENTORY $role"
    "$inventory" "$role"
done
data="$("$inventory" testbench)"
count="$(printf '%s\n' "$data" | sed -n '1p')"
if [[ "$count" == 1 ]]; then
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    bundle="$(printf '%s\n' "$data" | sed -n '3p')"
    exe="$(printf '%s\n' "$data" | sed -n '4p')"
    [[ "$pid" =~ ^[0-9]+$ ]] || exit 2
    echo "RUNNING PID=$pid BUNDLE=$bundle EXECUTABLE=$exe"
    ps -p "$pid" -o pid=,comm=,args=
    echo "OPEN EXECUTABLE MAPPINGS"
    /usr/sbin/lsof -nP -a -p "$pid" -d txt 2>/dev/null | head -n 25 || true
    if [[ -d "$bundle" && -f "$exe" ]]; then
        echo "RUNNING BUNDLE EXISTS"
        shasum -a 256 "$exe"
        codesign --verify --strict -R "$req" "$bundle" || true
    else
        echo "RUNNING BUNDLE OR EXECUTABLE MISSING"
    fi
elif [[ "$count" != 0 ]]; then
    echo "DISCOVERY BLOCKED: ambiguous testbench inventory"; exit 2
fi
echo "EXPECTED PATH"
ls -ld /private/tmp/sg14-testbench "$expected" 2>&1 || true
echo "SOURCE AND BUILD EVIDENCE"
for p in /tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de /tmp/sg14b-reconciled/manifest /tmp/sg15a-ready/pid /tmp/sg15a-ready/launch.permissions /tmp/sg14-testbench/source-manifest; do
    ls -ld "$p" 2>&1 || true
done
echo "SEARCH GUEST HOME, APPLICATIONS, TMP (including Trash when accessible)"
# Do not follow symlinks or search controller volumes.
while IFS= read -r candidate; do
    echo "FOUND $candidate"
    file="$candidate/Contents/MacOS/StageGuard"
    if [[ -f "$file" ]]; then
        actual="$(shasum -a 256 "$file" | awk '{print $1}')"
        echo "EXECUTABLE SHA256=$actual"
        if [[ "$actual" == "$hash" ]] && codesign --verify --strict -R "$req" "$candidate"; then
            echo "EXACT SIGNED MATCH=$candidate"
        fi
    fi
done < <(find "$HOME" /Applications /private/tmp -type d -iname '*stageguard*testbench*.app' -prune -print 2>/dev/null)
echo "DISCOVERY COMPLETE: report inventory and matches; no state changes"
