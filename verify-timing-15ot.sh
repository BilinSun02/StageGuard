#!/bin/bash
# 15oT: timing-adapted preparation and one scoped paired runtime trial.
set -euo pipefail
fail() { echo "15OT BLOCKED: $*"; exit 2; }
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
check_all() {
    check_prior_trials
    check_timing
    check_timing_absent
}
prepare() {
    check_prior_trials
    check_timing_absent
    [[ ! -e "$twork" && ! -L "$twork" ]] || fail "preserve existing timing artifacts"
    mkdir -m 700 "$twork"
    local revision=feed612868afa77678a026031fb24f90673fdbab
    curl --fail --location --output "$twork/source.zip" "https://codeload.github.com/BilinSun02/StageGuard/zip/$revision"
    unzip -t "$twork/source.zip" >"$twork/archive.log"
    unzip -q "$twork/source.zip" -d "$twork"
    cd "$twork/StageGuard-$revision"
    while read -r expected path; do
        actual="$(git hash-object "$path")"
        [[ "$actual" == "$expected" ]] || fail "source mismatch $path"
        printf '%s %s\n' "$actual" "$path"
    done <<'PINS' | tee "$twork/source-pins.log"
3342ac2fb0dff21939a7f39a903cbedf7a515d77 Sources/ContinuousDragObservationPolicy.swift
815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift
71e21c63e964853e96e09a6c15489b20af9a76a6 Tools/ContinuousDragLifecycleTiming/main.swift
793541db0530742a010119fe4d7285efff5e2a4d Tools/ContinuousDragLifecycleTiming/Info.plist
PINS
    [[ "$(wc -l < "$twork/source-pins.log" | tr -d ' ')" == 4 ]] || fail "pin count mismatch"
    echo "4 TIMING SOURCE PINS MATCH"
    mkdir -p "$tapp/Contents/MacOS"
    cp Tools/ContinuousDragLifecycleTiming/Info.plist "$tapp/Contents/Info.plist"
    plutil -lint "$tapp/Contents/Info.plist"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$tapp/Contents/Info.plist")" == local.stageguard.lifecycletiming ]] || fail "bundle identifier mismatch"
    if xcrun swiftc -swift-version 5 -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragLifecycleTiming/main.swift -o "$texe" >"$twork/compile.log" 2>&1; then
        echo "COMPILE EXIT 0"
    else
        cat "$twork/compile.log"
        check_paused
        fail "compile failed"
    fi
    codesign --force --sign - "$tapp"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecycletiming"' "$tapp"
    codesign -dv --verbose=4 "$tapp" >"$twork/signature.log" 2>&1
    grep -Fx 'Signature=adhoc' "$twork/signature.log" || fail "expected ad-hoc signature"
    grep -Fx 'Identifier=local.stageguard.lifecycletiming' "$twork/signature.log" || fail "unexpected signing identifier"
    local cdhash digest
    cdhash="$(sed -n 's/^CDHash=//p' "$twork/signature.log")"
    digest="$(shasum -a 256 "$texe" | awk '{print $1}')"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid timing identity"
    (set -o noclobber; printf '%s\n%s\n' "$cdhash" "$digest" > "$twork/identity") || fail "cannot create timing identity"
    fresh
    check_prior_trials
    check_timing_absent
    touch "$twork/complete"
    check_timing
    echo "15OT PREPARE PASS: distinct timing variant; not launched or authorized"
}

fresh() {
    for p in "$tlog" "$tonce" "$twlog"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "existing contrast trial evidence; preserve it"
    done
}
record() { printf '%s\n' "$*" | tee -a "$twlog"; }
phase_open() {
    [[ -f "$tlog" && ! -L "$tlog" ]] &&
    grep -Fxq '15T QUIET END clean=true keyboard=0 pointer=0 scroll=0 disabled=0' "$tlog" &&
    grep -Fxq '15T INPUT: await Terminal witness READY; one lowercase q, no Return' "$tlog" &&
    ! grep -Eq '^15T (INPUT END|RETIRED|BLOCKED|PASS|REGISTRATION REFUSED)' "$tlog"
}
show_evidence() {
    for p in "$tlog" "$twlog"; do
        if [[ -f "$p" && ! -L "$p" ]]; then
            cat "$p"
            stat -f 'mode=%Lp owner=%Su' "$p"
            shasum -a 256 "$p"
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
        echo "15OT PREFLIGHT PASS: no launch or permission change by helper"
        ;;
    run)
        [[ -t 0 && -t 1 ]] || fail "requires focused interactive guest Terminal"
        check_all
        fresh
        mkdir -m 700 "$tonce" || fail "cannot reserve single launch"
        (set -o noclobber; : > "$twlog") || fail "cannot create receipt evidence"
        start=$SECONDS
        record "15OT LAUNCH ONCE: no input until witness READY"
        open -g -W "$tapp" &
        opener=$!
        shown=0
        attempted=0
        while kill -0 "$opener" 2>/dev/null; do
            (( SECONDS - start < 160 )) || fail "LaunchServices wait timed out; do not relaunch"
            if [[ -f "$tlog" && ! -L "$tlog" ]]; then
                count="$(wc -l < "$tlog")"
                if (( count > shown )); then
                    cat "$tlog"
                    shown=$count
                fi
                if (( attempted == 0 )) && phase_open; then
                    attempted=1
                    armed=$SECONDS
                    record "15OT WITNESS READY: enter lowercase q once within 90 seconds; no Return; elapsed=$((armed-start))s"
                    key=
                    if IFS= read -r -n 1 -t 90 key; then
                        received=$SECONDS
                        echo
                        if [[ "$key" == q ]]; then
                            if phase_open && kill -0 "$opener" 2>/dev/null; then
                                record "15OT RECEIPT: expected q; input phase still open; elapsed=$((received-start))s since launch; since READY=$((received-armed))s"
                            else
                                record "15OT RECEIPT: expected q; phase overlap NOT established; elapsed=$((received-start))s"
                            fi
                        else
                            record "15OT WITNESS BLOCKED: unexpected input; content not recorded"
                        fi
                    else
                        echo
                        record "15OT WITNESS BLOCKED: no complete input within interval"
                    fi
                    unset key
                fi
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        record "15OT OPEN WAIT EXIT $rc (not app exit code)"
        if (( attempted == 0 )); then
            record "15OT WITNESS NOT ARMED: clean open input phase not observed"
        fi
        show_evidence
        check_all
        echo "15OT RUN RETURNED: revoke exact contrast grant; verdict from paired evidence"
        ;;
    final)
        show_evidence
        check_all
        echo "15OT FINAL READ-ONLY CHECK COMPLETE: Settings revocation evidence separate"
        ;;
    *) fail "expected prepare, preflight, run or final" ;;
esac
