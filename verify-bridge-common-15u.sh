#!/bin/bash
# 15u: isolated native common-mode callback and retirement trial.
set -euo pipefail
fail() { echo "15U BLOCKED: $*"; exit 2; }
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
scratch="$HOME/sg15oc-preparation"
contrast="$scratch/StageGuardLifecycleContrast.app"
bin="$contrast/Contents/MacOS/StageGuardLifecycleContrast"
clog="$scratch/lifecycle.log"
once="$scratch/15ocr-run-once"
wlog="$scratch/terminal-receipt.log"
umask 077
check_contrast() {
    [[ -d "$contrast" && -f "$scratch/complete" && -f "$bin" ]] || fail "contrast preparation missing"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecyclecontrast"' "$contrast" || fail "contrast signature mismatch"
    local sig
    sig="$(codesign -dv --verbose=4 "$contrast" 2>&1)" || fail "contrast signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "contrast not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx 'CDHash=ece9ef3c3d8c5599aa6407f5c9ae2e6c272d8b7e' || fail "contrast CDHash mismatch"
    [[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == da6bdf0f5419018542b65b8a17614dd6eda696f7a7ac01fd6e1fe570cc01da65 ]] || fail "contrast executable mismatch"
    echo "PINNED IMMUTABLE CONTRAST MATCH"
}
check_prior_base() {
    check_paused
    check_bundle
    check_no_probe
    check_previous
    check_contrast
    check_contrast_absent
}
twork="$HOME/sg15ot-preparation"
tapp="$twork/StageGuardLifecycleTiming.app"
texe="$tapp/Contents/MacOS/StageGuardLifecycleTiming"
tlog="$twork/lifecycle.log"
tonce="$twork/15ot-run-once"
twlog="$twork/terminal-receipt.log"
check_prior_trials() {
    check_prior_base
    [[ -d "$once" && ! -L "$once" && -f "$clog" && ! -L "$clog" && -f "$wlog" && ! -L "$wlog" ]] || fail "15oCR evidence missing"
    [[ "$(shasum -a 256 "$clog" | awk '{print $1}')" == f991ff26f0c5c3dec5649975a0a139027c698a2b4f899e459b5085eb8fd9eedb ]] || fail "15oCR lifecycle digest mismatch"
    [[ "$(shasum -a 256 "$wlog" | awk '{print $1}')" == f0246e19314a32bf3cf319273f7ddb916c6d9d738e751ea741296173ecf9017f ]] || fail "15oCR receipt digest mismatch"
    shasum -a 256 "$clog" "$wlog"
}
check_timing_absent() {
    local rc
    if pgrep -fl '/StageGuardLifecycleTiming[.]app/Contents/MacOS/StageGuardLifecycleTiming($| )'; then
        fail "timing process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "timing process check failed"
    fi
    echo "NO MATCHING TIMING PROCESS"
}
check_timing() {
    [[ -d "$tapp" && -f "$twork/complete" && -f "$texe" && -f "$twork/identity" && ! -L "$twork/identity" ]] || fail "timing preparation missing"
    local sig cdhash digest
    cdhash="$(sed -n '1p' "$twork/identity")"
    digest="$(sed -n '2p' "$twork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid preparation identity"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecycletiming"' "$tapp" || fail "timing signature mismatch"
    sig="$(codesign -dv --verbose=4 "$tapp" 2>&1)" || fail "timing signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "timing not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "timing CDHash mismatch"
    [[ "$(shasum -a 256 "$texe" | awk '{print $1}')" == "$digest" ]] || fail "timing executable mismatch"
    echo "TIMING CDHash=$cdhash SHA256=$digest"
}
check_old_all() {
    check_prior_trials
    check_timing
    check_timing_absent
}
check_accepted() {
    check_old_all
    [[ "$(sed -n '1p' "$twork/identity")" == 8d9536f8515aa6fad651a2979502675232fb588b &&
       "$(sed -n '2p' "$twork/identity")" == 55d744644a02203c8debb048ea57a959ddafb181fc8ba6187a56e9ba20d92e69 ]] || fail "accepted timing identity mismatch"
    [[ -d "$tonce" && ! -L "$tonce" && -f "$tlog" && ! -L "$tlog" && -f "$twlog" && ! -L "$twlog" ]] || fail "accepted timing evidence missing"
    [[ "$(shasum -a 256 "$tlog" | awk '{print $1}')" == 7db15dc367b41b9246bc00504416dfa4c27885508ec66a26b77fbeddf9ce4426 &&
       "$(shasum -a 256 "$twlog" | awk '{print $1}')" == 7f3e375cdd35c62767bdf56c74eb35c8fa94d06a24d26923e81e5ce7062959cd ]] || fail "accepted timing evidence digest mismatch"
    grep -Fx '15T PASS: registration and keyboard-category callback lifecycle only' "$tlog" || fail "timing PASS missing"
    grep -F '15OT RECEIPT: expected q; input phase still open;' "$twlog" || fail "timing receipt missing"
    shasum -a 256 "$tlog" "$twlog"
}
rwork="$HOME/sg15r-preparation"
rapp="$rwork/StageGuardBridgeVeto.app"
rexe="$rapp/Contents/MacOS/StageGuardBridgeVeto"
rlog="$rwork/lifecycle.log"
ronce="$rwork/15r-run-once"
rwlog="$rwork/terminal-receipt.log"
check_prior_accepted() {
    check_accepted
    [[ -f "$HOME/sg15p-sourcecheck/complete" && -f "$HOME/sg15q-sourcecheck/complete" ]] || fail "prior bridge gate missing"
    [[ "$(shasum -a 256 "$HOME/sg15q-sourcecheck/libNativeIngress.dylib" | awk '{print $1}')" == bd00fc7861163d28e88fe9596a9389755871409121b8d4cf84f3123eb9cdace1 ]] || fail "15q library digest mismatch"
    grep -Fx '15T REGISTERED pid=19871 id=1469834481 effectiveMaskComplete=true requestedMask=264248574' "$tlog" || fail "prior registration mismatch"
}
check_bridge_absent() {
    local rc
    if pgrep -fl '/StageGuardBridgeVeto[.]app/Contents/MacOS/StageGuardBridgeVeto($| )'; then
        fail "bridge veto process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "bridge veto process check failed"
    fi
    echo "NO MATCHING BRIDGE VETO PROCESS"
}
check_bridge() {
    [[ -d "$rapp" && -f "$rwork/complete" && -f "$rexe" && -f "$rwork/identity" && ! -L "$rwork/identity" ]] || fail "bridge preparation missing"
    local sig cdhash digest
    cdhash="$(sed -n '1p' "$rwork/identity")"
    digest="$(sed -n '2p' "$rwork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid bridge identity"
    codesign --verify --strict -R '=identifier "local.stageguard.bridgeveto"' "$rapp" || fail "bridge signature mismatch"
    sig="$(codesign -dv --verbose=4 "$rapp" 2>&1)" || fail "bridge signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "bridge not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "bridge CDHash mismatch"
    [[ "$(shasum -a 256 "$rexe" | awk '{print $1}')" == "$digest" ]] || fail "bridge executable mismatch"
    echo "BRIDGE VETO CDHash=$cdhash SHA256=$digest"
}
check_veto_bundle_and_prior() {
    check_prior_accepted
    check_bridge
    check_bridge_absent
}

