#!/bin/bash
# 15az: offline constructed-event conversion; no native dispatch or posting.
set -euo pipefail
fail() { echo "15AZ BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
inv="$base/readiness/inventory"
check_paused() {
    local data role status item
    [[ -x "$inv" && -f "$exe" && -f "$HOME/sg15j-sourcecheck/complete" && -f "$HOME/sg15l-sourcecheck/complete" && -f "$HOME/sg15m-sourcecheck/complete" ]] || fail "missing prior artifacts"
    data="$("$inv" testbench)" || fail "inventory unavailable"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 9273 ]] || fail "running inventory mismatch"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$tb" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$exe" ]] || fail "running path mismatch"
    for role in original probe witness; do
        [[ "$("$inv" "$role")" == 0 ]] || fail "unexpected running $role"
    done
    [[ "$(shasum -a 256 "$exe" | awk '{print $1}')" == 4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b ]] || fail "executable digest mismatch"
    codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$tb" || fail "signature mismatch"
    [[ "$(shasum -a 256 "$base/source-manifest" | awk '{print $1}')" == 43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd && "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == e2366053c93069cd468a33a59cb2936e0100098a ]] || fail "manifest mismatch"
    status="$("$exe" --control status)" || fail "status unavailable"
    printf '%s\n' "$status"
    for item in result=ok command=status pid=9273 revision=e2366053c93069cd468a33a59cb2936e0100098a mode=paused generation=20 baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
        printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
    done
    echo "PINNED PAUSED IDENTITY AND QUIESCENCE MATCH"
}
umask 077
[[ $# == 0 ]] || fail "no arguments"
check_paused
prior="$HOME/sg15ay-preparation"
app="$prior/StageGuardReleaseObservationContrast.app"
[[ -d "$prior/15ay-run-once" && ! -L "$prior/15ay-run-once" && ! -e "$prior/runtime-arm" && ! -L "$prior/runtime-arm" && -f "$prior/lifecycle.log" && ! -L "$prior/lifecycle.log" && -f "$prior/identity" && ! -L "$prior/identity" ]] || fail "15ay consumed evidence"
[[ "$(stat -f '%Lp %Su' "$prior/lifecycle.log")" == '600 personal' ]] || fail "15ay log owner/mode"
[[ "$(shasum -a 256 "$prior/lifecycle.log" | awk '{print $1}')" == d257488a54d65440018b888d80e2036df9789a16e508525faf681e50ebd796aa ]] || fail "15ay lifecycle digest"
[[ "$(sed -n '1p' "$prior/identity")" == ee39a5bbc9eabca9d61193667fdbbcc7303ee607 && "$(sed -n '2p' "$prior/identity")" == d2a89da9d899d4d51049e2d067f1f1f658d207aea86d5e45e3b422935ed2e4b2 ]] || fail "15ay saved identity"
codesign --verify --strict -R '=identifier "local.stageguard.releaseobservationcontrast"' "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep -Fx 'CDHash=ee39a5bbc9eabca9d61193667fdbbcc7303ee607'
[[ "$(shasum -a 256 "$app/Contents/MacOS/StageGuardReleaseObservationContrast" | awk '{print $1}')" == d2a89da9d899d4d51049e2d067f1f1f658d207aea86d5e45e3b422935ed2e4b2 ]] || fail "15ay executable identity"
grep -Fxq '15AY FIRST SUBMISSION REFUSAL reason=submission.viewRejected' "$prior/lifecycle.log" || fail "15ay refusal"
grep -Fxq '15AY RELEASE OBSERVATION attempted=true fallbackRan=true fallbackCompleted=true processSelf=1 sessionSelf=1 sessionOther=0 viewOwn=0' "$prior/lifecycle.log" || fail "15ay release observation"
grep -Fxq '15AY HANDLER received=0 exact=false foreign=0 identityMismatch=2 orderMismatch=1 geometryMismatch=0' "$prior/lifecycle.log" || fail "15ay handler"
if pgrep -fl '/StageGuardReleaseObservationContrast[.]app/Contents/MacOS/StageGuardReleaseObservationContrast($| )'; then
    fail "15ay fixture still running"
else
    rc=$?
    [[ "$rc" == 1 ]] || fail "15ay process check"
fi
for f in "$prior/window-before.log" "$prior/window-after.log" "$prior/window-final.log"; do
    [[ -f "$f" && ! -L "$f" ]] || fail "15ay missing snapshot"
done
for phase in after final; do
    if cmp -s "$prior/window-before.log" "$prior/window-$phase.log"; then
        echo "15AY SNAPSHOT $phase MATCH"
    else
        echo "15AY SNAPSHOT $phase DIFF"
        diff -u "$prior/window-before.log" "$prior/window-$phase.log" || true
    fi
done
echo "15AZ PRIOR CONSUMED EVIDENCE MATCH"
work="$HOME/sg15az-offline"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve previous run"
mkdir -m 700 "$work"
revision=212149cecd30a3343aa12efd34e199640412dad9
curl --fail --location --output "$work/source.swift" "https://raw.githubusercontent.com/BilinSun02/StageGuard/$revision/Tools/ContinuousDragOfflineBridgeContrast/main.swift"
[[ "$(git hash-object "$work/source.swift")" == a3886949a183b1f90fa8ca8f6809b36a0c7a8eae ]] || fail "source pin"
echo "15AZ SOURCE PIN MATCH"
if xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/source.swift" -o "$work/bridge-contrast" >"$work/compile.log" 2>&1; then
    echo "15AZ COMPILE EXIT 0"
else
    cat "$work/compile.log"
    fail "native compilation failed"
fi
check_paused
set +e
"$work/bridge-contrast" >"$work/contrast.log" 2>&1
rc=$?
set -e
cat "$work/contrast.log"
shasum -a 256 "$work/contrast.log"
echo "15AZ OFFLINE EXIT $rc"
check_paused
[[ "$rc" == 0 ]] || fail "offline contrast incomplete; preserve evidence"
grep -Eq '^15AZ COMPLETE .*noPosting=true noDispatch=true$' "$work/contrast.log" || fail "completion absent"
echo "15AZ OFFLINE COMPLETE: constructed events only; no launch of fixture, grants, arm or posting"
