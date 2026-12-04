#!/bin/bash
# 15baV3: fresh one-shot runtime scope, bind current paused epoch after permission preparation.
set -euo pipefail
fail() { echo "15BA BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
inv="$base/readiness/inventory"
sampled_generation=
observed_generation=
allow_epoch_change=false
check_paused() {
    local data role status item observed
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
    for item in result=ok command=status pid=9273 revision=e2366053c93069cd468a33a59cb2936e0100098a mode=paused baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
        printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
    done
    observed="$(printf '%s\n' "$status" | awk '{for(i=1;i<=NF;i++) if($i ~ /^generation=/){sub(/^generation=/,"",$i); print $i}}')"
    [[ "$observed" =~ ^[1-9][0-9]{0,8}$ ]] || fail "generation unavailable"
    (( observed >= 31 )) || fail "generation regressed"
    observed_generation="$observed"
    if [[ -z "$sampled_generation" ]]; then
        sampled_generation="$observed"
        echo "15BA V3 CURRENT PAUSED GENERATION $sampled_generation"
    else
        if [[ "$observed" != "$sampled_generation" ]]; then
            echo "15BA V3 EPOCH CHANGED $sampled_generation to $observed"
            [[ "$allow_epoch_change" == true ]] || fail "generation changed during guarded preparation"
        fi
    fi
    echo "PINNED PAUSED IDENTITY AND QUIESCENCE MATCH"
}
umask 077
work="$HOME/sg15bar-preparation"
app="$work/StageGuardExplicitIdentityContrast.app"
bin="$app/Contents/MacOS/StageGuardExplicitIdentityContrast"
arm="$work/runtime-arm"
once="$work/15ba-run-once"
log="$work/lifecycle.log"
snapshot="$work/window-snapshot"
check_identity() {
    [[ -d "$work" && ! -L "$work" && -f "$work/complete" && -f "$work/identity" && ! -L "$work/identity" && -f "$bin" && ! -L "$bin" ]] || fail "missing preparation"
    local sig
    codesign --verify --strict -R '=identifier "local.stageguard.explicitidentitycontrast"' "$app" || fail "bundle signature"
    sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    awk '{printf "15BA IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "15BA GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
    local cdhash digest
    cdhash="$(sed -n '1p' "$work/identity")"
    digest="$(sed -n '2p' "$work/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ && "$(wc -l <"$work/identity" | tr -d ' ')" == 2 ]] || fail "saved identity format"
    [[ "$cdhash" == 330dfd644ae218e1bfc0fbdb31ec9aa59762d415 && "$digest" == 51a851053eb83452378848f5e97759b4ed127fee654cc764c353e0afee854ed5 ]] || fail "coordinator artifact pins mismatch"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "actual CDHash mismatch"
    [[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == "$digest" ]] || fail "actual executable mismatch"

}
check_absent() {
    local rc
    if pgrep -fl '/StageGuardExplicitIdentityContrast[.]app/Contents/MacOS/StageGuardExplicitIdentityContrast($| )'; then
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
    echo "15BA PRIOR NATIVE HIT EVIDENCE MATCH"
    at="$HOME/sg15at-preparation"
    [[ -d "$at" && ! -L "$at" && -d "$at/15at-run-once" && ! -L "$at/15at-run-once" && ! -e "$at/runtime-arm" && ! -L "$at/runtime-arm" && -f "$at/lifecycle.log" && ! -L "$at/lifecycle.log" ]] || fail "15at evidence state"
    [[ "$(stat -f '%Lp %Su' "$at/lifecycle.log")" == '600 personal' ]] || fail "15at log mode/owner"
    [[ "$(shasum -a 256 "$at/lifecycle.log" | awk '{print $1}')" == 72c5c30a4492bf1f579946664c275eb452c3c6c77f21fac5ac20a19aa1ab44fe ]] || fail "15at lifecycle digest"
    grep -Fxq '15AT POINT POLICY nativeMouseDownHit=true intendedAndActual=true sampledNotAtomic=true' "$at/lifecycle.log" || fail "15at point policy"
    grep -Fxq '15AT QUIET clean=false scope=dualObserved fixtureReady=true pointReady=false' "$at/lifecycle.log" || fail "15at quiet verdict"
    grep -Fxq '15AT RESULT syntheticHandlerPass=false syntheticTapPass=false retirement=true fixtureClosed=true' "$at/lifecycle.log" || fail "15at result"
    echo "15BA PRIOR DUAL-HIT REFUSAL MATCH"
    local au="$HOME/sg15au-preparation" auapp
    auapp="$au/StageGuardPointAdmissionContrast.app"
    [[ -d "$au/15au-run-once" && ! -L "$au/15au-run-once" && ! -e "$au/runtime-arm" && ! -L "$au/runtime-arm" && -f "$au/lifecycle.log" && ! -L "$au/lifecycle.log" && -f "$au/identity" && ! -L "$au/identity" ]] || fail "15au consumed evidence missing"
    [[ "$(shasum -a 256 "$au/lifecycle.log" | awk '{print $1}')" == 6b2e34c5e92191447c37ee84d882de13a40c48c17728bb43742072b615c48376 ]] || fail "15au lifecycle digest"
    [[ "$(sed -n '1p' "$au/identity")" == f15a97853131cdb913230c00ec852a68b92e887f && "$(sed -n '2p' "$au/identity")" == 324b0f45887b208220a95763881e862e7d85297deaa8f20784fe380156f41295 ]] || fail "15au saved identity"
    codesign --verify --strict -R '=identifier "local.stageguard.pointadmissioncontrast"' "$auapp"
    codesign -dv --verbose=4 "$auapp" 2>&1 | grep -Fx 'CDHash=f15a97853131cdb913230c00ec852a68b92e887f'
    [[ "$(shasum -a 256 "$auapp/Contents/MacOS/StageGuardPointAdmissionContrast" | awk '{print $1}')" == 324b0f45887b208220a95763881e862e7d85297deaa8f20784fe380156f41295 ]] || fail "15au executable identity"
    grep -Fxq '15AU QUIET settled=true otherGuardsClean=true allPointsReady=true samples=187 failed=0 originalQuietWouldPass=true' "$au/lifecycle.log" || fail "15au quiet result"
    grep -Fxq '15AU COMPLETE otherGuardsClean=true allPointsReady=true retirement=true fixtureClosed=true noPosting=true' "$au/lifecycle.log" || fail "15au completion"
    cmp -s "$au/window-before.log" "$au/window-after.log" || fail "15au immediate snapshots differ"
    if pgrep -fl '/StageGuardPointAdmissionContrast[.]app/Contents/MacOS/StageGuardPointAdmissionContrast($| )'; then
        fail "15au fixture still present"
    else
        local rc=$?
        [[ "$rc" == 1 ]] || fail "15au process check unavailable"
    fi
    echo "15BA PRIOR NO-POSTING CONTRAST MATCH"
    local aw awapp ax axapp f phase rc
    aw="$HOME/sg15aw-preparation"
    awapp="$aw/StageGuardFirstRefusalContrast.app"
    [[ -d "$aw/15aw-run-once" && ! -L "$aw/15aw-run-once" && ! -e "$aw/runtime-arm" && ! -L "$aw/runtime-arm" && -f "$aw/lifecycle.log" && ! -L "$aw/lifecycle.log" && -f "$aw/identity" && ! -L "$aw/identity" ]] || fail "15aw consumed evidence missing"
    [[ "$(stat -f '%Lp %Su' "$aw/lifecycle.log")" == '600 personal' ]] || fail "15aw lifecycle owner/mode"
    [[ "$(shasum -a 256 "$aw/lifecycle.log" | awk '{print $1}')" == 2f5a3c84f5e410c6af4c764cbc061b3c418de01fc82d22dc77323e97886457b4 ]] || fail "15aw lifecycle digest"
    [[ "$(sed -n '1p' "$aw/identity")" == 7575e7ef9346e0f004cc28a939d8d24d35742421 && "$(sed -n '2p' "$aw/identity")" == 0f9e18502b2fbe352eb770cd2f1c78e24328f5aa412b7fa081b5fed9c334b320 ]] || fail "15aw saved identity"
    codesign --verify --strict -R '=identifier "local.stageguard.firstrefusalcontrast"' "$awapp"
    codesign -dv --verbose=4 "$awapp" 2>&1 | grep -Fx 'CDHash=7575e7ef9346e0f004cc28a939d8d24d35742421'
    [[ "$(shasum -a 256 "$awapp/Contents/MacOS/StageGuardFirstRefusalContrast" | awk '{print $1}')" == 0f9e18502b2fbe352eb770cd2f1c78e24328f5aa412b7fa081b5fed9c334b320 ]] || fail "15aw executable identity"
    grep -Fxq '15AW FIRST REFUSAL reason=none quietChecks=185' "$aw/lifecycle.log" || fail "15aw first refusal"
    grep -Fxq '15AW QUIET settled=true clean=true originalQuietWouldPass=true' "$aw/lifecycle.log" || fail "15aw quiet"
    grep -Fxq '15AW COMPLETE quietClean=true originalQuietWouldPass=true retirement=true fixtureClosed=true noPosting=true' "$aw/lifecycle.log" || fail "15aw completion"
    if pgrep -fl '/StageGuardFirstRefusalContrast[.]app/Contents/MacOS/StageGuardFirstRefusalContrast($| )'; then
        fail "15aw fixture still present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "15aw process check unavailable"
    fi
    for f in "$aw/window-before.log" "$aw/window-after.log" "$aw/window-final.log"; do
        [[ -f "$f" && ! -L "$f" ]] || fail "15aw snapshot evidence missing"
    done
    for phase in after final; do
        if cmp -s "$aw/window-before.log" "$aw/window-$phase.log"; then
            echo "15AW SNAPSHOT $phase MATCH"
        else
            echo "15AW SNAPSHOT $phase DIFF (not membership evidence)"
            diff -u "$aw/window-before.log" "$aw/window-$phase.log" || true
        fi
    done
    echo "15BA PRIOR FAIL-FAST CONTRAST MATCH"
    ax="$HOME/sg15ax-preparation"
    axapp="$ax/StageGuardGuardedSessionContrast.app"
    [[ -d "$ax" && ! -L "$ax" && -f "$ax/complete" && -f "$ax/identity" && ! -L "$ax/identity" && ! -e "$ax/runtime-arm" && ! -L "$ax/runtime-arm" && ! -e "$ax/lifecycle.log" && ! -L "$ax/lifecycle.log" ]] || fail "15ax preparation evidence"
    [[ "$(sed -n '1p' "$ax/identity")" == 1922d1e2773522fd10e5e0f762a19fb35ce0c274 && "$(sed -n '2p' "$ax/identity")" == 19ab4071b18368949240782be2ade75311e9886148f90e2086f3b97c0599a0d7 ]] || fail "15ax saved identity"
    codesign --verify --strict -R '=identifier "local.stageguard.guardedsessioncontrast"' "$axapp"
    codesign -dv --verbose=4 "$axapp" 2>&1 | grep -Fx 'CDHash=1922d1e2773522fd10e5e0f762a19fb35ce0c274'
    [[ "$(shasum -a 256 "$axapp/Contents/MacOS/StageGuardGuardedSessionContrast" | awk '{print $1}')" == 19ab4071b18368949240782be2ade75311e9886148f90e2086f3b97c0599a0d7 ]] || fail "15ax executable identity"
    if pgrep -fl '/StageGuardGuardedSessionContrast[.]app/Contents/MacOS/StageGuardGuardedSessionContrast($| )'; then
        fail "15ax unexpectedly running"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "15ax process check unavailable"
    fi
    echo "15BA PRIOR 15AX PREPARED UNLAUNCHED MATCH"
    local app prior az azdigest failed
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
    echo "15BA HISTORICAL 15AY CONSUMED EVIDENCE MATCH; no execution"
    az="$HOME/sg15az-offline"
    [[ -d "$az" && ! -L "$az" && -f "$az/contrast.log" && ! -L "$az/contrast.log" && -f "$az/source.swift" && ! -L "$az/source.swift" ]] || fail "15az prior evidence"
    [[ "$(git hash-object "$az/source.swift")" == a3886949a183b1f90fa8ca8f6809b36a0c7a8eae ]] || fail "15az source identity"
    grep -Fxq '15AZ COMPLETE cases=6 converted=6 snapshots=24 unavailable=0 tagDifferences=0 sourceDifferences=0 targetDifferences=0 originalDifferences=0 noPosting=true noDispatch=true' "$az/contrast.log" || fail "15az completion"
    [[ "$(grep -c '^15AZ SAMPLE ' "$az/contrast.log")" == 24 ]] || fail "15az sample count"
    azdigest="$(shasum -a 256 "$az/contrast.log" | awk '{print $1}')"
    [[ "$azdigest" == fab464c274789ea16b3fb854b97cea22387310e9377e868033c7ff0ac195700e ]] || fail "15az corrected digest mismatch"
    [[ "$azdigest" =~ ^[0-9a-f]{64}$ ]] || fail "15az digest format"
    printf '%s\n' "$azdigest" | awk '{printf "15AZ RECOVERED DIGEST length=%d\n",length($0);for(i=1;i<=length($0);i+=8) printf "15AZ GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}'
    echo "15BA PRIOR 15AZ CONTENT AND CORRECTED DIGEST MATCH"
    [[ -f "$work/shadow.log" && ! -L "$work/shadow.log" ]] || fail "shadow proof missing"
    [[ "$(shasum -a 256 "$work/shadow.log" | awk '{print $1}')" == 1e7c13f9d192ec37cd97b246237d9eee4f2fb1255723cea8e2795902d4a98425 ]] || fail "shadow proof digest"
    grep -Fxq '15BA SHADOW unqualified=-1 inherited=-1 expectedPositive=true bindsInherited=true legacyTagOK=false inheritedTagOK=false explicitTagOK=true sourceOK=true' "$work/shadow.log" || fail "shadow comparison"
    grep -Fxq '15BA SHADOW RESULT confirmed=true originalExact=true noWindow=true noPosting=true noDispatch=true' "$work/shadow.log" || fail "shadow verdict"
    [[ -f "$work/source-pins.log" && ! -L "$work/source-pins.log" && -f "$work/submission-tests.log" && ! -L "$work/submission-tests.log" && -f "$work/veto-tests.log" && ! -L "$work/veto-tests.log" ]] || fail "preparation evidence"
    grep -Fxq '9de99e0f5a3e529e0483c8212550a72fc876ec7a Tools/ContinuousDragExplicitIdentityContrast/main.swift' "$work/source-pins.log" || fail "corrected source pin"
    grep -Fxq '6fee5ab448e8fe7558011f9f2bb067ae38f41c12 Tests/ContinuousDragIdentityShadow/main.swift' "$work/source-pins.log" || fail "shadow source pin"
    [[ "$(wc -l <"$work/source-pins.log" | tr -d ' ')" == 11 && "$(grep -c '^PASS ' "$work/submission-tests.log")" == 27 && "$(grep -c '^PASS ' "$work/veto-tests.log")" == 16 ]] || fail "preparation counts"
    failed="$HOME/sg15ba-preparation"
    [[ -d "$failed" && ! -L "$failed" && -f "$failed/shadow-compile.log" && ! -L "$failed/shadow-compile.log" && ! -e "$failed/runtime-arm" && ! -L "$failed/runtime-arm" && ! -e "$failed/lifecycle.log" && ! -L "$failed/lifecycle.log" ]] || fail "failed preparation preservation"
    echo "15BA HISTORICAL 15BA SHADOW PROOF MATCH; no offline test re-executed"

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
check_buttons() {
    [[ -x "$work/buttons" && ! -L "$work/buttons" && -f "$work/buttons.sha256" && ! -L "$work/buttons.sha256" ]] || fail "button sampler unavailable"
    [[ "$(shasum -a 256 "$work/buttons" | awk '{print $1}')" == "$(cat "$work/buttons.sha256")" ]] || fail "button sampler digest"
    "$work/buttons" || fail "button state not idle; no GUI interaction or retry"
}
capture() {
    check_snapshot
    [[ ! -e "$1" && ! -L "$1" ]] || fail "preserve prior snapshot"
    (set -o noclobber; "$snapshot" >"$1") || fail "snapshot unavailable"
    cat "$1"
}
show_log() {
    if [[ -f "$log" && ! -L "$log" ]]; then
        cat "$log"
        stat -f 'mode=%Lp owner=%Su' "$log"
        shasum -a 256 "$log" | awk '{printf "15BA LOG SHA256 ";for(i=1;i<=8;i++)printf "%s%s",substr($1,(i-1)*8+1,8),(i==8?"\n":" ")}'
    else
        echo "15BA LOG ABSENT"
    fi
}
disarm() {
    if [[ -d "$arm" && ! -L "$arm" ]]; then
        rmdir "$arm" || echo "15BA DISARM INCOMPLETE"
    fi
}
# Run arguments are tester attestations of visually verified exact-app grants.
# They do not inspect TCC or substitute for native preflight inside the app.
[[ $# -ge 1 ]] || fail "expected verify, clearance, run im-on ax-on blank-point guarded-session, or final"
case "$1" in
    verify|clearance|final) [[ $# == 1 ]] || fail "unexpected arguments" ;;
    run) [[ $# == 5 && "$2" == im-on && "$3" == ax-on && "$4" == blank-point && "$5" == guarded-session ]] || fail "verify exact-app grants and innocuous stationary pointer context before run" ;;
    *) fail "expected verify, clearance, run im-on ax-on blank-point guarded-session, or final" ;;
esac
[[ -f /tmp/sg15bav.sh && ! -L /tmp/sg15bav.sh && "$(git hash-object /tmp/sg15bav.sh)" == 7308028d480256e058de2a5620a81b05c307fe88 ]] || fail "original generation-20 helper changed"
[[ -f /tmp/sg15bav2.sh && ! -L /tmp/sg15bav2.sh && "$(git hash-object /tmp/sg15bav2.sh)" == 4122ee80ae1b2c58a63f50113b1720dff0f40cd2 ]] || fail "V2 helper pin"
[[ -f /tmp/sg15bav2d.sh && ! -L /tmp/sg15bav2d.sh && "$(git hash-object /tmp/sg15bav2d.sh)" == 016c0b0f73c66d5d3f5cc340b3adc0743090eddf ]] || fail "V2-D helper pin"
check_paused
echo "15BA V3 FRESH SCOPE: preparation epoch sampled, launch requires stable epoch; old runtime helpers not executed"
echo "15BA V2 HISTORICAL VERIFICATION BEGIN: preserved evidence only"
check_prior
echo "15BA V2 HISTORICAL VERIFICATION END: no previous candidate executed"
check_identity
case "$1" in
    verify|clearance)
        check_absent
        check_fresh
        check_snapshot
        [[ -x "$work/clearance" && ! -L "$work/clearance" && -f "$work/clearance.sha256" && ! -L "$work/clearance.sha256" ]] || fail "clearance sampler missing"
        [[ "$(shasum -a 256 "$work/clearance" | awk '{print $1}')" == "$(cat "$work/clearance.sha256")" ]] || fail "clearance sampler digest"
        if [[ "$1" == clearance ]]; then
            "$work/clearance" || fail "clearance refused; no launch"
        fi
        check_paused
        check_buttons
        echo "15BA UNCONSUMED VERIFIED: no launch, arm or runtime snapshots"
        ;;
    run)
        check_absent
        check_fresh
        check_snapshot
        check_buttons
        echo "15BA TESTER ATTESTATION: exact-app IM and AX on; innocuous stationary pointer context confirmed; native gates still required"
        [[ -x "$work/clearance" && ! -L "$work/clearance" && -f "$work/clearance.sha256" && ! -L "$work/clearance.sha256" ]] || fail "clearance sampler missing"
        [[ "$(shasum -a 256 "$work/clearance" | awk '{print $1}')" == "$(cat "$work/clearance.sha256")" ]] || fail "clearance sampler digest"
        "$work/clearance" || fail "prelaunch clearance refused; no runtime marker or arm created"
        check_paused
        check_buttons
        "$work/clearance" || fail "final clearance refused; no runtime marker or arm created"
        check_absent
        check_fresh
        capture "$work/window-before.log"
        grep -Eq '^frontmost=com[.]apple[.]Terminal pid=[0-9]+
        (set -o noclobber; printf '%s\n' "$sampled_generation" >"$once/launch-generation")
        echo "15BA V3 LAUNCH EPOCH $sampled_generation"
        mkdir -m 700 "$arm"
        trap disarm EXIT
        echo "15BA LAUNCH ONCE: guarded stationary session-route fixture only; hands off throughout"
        open -g -W "$app" &
        opener=$!
        start=$SECONDS
        while kill -0 "$opener" 2>/dev/null; do
            if (( SECONDS - start >= 45 )); then
                show_log
                fail "wait exceeded 45s; do not force terminate or relaunch; consult coordinator before permission cleanup"
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        echo "15BA OPEN WAIT EXIT $rc (not app exit code)"
        disarm
        trap - EXIT
        [[ ! -e "$arm" && ! -L "$arm" ]] || fail "arm remains"
        check_absent
        allow_epoch_change=true
        check_paused
        allow_epoch_change=false
        post_generation="$observed_generation"
        [[ "$post_generation" -ge "$sampled_generation" ]] || fail "generation regressed after run"
        check_identity
        capture "$work/window-after.log"
        if cmp -s "$work/window-before.log" "$work/window-after.log"; then
            echo "15BA POSTEXIT SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15BA POSTEXIT SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-after.log" || true
        fi
        echo "15BA FRESH TRIAL LIFECYCLE BEGIN"
        show_log
        echo "15BA FRESH TRIAL LIFECYCLE END"
        check_buttons
        if [[ "$post_generation" == "$sampled_generation" ]]; then
            echo "15BA V3 RUNTIME EPOCH MATCH $post_generation"
        else
            echo "15BA V3 RUNTIME EPOCH MISMATCH launch=$sampled_generation post=$post_generation; runtime evidence not clean"
        fi
        echo "15BA RUN RETURNED: process absent, protected identity/quiescence checked, buttons idle; scoped cleanup permitted; no relaunch"
        ;;
    final)
        check_absent
        [[ -d "$once" && ! -L "$once" && ! -e "$arm" && ! -L "$arm" && -f "$work/window-before.log" && ! -L "$work/window-before.log" ]] || fail "marker/arm/baseline mismatch"
        [[ -f "$log" && ! -L "$log" && -f "$work/window-after.log" && ! -L "$work/window-after.log" ]] || fail "postexit evidence incomplete; preserve and report"
        [[ -f "$once/launch-generation" && ! -L "$once/launch-generation" ]] || fail "launch epoch record absent"
        launch_generation="$(cat "$once/launch-generation")"
        [[ "$launch_generation" =~ ^[1-9][0-9]{0,8}$ && "$launch_generation" -ge 31 && "$sampled_generation" -ge "$launch_generation" ]] || fail "launch epoch record invalid"
        check_buttons
        capture "$work/window-final.log"
        if cmp -s "$work/window-before.log" "$work/window-final.log"; then
            echo "15BA FINAL SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15BA FINAL SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-final.log" || true
        fi
        echo "15BA PRESERVED CURRENT TRIAL LOG: readback only"
        show_log
        check_paused
        echo "15BA V3 FINAL EPOCH launch=$launch_generation cleanup=$sampled_generation (cleanup epoch is not runtime evidence)"
        echo "15BA FINAL READ-ONLY CHECK COMPLETE"
        ;;
    *) fail "expected verify, clearance, run im-on ax-on blank-point guarded-session, or final" ;;