check_veto_accepted() {
    check_veto_bundle_and_prior
    [[ "$(sed -n '1p' "$rwork/identity")" == 46baa8012335d42c4a10fada2ab697d30e793063 &&
       "$(sed -n '2p' "$rwork/identity")" == c1ec0fd9f56d62ea6b5fb16629ccf27848d79e45d56824f24a3c425686ffdac5 ]] || fail "15r identity mismatch"
    [[ -d "$ronce" && ! -L "$ronce" && -f "$rlog" && ! -L "$rlog" && -f "$rwlog" && ! -L "$rwlog" ]] || fail "15r evidence missing"
    [[ "$(shasum -a 256 "$rlog" | awk '{print $1}')" == 3301ddc0ea2886f0f78c1d2f4c18878700b1e31364d19f3caae8d55759bcff15 &&
       "$(shasum -a 256 "$rwlog" | awk '{print $1}')" == de06cf925ed08a0c4fbb52d0c0f427d2b621761d2bccf1e79b041d3c70d18750 ]] || fail "15r evidence digest mismatch"
    grep -Fx '15R PASS: native keyboard-category veto and retirement only' "$rlog" || fail "15r PASS missing"
    grep -F '15R RECEIPT: expected q; input phase still open;' "$rwlog" || fail "15r receipt missing"
    grep -Fx '815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift' "$rwork/source-pins.log" || fail "15r registration source pin mismatch"
    grep -Fx '86c6b16a15e4f5a6419f3730c3fb5d851171667b Tools/ContinuousDragBridgeVeto/Info.plist' "$rwork/source-pins.log" || fail "15r plist pin mismatch"
    shasum -a 256 "$rlog" "$rwlog"
}
uwork="$HOME/sg15u-preparation"
uapp="$uwork/StageGuardBridgeCommon.app"
uexe="$uapp/Contents/MacOS/StageGuardBridgeCommon"
ulog="$uwork/lifecycle.log"
uonce="$uwork/15u-run-once"
uwlog="$uwork/terminal-receipt.log"
check_classification_accepted() {
    check_veto_accepted
    local s="$HOME/sg15s-sourcecheck"
    [[ -f "$s/complete" && -f "$s/classification-tests.log" && ! -L "$s/classification-tests.log" ]] || fail "15s evidence missing"
    [[ "$(shasum -a 256 "$s/classification-tests.log" | awk '{print $1}')" == d905315500b8bec1574caeb5904189382949c03b30d4849a51c1f0cd3af4622d ]] || fail "15s fixture log digest differs from exact expected PASS lines"
    [[ "$(grep -c '^PASS ' "$s/classification-tests.log")" == 17 ]] || fail "15s fixture count mismatch"
    echo "15U 15S ACCEPTED LOG MATCH"
    shasum -a 256 "$s/classification-tests.log"
}
check_common_absent() {
    local rc
    if pgrep -fl '/StageGuardBridgeCommon[.]app/Contents/MacOS/StageGuardBridgeCommon($| )'; then
        fail "common-mode diagnostic process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "common-mode process check failed"
    fi
    echo "NO MATCHING COMMON-MODE PROCESS"
}
check_common() {
    [[ -d "$uapp" && -f "$uwork/complete" && -f "$uexe" && -f "$uwork/identity" && ! -L "$uwork/identity" ]] || fail "common-mode preparation missing"
    local sig cdhash digest
    cdhash="$(sed -n '1p' "$uwork/identity")"
    digest="$(sed -n '2p' "$uwork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid common-mode identity"
    codesign --verify --strict -R '=identifier "local.stageguard.bridgecommon"' "$uapp" || fail "common-mode signature mismatch"
    sig="$(codesign -dv --verbose=4 "$uapp" 2>&1)" || fail "common-mode signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "common-mode not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "common-mode CDHash mismatch"
    [[ "$(shasum -a 256 "$uexe" | awk '{print $1}')" == "$digest" ]] || fail "common-mode executable mismatch"
    echo "COMMON MODE CDHash=$cdhash SHA256=$digest"
    printf '%s\n' "$digest" | awk '{for(i=1;i<=8;i++) printf "15U EXECUTABLE SHA256 GROUP %d: %s\n", i, substr($0,(i-1)*8+1,8)}'
}
check_all() {
    check_classification_accepted
    check_common
    check_common_absent
}

