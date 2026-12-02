#!/bin/bash
# SG-CONTROL-POLICY-13c: signed scratch singleton permission comparison.
# Never overwrite either bundle, sign, change TCC, or select recovery.
set -euo pipefail
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
trial=/tmp/sg13-sign.xD5tLz/StageGuard.app
inventory=/tmp/sg11e-retry/inventory
work=/tmp/sg13c-permissions
log="$HOME/Library/Logs/StageGuard.log"
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
newrev=095a5bb7bd6fe6cb649544e502012de613ee79de
trialhash=d19575b8d489eb1994e7e52cae7872a3bfcc22076562ac618fddf4a10bbe07cc
fail() { echo "PERMISSIONS BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing status field $2"; }
zero() {
    [[ "$("$inventory" original)" == 0 && "$("$inventory" probe)" == 0 ]] || fail "require zero running StageGuard instances"
}
one() {
    local data
    data="$("$inventory" original)"
    printf 'INVENTORY\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$("$inventory" probe)" == 0 ]] || fail "unexpected running instances"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    [[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$1" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$1/Contents/MacOS/StageGuard" ]] || fail "running file identity mismatch"
}
old_integrity() {
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat /tmp/sg11d-isolated/old-digest)" ]] || fail "original digest changed"
    codesign --verify --strict "$old"
}
trial_integrity() {
    [[ ! "$old" -ef "$trial" && "$(digest "$trial/Contents/MacOS/StageGuard")" == "$trialhash" ]] || fail "candidate identity mismatch"
    local req
    req="$(requirement "$old")"
    [[ -n "$req" && "$(requirement "$trial")" == "$req" ]] || fail "requirement mismatch"
    codesign --verify --strict -R "=$req" "$trial"
}
snapshot() {
    local bundle="$1" revision="$2" cmd="$3" result
    one "$bundle"
    result="$("$bundle/Contents/MacOS/StageGuard" --control "$cmd")" || fail "control not confirmed"
    printf '%s\n' "$result"
    for item in result=ok command="$cmd" pid="$pid" revision="$revision" mode=paused baselineReady=false timerActive=false pending=false probeStopped=true; do field "$result" "$item"; done
    if [[ "$revision" == "$newrev" ]]; then
        for item in accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
    fi
}
mark() {
    [[ -f "$log" ]] || fail "permission log missing"
    stat -f '%d:%i' "$log" >"$work/$1.inode"
    stat -f '%z' "$log" >"$work/$1.offset"
}
permissions() {
    local tag="$1" reason="$2" revision="$3" offset entry
    [[ "$(stat -f '%d:%i' "$log")" == "$(cat "$work/$tag.inode")" ]] || fail "log replaced"
    offset="$(cat "$work/$tag.offset")"
    [[ "$(stat -f '%z' "$log")" -ge "$offset" ]] || fail "log truncated"
    entry="$(tail -c "+$((offset+1))" "$log" | grep -F "permission reason=$reason pid=$pid " | grep -F "buildRevision=$revision " | tail -n 1)" || fail "fresh permission observation missing"
    [[ -n "$entry" ]] || fail "fresh permission observation missing"
    printf '%s\n' "$entry"
    if [[ "$revision" == "$newrev" ]]; then
        field "$entry" buildSourceSHA256=309c6c2436b824bcb8983819dba77860588fb684eda0bd013c4c0aa68e01b040
    fi
    for item in axTrusted postEvent listenEvent; do field "$entry" "$item=(true|false)"; done
    printf '%s\n' "$entry" >"$work/$tag.permissions"
}
launch_exact() {
    zero
    open -a "$1" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do sleep 1; [[ "$("$inventory" original)" == 0 ]] || break; done
    one "$1"
}
[[ -x "$inventory" ]] || fail "inventory helper missing"
case "${1:-}" in
prepare)
    old_integrity; trial_integrity
    snapshot "$old" "$oldrev" status
    [[ "$pid" == 16667 ]] || fail "unexpected original PID"
    mkdir -m 700 "$work" || fail "preserve existing trial state"
    mark original
    touch "$work/prepared"
    echo "PREPARE PASS: original paused; request manual permission diagnostics"
    ;;
baseline)
    [[ -f "$work/prepared" && ! -e "$work/baseline" ]] || fail "wrong baseline phase"
    snapshot "$old" "$oldrev" status
    [[ "$pid" == 16667 ]] || fail "unexpected original PID"
    permissions original manual "$oldrev"
    touch "$work/baseline"
    echo "BASELINE PASS: original permission values captured; normal Quit now permitted"
    ;;
launch)
    [[ -f "$work/baseline" && ! -e "$work/launched" && ! -e "$work/restored" ]] || fail "wrong launch phase"
    old_integrity; trial_integrity; zero
    mark trial
    touch "$work/launched"
    launch_exact "$trial"
    printf '%s\n' "$pid" >"$work/trial-pid"
    snapshot "$trial" "$newrev" status
    [[ "$pid" == "$(cat "$work/trial-pid")" ]] || fail "trial PID changed"
    permissions trial launch "$newrev"
    echo "ORIGINAL PERMISSIONS"; cat "$work/original.permissions"
    echo "CANDIDATE PERMISSIONS"; cat "$work/trial.permissions"
    touch "$work/observed"
    echo "OBSERVATION PASS: candidate paused; permission comparison captured"
    ;;
pause)
    trial_integrity
    one "$trial"
    [[ -f "$work/launched" && -f "$work/trial-pid" && "$pid" == "$(cat "$work/trial-pid")" ]] || fail "trial PID not pinned"
    snapshot "$trial" "$newrev" pause
    echo "PAUSE PASS: candidate quiescent"
    ;;
restore)
    [[ -f "$work/prepared" && ! -e "$work/restored" ]] || fail "wrong restore phase"
    old_integrity; zero
    mark restored
    touch "$work/restored"
    launch_exact "$old"
    snapshot "$old" "$oldrev" status
    permissions restored launch "$oldrev"
    old_integrity
    echo "RESTORE PASS: original bundle running paused; compare restored permissions"
    ;;
inspect)
    "$inventory" original
    "$inventory" probe
    ;;
*) fail "usage: prepare, baseline, launch, pause, restore, inspect";;
esac