esac
 "$work/window-before.log" || fail "Terminal must be foreground before launch"
        check_paused
        check_buttons
        mkdir -m 700 "$once"
        (set -o noclobber; printf '%s\n' "$sampled_generation" >"$once/launch-generation")
        echo "15BA V3 LAUNCH EPOCH $sampled_generation"
        mkdir -m 700 "$arm"
        trap disarm EXIT
        echo "15BA LAUNCH ONCE: guarded stationary session-route fixture only; hands off throughout"
        open -g -W "$app" &
        opener=$!
        start=$SECONDS
        while kill -0 "$opener" 2>/dev/null; do
            if (( SECONDS - start >= 45 )); then
                show_log
                fail "wait exceeded 45s; do not force terminate or relaunch; consult coordinator before permission cleanup"
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        echo "15BA OPEN WAIT EXIT $rc (not app exit code)"
        disarm
        trap - EXIT
        [[ ! -e "$arm" && ! -L "$arm" ]] || fail "arm remains"
        check_absent
        allow_epoch_change=true
        check_paused
        allow_epoch_change=false
        post_generation="$observed_generation"
        [[ "$post_generation" -ge "$sampled_generation" ]] || fail "generation regressed after run"
        check_identity
        capture "$work/window-after.log"
        if cmp -s "$work/window-before.log" "$work/window-after.log"; then
            echo "15BA POSTEXIT SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15BA POSTEXIT SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-after.log" || true
        fi
        echo "15BA FRESH TRIAL LIFECYCLE BEGIN"
        show_log
        echo "15BA FRESH TRIAL LIFECYCLE END"
        check_buttons
        if [[ "$post_generation" == "$sampled_generation" ]]; then
            echo "15BA V3 RUNTIME EPOCH MATCH $post_generation"
        else
            echo "15BA V3 RUNTIME EPOCH MISMATCH launch=$sampled_generation post=$post_generation; runtime evidence not clean"
        fi
        echo "15BA RUN RETURNED: process absent, protected identity/quiescence checked, buttons idle; scoped cleanup permitted; no relaunch"
        ;;
    final)
        check_absent
        [[ -d "$once" && ! -L "$once" && ! -e "$arm" && ! -L "$arm" && -f "$work/window-before.log" && ! -L "$work/window-before.log" ]] || fail "marker/arm/baseline mismatch"
        [[ -f "$log" && ! -L "$log" && -f "$work/window-after.log" && ! -L "$work/window-after.log" ]] || fail "postexit evidence incomplete; preserve and report"
        [[ -f "$once/launch-generation" && ! -L "$once/launch-generation" ]] || fail "launch epoch record absent"
        launch_generation="$(cat "$once/launch-generation")"
        [[ "$launch_generation" =~ ^[1-9][0-9]{0,8}$ && "$launch_generation" -ge 31 && "$sampled_generation" -ge "$launch_generation" ]] || fail "launch epoch record invalid"
        check_buttons
        capture "$work/window-final.log"
        if cmp -s "$work/window-before.log" "$work/window-final.log"; then
            echo "15BA FINAL SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15BA FINAL SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-final.log" || true
        fi
        echo "15BA PRESERVED CURRENT TRIAL LOG: readback only"
        show_log
        check_paused
        echo "15BA V3 FINAL EPOCH launch=$launch_generation cleanup=$sampled_generation (cleanup epoch is not runtime evidence)"
        echo "15BA FINAL READ-ONLY CHECK COMPLETE"
        ;;
    *) fail "expected verify, clearance, run im-on ax-on blank-point guarded-session, or final" ;;
esac
