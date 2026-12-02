#!/bin/bash
# SG-CONTROL-POLICY-15b: one read-only witness activation and immediate pause.
# Guest only. Observe/pause controls only; never select recovery.
set -euo pipefail
base=/Users/personal/sg15-testbench
ready="$base/readiness"
prior="$base/hold-native-02"
work="$base/witness-activation-15b"
inv="$ready/inventory"
tb="$base/StageGuardTestbench.app"
buildroot=/Users/personal/sghold01r
holdroot=$buildroot/StageGuard-b475c2fd3546af8767bc45fe727908796b0caa0b
hold="$holdroot/build/StageGuard.app"
tbrev=e2366053c93069cd468a33a59cb2936e0100098a
tbhash=4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b
tbsource=43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd
hrev=b475c2fd3546af8767bc45fe727908796b0caa0b
hhash=4b180a3205c6d3ac0c53aa1f61354d7a1cdf80439dcc56ec09d2d8e05901c60a
hsource=cb431525236d1762979a9bbd1f641d296a164b12121a00c56d8b6bf19d218848
hlog="$HOME/Library/Logs/StageGuard.log"
tlog="$base/testbench.log"
leaf=3c517723307f1994bfdd33dc5391bd47e4cb6b9c
fail() { echo "HOLD BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing $2"; }
inventory() { local role; for role in original testbench probe witness; do echo "INVENTORY $role"; "$inv" "$role"; done; }
zero() { local role; for role in original testbench probe witness; do [[ "$("$inv" "$role")" == 0 ]] || fail "nonzero $role"; done; }
one() {
    local role="$1" bundle="$2" data other
    data="$("$inv" "$role")"
    printf 'INVENTORY %s\n%s\n' "$role" "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "not singleton $role"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    [[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$bundle" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$bundle/Contents/MacOS/StageGuard" ]] || fail "wrong running bundle"
    for other in original testbench probe witness; do
        [[ "$other" == "$role" ]] || [[ "$("$inv" "$other")" == 0 ]] || fail "nonzero $other"
    done
}
verify() {
    local app="$1" expected="$2" id="$3"
    [[ -d "$app" && -f "$app/Contents/MacOS/StageGuard" ]] || fail "missing exact artifact $app"
    [[ "$(digest "$app/Contents/MacOS/StageGuard")" == "$expected" ]] || fail "executable digest mismatch $app"
    codesign --verify --strict -R "=identifier \"$id\" and certificate leaf = H\"$leaf\"" "$app"
}
tb_integrity() {
    verify "$tb" "$tbhash" local.stageguard.autonomoustestbench
    [[ "$(digest "$base/source-manifest")" == "$tbsource" && "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == "$tbrev" ]] || fail "testbench manifest mismatch"
    (cd "$base/base" && shasum -a 256 -c "$base/source-manifest")
}
status() {
    local bundle="$1" revision="$2" cmd="$3" expectedmode="$4"
    result="$("$bundle/Contents/MacOS/StageGuard" --control "$cmd")" || fail "control $cmd unconfirmed"
    printf '%s\n' "$result"
    for item in result=ok command="$cmd" pid="$pid" revision="$revision" mode="$expectedmode" pending=false probeStopped=true; do field "$result" "$item"; done
    if [[ "$expectedmode" == paused ]]; then
        field "$result" timerActive=false
    else
        field "$result" timerActive=true
    fi
    if [[ "$bundle" == "$tb" ]]; then
        for item in accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
    fi
}
no_probe_child() {
    local children
    children="$(ps -axo pid=,ppid=,command= | awk -v p="$pid" '$2==p {print}')"
    printf '%s\n' "$children"
    [[ -z "$(printf '%s\n' "$children" | grep -E '(^|/| )log[[:space:]]+stream([[:space:]]|$)' || true)" ]] || fail "active log-stream child"
}
mark() {
    local f="$1" tag="$2"
    if [[ -f "$f" ]]; then
        stat -f '%d:%i' "$f" >"$work/$tag.inode"
        stat -f '%z' "$f" >"$work/$tag.offset"
    elif [[ ! -e "$f" ]]; then
        echo absent >"$work/$tag.inode"; echo 0 >"$work/$tag.offset"
    else fail "invalid log $f"; fi
}
fresh() {
    local f="$1" tag="$2" n
    [[ -f "$f" ]] || fail "missing log $f"
    if [[ "$(cat "$work/$tag.inode")" != absent ]]; then
        [[ "$(stat -f '%d:%i' "$f")" == "$(cat "$work/$tag.inode")" ]] || fail "log replaced"
    fi
    n="$(cat "$work/$tag.offset")"
    [[ "$(stat -f '%z' "$f")" -ge "$n" ]] || fail "log truncated"
    tail -c "+$((n+1))" "$f"
}
perm() {
    local f="$1" tag="$2" rev="$3" src="$4" id="$5" app="$6" reason="$7" entry bp ep
    entry="$(fresh "$f" "$tag" | grep -F "permission reason=$reason pid=$pid " | grep -F "buildRevision=$rev " | tail -n 1)" || fail "fresh permission record unavailable"
    printf '%s\n' "$entry" | tee "$work/$tag.permissions"
    for item in buildSourceSHA256="$src" axTrusted=true postEvent=true listenEvent=true; do field "$entry" "$item"; done
    printf '%s\n' "$entry" | grep -F "bundleID=\"$id\" " >/dev/null || fail "bundle identifier mismatch"
    bp="$(printf '%s\n' "$entry" | sed -n 's/.*bundlePath="\([^"]*\)" .*/\1/p')"
    ep="$(printf '%s\n' "$entry" | sed -n 's/.*executablePath="\([^"]*\)" .*/\1/p')"
    [[ "$bp" -ef "$app" && "$ep" -ef "$app/Contents/MacOS/StageGuard" ]] || fail "logged bundle identity mismatch"
}

exact() {
    tb_integrity
    one testbench "$tb"
    [[ "$pid" == 9273 && "$(cat "$ready/pid")" == 9273 && -f "$ready/ready" ]] || fail "expected restored PID9273"
}
value() { printf '%s\n' "$1" | tr ' ' '\n' | sed -n "s/^$2=//p"; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal && -x "$inv" ]] || fail "unexpected guest or missing inventory"
case "${1:-}" in
hold-evidence)
    [[ -f "$prior/restored" && "$(cat "$prior/restored.pid")" == 9273 ]] || fail "prior restoration missing"
    for f in pre-activation.log transition.log trial.log; do
        echo "EVIDENCE $f"
        [[ -f "$prior/$f" ]] || fail "missing $f"
        grep -nE 'baseline space=|transition space=|Empty-strip transition|Test control snapshot' "$prior/$f" || true
    done
    ;;
arm)
    exact
    [[ -f "$prior/restored" && "$(cat "$prior/restored.pid")" == 9273 ]] || fail "prior restoration missing"
    status "$tb" "$tbrev" status paused
    field "$result" baselineReady=false
    no_probe_child
    gen="$(value "$result" generation)"
    [[ "$gen" =~ ^[0-9]+$ ]] || fail "invalid baseline generation"
    entry="$(cat "$ready/last-restored.permissions")"
    for item in reason=launch pid=9273 buildRevision="$tbrev" buildSourceSHA256="$tbsource" axTrusted=true postEvent=true listenEvent=true; do field "$entry" "$item"; done
    printf '%s\n' "$entry" | grep -F "bundleID=\"local.stageguard.autonomoustestbench\" " | grep -F "bundlePath=\"$tb\" " | grep -F "executablePath=\"$tb/Contents/MacOS/StageGuard\" " >/dev/null || fail "permission identity mismatch"
    [[ ! -e "$work" && ! -L "$work" ]] || fail "prior witness activation evidence exists"
    mkdir -m 700 "$work"
    printf '%s\n' "$result" >"$work/before.status"
    printf '%s\n' "$gen" >"$work/generation"
    cat >"$work/uptime.swift" <<'SWIFT'
import Foundation
print(ProcessInfo.processInfo.systemUptime)
SWIFT
    xcrun swiftc "$work/uptime.swift" -o "$work/uptime"
    mark "$tlog" activation
    "$work/uptime" >"$work/armed.uptime"
    touch "$work/armed"
    echo "ARM PASS: select Input witness test (8-second wait, no recovery) once; no stage switch"
    ;;
check)
    [[ -f "$work/armed" && ! -e "$work/check.started" ]] || fail "wrong check phase"
    exact
    touch "$work/check.started"
    "$work/uptime" >"$work/check.uptime"
    # Capture a potentially unconfirmed status, then pause regardless of that result.
    set +e
    "$tb/Contents/MacOS/StageGuard" --control status >"$work/active.status" 2>&1
    active_rc=$?
    set -e
    one testbench "$tb"
    [[ "$pid" == 9273 ]] || fail "PID changed before cleanup"
    status "$tb" "$tbrev" pause paused
    status "$tb" "$tbrev" status paused
    field "$result" baselineReady=false
    no_probe_child
    printf '%s\n' "$result" >"$work/paused.status"
    touch "$work/paused"
    echo "CLEANUP PASS: exact testbench paused"
    cat "$work/active.status"
    fresh "$tlog" activation >"$work/activation.log"
    [[ "$active_rc" == 0 ]] || fail "active status unconfirmed; cleanup completed"
    active="$(cat "$work/active.status")"
    for item in result=ok command=status pid=9273 revision="$tbrev" mode=dragWitnessOnly timerActive=true pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false; do field "$active" "$item"; done
    gen="$(cat "$work/generation")"
    field "$active" "generation=$((gen+2))"
    request="$(value "$active" sessionRequest)"
    deadline="$(value "$active" sessionDeadlineUptime)"
    [[ "$request" =~ ^[0-9A-Fa-f-]{36}$ && "$deadline" =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "invalid active session identity/deadline"
    commits="$(grep -F 'Recovery activation committed request=' "$work/activation.log")" || fail "activation commit missing"
    printf '%s\n' "$commits"
    [[ "$(printf '%s\n' "$commits" | wc -l | tr -d ' ')" == 1 ]] || fail "not exactly one activation commit"
    for item in request="$request" pid=9273 revision="$tbrev" mode=dragWitnessOnly generation="$((gen+2))" sessionDeadlineUptime="$deadline" timerActive=true pending=false probeStopped=true; do field "$commits" "$item"; done
    awk -v a="$(cat "$work/armed.uptime")" -v c="$(cat "$work/check.uptime")" -v d="$deadline" 'BEGIN {exit !(d>c && d<=c+300.001 && d>=a)}' || fail "session deadline outside measured bound"
    if grep -Eq 'transition space=|Empty-strip transition (held|sample|resolved|abandoned)|Input witness terminal|Drag diagnostic invoking|Fallback invoking|AXAddToStage accepted' "$work/activation.log"; then fail "unexpected transition or intervention evidence; cleanup completed"; fi
    touch "$work/pass"
    echo "ACTIVATION PASS: one read-only witness session committed and cleared; no intentional stage transition"
    ;;
inspect) inventory;;
*) fail "usage: hold-evidence, arm, check, inspect";;
esac
