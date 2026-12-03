#!/bin/bash
# 15oC: prepare separate contrast bundle; never launch or grant permissions.
set -euo pipefail
fail() { echo "15OC BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
inv="$base/readiness/inventory"
work="$HOME/sg15or-preparation"
app="$work/StageGuardLifecycleProbe.app"
probe="$app/Contents/MacOS/StageGuardLifecycleProbe"
log="$work/lifecycle.log"
marker="$work/15ol-run-once"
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
check_bundle() {
    [[ -d "$app" && -f "$work/complete" && -f "$probe" ]] || fail "missing prepared artifacts"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecycleprobe"' "$app" || fail "probe signature mismatch"
    local sig
    sig="$(codesign -dv --verbose=4 "$app" 2>&1)" || fail "signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx 'CDHash=625ad7640a14595498f5a8e1147ca116a447488b' || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$probe" | awk '{print $1}')" == 7609bcfabf6b5b8b3ed73683c43ea882e1c612448a5af6aa11132c5039a9e12b ]] || fail "probe digest mismatch"
    echo "PINNED IMMUTABLE PROBE MATCH"
}
check_no_probe() {
    local rc
    if pgrep -fl '/StageGuardLifecycleProbe[.]app/Contents/MacOS/StageGuardLifecycleProbe($| )'; then
        fail "probe process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check failed"
    fi
    echo "NO MATCHING PROBE PROCESS"
}
check_fresh() {
    [[ ! -e "$log" && ! -L "$log" && ! -e "$marker" && ! -L "$marker" ]] || fail "prior launch evidence; preserve it"
}
# 15oW: independent Terminal receipt, no probe launch or permission change.
# Keep the original trial log and single-launch marker untouched.
check_previous() {
    [[ -f "$log" && ! -L "$log" && -d "$marker" && ! -L "$marker" ]] || fail "missing prior trial evidence"
    grep -Fx '15O START bundle=local.stageguard.lifecycleprobe pid=17462' "$log" || fail "prior start mismatch"
    grep -Fx '15N REGISTERED pid=17462 id=2114738097 effectiveMaskComplete=true requestedMask=264248574' "$log" || fail "prior registration mismatch"
    grep -Fx '15N QUIET END clean=true keyboard=0 pointer=0 scroll=0 disabled=0' "$log" || fail "prior quiet mismatch"
    grep -Fx '15N INPUT END healthy=true keyboardPairObserved=false keyboard=0 pointer=0 scroll=0 disabled=0' "$log" || fail "prior input mismatch"
    grep -Fx '15N RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' "$log" || fail "prior retirement mismatch"
    grep -Fx '15N BLOCKED: lifecycle or stimulus evidence incomplete' "$log" || fail "prior verdict mismatch"
    [[ "$(shasum -a 256 "$log" | awk '{print $1}')" == 8ede92433e61f43d28803555853a7c4dfe5bf10b2d79420f5123a9e2c09ad290 ]] || fail "prior log digest mismatch"
    shasum -a 256 "$log"
}
check_contrast_absent() {
    local rc
    if pgrep -fl '/StageGuardLifecycleContrast[.]app/Contents/MacOS/StageGuardLifecycleContrast($| )'; then
        fail "contrast process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "contrast process check failed"
    fi
}
check_paused
check_bundle
check_no_probe
check_previous
check_contrast_absent
revision=22702d346e8ae900268a22cd0029a8d133024291
scratch="$HOME/sg15oc-preparation"
[[ ! -e "$scratch" && ! -L "$scratch" ]] || fail "preserve existing contrast artifacts"
mkdir -m 700 "$scratch"
curl --fail --location --output "$scratch/source.zip" "https://codeload.github.com/BilinSun02/StageGuard/zip/$revision"
unzip -t "$scratch/source.zip" >"$scratch/archive.log"
unzip -q "$scratch/source.zip" -d "$scratch"
cd "$scratch/StageGuard-$revision"
while read -r expected path; do
    actual="$(git hash-object "$path")"
    [[ "$actual" == "$expected" ]] || fail "source mismatch $path"
    printf '%s %s\n' "$actual" "$path"
done <<'PINS' | tee "$scratch/source-pins.log"
3342ac2fb0dff21939a7f39a903cbedf7a515d77 Sources/ContinuousDragObservationPolicy.swift
815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift
c736e0e3cef619c2d5bf66c9025bb5557e15022e Tools/ContinuousDragLifecycleContrast/main.swift
fe68ec9ec59a44bec225c86af796d5d4f2526bbc Tools/ContinuousDragLifecycleContrast/Info.plist
PINS
[[ "$(wc -l < "$scratch/source-pins.log" | tr -d ' ')" == 4 ]] || fail "pin count mismatch"
echo "4 CONTRAST SOURCE PINS MATCH"
contrast="$scratch/StageGuardLifecycleContrast.app"
bin="$contrast/Contents/MacOS/StageGuardLifecycleContrast"
mkdir -p "$contrast/Contents/MacOS"
cp Tools/ContinuousDragLifecycleContrast/Info.plist "$contrast/Contents/Info.plist"
plutil -lint "$contrast/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$contrast/Contents/Info.plist")" == local.stageguard.lifecyclecontrast ]] || fail "bundle identifier mismatch"
if xcrun swiftc -swift-version 5 -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragLifecycleContrast/main.swift -o "$bin" >"$scratch/compile.log" 2>&1; then
    echo "COMPILE EXIT 0"
else
    cat "$scratch/compile.log"
    check_paused
    fail "compile failed"
fi
codesign --force --sign - "$contrast"
codesign --verify --strict -R '=identifier "local.stageguard.lifecyclecontrast"' "$contrast"
codesign -dv --verbose=4 "$contrast" >"$scratch/signature.log" 2>&1
grep -Fx 'Signature=adhoc' "$scratch/signature.log" || fail "expected ad-hoc signature"
grep -Fx 'Identifier=local.stageguard.lifecyclecontrast' "$scratch/signature.log" || fail "unexpected signing identifier"
grep -E '^CDHash=[0-9a-f]+$' "$scratch/signature.log" || fail "missing CDHash"
shasum -a 256 "$bin" | tee "$scratch/executable.sha256"
[[ ! -e "$scratch/lifecycle.log" && ! -L "$scratch/lifecycle.log" ]] || fail "unexpected launch evidence"
check_contrast_absent
check_no_probe
check_previous
check_paused
touch "$scratch/complete"
echo "15OC PASS: contrast built and ad-hoc signed; not launched or authorized"
