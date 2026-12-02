#!/bin/bash
# SG-CONTROL-POLICY-15d: one read-only witness input-veto trial, gated on positive control.
# Guest only. Observe/pause controls only; never select recovery.
set -euo pipefail
base=/Users/personal/sg15-testbench
ready="$base/readiness"
prior="$base/hold-native-02"
accepted="$base/witness-activation-15b"
positive="$base/witness-transition-15c"
work="$base/witness-veto-15d"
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
classify() {
    [[ -f "$positive/paused" && -f "$positive/baseline.ready" ]] || fail "15c cleanup or baseline missing"
    field "$(cat "$positive/paused.status")" generation=7
    echo "15c SOURCE WINDOW $(cat "$positive/source.window") PID $(cat "$positive/source.pid")"
    grep -nE 'baseline space=|transition space=|Empty-strip transition (held|resolved|abandoned)|Interruption test armed|Input witness terminal|Interruption test pending|Merge outcome|Test control snapshot' "$positive/trial.log" || true
    [[ "$(cat "$positive/source.window")" == 136 ]] || fail "first witness group does not match recorded Terminal source"
    # Require the first normal or held-resolved transition to match the reported source/destination.
    first="$(grep -E 'transition space=|Empty-strip transition resolved group=' "$positive/transition.log" | head -n 1)"
    printf '%s\n' "$first" | grep -F 'before=[136] after=[64]' >/dev/null || fail "first transition does not prove intended direction"
    terminal="$(grep -F 'Input witness terminal group=[136]' "$positive/transition.log" | head -n 1)"
    for item in pendingObserverSafe=true noInputPosted=true observerEnabled=true vetoClean=true; do field "$terminal" "$item"; done
    printf '%s\n' "$terminal" | grep -F 'armedUptime=36024.415991875 checkedUptime=36032.531269125' >/dev/null || fail "reported witness interval mismatch"
    outcome="$(grep -F 'Merge outcome reason=inputWitnessReadOnly' "$positive/transition.log" | head -n 1)"
    for item in 'expected=\[64,136\]' 'missing=\[136\]' foregroundPID=401; do field "$outcome" "$item"; done
    [[ "$(ps -p 401 -o comm= | sed 's/^[[:space:]]*//')" == "/System/Applications/Utilities/Activity Monitor.app/Contents/MacOS/Activity Monitor" ]] || fail "destination owner not independently verified; report logs"
    echo "POSITIVE CONTROL ATTRIBUTION PASS: Terminal 136 -> Activity Monitor 64 PID401"
}
case "${1:-}" in
classify)
    exact
    status "$tb" "$tbrev" status paused
    field "$result" generation=7
    classify
    ;;
arm)
    exact
    [[ -f "$accepted/pass" && -f "$accepted/paused" && -x "$accepted/uptime" ]] || fail "15b acceptance missing"
    status "$tb" "$tbrev" status paused
    field "$result" generation=7
    classify
    status "$tb" "$tbrev" status paused
    field "$result" generation=7
    field "$result" baselineReady=false
    no_probe_child
    entry="$(cat "$ready/last-restored.permissions")"
    for item in reason=launch pid=9273 buildRevision="$tbrev" buildSourceSHA256="$tbsource" axTrusted=true postEvent=true listenEvent=true; do field "$entry" "$item"; done
    printf '%s\n' "$entry" | grep -F "bundleID=\"local.stageguard.autonomoustestbench\" " | grep -F "bundlePath=\"$tb\" " | grep -F "executablePath=\"$tb/Contents/MacOS/StageGuard\" " >/dev/null || fail "permission identity mismatch"
    [[ ! -e "$work" && ! -L "$work" ]] || fail "preserve previous trial evidence"
    mkdir -m 700 "$work"
    printf '%s\n' "$result" >"$work/before.status"
    mark "$tlog" activation
    "$accepted/uptime" >"$work/armed.uptime"
    touch "$work/armed"
    echo "ARM PASS: select read-only Input witness test once from Terminal; then idle eight seconds"
    ;;
