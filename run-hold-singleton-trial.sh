#!/bin/bash
# SG-HOLD-NATIVE-02: singleton fixture; restored PID8519; no grouping or recovery.
# Guest only. Observe/pause controls only; never select recovery.
set -euo pipefail
base=/Users/personal/sg15-testbench
ready="$base/readiness"
work="$base/hold-native-02"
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
hold_integrity() {
    [[ -f "$buildroot/build-complete" && "$(cat "$buildroot/executable.sha256")" == "$hhash" && "$(cat "$buildroot/source.sha256")" == "$hsource" ]] || fail "rebuild evidence mismatch"
    verify "$hold" "$hhash" local.stageguard
    [[ "$(cd "$holdroot" && shasum -a 256 Sources/Policy.swift Sources/MacStage.swift Sources/main.swift Info.plist build.sh | shasum -a 256 | awk '{print $1}')" == "$hsource" ]] || fail "hold source digest mismatch"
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
start() {
    local role="$1" app="$2" n
    zero
    open -g -a "$app" --args --test-controls
    for n in 1 2 3 4 5 6 7 8 9 10; do
        sleep 1
        [[ "$("$inv" "$role")" == 0 ]] || break
    done
    one "$role" "$app"
}
hold_one() {
    one original "$hold"
    [[ -f "$work/hold.pid" && "$pid" == "$(cat "$work/hold.pid")" ]] || fail "hold PID changed"
}
# Exercise real start()/zero() with local mock commands in isolated subshells.
# No actual open, sleep, process query, or guest state change in this check.
scope_regression() (
    local expected
    for expected in original testbench; do
        (
            inv=mock_inventory
            launched=false
            mock_inventory() {
                if [[ "$launched" == true && "$1" == "$expected" ]]; then printf '1\n'; else printf '0\n'; fi
            }
            open() {
                [[ "$*" == "-g -a /mock/$expected --args --test-controls" ]] || fail "wrong mock launch arguments"
                launched=true
            }
            sleep() { :; }
            one() {
                [[ "$1" == "$expected" && "$2" == "/mock/$expected" && "$(mock_inventory "$1")" == 1 ]] || fail "mock launch role changed"
                echo "SCOPE REGRESSION PASS $1"
            }
            start "$expected" "/mock/$expected"
        ) || fail "launch scope regression"
    done
)
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal && -x "$inv" ]] || fail "unexpected guest or missing inventory"
case "${1:-}" in
prepare)
    [[ -f "$ready/ready" && "$(cat "$ready/pid")" == 8519 && -f "$base/hold-deploy-03/restored" && "$(cat "$base/hold-deploy-03/restored.pid")" == 8519 ]] || fail "readiness or reconciliation evidence mismatch"
    scope_regression
    tb_integrity; hold_integrity
    one testbench "$tb"
    [[ "$pid" == 8519 ]] || fail "unexpected testbench PID"
    status "$tb" "$tbrev" status paused
    no_probe_child
    [[ ! -e "$work" ]] || fail "preserve prior hold evidence"
    mkdir -m 700 "$work"
    printf '%s\n' "$result" >"$work/testbench-before.status"
    cp "$ready/last-restored.permissions" "$work/testbench-before.permissions"
    entry="$(cat "$work/testbench-before.permissions")"
    for item in pid=8519 buildRevision="$tbrev" buildSourceSHA256="$tbsource" axTrusted=true postEvent=true listenEvent=true; do field "$entry" "$item"; done
    printf '%s\n' "$entry"
    printf '%s\n' "$entry" | grep -F "bundleID=\"local.stageguard.autonomoustestbench\" " | grep -F "bundlePath=\"$tb\" " | grep -F "executablePath=\"$tb/Contents/MacOS/StageGuard\" " >/dev/null || fail "restored permission identity mismatch"
    echo "PINNED TESTBENCH SOURCE SHA256=$(digest "$base/source-manifest")"
    touch "$work/prepared"
    echo "PREPARE PASS: exact live testbench and isolated hold candidate; normal Quit testbench permitted"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/hold.started" ]] || fail "wrong launch phase"
    tb_integrity; hold_integrity; zero
    mark "$hlog" hold-launch
    touch "$work/hold.started"
    start original "$hold"
    printf '%s\n' "$pid" >"$work/hold.pid"
    status "$hold" "$hrev" status paused
    no_probe_child
    perm "$hlog" hold-launch "$hrev" "$hsource" local.stageguard "$hold" launch
    touch "$work/hold.ready"
    echo "DEPLOY PASS: isolated exact hold candidate paused; permissions confirmed; no file replacement"
    ;;
