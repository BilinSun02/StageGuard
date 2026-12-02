#!/bin/bash
# SG-CONTROL-POLICY-11d. Phased, operator-gated singleton trial.
# No automatic Quit, no force kill, no installed-bundle changes, no TCC changes.
set -euo pipefail
state=/tmp/sg11d-transition
source=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de/build/StageGuard.app
trial="$state/StageGuard.app"
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
newrev=095a5bb7bd6fe6cb649544e502012de613ee79de
sourcehash=c35e1c154b0b8e5add6a28b2eae93370c8129e3f0b0a818b7913e2ca5abf10d5
identity=3C517723307F1994BFDD33DC5391BD47E4CB6B9C
log="$HOME/Library/Logs/StageGuard.log"
fail() { echo "TRANSITION BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
physical() { (cd -P "$1" && pwd -P); }
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'; }
inventory() { "$state/inventory"; }
expect_zero() { [[ "$(inventory)" == 0 ]] || fail "require zero running StageGuard instances"; }
expect_one() {
    local data
    data="$(inventory)"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "require one running instance"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    running="$(printf '%s\n' "$data" | sed -n '3p')"
    executable="$(printf '%s\n' "$data" | sed -n '4p')"
    [[ "$pid" =~ ^[0-9]+$ && "$running" == "$(physical "$1")" &&
       "$executable" == "$running/Contents/MacOS/StageGuard" ]] || fail "wrong running bundle"
    printf 'SINGLETON pid=%s bundle=%s\n' "$pid" "$running"
}
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing status field $2"; }
status() {
    local cmd="$1" revision="$2" mode="$3" result
    result="$("$executable" --control "$cmd")" || fail "control $cmd not confirmed"
    printf '%s\n' "$result"
    for item in result=ok command="$cmd" pid="$pid" revision="$revision" mode="$mode" pending=false probeStopped=true; do field "$result" "$item"; done
    if [[ "$mode" == paused ]]; then
        field "$result" timerActive=false
        field "$result" baselineReady=false
    else
        field "$result" timerActive=true
    fi
    if [[ "$revision" == "$newrev" ]]; then
        for item in accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
    fi
    generation="$(printf '%s\n' "$result" | tr ' ' '\n' | sed -n 's/^generation=//p')"
    [[ "$generation" =~ ^[0-9]+$ ]] || fail "missing generation"
}
old_integrity() {
    old="$(cat "$state/old-path")"
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat "$state/old-digest")" ]] || fail "original executable changed"
    codesign --verify --strict "$old" || fail "original signature changed"
    [[ "$(requirement "$old")" == "$(cat "$state/old-requirement")" ]] || fail "original requirement changed"
}
trial_integrity() {
    [[ "$(digest "$trial/Contents/MacOS/StageGuard")" == "$(cat "$state/trial-digest")" ]] || fail "candidate executable changed"
    codesign --verify --strict "$trial" || fail "candidate signature invalid"
    [[ "$(requirement "$trial")" == "$(cat "$state/old-requirement")" ]] || fail "candidate designated requirement differs"
}
logmark() {
    [[ -f "$log" ]] || fail "missing existing log"
    stat -f '%d:%i' "$log" >"$state/log-inode"
    stat -f '%z' "$log" >"$state/log-offset"
}
logslice() {
    [[ "$(stat -f '%d:%i' "$log")" == "$(cat "$state/log-inode")" ]] || fail "log identity changed"
    local offset
    offset="$(cat "$state/log-offset")"
    [[ "$(stat -f '%z' "$log")" -ge "$offset" ]] || fail "log truncated"
    tail -c "+$((offset + 1))" "$log" >"$state/log-slice"
}
launch_exact() {
    expect_zero
    open -a "$1" --args --test-controls
    # Bounded discovery; never select an ambiguous or wrong bundle.
    for n in 1 2 3 4 5 6 7 8; do
        sleep 1
        [[ "$(inventory)" == 0 ]] || break
    done
    expect_one "$1"
}
case "${1:-}" in
prepare)
    mkdir -m 700 "$state" || fail "state directory already exists; preserve evidence"
    cat >"$state/inventory.swift" <<'SWIFT'
