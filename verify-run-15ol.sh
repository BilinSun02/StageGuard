#!/bin/bash
# 15oL: verify existing immutable bundle; single bounded LaunchServices trial.
# Human/operator uses normal guest Settings for exact-app grant and revocation.
set -euo pipefail
fail() { echo "15OL BLOCKED: $*"; exit 2; }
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
case "$1" in
    preflight)
        check_paused
        check_bundle
        check_no_probe
        check_fresh
        echo "15OL PREFLIGHT PASS: no launch or permission change by helper"
        ;;
    run)
        check_paused
        check_bundle
        check_no_probe
        check_fresh
        mkdir -m 700 "$marker" || fail "cannot reserve single launch"
        echo "15OL LAUNCH ONCE: hands off until exact INPUT marker"
        open -g -W "$app" &
        opener=$!
        start=$SECONDS
        shown=0
        while kill -0 "$opener" 2>/dev/null; do
            if [[ -f "$log" && ! -L "$log" ]]; then
                count="$(wc -l < "$log")"
                if (( count > shown )); then
                    cat "$log"
                    shown=$count
                fi
            fi
            (( SECONDS - start < 50 )) || fail "LaunchServices wait timed out; do not relaunch"
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        echo "15OL OPEN WAIT EXIT $rc (not probe exit code)"
        check_no_probe
        [[ -f "$log" && ! -L "$log" ]] || fail "no lifecycle log"
        cat "$log"
        stat -f 'log mode=%Lp owner=%Su' "$log"
        check_paused
        echo "15OL RUN RETURNED: revoke exact probe grant; native verdict from log"
        ;;
    final)
        check_no_probe
        check_bundle
        check_paused
        if [[ -f "$log" && ! -L "$log" ]]; then
            cat "$log"
            stat -f 'log mode=%Lp owner=%Su' "$log"
        fi
        echo "15OL FINAL READ-ONLY CHECK COMPLETE: Settings revocation evidence separate"
        ;;
    *) fail "expected preflight, run, or final" ;;
esac