baseline)
    [[ -f "$work/armed" && ! -e "$work/baseline.checked" && ! -e "$work/paused" ]] || fail "wrong baseline phase"
    exact
    touch "$work/baseline.checked"
    result="$("$tb/Contents/MacOS/StageGuard" --control status)" || fail "active status unavailable"
    printf '%s\n' "$result" | tee "$work/active.status"
    for item in result=ok command=status pid=9273 revision="$tbrev" mode=dragWitnessOnly generation=9 baselineReady=true timerActive=true pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false; do field "$result" "$item"; done
    request="$(value "$result" sessionRequest)"
    deadline="$(value "$result" sessionDeadlineUptime)"
    [[ "$request" =~ ^[0-9A-Fa-f-]{36}$ && "$deadline" =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "invalid session"
    now="$("$accepted/uptime")"
    awk -v n="$now" -v d="$deadline" 'BEGIN {exit !(d>n+30 && d<=n+300.001)}' || fail "insufficient or invalid session time"
    fresh "$tlog" activation >"$work/pre-activation.log"
    commits="$(grep -F 'Recovery activation committed request=' "$work/pre-activation.log")" || fail "missing commit"
    [[ "$(printf '%s\n' "$commits" | wc -l | tr -d ' ')" == 1 ]] || fail "multiple activation commits"
    for item in request="$request" pid=9273 revision="$tbrev" mode=dragWitnessOnly generation=9 sessionDeadlineUptime="$deadline"; do field "$commits" "$item"; done
    if grep -Eq 'transition space=|Empty-strip transition|Interruption test armed|Drag diagnostic setup' "$work/pre-activation.log"; then fail "premature transition"; fi
    entry="$(grep -E 'baseline space=[0-9]+ visible=' "$work/pre-activation.log")" || fail "baseline missing"
    printf '%s\n' "$entry"
    [[ "$(printf '%s\n' "$entry" | wc -l | tr -d ' ')" == 1 ]] || fail "multiple baselines"
    printf '%s\n' "$entry" | grep -Eq 'visible=\[[0-9]+\] groups=' || fail "source not singleton"
    owner="$(printf '%s\n' "$entry" | sed -n 's/.*foregroundPID=\([0-9][0-9]*\) frontToBack=.*/\1/p')"
    [[ "$owner" =~ ^[0-9]+$ ]] || fail "foreground missing"
    [[ "$(ps -p "$owner" -o comm= | sed 's/^[[:space:]]*//')" == /System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal ]] || fail "foreground not Terminal"
    window="$(printf '%s\n' "$entry" | sed -n 's/.*visible=\[\([0-9][0-9]*\)\] groups=.*/\1/p')"
    printf '%s\n' "$entry" | grep -F "$window:pid=$owner:bounds=" >/dev/null || fail "source owner mismatch"
    printf '%s\n' "$window" >"$work/source.window"
    printf '%s\n' "$owner" >"$work/source.pid"
    mark "$tlog" transition
    [[ "$window" == "$(cat "$positive/source.window")" && "$owner" == "$(cat "$positive/source.pid")" ]] || fail "source differs from positive control"
    touch "$work/baseline.ready"
    echo "BASELINE PASS: matched Terminal singleton; one Activity Monitor thumbnail click permitted"
    ;;
finish)
    [[ -f "$work/armed" && ! -e "$work/paused" ]] || fail "wrong cleanup phase"
    exact
    # Pause before log processing or interpretation. Do not depend on baseline success.
    status "$tb" "$tbrev" pause paused
    status "$tb" "$tbrev" status paused
    field "$result" baselineReady=false
    no_probe_child
    printf '%s\n' "$result" >"$work/paused.status"
    touch "$work/paused"
    echo "CLEANUP PASS: exact testbench paused"
    fresh "$tlog" activation >"$work/trial.log"
    if [[ -f "$work/baseline.ready" ]]; then fresh "$tlog" transition >"$work/transition.log"; fi
    grep -nE 'Recovery activation committed|baseline space=|transition space=|Empty-strip transition|Interruption test|Input witness|Drag diagnostic|AXAddToStage|Fallback|Test control snapshot' "$work/trial.log" || true
    echo "EVIDENCE CAPTURED: distinguish intended transition from return-to-Terminal cleanup; no automatic trial verdict"
    ;;
inspect) inventory;;
*) fail "usage: classify, arm, baseline, finish, inspect";;
esac