import AppKit
import Foundation
import LocalAuthentication
if Array(CommandLine.arguments.dropFirst()) == ["biometrics"] {
    let context = LAContext()
    var error: NSError?
    let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    context.invalidate()
    print("BIOMETRICS available=\(available) errorCode=\(error?.code ?? 0)")
    exit(available ? 3 : 0)
}
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.stageguard").filter { !$0.isTerminated }
print(apps.count)
if apps.count == 1, let app = apps.first, let bundle = app.bundleURL, let executable = app.executableURL {
    print(app.processIdentifier)
    print(bundle.resolvingSymlinksInPath().path)
    print(executable.resolvingSymlinksInPath().path)
}
SWIFT
    xcrun swiftc -swift-version 5 -framework AppKit -framework LocalAuthentication "$state/inventory.swift" -o "$state/inventory"
    data="$(inventory)"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "original singleton missing"
    old="$(printf '%s\n' "$data" | sed -n '3p')"
    expect_one "$old"
    [[ "$pid" == 16667 ]] || fail "original PID changed"
    status status "$oldrev" paused
    [[ "$(physical "$source")" != "$old" ]] || fail "candidate is original"
    [[ "$(digest "$source/Contents/MacOS/StageGuard")" == "$sourcehash" ]] || fail "ad hoc candidate digest mismatch"
    codesign --verify --strict "$source"
    codesign --verify --strict "$old"
    req="$(requirement "$old")"
    [[ -n "$req" ]] || fail "missing original designated requirement"
    printf '%s\n' "$old" >"$state/old-path"
    digest "$executable" >"$state/old-digest"
    printf '%s\n' "$req" >"$state/old-requirement"
    security find-identity -v -p codesigning | grep -F "$identity" || fail "reported identity no longer available"
    ditto "$source" "$trial"
    [[ "$(digest "$trial/Contents/MacOS/StageGuard")" == "$sourcehash" ]] || fail "copy digest mismatch"
    codesign --force --sign "$identity" "$trial"
    codesign --verify --strict --verbose=2 "$trial"
    [[ "$(requirement "$trial")" == "$req" ]] || fail "signing continuity not established"
    codesign --verify --strict -R "$req" "$trial"
    digest "$trial/Contents/MacOS/StageGuard" >"$state/trial-digest"
    old_integrity
    expect_one "$old"
    [[ "$pid" == 16667 ]] || fail "original PID changed during preparation"
    status status "$oldrev" paused
    printf 'ORIGINAL PATH=%s DIGEST=%s\n' "$old" "$(cat "$state/old-digest")"
    printf 'SIGNED TRIAL PATH=%s DIGEST=%s\n' "$trial" "$(cat "$state/trial-digest")"
    printf 'MATCHING REQUIREMENT=%s\n' "$req"
    touch "$state/prepared"
    echo "PREPARE PASS: original remains paused; signed scratch trial ready"
    ;;
launch)
    [[ -f "$state/prepared" && ! -e "$state/launch-started" ]] || fail "not prepared or launch already attempted"
    old_integrity; trial_integrity; expect_zero
    logmark
    touch "$state/launch-started"
    launch_exact "$trial"
    printf '%s\n' "$pid" >"$state/trial-pid"
    status status "$newrev" paused
    logslice
    grep -F "buildRevision=$newrev " "$state/log-slice" | grep -F "pid=$pid " | grep -F 'buildSourceSHA256=309c6c2436b824bcb8983819dba77860588fb684eda0bd013c4c0aa68e01b040' || fail "launch provenance missing"
    touch "$state/startup-verified"
    echo "STARTUP PASS: exact paused candidate singleton and provenance"
    ;;
controls)
    [[ -f "$state/startup-verified" && ! -e "$state/menu-ready" ]] || fail "startup not verified or controls already completed"
    trial_integrity
    expect_one "$trial"
    [[ "$pid" == "$(cat "$state/trial-pid")" ]] || fail "candidate PID changed"
    status status "$newrev" paused
    set +e
    "$executable" --control preserve
    invalid=$?
    set -e
    [[ "$invalid" == 64 ]] || fail "unsupported recovery command exit=$invalid"
    echo "UNSUPPORTED CLI EXIT=64"
    status status "$newrev" paused
    status observe "$newrev" observe
    status pause "$newrev" paused
    first="$generation"
    status pause "$newrev" paused
    [[ "$generation" -gt "$first" ]] || fail "repeated Pause did not advance"
    status status "$newrev" paused
    printf '%s\n' "$generation" >"$state/menu-generation"
    "$state/inventory" biometrics || fail "biometrics available or preflight failed"
    logmark
    touch "$state/menu-ready"
    echo "CONTROLS PASS: CLI checks complete; menu test ready"
    ;;
check)
    [[ -f "$state/menu-ready" && ! -e "$state/menu-checked" ]] || fail "menu test not ready or already checked"
    expect_one "$trial"
    [[ "$pid" == "$(cat "$state/trial-pid")" ]] || fail "candidate PID changed"
    status status "$newrev" paused
    [[ "$generation" -gt "$(cat "$state/menu-generation")" ]] || fail "no new selection generation"
    logslice
    grep -F 'Paused — awaiting recovery authentication' "$state/log-slice" || fail "no authentication request evidence"
    grep -F 'Paused — recovery authorization denied, unavailable or expired' "$state/log-slice" || fail "no explicit denial evidence"
    if grep -E 'Recovery activation committed|Recovery authorized|Native mutation token accounting failed' "$state/log-slice"; then fail "unexpected authorization or accounting fault"; fi
    status pause "$newrev" paused
    first="$generation"
    status pause "$newrev" paused
    [[ "$generation" -gt "$first" ]] || fail "repeated Pause did not advance"
    status status "$newrev" paused
    touch "$state/menu-checked"
    echo "CHECK PASS: production menu denial and paused IPC verified"
    ;;
pause)
    expect_one "$trial"
    status pause "$newrev" paused
    status status "$newrev" paused
    echo "PAUSE PASS: candidate quiescent"
    ;;
restore)
    [[ -f "$state/prepared" ]] || fail "preparation incomplete"
    old_integrity
    expect_zero
    launch_exact "$old"
    status status "$oldrev" paused
    old_integrity
    echo "RESTORE PASS: original unchanged, singleton paused"
    ;;
inspect)
    inventory
    ;;
*) fail "usage: prepare, launch, controls, check, pause, restore, inspect";;
esac
