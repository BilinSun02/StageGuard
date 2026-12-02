#!/bin/bash
# 15kR: read-only identity reconciliation; never launch, pause, or alter a bundle.
set -euo pipefail
fail() { echo "IDENTITY BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
expected=e2366053c93069cd468a33a59cb2936e0100098a
reported=e2366053c93069cd468a33a59cb29360e010098a
inv="$base/readiness/inventory"
[[ -x "$inv" && -f "$exe" ]] || fail "missing artifacts"
data="$("$inv" testbench)"
[[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 9273 ]] || fail "running inventory mismatch"
[[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$tb" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$exe" ]] || fail "running path mismatch"
for role in original probe witness; do
    [[ "$("$inv" "$role")" == 0 ]] || fail "unexpected running $role"
done
echo "INVENTORY MATCH"
[[ "$(shasum -a 256 "$exe" | awk '{print $1}')" == 4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b ]] || fail "executable digest mismatch"
echo "EXECUTABLE DIGEST MATCH"
codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$tb" || fail "signature mismatch"
echo "SIGNATURE MATCH"
[[ "$(shasum -a 256 "$base/source-manifest" | awk '{print $1}')" == 43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd && "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == "$expected" ]] || fail "manifest mismatch"
echo "MANIFEST MATCH"
if [[ -f "$HOME/sg15j-sourcecheck/complete" ]]; then echo "15j COMPLETE MARKER PRESENT"; else echo "15j COMPLETE MARKER ABSENT"; fi
status="$("$exe" --control status)" || fail "status unavailable"
for item in result=ok command=status pid=9273 mode=paused generation=20 baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
    printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
done
echo "QUIESCENCE MATCH"
actual="$(printf '%s\n' "$status" | tr ' ' '\n' | sed -n 's/^revision=//p')"
if [[ "$actual" == "$expected" ]]; then
    echo "IDENTITY PASS: EXPECTED REVISION MATCH"
elif [[ "$actual" == "$reported" ]]; then
    echo "IDENTITY BLOCKED: REPORTED ALTERNATE REVISION MATCH"
    exit 2
else
    echo "IDENTITY BLOCKED: NEITHER REVISION MATCHES"
    exit 2
fi
