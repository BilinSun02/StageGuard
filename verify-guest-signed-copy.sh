#!/bin/bash
# SG-CONTROL-POLICY-13b: verify already signed scratch candidate; no signing or app transition.
set -euo pipefail
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
source=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de/build/StageGuard.app
inventory=/tmp/sg11e-retry/inventory
fail() { echo "SIGNING BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'; }
original() {
    local data result
    data="$("$inventory" original)"
    printf 'ORIGINAL INVENTORY\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 16667 ]] || fail "original singleton changed"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$old" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$old/Contents/MacOS/StageGuard" ]] || fail "original path mismatch"
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat /tmp/sg11d-isolated/old-digest)" ]] || fail "original executable changed"
    result="$("$old/Contents/MacOS/StageGuard" --control status)"
    printf '%s\n' "$result"
    for field in result=ok pid=16667 revision=b475c2fd3546af8767bc45fe727908796b0caa0b mode=paused generation=12 baselineReady=false timerActive=false pending=false probeStopped=true; do
        printf '%s\n' "$result" | grep -Eq "(^| )$field( |$)" || fail "missing status field $field"
    done
    [[ "$("$inventory" probe)" == 0 ]] || fail "diagnostic probe running"
}
[[ -x "$inventory" ]] || fail "verified helper missing"
original
[[ ! "$old" -ef "$source" ]] || fail "source is original"
[[ "$(digest "$source/Contents/MacOS/StageGuard")" == c35e1c154b0b8e5add6a28b2eae93370c8129e3f0b0a818b7913e2ca5abf10d5 ]] || fail "candidate digest mismatch"
codesign --verify --strict "$old"
codesign --verify --strict "$source"
req="$(requirement "$old")"
[[ -n "$req" ]] || fail "original designated requirement missing"
prior=/tmp/sg13-sign.xD5tLz
trial="$prior/StageGuard.app"
[[ -d "$trial" && ! "$trial" -ef "$old" && ! "$trial" -ef "$source" ]] || fail "wrong scratch bundle"
[[ -s "$prior/original-cert0" ]] || fail "prior certificate evidence missing"
identity=3C517723307F1994BFDD33DC5391BD47E4CB6B9C
[[ "$(shasum -a 1 "$prior/original-cert0" | awk '{print toupper($1)}')" == "$identity" ]] || fail "prior leaf certificate mismatch"
work="$(mktemp -d /tmp/sg13-verify.XXXXXX)"
echo "SIGNING VERIFICATION EVIDENCE=$work"
codesign --verify --strict --verbose=2 "$trial"
[[ "$(requirement "$trial")" == "$req" ]] || fail "designated requirement differs"
codesign --verify --strict --verbose=2 -R "=$req" "$old"
codesign --verify --strict --verbose=2 -R "=$req" "$trial"
codesign -d --extract-certificates="$work/trial-cert" "$trial"
cmp "$prior/original-cert0" "$work/trial-cert0" || fail "trial leaf certificate differs"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$trial/Contents/Info.plist")" == local.stageguard ]] || fail "wrong trial bundle ID"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$trial/Contents/Info.plist")" == StageGuard ]] || fail "wrong trial executable"
printf '%s\n' "$req" >"$work/requirement"
digest "$trial/Contents/MacOS/StageGuard" >"$work/trial-digest"
printf '%s\n' "$trial" >"$work/trial-path"
echo "SIGNED TRIAL SHA256=$(cat "$work/trial-digest")"
echo "MATCHING REQUIREMENT=$req"
original
codesign --verify --strict "$old"
[[ "$(requirement "$old")" == "$req" ]] || fail "original requirement changed"
echo "SIGNING VERIFICATION PASS: existing scratch signature and original requirement verified; no re-signing"
echo "SIGNING VERIFICATION EXIT=0"
