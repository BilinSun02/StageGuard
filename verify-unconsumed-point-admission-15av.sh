#!/bin/bash
# 15av: read-only unconsumed 15au verification and optional clearance measurement.
set -euo pipefail
fail() { echo "15AV BLOCKED: $*"; exit 2; }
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
work="$HOME/sg15au-preparation"
app="$work/StageGuardPointAdmissionContrast.app"
bin="$app/Contents/MacOS/StageGuardPointAdmissionContrast"
arm="$work/runtime-arm"
once="$work/15au-run-once"
log="$work/lifecycle.log"
snapshot="$work/window-snapshot"
check_identity() {
    [[ -d "$work" && ! -L "$work" && -f "$work/complete" && -f "$work/identity" && ! -L "$work/identity" && -f "$bin" && ! -L "$bin" ]] || fail "missing preparation"
    local sig
    codesign --verify --strict -R '=identifier "local.stageguard.pointadmissioncontrast"' "$app" || fail "bundle signature"
    sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    awk '{printf "15AU IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "15AU GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
    local cdhash digest
    cdhash="$(sed -n '1p' "$work/identity")"
    digest="$(sed -n '2p' "$work/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ && "$(wc -l <"$work/identity" | tr -d ' ')" == 2 ]] || fail "saved identity format"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "actual CDHash mismatch"
    [[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == "$digest" ]] || fail "actual executable mismatch"

}
check_absent() {
    local rc
    if pgrep -fl '/StageGuardPointAdmissionContrast[.]app/Contents/MacOS/StageGuardPointAdmissionContrast($| )'; then
        fail "fixture process present; no force termination or relaunch"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check unavailable"
    fi
}
check_prior() {
    local prior="$HOME/sg15aa-preparation"
    [[ -f "$prior/lifecycle.log" && ! -L "$prior/lifecycle.log" && -d "$prior/15aa-run-once" && ! -e "$prior/runtime-arm" && ! -L "$prior/runtime-arm" ]] || fail "prior evidence state"
    [[ "$(shasum -a 256 "$prior/lifecycle.log" | awk '{print $1}')" == 028fd54c869edcb98a8495c1bc3f0fdd8fff6b466837baa7c010247a09769eae ]] || fail "prior lifecycle digest"
    grep -Fxq '15AA PASS: own-PID delivery and annotated-observer route contrast only' "$prior/lifecycle.log" || fail "prior verdict"
    local ah="$HOME/sg15ah-preparation" ai="$HOME/sg15ai-preparation" dir
    for dir in "$ah" "$ai"; do
        [[ -d "$dir" && ! -L "$dir" && -f "$dir/lifecycle.log" && ! -L "$dir/lifecycle.log" && ! -e "$dir/runtime-arm" && ! -L "$dir/runtime-arm" ]] || fail "prior activation evidence state"
        [[ "$(stat -f '%Lp %Su' "$dir/lifecycle.log")" == '600 personal' ]] || fail "prior activation log owner/mode"
    done
    [[ -d "$ah/15ah-run-once" && ! -L "$ah/15ah-run-once" && -d "$ai/15ai-run-once" && ! -L "$ai/15ai-run-once" ]] || fail "prior activation markers"
    [[ "$(shasum -a 256 "$ah/lifecycle.log" | awk '{print $1}')" == bc9f6c7d6cbabc1bd0a89fd101ff130c66ca2dc38155dce3710c7f29d9c01721 ]] || fail "15ah lifecycle digest"
    [[ "$(shasum -a 256 "$ai/lifecycle.log" | awk '{print $1}')" == 64182143fb5f8d1d6568715f177208e6649312a3f87ad0a6c8cd781621efd617 ]] || fail "15ai lifecycle digest"
    grep -Fxq '15AH BLOCKED: accessory activation policy refused' "$ah/lifecycle.log" || fail "15ah verdict"
    grep -Fxq '15AI COMPLETE initialAccessory=true setterResult=false finalAccessoryWindowlessInactive=true' "$ai/lifecycle.log" || fail "15ai verdict"
    local aj="$HOME/sg15aj-preparation"
    [[ -d "$aj" && ! -L "$aj" && -d "$aj/15aj-run-once" && ! -L "$aj/15aj-run-once" && ! -e "$aj/runtime-arm" && ! -L "$aj/runtime-arm" && -f "$aj/lifecycle.log" && ! -L "$aj/lifecycle.log" ]] || fail "15aj prior evidence state"
    [[ "$(stat -f '%Lp %Su' "$aj/lifecycle.log")" == '600 personal' ]] || fail "15aj log mode/owner"
    [[ "$(shasum -a 256 "$aj/lifecycle.log" | awk '{print $1}')" == 22a3857cd720879672a02c20d28c16de6d89472b14e8b222faf30a43e299e997 ]] || fail "15aj lifecycle digest"
    grep -Fxq '15AJ HANDLER received=0 exact=false foreign=0 identityMismatch=0 orderMismatch=0 geometryMismatch=0' "$aj/lifecycle.log" || fail "15aj handler evidence"
    grep -Fxq '15AJ SESSION RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true cleanupConfirmed=true evidenceComplete=false' "$aj/lifecycle.log" || fail "15aj session retirement"
    grep -Fxq '15AJ RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' "$aj/lifecycle.log" || fail "15aj process retirement"
    grep -Fxq '15AJ BLOCKED: route contrast or retirement incomplete' "$aj/lifecycle.log" || fail "15aj verdict"
    local al="$HOME/sg15al-preparation" boundary
    [[ -d "$al" && ! -L "$al" && -d "$al/15al-run-once" && ! -L "$al/15al-run-once" && ! -e "$al/runtime-arm" && ! -L "$al/runtime-arm" && -f "$al/lifecycle.log" && ! -L "$al/lifecycle.log" ]] || fail "15al prior evidence state"
    [[ "$(stat -f '%Lp %Su' "$al/lifecycle.log")" == '600 personal' ]] || fail "15al log mode/owner"
    [[ "$(shasum -a 256 "$al/lifecycle.log" | awk '{print $1}')" == 5d3e4e5525583be340ae751cb2d860bbc5f073d40edf462e6b21cc876b64d0f9 ]] || fail "15al lifecycle digest"
    grep -Fxq '15AL BOUNDARY phase=synthetic layer=queue total=14 tag=14 source=14 cgMissing=0 ownWindow=0 noWindow=14 otherWindow=0 order=down,drag,drag,drag,drag,drag,drag,drag,drag,drag,drag,drag,drag,up' "$al/lifecycle.log" || fail "15al queue evidence"
    grep -Fxq '15AL BOUNDARY phase=synthetic layer=window total=0 tag=0 source=0 cgMissing=0 ownWindow=0 noWindow=0 otherWindow=0 order=' "$al/lifecycle.log" || fail "15al window evidence"
    for boundary in queue window view; do
        grep -Fxq "15AL BOUNDARY phase=control layer=$boundary total=3 tag=0 source=0 cgMissing=0 ownWindow=3 noWindow=0 otherWindow=0 order=down,drag,up" "$al/lifecycle.log" || fail "15al ordinary input $boundary"
    done
    grep -Fxq '15AL RESULT syntheticHandlerPass=false syntheticTapPass=true controlExact=false retirement=true fixtureClosed=true' "$al/lifecycle.log" || fail "15al verdict"
    an="$HOME/sg15an-preparation"
    aq="$HOME/sg15aq-preparation"
    as="$HOME/sg15as-preparation"
    for p in "$an" "$aq" "$as"; do
        [[ -d "$p" && ! -L "$p" && ! -e "$p/runtime-arm" && ! -L "$p/runtime-arm" && -f "$p/lifecycle.log" && ! -L "$p/lifecycle.log" ]] || fail "prior evidence state $p"
        [[ "$(stat -f '%Lp %Su' "$p/lifecycle.log")" == '600 personal' ]] || fail "prior lifecycle mode/owner"
    done
    [[ -d "$an/15an-run-once" && ! -L "$an/15an-run-once" && -d "$aq/15aq-run-once" && ! -L "$aq/15aq-run-once" && -d "$as/15as-run-once" && ! -L "$as/15as-run-once" ]] || fail "prior run markers"
    [[ "$(shasum -a 256 "$an/lifecycle.log" | awk '{print $1}')" == 1dfda07cf26adf10e01367f6e95739cb2ddf089c0165d81e8e6ab9ecf3404598 ]] || fail "15an lifecycle digest"
    [[ "$(shasum -a 256 "$aq/lifecycle.log" | awk '{print $1}')" == 7890d0fc684febedc1a6689a02803c28505bbc22fb88b6d4d430c423140ce04e ]] || fail "15aq lifecycle digest"
    [[ "$(shasum -a 256 "$as/lifecycle.log" | awk '{print $1}')" == 09bb34188d628a917a677b60a0c9a55a394ec79820f69952f8aafc1fd1eabe49 ]] || fail "15as lifecycle digest"
    grep -Fxq '15AN QUIET clean=false scope=dualObserved fixtureReady=true pointReady=false' "$an/lifecycle.log" || fail "15an admission"
    grep -Fxq '15AN RESULT syntheticHandlerPass=false syntheticTapPass=false retirement=true fixtureClosed=true' "$an/lifecycle.log" || fail "15an verdict"
    grep -Fxq '15AQ CONTROL received=3 order=down,drag,up invalid=false completeGesture=true' "$aq/lifecycle.log" || fail "15aq ordinary gesture"
    grep -Fxq '15AQ COMPLETE samples=false,false,false controlGesture=true closed=true noPosting=true' "$aq/lifecycle.log" || fail "15aq verdict"
    for phase in settled plus1s plus3s; do
        grep -Fxq "15AS NATIVE HIT phase=$phase positive=true fixture=true" "$as/lifecycle.log" || fail "15as native hit $phase"
        grep -Fxq "15AS POINT phase=$phase result=false reason=candidateMismatch" "$as/lifecycle.log" || fail "15as geometric contrast $phase"
    done
    grep -Fxq '15AS HIT CONTROL phase=intercepting fixture=false overlay=true healthy=true ignoresMouse=false' "$as/lifecycle.log" || fail "15as intercepting control"
    grep -Fxq '15AS HIT CONTROL phase=ignoring fixture=true overlay=false healthy=true ignoresMouse=true' "$as/lifecycle.log" || fail "15as ignoring control"
    grep -Fxq '15AS HIT CONTROLS exact=true overlayClosed=true fixtureHitAfterClose=true' "$as/lifecycle.log" || fail "15as overlay closure"
    grep -Fxq '15AS COMPLETE samples=false,false,false nativeControls=true closed=true noPosting=true' "$as/lifecycle.log" || fail "15as verdict"
    echo "15AU PRIOR NATIVE HIT EVIDENCE MATCH"
    at="$HOME/sg15at-preparation"
    [[ -d "$at" && ! -L "$at" && -d "$at/15at-run-once" && ! -L "$at/15at-run-once" && ! -e "$at/runtime-arm" && ! -L "$at/runtime-arm" && -f "$at/lifecycle.log" && ! -L "$at/lifecycle.log" ]] || fail "15at evidence state"
    [[ "$(stat -f '%Lp %Su' "$at/lifecycle.log")" == '600 personal' ]] || fail "15at log mode/owner"
    [[ "$(shasum -a 256 "$at/lifecycle.log" | awk '{print $1}')" == 72c5c30a4492bf1f579946664c275eb452c3c6c77f21fac5ac20a19aa1ab44fe ]] || fail "15at lifecycle digest"
    grep -Fxq '15AT POINT POLICY nativeMouseDownHit=true intendedAndActual=true sampledNotAtomic=true' "$at/lifecycle.log" || fail "15at point policy"
    grep -Fxq '15AT QUIET clean=false scope=dualObserved fixtureReady=true pointReady=false' "$at/lifecycle.log" || fail "15at quiet verdict"
    grep -Fxq '15AT RESULT syntheticHandlerPass=false syntheticTapPass=false retirement=true fixtureClosed=true' "$at/lifecycle.log" || fail "15at result"
    echo "15AU PRIOR DUAL-HIT REFUSAL MATCH"
}
check_fresh() {
    local p
    for p in "$arm" "$once" "$log" "$work/window-before.log" "$work/window-after.log" "$work/window-final.log"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "preserve existing runtime evidence: $p"
    done
}
check_snapshot() {
    [[ -x "$snapshot" && ! -L "$snapshot" && -f "$work/window-snapshot.sha256" && ! -L "$work/window-snapshot.sha256" ]] || fail "read-only snapshot tool missing"
    [[ "$(shasum -a 256 "$snapshot" | awk '{print $1}')" == "$(cat "$work/window-snapshot.sha256")" ]] || fail "snapshot tool digest mismatch"
}
[[ $# == 1 && ( "$1" == verify || "$1" == clearance ) ]] || fail "expected verify or clearance"
helper=/tmp/sg15au.sh
[[ -f "$helper" && ! -L "$helper" ]] || fail "15au helper missing"
[[ "$(git hash-object "$helper")" == e8aa4be81dd310462078618fd9a53736f8fc6dcd ]] || fail "15au helper identity"
bash -n "$helper"
check_paused
check_prior
check_identity
check_absent
check_fresh
check_snapshot
[[ -x "$work/clearance" && ! -L "$work/clearance" && -f "$work/clearance.sha256" && ! -L "$work/clearance.sha256" ]] || fail "clearance sampler missing"
[[ "$(shasum -a 256 "$work/clearance" | awk '{print $1}')" == "$(cat "$work/clearance.sha256")" ]] || fail "clearance sampler digest"
echo "15AV UNCONSUMED VERIFIED: no fixture process, marker, arm, lifecycle or runtime snapshots; preparation intact"
if [[ "$1" == clearance ]]; then
    rc=0
    "$work/clearance" || rc=$?
    echo "15AV CLEARANCE EXIT $rc"
    check_paused
    if [[ "$rc" != 0 ]]; then fail "clearance refused; no launch"; fi
fi
check_paused
echo "15AV READ-ONLY CHECK COMPLETE: no launch, arm, grants or posting"