observe)
    [[ -f "$work/hold.ready" && ! -e "$work/trial.started" ]] || fail "wrong trial phase"
    hold_one; status "$hold" "$hrev" status paused
    hold_integrity
    mark "$hlog" trial
    touch "$work/trial.started"
    status "$hold" "$hrev" observe observe
    echo "OBSERVE PASS: hands off eight seconds, then baseline check"
    ;;
baseline)
    [[ -f "$work/trial.started" && ! -e "$work/trial.paused" && ! -e "$work/baseline.checked" ]] || fail "wrong baseline phase"
    hold_one; status "$hold" "$hrev" status observe
    touch "$work/baseline.checked"
    field "$result" baselineReady=true
    fresh "$hlog" trial >"$work/pre-activation.log"
    entry="$(grep -E 'baseline space=[0-9]+ visible=' "$work/pre-activation.log")" || fail "baseline log missing"
    printf '%s\n' "$entry"
    [[ "$(printf '%s\n' "$entry" | wc -l | tr -d ' ')" == 1 ]] || fail "multiple baselines"
    printf '%s\n' "$entry" | grep -Eq 'visible=\[[0-9]+\] groups=' || fail "source is not singleton"
    if grep -Eq 'transition space=|Empty-strip transition (held|resolved|abandoned|sample)' "$work/pre-activation.log"; then fail "transition occurred before intended activation"; fi
    owner="$(printf '%s\n' "$entry" | sed -n 's/.*foregroundPID=\([0-9][0-9]*\) frontToBack=.*/\1/p')"
    [[ "$owner" =~ ^[0-9]+$ ]] || fail "foreground PID missing"
    [[ "$(ps -p "$owner" -o comm= | sed 's/^[[:space:]]*//')" == /System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal ]] || fail "baseline foreground not exact Terminal executable"
    window="$(printf '%s\n' "$entry" | sed -n 's/.*visible=\[\([0-9][0-9]*\)\] groups=.*/\1/p')"
    printf '%s\n' "$entry" | grep -F "$window:pid=$owner:bounds=" >/dev/null || fail "singleton window owner mismatch"
    printf '%s\n' "$result" >"$work/baseline.status"
    printf '%s\n' "$window" >"$work/source.window"
    printf '%s\n' "$owner" >"$work/source.pid"
    mark "$hlog" transition
    echo "BASELINE PASS: exact Terminal singleton; one visually verified Activity Monitor thumbnail activation only"
    ;;
capture)
    [[ -f "$work/baseline.status" && ! -e "$work/transition.log" && ! -e "$work/hold.paused" ]] || fail "wrong capture phase"
    hold_one
    fresh "$hlog" transition >"$work/transition.log"
    echo "CAPTURE PASS: transition evidence saved before Pause (may include return-to-Terminal transition)"
    ;;
pause)
    [[ -f "$work/hold.started" ]] || fail "hold was not launched"
    hold_one; status "$hold" "$hrev" pause paused
    status "$hold" "$hrev" status paused
    no_probe_child
    if [[ -f "$work/trial.started" ]]; then
        fresh "$hlog" trial >"$work/trial.log"
        touch "$work/trial.paused"
    fi
    touch "$work/hold.paused"
    echo "PAUSE PASS: hold candidate quiescent; normal Quit permitted"
    ;;
restore)
    [[ -f "$work/prepared" && ! -e "$work/restore.started" ]] || fail "wrong restore phase"
    tb_integrity; zero
    mark "$tlog" restore
    touch "$work/restore.started"
    start testbench "$tb"
    status "$tb" "$tbrev" status paused
    perm "$tlog" restore "$tbrev" "$tbsource" local.stageguard.autonomoustestbench "$tb" launch
    printf '%s\n' "$pid" >"$work/restored.pid"
    cp "$ready/pid" "$work/previous-readiness.pid"
    printf '%s\n' "$pid" >"$ready/pid"
    cp "$work/restore.permissions" "$ready/last-restored.permissions"
    touch "$work/restored"
    echo "RESTORE PASS: exact durable testbench paused; all three permissions confirmed"
    ;;
inspect) inventory;;
*) fail "usage: prepare, launch, observe, baseline, capture, pause, restore, inspect";;
esac
