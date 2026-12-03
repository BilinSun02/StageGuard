#!/bin/bash
# 15aj: compile-only disposable handler fixture; no launch or grants.
set -euo pipefail
fail() { echo "15AJ BLOCKED: $*"; exit 2; }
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
[[ $# == 0 ]] || fail "compile-only helper takes no arguments"
umask 077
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
echo "15AJ PRIOR ACTIVATION EVIDENCE MATCH"
work="$HOME/sg15aj-preparation"
app="$work/StageGuardHandlerContrastCorrected.app"
bin="$app/Contents/MacOS/StageGuardHandlerContrastCorrected"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve existing preparation"
mkdir -m 700 "$work"
revision=35fcc3f0411749b23c0f4328b9c1701dde4abb31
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
1138456518682f13e13036be136ec57baa8c49d8 Tools/ContinuousDragHandlerContrastCorrected/main.swift
f4fcad1cd1684bea2159be16b027e90e3a254c66 Tools/ContinuousDragHandlerContrastCorrected/Info.plist
c9481cda8ff311c0e870198e50d3eed257135bba Tests/ContinuousDragSubmission/main.swift
PINS
[[ "$(wc -l <"$work/source-pins.log" | tr -d ' ')" == 8 ]] || fail "source pin count"
xcrun swiftc -swift-version 5 Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragSubmission.swift Tests/ContinuousDragSubmission/main.swift -o "$work/submission-tests"
"$work/submission-tests" | tee "$work/submission-tests.log"
[[ "$(grep -c '^PASS ' "$work/submission-tests.log")" == 27 ]] || fail "fixture count"
mkdir -p "$app/Contents/MacOS"
cp Tools/ContinuousDragHandlerContrastCorrected/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
if xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragIngress.swift Sources/ContinuousDragSubmission.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragNativeIngress.swift Tools/ContinuousDragHandlerContrastCorrected/main.swift -o "$bin" >"$work/compile.log" 2>&1; then
    echo "15AJ COMPILE EXIT 0"
else
    cat "$work/compile.log"
    fail "native compilation failed"
fi
codesign --force --sign - "$app"
codesign --verify --strict -R '=identifier "local.stageguard.handlercontrastcorrected"' "$app"
sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc'
cdhash="$(printf '%s\n' "$sig" | sed -n 's/^CDHash=//p')"
digest="$(shasum -a 256 "$bin" | awk '{print $1}')"
[[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
printf '%s\n%s\n' "$cdhash" "$digest" >"$work/identity"
# Numbered groups generated on the guest, not manual concatenation.
awk '{printf "15AJ IDENTITY line=%d length=%d\n", NR,length($0); for(i=1;i<=length($0);i+=8) printf "15AJ GROUP %d %s\n", (i-1)/8+1,substr($0,i,8)}' "$work/identity"
[[ ! -e "$work/runtime-arm" && ! -L "$work/runtime-arm" && ! -e "$work/lifecycle.log" && ! -L "$work/lifecycle.log" ]] || fail "unexpected runtime artifacts"
check_paused
touch "$work/complete"
echo "15AJ PREPARE PASS: 8 pins, 27 existing pure fixtures, native compile/sign; no launch, grants or runtime arm"