prepare() {
    check_classification_accepted
    check_common_absent
    [[ ! -e "$uwork" && ! -L "$uwork" ]] || fail "preserve existing common-mode artifacts"
    mkdir -m 700 "$uwork"
    local revision=7d0c33f70ca29ccf4c10443c79f493a4a12f4107
    curl --fail --location --output "$uwork/source.zip" "https://codeload.github.com/BilinSun02/StageGuard/zip/$revision"
    unzip -t "$uwork/source.zip" >"$uwork/archive.log"
    unzip -q "$uwork/source.zip" -d "$uwork"
    cd "$uwork/StageGuard-$revision"
    while read -r expected path; do
        actual="$(git hash-object "$path")"
        [[ "$actual" == "$expected" ]] || fail "source mismatch $path"
        printf '%s %s\n' "$actual" "$path"
    done <<'PINS' | tee "$uwork/source-pins.log"
3342ac2fb0dff21939a7f39a903cbedf7a515d77 Sources/ContinuousDragObservationPolicy.swift
815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift
1b12644c5962467a827b5a958b82bdacbbf9f6bb Sources/ContinuousDragIngress.swift
aecc5af5b3e015ea07394830065dde5e5802bda9 Tools/ContinuousDragNativeIngress.swift
3e532e542ea8fc6ed08d3057a59b2a851c14063e Tools/ContinuousDragBridgeCommon/main.swift
f0a4a0cc73257debe27e99ea45e4c43ff4ec12cf Tools/ContinuousDragBridgeCommon/Info.plist
PINS
    [[ "$(wc -l < "$uwork/source-pins.log" | tr -d ' ')" == 6 ]] || fail "pin count mismatch"
    echo "6 COMMON-MODE SOURCE PINS MATCH"
    mkdir -p "$uapp/Contents/MacOS"
    cp Tools/ContinuousDragBridgeCommon/Info.plist "$uapp/Contents/Info.plist"
    plutil -lint "$uapp/Contents/Info.plist"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$uapp/Contents/Info.plist")" == local.stageguard.bridgecommon ]] || fail "bundle identifier mismatch"
    if xcrun swiftc -swift-version 5 -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Sources/ContinuousDragIngress.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragNativeIngress.swift Tools/ContinuousDragBridgeCommon/main.swift -o "$uexe" >"$uwork/compile.log" 2>&1; then
        echo "COMPILE EXIT 0"
    else
        cat "$uwork/compile.log"
        check_paused
        fail "compile failed"
    fi
    codesign --force --sign - "$uapp"
    codesign --verify --strict -R '=identifier "local.stageguard.bridgecommon"' "$uapp"
    codesign -dv --verbose=4 "$uapp" >"$uwork/signature.log" 2>&1
    grep -Fx 'Signature=adhoc' "$uwork/signature.log" || fail "expected ad-hoc signature"
    grep -Fx 'Identifier=local.stageguard.bridgecommon' "$uwork/signature.log" || fail "unexpected signing identifier"
    local cdhash digest
    cdhash="$(sed -n 's/^CDHash=//p' "$uwork/signature.log")"
    digest="$(shasum -a 256 "$uexe" | awk '{print $1}')"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid common-mode identity"
    (set -o noclobber; printf '%s\n%s\n' "$cdhash" "$digest" > "$uwork/identity") || fail "cannot create common-mode identity"
    fresh
    check_classification_accepted
    check_common_absent
    touch "$uwork/complete"
    check_common
    echo "15U PREPARE PASS: distinct common-mode diagnostic; not launched or authorized"
}

