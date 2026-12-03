#!/bin/bash
# 15au: prepare and one no-posting dual-observer point acquisition.
set -euo pipefail
fail() { echo "15AU BLOCKED: $*"; exit 2; }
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
if [[ $# == 1 && "$1" == prepare ]]; then

check_paused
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
cat "$ai/lifecycle.log"
echo "15AU PRIOR ACTIVATION EVIDENCE MATCH"
aj="$HOME/sg15aj-preparation"
[[ -d "$aj" && ! -L "$aj" && -d "$aj/15aj-run-once" && ! -L "$aj/15aj-run-once" && ! -e "$aj/runtime-arm" && ! -L "$aj/runtime-arm" && -f "$aj/lifecycle.log" && ! -L "$aj/lifecycle.log" ]] || fail "15aj prior evidence state"
[[ "$(stat -f '%Lp %Su' "$aj/lifecycle.log")" == '600 personal' ]] || fail "15aj log mode/owner"
[[ "$(shasum -a 256 "$aj/lifecycle.log" | awk '{print $1}')" == 22a3857cd720879672a02c20d28c16de6d89472b14e8b222faf30a43e299e997 ]] || fail "15aj lifecycle digest"
grep -Fxq '15AJ START pid=45670 target=self route=processDirected' "$aj/lifecycle.log" || fail "15aj PID/route"
grep -Fxq '15AJ HANDLER received=0 exact=false foreign=0 identityMismatch=0 orderMismatch=0 geometryMismatch=0' "$aj/lifecycle.log" || fail "15aj handler evidence"
grep -Fxq '15AJ SESSION RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true cleanupConfirmed=true evidenceComplete=false' "$aj/lifecycle.log" || fail "15aj session retirement"
grep -Fxq '15AJ RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' "$aj/lifecycle.log" || fail "15aj process retirement"
grep -Fxq '15AJ BLOCKED: route contrast or retirement incomplete' "$aj/lifecycle.log" || fail "15aj verdict"
cat "$aj/lifecycle.log"
echo "15AU PRIOR HANDLER BOUNDARY EVIDENCE MATCH"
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
echo "15AU PRIOR DISPATCH BOUNDARY EVIDENCE MATCH"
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
work="$HOME/sg15au-preparation"
app="$work/StageGuardPointAdmissionContrast.app"
bin="$app/Contents/MacOS/StageGuardPointAdmissionContrast"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve existing preparation"
mkdir -m 700 "$work"
revision=807aded0349f27f6086f248ad84133a926983514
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
9f44966022510686232f8cc5d8e11d9e281bbc6f Tools/ContinuousDragPointAdmissionContrast/main.swift
715f22babc801a5904ea90fbcf36c3a5289dcba2 Tools/ContinuousDragPointAdmissionContrast/Info.plist
c9481cda8ff311c0e870198e50d3eed257135bba Tests/ContinuousDragSubmission/main.swift
PINS
[[ "$(wc -l <"$work/source-pins.log" | tr -d ' ')" == 8 ]] || fail "source pin count"
xcrun swiftc -swift-version 5 Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragSubmission.swift Tests/ContinuousDragSubmission/main.swift -o "$work/submission-tests"
"$work/submission-tests" | tee "$work/submission-tests.log"
[[ "$(grep -c '^PASS ' "$work/submission-tests.log")" == 27 ]] || fail "fixture count"
mkdir -p "$app/Contents/MacOS"
cp Tools/ContinuousDragPointAdmissionContrast/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
if xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragIngress.swift Sources/ContinuousDragSubmission.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragNativeIngress.swift Tools/ContinuousDragPointAdmissionContrast/main.swift -o "$bin" >"$work/compile.log" 2>&1; then
    echo "15AU COMPILE EXIT 0"
else
    cat "$work/compile.log"
    fail "native compilation failed"
fi
codesign --force --sign - "$app"
codesign --verify --strict -R '=identifier "local.stageguard.pointadmissioncontrast"' "$app"
sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc'
cdhash="$(printf '%s\n' "$sig" | sed -n 's/^CDHash=//p')"
digest="$(shasum -a 256 "$bin" | awk '{print $1}')"
[[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
printf '%s\n%s\n' "$cdhash" "$digest" >"$work/identity"
# Numbered groups generated on the guest, not manual concatenation.
awk '{printf "15AU IDENTITY line=%d length=%d\n", NR,length($0); for(i=1;i<=length($0);i+=8) printf "15AU GROUP %d %s\n", (i-1)/8+1,substr($0,i,8)}' "$work/identity"
[[ ! -e "$work/runtime-arm" && ! -L "$work/runtime-arm" && ! -e "$work/lifecycle.log" && ! -L "$work/lifecycle.log" ]] || fail "unexpected runtime artifacts"
check_paused
touch "$work/complete"
echo "15AU PREPARE PASS: 8 pins, 27 existing pure fixtures, native compile/sign; no launch, grants or runtime arm"

    set -- preflight
fi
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
        shasum -a 256 "$log" | awk '{printf "15AU LOG SHA256 ";for(i=1;i<=8;i++)printf "%s%s",substr($1,(i-1)*8+1,8),(i==8?"\n":" ")}'
    else
        echo "15AU LOG ABSENT"
    fi
}
disarm() {
    if [[ -d "$arm" && ! -L "$arm" ]]; then
        rmdir "$arm" || echo "15AU DISARM INCOMPLETE"
    fi
}
# Run arguments are tester attestations of visually verified exact-app grants.
# They do not inspect TCC or substitute for native preflight inside the app.
[[ $# -ge 1 ]] || fail "expected prepare, preflight, run im-on ax-on blank-point, or final"
case "$1" in
    preflight|final) [[ $# == 1 ]] || fail "unexpected arguments" ;;
    run) [[ $# == 4 && "$2" == im-on && "$3" == ax-on && "$4" == blank-point ]] || fail "verify exact-app grants and innocuous stationary pointer context before run" ;;
    *) fail "expected prepare, preflight, run im-on ax-on blank-point, or final" ;;
esac
check_paused
check_prior
check_identity
case "$1" in
    preflight)
        check_absent
        check_fresh
        [[ ! -e "$snapshot" && ! -L "$snapshot" && ! -e "$work/window-snapshot.swift" && ! -L "$work/window-snapshot.swift" && ! -e "$work/window-snapshot.sha256" && ! -L "$work/window-snapshot.sha256" ]] || fail "preserve existing snapshot preparation"
        (set -o noclobber; cat >"$work/window-snapshot.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Darwin
// Read-only, no title/content, no accessibility request or window mutation.
guard let front = NSWorkspace.shared.frontmostApplication,
      let bundle = front.bundleIdentifier,
      let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { exit(2) }
print("frontmost=\(bundle) pid=\(front.processIdentifier)")
var result = [String]()
for row in rows {
    guard let layer = row[kCGWindowLayer as String] as? NSNumber, layer.intValue == 0,
          let owner = row[kCGWindowOwnerPID as String] as? NSNumber,
          let number = row[kCGWindowNumber as String] as? NSNumber else { continue }
    result.append("visibleNormal ownerPID=\(owner) windowID=\(number)")
}
for line in result.sorted() { print(line) }
print("visibleNormalCount=\(result.count)")
SWIFT
        )
        xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/window-snapshot.swift" -o "$snapshot"
        shasum -a 256 "$snapshot" | awk '{print $1}' >"$work/window-snapshot.sha256"
        check_snapshot
        [[ ! -e "$work/clearance.swift" && ! -L "$work/clearance.swift" && ! -e "$work/clearance" && ! -L "$work/clearance" && ! -e "$work/clearance.sha256" && ! -L "$work/clearance.sha256" ]] || fail "preserve existing clearance preparation"
        (set -o noclobber; cat >"$work/clearance.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Darwin
guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Terminal",
      let screen = NSScreen.screens.first, NSScreen.screens.count == 1,
      screen.frame.origin == .zero, CGDisplayBounds(CGMainDisplayID()).origin == .zero,
      abs(screen.frame.width - CGDisplayBounds(CGMainDisplayID()).width) < 0.5,
      abs(screen.frame.height - CGDisplayBounds(CGMainDisplayID()).height) < 0.5,
      screen.visibleFrame.width >= 440, screen.visibleFrame.height >= 320,
      let cursor = CGEvent(source: nil)?.location else {
    print("15AU PRELAUNCH BLOCKED: Terminal/display/cursor"); exit(2)
}
let rect = NSRect(x: cursor.x - 160, y: screen.frame.maxY - cursor.y - 100, width: 320, height: 200)
let f = screen.visibleFrame
let clear = f.contains(rect.insetBy(dx: -20, dy: -60))
print("15AU PRELAUNCH CLEARANCE ready=\(clear) left=\(rect.minX - 20 - f.minX) right=\(f.maxX - rect.maxX - 20) bottom=\(rect.minY - 60 - f.minY) top=\(f.maxY - rect.maxY - 60)")
exit(clear ? 0 : 2)
SWIFT
        )
xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/clearance.swift" -o "$work/clearance"
        shasum -a 256 "$work/clearance" | awk '{print $1}' >"$work/clearance.sha256"
        "$snapshot"
        check_paused
        echo "15AU RUNTIME PREFLIGHT PASS: no launch or grants"
        ;;
    run)
        check_absent
        check_fresh
        echo "15AU TESTER ATTESTATION: exact-app IM and AX on; innocuous stationary pointer context confirmed; native gates still required"
        [[ -x "$work/clearance" && ! -L "$work/clearance" && -f "$work/clearance.sha256" && ! -L "$work/clearance.sha256" ]] || fail "clearance sampler missing"
        [[ "$(shasum -a 256 "$work/clearance" | awk '{print $1}')" == "$(cat "$work/clearance.sha256")" ]] || fail "clearance sampler digest"
        "$work/clearance" || fail "prelaunch clearance refused; no runtime marker or arm created"
        capture "$work/window-before.log"
        grep -Eq '^frontmost=com[.]apple[.]Terminal pid=[0-9]+$' "$work/window-before.log" || fail "Terminal must be foreground before launch"
        mkdir -m 700 "$once"
        mkdir -m 700 "$arm"
        trap disarm EXIT
        echo "15AU LAUNCH ONCE: no posting; hands off throughout; no click control"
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
        echo "15AU OPEN WAIT EXIT $rc (not app exit code)"
        disarm
        trap - EXIT
        [[ ! -e "$arm" && ! -L "$arm" ]] || fail "arm remains"
        check_absent
        check_paused
        check_identity
        capture "$work/window-after.log"
        if cmp -s "$work/window-before.log" "$work/window-after.log"; then
            echo "15AU POSTEXIT SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15AU POSTEXIT SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-after.log" || true
        fi
        show_log
        echo "15AU RUN RETURNED: restore only new grants; return to original Terminal window"
        ;;
    final)
        check_absent
        [[ -d "$once" && ! -L "$once" && ! -e "$arm" && ! -L "$arm" && -f "$work/window-before.log" && ! -L "$work/window-before.log" ]] || fail "marker/arm/baseline mismatch"
        capture "$work/window-final.log"
        if cmp -s "$work/window-before.log" "$work/window-final.log"; then
            echo "15AU FINAL SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15AU FINAL SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-final.log" || true
        fi
        show_log
        check_paused
        echo "15AU FINAL READ-ONLY CHECK COMPLETE"
        ;;
    *) fail "expected prepare, preflight, run im-on ax-on blank-point, or final" ;;
esac
