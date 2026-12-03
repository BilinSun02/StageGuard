#!/bin/bash
# 15baPR: fresh workspace, offline shadow proof then compile-only preparation.
set -euo pipefail
fail() { echo "15BA BLOCKED: $*"; exit 2; }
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
[[ $# == 0 ]] || fail "prepare only; no arguments"

check_paused
failed="$HOME/sg15ba-preparation"
[[ -f /tmp/sg15ba.sh && ! -L /tmp/sg15ba.sh && "$(git hash-object /tmp/sg15ba.sh)" == 7eb6b30109f3a87b6ea8cfc58c66e9c202039e7b ]] || fail "original failed helper mismatch"
[[ -d "$failed" && ! -L "$failed" && -f "$failed/shadow-compile.log" && ! -L "$failed/shadow-compile.log" ]] || fail "failed preparation evidence missing"
grep -Fq "constant must be declared private or fileprivate because its type" "$failed/shadow-compile.log" || fail "original compiler diagnostic missing"
grep -Fq "FixtureView" "$failed/shadow-compile.log" || fail "original private type diagnostic missing"
for item in complete runtime-arm lifecycle.log shadow.log StageGuardExplicitIdentityContrast.app; do
    [[ ! -e "$failed/$item" && ! -L "$failed/$item" ]] || fail "unexpected failed preparation artifact $item"
done
echo "15BA RECOVERY: original compile failure preserved; fresh workspace only"
echo "15BA HISTORICAL VERIFICATION BEGIN: existing logs and artifacts only; no replayed lifecycle execution"
aawork="$HOME/sg15aa-preparation"
aalog="$aawork/lifecycle.log"
[[ -f "$aalog" && ! -L "$aalog" && -d "$aawork/15aa-run-once" && ! -L "$aawork/15aa-run-once" && ! -e "$aawork/runtime-arm" && ! -L "$aawork/runtime-arm" ]] || fail "prior route evidence state"
[[ "$(shasum -a 256 "$aalog" | awk '{print $1}')" == 028fd54c869edcb98a8495c1bc3f0fdd8fff6b466837baa7c010247a09769eae ]] || fail "prior lifecycle digest mismatch"
grep -Fxq '15AA PASS: own-PID delivery and annotated-observer route contrast only' "$aalog" || fail "prior route verdict"
# Preserve and verify the consumed original trial and activation-only contrast.
ah="$HOME/sg15ah-preparation"
ai="$HOME/sg15ai-preparation"
for prior in "$ah" "$ai"; do
    [[ -d "$prior" && ! -L "$prior" && -f "$prior/lifecycle.log" && ! -L "$prior/lifecycle.log" && ! -e "$prior/runtime-arm" && ! -L "$prior/runtime-arm" ]] || fail "prior evidence state"
    [[ "$(stat -f '%Lp %Su' "$prior/lifecycle.log")" == '600 personal' ]] || fail "prior log mode/owner"
done
[[ -d "$ah/15ah-run-once" && ! -L "$ah/15ah-run-once" && -d "$ai/15ai-run-once" && ! -L "$ai/15ai-run-once" ]] || fail "prior markers"
[[ "$(shasum -a 256 "$ah/lifecycle.log" | awk '{print $1}')" == bc9f6c7d6cbabc1bd0a89fd101ff130c66ca2dc38155dce3710c7f29d9c01721 ]] || fail "15ah lifecycle digest"
[[ "$(shasum -a 256 "$ai/lifecycle.log" | awk '{print $1}')" == 64182143fb5f8d1d6568715f177208e6649312a3f87ad0a6c8cd781621efd617 ]] || fail "15ai lifecycle digest"
grep -Fxq '15AH BLOCKED: accessory activation policy refused' "$ah/lifecycle.log" || fail "15ah blocker"
for line in \
    '15AI INITIAL policy=1 accessory=true windows=0 active=false' \
    '15AI SETTER_BEFORE_FINISH result=false' \
    '15AI AFTER_SETTER policy=1 accessory=true windows=0 active=false' \
    '15AI AFTER_FINISH policy=1 accessory=true windows=0 active=false' \
    '15AI LATE_SETTER skipped' \
    '15AI COMPLETE initialAccessory=true setterResult=false finalAccessoryWindowlessInactive=true'; do
    grep -Fxq "$line" "$ai/lifecycle.log" || fail "15ai expected line missing: $line"
done
echo "15BA HISTORICAL 15AI: preserved log verified; raw replay suppressed; no execution"
echo "15BA PRIOR ACTIVATION EVIDENCE MATCH"
aj="$HOME/sg15aj-preparation"
[[ -d "$aj" && ! -L "$aj" && -d "$aj/15aj-run-once" && ! -L "$aj/15aj-run-once" && ! -e "$aj/runtime-arm" && ! -L "$aj/runtime-arm" && -f "$aj/lifecycle.log" && ! -L "$aj/lifecycle.log" ]] || fail "15aj prior evidence state"
[[ "$(stat -f '%Lp %Su' "$aj/lifecycle.log")" == '600 personal' ]] || fail "15aj log mode/owner"
[[ "$(shasum -a 256 "$aj/lifecycle.log" | awk '{print $1}')" == 22a3857cd720879672a02c20d28c16de6d89472b14e8b222faf30a43e299e997 ]] || fail "15aj lifecycle digest"
grep -Fxq '15AJ START pid=45670 target=self route=processDirected' "$aj/lifecycle.log" || fail "15aj PID/route"
grep -Fxq '15AJ HANDLER received=0 exact=false foreign=0 identityMismatch=0 orderMismatch=0 geometryMismatch=0' "$aj/lifecycle.log" || fail "15aj handler evidence"
grep -Fxq '15AJ SESSION RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true cleanupConfirmed=true evidenceComplete=false' "$aj/lifecycle.log" || fail "15aj session retirement"
grep -Fxq '15AJ RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' "$aj/lifecycle.log" || fail "15aj process retirement"
grep -Fxq '15AJ BLOCKED: route contrast or retirement incomplete' "$aj/lifecycle.log" || fail "15aj verdict"
echo "15BA HISTORICAL 15AJ: preserved log verified; raw replay suppressed; no execution"
echo "15BA PRIOR HANDLER BOUNDARY EVIDENCE MATCH"
al="$HOME/sg15al-preparation"
[[ -d "$al" && ! -L "$al" && -d "$al/15al-run-once" && ! -L "$al/15al-run-once" && ! -e "$al/runtime-arm" && ! -L "$al/runtime-arm" && -f "$al/lifecycle.log" && ! -L "$al/lifecycle.log" ]] || fail "15al prior evidence state"
[[ "$(stat -f '%Lp %Su' "$al/lifecycle.log")" == '600 personal' ]] || fail "15al log mode/owner"
[[ "$(shasum -a 256 "$al/lifecycle.log" | awk '{print $1}')" == 5d3e4e5525583be340ae751cb2d860bbc5f073d40edf462e6b21cc876b64d0f9 ]] || fail "15al lifecycle digest"
grep -Fxq '15AL BOUNDARY phase=synthetic layer=queue total=14 tag=14 source=14 cgMissing=0 ownWindow=0 noWindow=14 otherWindow=0 order=down,drag,drag,drag,drag,drag,drag,drag,drag,drag,drag,drag,drag,up' "$al/lifecycle.log" || fail "15al queue evidence"
grep -Fxq '15AL BOUNDARY phase=synthetic layer=window total=0 tag=0 source=0 cgMissing=0 ownWindow=0 noWindow=0 otherWindow=0 order=' "$al/lifecycle.log" || fail "15al window evidence"
for boundary in queue window view; do
    grep -Fxq "15AL BOUNDARY phase=control layer=$boundary total=3 tag=0 source=0 cgMissing=0 ownWindow=3 noWindow=0 otherWindow=0 order=down,drag,up" "$al/lifecycle.log" || fail "15al ordinary-input evidence $boundary"
done
grep -Fxq '15AL RESULT syntheticHandlerPass=false syntheticTapPass=true controlExact=false retirement=true fixtureClosed=true' "$al/lifecycle.log" || fail "15al verdict"
echo "15BA PRIOR DISPATCH BOUNDARY EVIDENCE MATCH"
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
au="$HOME/sg15au-preparation"
[[ -d "$au/15au-run-once" && ! -L "$au/15au-run-once" && ! -e "$au/runtime-arm" && ! -L "$au/runtime-arm" && -f "$au/lifecycle.log" && ! -L "$au/lifecycle.log" && -f "$au/identity" && ! -L "$au/identity" ]] || fail "15au consumed evidence missing"
[[ "$(shasum -a 256 "$au/lifecycle.log" | awk '{print $1}')" == 6b2e34c5e92191447c37ee84d882de13a40c48c17728bb43742072b615c48376 ]] || fail "15au lifecycle digest"
[[ "$(sed -n '1p' "$au/identity")" == f15a97853131cdb913230c00ec852a68b92e887f && "$(sed -n '2p' "$au/identity")" == 324b0f45887b208220a95763881e862e7d85297deaa8f20784fe380156f41295 ]] || fail "15au saved identity"
auapp="$au/StageGuardPointAdmissionContrast.app"
codesign --verify --strict -R '=identifier "local.stageguard.pointadmissioncontrast"' "$auapp"
codesign -dv --verbose=4 "$auapp" 2>&1 | grep -Fx 'CDHash=f15a97853131cdb913230c00ec852a68b92e887f'
[[ "$(shasum -a 256 "$auapp/Contents/MacOS/StageGuardPointAdmissionContrast" | awk '{print $1}')" == 324b0f45887b208220a95763881e862e7d85297deaa8f20784fe380156f41295 ]] || fail "15au executable identity"
grep -Eq '^15AU QUIET settled=true otherGuardsClean=true allPointsReady=true samples=187 failed=0 originalQuietWouldPass=true$' "$au/lifecycle.log" || fail "15au quiet result"
grep -Fxq '15AU COMPLETE otherGuardsClean=true allPointsReady=true retirement=true fixtureClosed=true noPosting=true' "$au/lifecycle.log" || fail "15au completion"
cmp -s "$au/window-before.log" "$au/window-after.log" || fail "15au immediate snapshots differ"
if pgrep -fl '/StageGuardPointAdmissionContrast[.]app/Contents/MacOS/StageGuardPointAdmissionContrast($| )'; then
    fail "15au fixture still present"
else
    rc=$?
    [[ "$rc" == 1 ]] || fail "15au process check unavailable"
fi
echo "15BA PRIOR NO-POSTING CONTRAST MATCH"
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
echo "15BA PRIOR 15AY CONSUMED EVIDENCE MATCH"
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
echo "15BA HISTORICAL VERIFICATION END: no historical candidate executed"
work="$HOME/sg15bar-preparation"
app="$work/StageGuardExplicitIdentityContrast.app"
bin="$app/Contents/MacOS/StageGuardExplicitIdentityContrast"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve existing preparation"
mkdir -m 700 "$work"
revision=a1ea16fbf112bcd8741b9a462d34702046b5edce
curl --fail --location --output "$work/source.zip" "https://codeload.github.com/BilinSun02/StageGuard/zip/$revision"
unzip -t "$work/source.zip" >"$work/archive.log"
unzip -q "$work/source.zip" -d "$work"
cd "$work/StageGuard-$revision"
while read -r expected path; do
    actual="$(git hash-object "$path")"
    [[ "$actual" == "$expected" ]] || fail "source pin mismatch $path"
    printf '%s %s\n' "$actual" "$path"
done <<'PINS' | tee "$work/source-pins.log"
3342ac2fb0dff21939a7f39a903cbedf7a515d77 Sources/ContinuousDragObservationPolicy.swift
815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift
1b12644c5962467a827b5a958b82bdacbbf9f6bb Sources/ContinuousDragIngress.swift
aecc5af5b3e015ea07394830065dde5e5802bda9 Tools/ContinuousDragNativeIngress.swift
6bbc850965fb5b0bc18af4ddc475fa025eaa7d37 Sources/ContinuousDragSubmission.swift
9de99e0f5a3e529e0483c8212550a72fc876ec7a Tools/ContinuousDragExplicitIdentityContrast/main.swift
c448658013c72242fbe6cbfb02f78b3c4efb16a1 Tools/ContinuousDragExplicitIdentityContrast/Info.plist
c9481cda8ff311c0e870198e50d3eed257135bba Tests/ContinuousDragSubmission/main.swift
fcc18331269e344731e9c88ad8163a43f4ecd371 Tools/ContinuousDragTrialVeto.swift
1bb4814845a171ec5071014635e390856995b9a8 Tests/ContinuousDragTrialVeto/main.swift
6fee5ab448e8fe7558011f9f2bb067ae38f41c12 Tests/ContinuousDragIdentityShadow/main.swift
PINS
[[ "$(wc -l <"$work/source-pins.log" | tr -d ' ')" == 11 ]] || fail "source pin count"
if xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics Tests/ContinuousDragIdentityShadow/main.swift -o "$work/shadow-test" >"$work/shadow-compile.log" 2>&1; then
    echo "15BA FRESH SHADOW COMPILE EXIT 0"
else
    cat "$work/shadow-compile.log"
    fail "shadow test compile"
fi
check_paused
set +e
echo "15BA FRESH OFFLINE SHADOW EXECUTION: constructed event only"
"$work/shadow-test" >"$work/shadow.log" 2>&1
shadowrc=$?
set -e
cat "$work/shadow.log"
shasum -a 256 "$work/shadow.log"
echo "15BA SHADOW EXIT $shadowrc"
check_paused
[[ "$shadowrc" == 0 ]] || fail "shadow hypothesis not confirmed; no candidate build"
grep -Fxq '15BA SHADOW RESULT confirmed=true originalExact=true noWindow=true noPosting=true noDispatch=true' "$work/shadow.log" || fail "shadow verdict"
xcrun swiftc -swift-version 5 Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragSubmission.swift Tests/ContinuousDragSubmission/main.swift -o "$work/submission-tests"
"$work/submission-tests" | tee "$work/submission-tests.log"
[[ "$(grep -c '^PASS ' "$work/submission-tests.log")" == 27 ]] || fail "fixture count"
xcrun swiftc -swift-version 5 Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragSubmission.swift Tools/ContinuousDragTrialVeto.swift Tests/ContinuousDragTrialVeto/main.swift -o "$work/veto-tests"
"$work/veto-tests" | tee "$work/veto-tests.log"
[[ "$(grep -c '^PASS ' "$work/veto-tests.log")" == 16 ]] || fail "new veto fixture count"
mkdir -p "$app/Contents/MacOS"
cp Tools/ContinuousDragExplicitIdentityContrast/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
if xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragIngress.swift Sources/ContinuousDragSubmission.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragNativeIngress.swift Tools/ContinuousDragTrialVeto.swift Tools/ContinuousDragExplicitIdentityContrast/main.swift -o "$bin" >"$work/compile.log" 2>&1; then
    echo "15BA COMPILE EXIT 0"
else
    cat "$work/compile.log"
    fail "native compilation failed"
fi
codesign --force --sign - "$app"
codesign --verify --strict -R '=identifier "local.stageguard.explicitidentitycontrast"' "$app"
sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc'
cdhash="$(printf '%s\n' "$sig" | sed -n 's/^CDHash=//p')"
digest="$(shasum -a 256 "$bin" | awk '{print $1}')"
[[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
printf '%s\n%s\n' "$cdhash" "$digest" >"$work/identity"
# Numbered groups generated on the guest, not manual concatenation.
awk '{printf "15BA IDENTITY line=%d length=%d\n", NR,length($0); for(i=1;i<=length($0);i+=8) printf "15BA GROUP %d %s\n", (i-1)/8+1,substr($0,i,8)}' "$work/identity"
[[ ! -e "$work/runtime-arm" && ! -L "$work/runtime-arm" && ! -e "$work/lifecycle.log" && ! -L "$work/lifecycle.log" ]] || fail "unexpected runtime artifacts"
check_paused
touch "$work/complete"
echo "15BA PREPARE PASS: 11 pins, shadow confirmed, 27 existing and 16 veto fixtures, native compile/sign; no launch, grants or runtime arm"

