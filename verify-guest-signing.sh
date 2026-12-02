#!/bin/bash
# SG-CONTROL-POLICY-13a: guest-only signing preflight; no singleton transition.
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
work="$(mktemp -d /tmp/sg13-sign.XXXXXX)"
echo "SIGNING EVIDENCE=$work"
# Derive the exact original signer from its embedded leaf certificate,
# not from a transcribed fingerprint or a possibly ambiguous identity name.
codesign -d --extract-certificates="$work/original-cert" "$old"
[[ -s "$work/original-cert0" ]] || fail "original signing certificate not extracted"
identity="$(shasum -a 1 "$work/original-cert0" | awk '{print toupper($1)}')"
[[ "$identity" =~ ^[0-9A-F]{40}$ ]] || fail "invalid certificate fingerprint"
security find-identity -v -p codesigning >"$work/identities"
grep -F "$identity" "$work/identities" || fail "original signing identity not available"
echo "ORIGINAL SIGNER=$identity"
trial="$work/StageGuard.app"
ditto "$source" "$trial"
[[ "$(digest "$trial/Contents/MacOS/StageGuard")" == "$(digest "$source/Contents/MacOS/StageGuard")" ]] || fail "scratch copy digest mismatch"
echo "SIGNING SCRATCH COPY=$trial"
# A normal expected guest keychain authentication prompt may be answered
# by the operator using the existing guest credential. No ACL changes.
codesign --force --sign "$identity" "$trial"
codesign --verify --strict --verbose=2 "$trial"
[[ "$(requirement "$trial")" == "$req" ]] || fail "designated requirement differs"
codesign --verify --strict -R "=$req" "$trial"
printf '%s\n' "$req" >"$work/requirement"
digest "$trial/Contents/MacOS/StageGuard" >"$work/trial-digest"
echo "SIGNED TRIAL SHA256=$(cat "$work/trial-digest")"
original
codesign --verify --strict "$old"
[[ "$(requirement "$old")" == "$req" ]] || fail "original requirement changed"
echo "SIGNING PASS: scratch candidate signed; matching designated requirement; original unchanged"
echo "SIGNING EXIT=0"