fresh() {
    for p in "$ulog" "$uonce" "$uwlog"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "existing common-mode trial evidence; preserve it"
    done
}
record() { printf '%s\n' "$*" | tee -a "$uwlog"; }
phase_open() {
    [[ -f "$ulog" && ! -L "$ulog" ]] &&
    grep -Fxq '15U QUIET END clean=true keyboard=0 pointer=0 scroll=0 disabled=0' "$ulog" &&
    grep -Fxq '15U INPUT: await Terminal witness READY; one lowercase q, no Return' "$ulog" &&
    ! grep -Eq '^15U (INPUT END|RETIRED|BLOCKED|PASS|REGISTRATION REFUSED)' "$ulog"
}
show_evidence() {
    for p in "$ulog" "$uwlog"; do
        if [[ -f "$p" && ! -L "$p" ]]; then
            cat "$p"
            stat -f 'mode=%Lp owner=%Su' "$p"
            shasum -a 256 "$p"
            shasum -a 256 "$p" | awk '{for(i=1;i<=8;i++) printf "SHA256 GROUP %d: %s\n", i, substr($1,(i-1)*8+1,8)}'
        else
            echo "EVIDENCE ABSENT: $p"
        fi
    done
}
[[ $# == 1 ]] || fail "expected prepare, preflight, run or final"
case "$1" in
    prepare)
        prepare
        ;;
    preflight)
        check_all
        fresh
        echo "15U PREFLIGHT PASS: no launch or permission change by helper"
        ;;
    run)
        [[ -t 0 && -t 1 ]] || fail "requires focused interactive guest Terminal"
        check_all
        fresh
        mkdir -m 700 "$uonce" || fail "cannot reserve single launch"
        (set -o noclobber; : > "$uwlog") || fail "cannot create receipt evidence"
        start=$SECONDS
        record "15U LAUNCH ONCE: no input until witness READY"
        open -g -W "$uapp" &
        opener=$!
        shown=0
        attempted=0
        while kill -0 "$opener" 2>/dev/null; do
            (( SECONDS - start < 160 )) || fail "LaunchServices wait timed out; do not relaunch"
            if [[ -f "$ulog" && ! -L "$ulog" ]]; then
                count="$(wc -l < "$ulog")"
                if (( count > shown )); then
                    cat "$ulog"
                    shown=$count
                fi
                if (( attempted == 0 )) && phase_open; then
                    attempted=1
                    armed=$SECONDS
                    record "15U WITNESS READY: enter lowercase q once within 90 seconds; no Return; elapsed=$((armed-start))s"
                    key=
                    if IFS= read -r -n 1 -t 90 key; then
                        received=$SECONDS
                        echo
                        if [[ "$key" == q ]]; then
                            if phase_open && kill -0 "$opener" 2>/dev/null; then
                                record "15U RECEIPT: expected q; input phase still open; elapsed=$((received-start))s since launch; since READY=$((received-armed))s"
                            else
                                record "15U RECEIPT: expected q; phase overlap NOT established; elapsed=$((received-start))s"
                            fi
                        else
                            record "15U WITNESS BLOCKED: unexpected input; content not recorded"
                        fi
                    else
                        echo
                        record "15U WITNESS BLOCKED: no complete input within interval"
                    fi
                    unset key
                fi
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        record "15U OPEN WAIT EXIT $rc (not app exit code)"
        if (( attempted == 0 )); then
            record "15U WITNESS NOT ARMED: clean open input phase not observed"
        fi
        show_evidence
        check_all
        echo "15U RUN RETURNED: revoke exact common-mode grant; verdict from paired evidence"
        ;;
    final)
        show_evidence
        check_all
        echo "15U FINAL READ-ONLY CHECK COMPLETE: Settings revocation evidence separate"
        ;;
    *) fail "expected prepare, preflight, run or final" ;;
esac
