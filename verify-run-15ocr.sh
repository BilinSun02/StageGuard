#!/bin/bash
# 15oCR: one scoped LaunchServices trial with an independent Terminal receipt.
set -euo pipefail
fail() { echo "15OCR BLOCKED: $*"; exit 2; }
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
check_all() {
    check_paused
    check_bundle
    check_no_probe
    check_previous
    check_contrast
    check_contrast_absent
}
fresh() {
    for p in "$clog" "$once" "$wlog"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "existing contrast trial evidence; preserve it"
    done
}
record() { printf '%s\n' "$*" | tee -a "$wlog"; }
phase_open() {
    [[ -f "$clog" && ! -L "$clog" ]] &&
    grep -Fxq '15C QUIET END clean=true keyboard=0 pointer=0 scroll=0 disabled=0' "$clog" &&
    grep -Fxq '15C INPUT: await Terminal witness READY; one lowercase q, no Return' "$clog" &&
    ! grep -Eq '^15C (INPUT END|RETIRED|BLOCKED|PASS|REGISTRATION REFUSED)' "$clog"
}
show_evidence() {
    for p in "$clog" "$wlog"; do
        if [[ -f "$p" && ! -L "$p" ]]; then
            cat "$p"
            stat -f 'mode=%Lp owner=%Su' "$p"
            shasum -a 256 "$p"
        else
            echo "EVIDENCE ABSENT: $p"
        fi
    done
}
[[ $# == 1 ]] || fail "expected preflight, run or final"
case "$1" in
    preflight)
        check_all
        fresh
        echo "15OCR PREFLIGHT PASS: no launch or permission change by helper"
        ;;
    run)
        [[ -t 0 && -t 1 ]] || fail "requires focused interactive guest Terminal"
        check_all
        fresh
        mkdir -m 700 "$once" || fail "cannot reserve single launch"
        (set -o noclobber; : > "$wlog") || fail "cannot create receipt evidence"
        start=$SECONDS
        record "15OCR LAUNCH ONCE: no input until witness READY"
        open -g -W "$contrast" &
        opener=$!
        shown=0
        attempted=0
        while kill -0 "$opener" 2>/dev/null; do
            (( SECONDS - start < 65 )) || fail "LaunchServices wait timed out; do not relaunch"
            if [[ -f "$clog" && ! -L "$clog" ]]; then
                count="$(wc -l < "$clog")"
                if (( count > shown )); then
                    cat "$clog"
                    shown=$count
                fi
                if (( attempted == 0 )) && phase_open; then
                    attempted=1
                    armed=$SECONDS
                    record "15OCR WITNESS READY: enter lowercase q once within 18 seconds; no Return; elapsed=$((armed-start))s"
                    key=
                    if IFS= read -r -n 1 -t 18 key; then
                        received=$SECONDS
                        echo
                        if [[ "$key" == q ]]; then
                            if phase_open && kill -0 "$opener" 2>/dev/null; then
                                record "15OCR RECEIPT: expected q; input phase still open; elapsed=$((received-start))s since launch; since READY=$((received-armed))s"
                            else
                                record "15OCR RECEIPT: expected q; phase overlap NOT established; elapsed=$((received-start))s"
                            fi
                        else
                            record "15OCR WITNESS BLOCKED: unexpected input; content not recorded"
                        fi
                    else
                        echo
                        record "15OCR WITNESS BLOCKED: no complete input within interval"
                    fi
                    unset key
                fi
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        record "15OCR OPEN WAIT EXIT $rc (not app exit code)"
        if (( attempted == 0 )); then
            record "15OCR WITNESS NOT ARMED: clean open input phase not observed"
        fi
        show_evidence
        check_all
        echo "15OCR RUN RETURNED: revoke exact contrast grant; verdict from paired evidence"
        ;;
    final)
        show_evidence
        check_all
        echo "15OCR FINAL READ-ONLY CHECK COMPLETE: Settings revocation evidence separate"
        ;;
    *) fail "expected preflight, run or final" ;;
esac
