#!/bin/bash
# Post-restart 15a: verify a deliberate Finder copy to ordinary guest home.
# No app launch, termination, permission changes or rebuild.
set -euo pipefail
base=/Users/personal/sg14-testbench
app="$base/StageGuardTestbench.app"
exe="$app/Contents/MacOS/StageGuard"
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
rev=36c115a8db568831f2074faa375aa6cf3a75971a
manifest=b2f52ba945b3beb800dbf198cd4a2bbe481d12efaac1d630656b4660d57b8cb2
hash=9e1bae699b694c333ddb48bb19fb432bb2968f91b48228d463608dc194a91b94
witness=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/StageGuardInputWitness.app
fail() { echo "HOME ARTIFACT BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
case "${1:-}" in
prepare)
    sw_vers
    sysctl kern.boottime
    pgrep -afil StageGuard || true
    if [[ -d "$witness" ]]; then
        echo "WITNESS METADATA"
        /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$witness/Contents/Info.plist"
        /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$witness/Contents/Info.plist"
        codesign -d -r- "$witness" 2>&1
        codesign --verify --strict "$witness"
    fi
    [[ ! -e "$base" && ! -L "$base" ]] || fail "home destination already exists; do not overwrite"
    echo "PREPARE PASS: home destination absent; Finder copy permitted"
    ;;
verify)
    [[ -d "$base" && ! -L "$base" && -d "$app" && ! -L "$app" ]] || fail "expected actual home directory and bundle"
    [[ "$(digest "$exe")" == "$hash" ]] || fail "pinned executable mismatch"
    codesign --verify --strict --verbose=2 -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$app"
    [[ "$(digest "$base/source-manifest")" == "$manifest" && "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == "$rev" ]] || fail "pinned manifest mismatch"
    [[ "$(cat "$base/revision")" == "$rev" ]] || fail "stored revision mismatch"
    [[ "$(wc -l <"$base/source-manifest" | tr -d ' ')" == 6 ]] || fail "manifest entry count"
    work="$(mktemp -d /tmp/sg15-home-evidence.XXXXXX)"
    echo "EVIDENCE $work"
    while read -r expected path; do
        case "$path" in
            /tmp/sg14-testbench/Policy.swift|/tmp/sg14-testbench/TestbenchRecoveryApprovalProvider.swift|/tmp/sg14-testbench/main.swift|/tmp/sg14-testbench/StageGuardTestbench.app/Contents/Info.plist)
                actual="$base/${path#/tmp/sg14-testbench/}";;
            Sources/RecoverySessionPolicy.swift|Sources/MacStage.swift)
                actual="$root/$path"
                if [[ ! -f "$actual" ]]; then
                    actual="$work/$(basename "$path")"
                    curl --fail --location --proto-default https --output "$actual" "raw.githubusercontent.com/bilinsun02/stageguard/095a5bb7bd6fe6cb649544e502012de613ee79de/$path"
                fi;;
            *) fail "unexpected manifest path $path";;
        esac
        [[ "$expected" =~ ^[0-9a-f]{64}$ && "$(digest "$actual")" == "$expected" ]] || fail "source mismatch $actual"
        echo "SOURCE PASS $path"
    done <"$base/source-manifest"
    printf 'REVISION=%s MANIFEST=%s EXECUTABLE=%s\n' "$rev" "$manifest" "$hash"
    pgrep -afil StageGuard || true
    echo "VERIFY PASS: exact signed home artifact; no launch"
    ;;
*) fail "usage: prepare or verify";;
esac
