#!/bin/bash
# SG-CONTROL-POLICY-11e: retry exact existing ad hoc probe; original remains running.
# No keychain private key, installed-bundle change, TCC change, or real recovery.
set -euo pipefail
base=/tmp/sg11d-isolated
work=/tmp/sg11e-retry
app="$base/StageGuardNegativeProbe.app"
exe="$app/Contents/MacOS/StageGuard"
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
log="$base/negative.log"
expected_revision=e0284e57f1b5c69e787cd1d4a4d46af3bbfec4b1
expected_digest=2969ed724c0ed96bde59e242b9a3f96b95fa841aebc03dd5f8cb66c6267d1c29
expected_manifest=0cc6f5d714887134a038f8860a4cf54885363e0fca3ed718c32319193fc9f419
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
fail() { echo "ISOLATED BLOCKED: $*"; exit 2; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing field $2"; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
original() {
    local data result
    data="$("$work/inventory" original)"
    printf 'ORIGINAL INVENTORY\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 16667 ]] || fail "original singleton changed"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$old" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$old/Contents/MacOS/StageGuard" ]] || fail "original bundle or executable identity changed"
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat "$base/old-digest")" ]] || fail "original digest changed"
    result="$("$old/Contents/MacOS/StageGuard" --control status)" || fail "original status unconfirmed"
    printf '%s\n' "$result"
    for item in result=ok pid=16667 revision="$oldrev" mode=paused timerActive=false pending=false probeStopped=true; do field "$result" "$item"; done
}
target() {
    local data
    data="$("$work/inventory" probe)"
    printf 'PROBE INVENTORY\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "probe singleton absent or ambiguous"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    local running_bundle running_exe
    running_bundle="$(printf '%s\n' "$data" | sed -n '3p')"
    running_exe="$(printf '%s\n' "$data" | sed -n '4p')"
    printf 'PATH CHECK running=%s expected=%s physical=%s\n' "$running_bundle" "$app" "$(cd -P "$app" && pwd -P)"
    [[ "$pid" =~ ^[0-9]+$ && "$running_bundle" -ef "$app" && "$running_exe" -ef "$exe" ]] || fail "wrong probe file identity"
    if [[ -f "$work/pid" ]]; then [[ "$pid" == "$(cat "$work/pid")" ]] || fail "probe PID changed"; fi
    [[ "$(digest "$exe")" == "$expected_digest" ]] || fail "probe digest changed"
    echo "IDENTITY PASS: bundle and executable refer to exact files"
}
zero() { [[ "$("$work/inventory" probe)" == 0 ]] || fail "probe is already running"; }
status() {
    local command="$1" mode="$2" result
    target
    result="$("$exe" --control "$command")" || fail "probe $command not confirmed"
    printf '%s\n' "$result"
    for item in result=ok command="$command" pid="$pid" revision="$expected_revision" mode="$mode" pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
    if [[ "$mode" == paused ]]; then field "$result" timerActive=false; field "$result" baselineReady=false
    else field "$result" timerActive=true; fi
    generation="$(printf '%s\n' "$result" | tr ' ' '\n' | sed -n 's/^generation=//p')"
    [[ "$generation" =~ ^[0-9]+$ ]] || fail "generation unavailable"
}
reconcile() {
    [[ "$expected_revision" =~ ^[0-9a-f]{40}$ && "$expected_digest" =~ ^[0-9a-f]{64}$ && "$expected_manifest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid pinned digest format"
    [[ -f "$base/prepared" && -f "$base/launch-started" && ! -e "$base/startup" ]] || fail "unexpected prior phase state"
    [[ "$(cat "$base/revision")" == "$expected_revision" && "$(cat "$base/probe-digest")" == "$expected_digest" ]] || fail "prior provenance mismatch"
    [[ "$(digest "$exe")" == "$expected_digest" ]] || fail "probe executable digest mismatch"
    [[ "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == "$expected_revision" && "$(digest "$base/source-manifest")" == "$expected_manifest" ]] || fail "manifest digest mismatch"
    (cd -P "$root" && shasum -a 256 -c "$base/source-manifest") || fail "source manifest contents mismatch"
    grep -Fx "let stageGuardBuildRevision = \"$expected_revision\"" "$base/BuildProvenance.swift" || fail "generated revision mismatch"
    grep -Fx 'let stageGuardBuildRevisionSource = "instrumentedNegativeProbe"' "$base/BuildProvenance.swift" || fail "generated revision source mismatch"
    grep -Fx "let stageGuardBuildSourceSHA256 = \"$expected_manifest\"" "$base/BuildProvenance.swift" || fail "generated source hash mismatch"
    grep -F 'pid=20143 ' "$log" | grep -F "buildRevision=$expected_revision " | grep -F "buildSourceSHA256=$expected_manifest " | grep -F 'revisionSource=instrumentedNegativeProbe ' || fail "prior launch provenance missing"
    codesign --verify --strict --verbose=2 "$app" || fail "probe signature invalid"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == local.stageguard.negativeprobe ]] || fail "wrong bundle identifier"
    echo "RECONCILE PASS: pinned binary, source manifest, signature and prior launch evidence"
}
case "$1" in
reconcile)
    reconcile
    [[ "$("$base/inventory" probe)" == 0 ]] || fail "probe unexpectedly running"
    echo "RECONCILE EXIT=0"
    ;;
prepare)
    reconcile
    [[ -f "$base/prepared" && -f "$base/launch-started" && ! -e "$base/startup" ]] || fail "unexpected prior phase state"
    [[ "$expected_revision" =~ ^[0-9a-f]{40}$ && "$expected_digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid pinned digest format"
    printf 'EXPECTED REVISION=%s SHA256=%s\n' "$expected_revision" "$expected_digest"
    printf 'STORED REVISION=%s SHA256=%s\n' "$(cat "$base/revision")" "$(cat "$base/probe-digest")"
    [[ "$(cat "$base/revision")" == "$expected_revision" && "$(cat "$base/probe-digest")" == "$expected_digest" ]] || fail "prior provenance mismatch"
    [[ "$(digest "$exe")" == "$expected_digest" ]] || fail "probe executable digest mismatch"
    codesign --verify --strict --verbose=2 "$app"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == local.stageguard.negativeprobe ]] || fail "wrong bundle identifier"
    mkdir -m 700 "$work" || fail "retry state exists; preserve evidence"
    cat >"$work/inventory.swift" <<'SWIFT'
import AppKit
import LocalAuthentication
let arg = CommandLine.arguments.last
if arg == "biometrics" {
    let context = LAContext()
    var error: NSError?
    let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    context.invalidate()
    print("BIOMETRICS available=\(available) errorCode=\(error?.code ?? 0)")
    exit(available ? 3 : 0)
}
guard arg == "original" || arg == "probe" else { exit(2) }
let id = arg == "original" ? "local.stageguard" : "local.stageguard.negativeprobe"
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
print(apps.count)
if apps.count == 1, let app = apps.first, let bundle = app.bundleURL, let executable = app.executableURL {
    print(app.processIdentifier)
    print(bundle.resolvingSymlinksInPath().path)
    print(executable.resolvingSymlinksInPath().path)
}
SWIFT
    xcrun swiftc -swift-version 5 -framework AppKit -framework LocalAuthentication "$work/inventory.swift" -o "$work/inventory"
    original; zero
    "$work/inventory" biometrics || fail "biometric availability not negative"
    [[ "$app" -ef "$(cd -P "$app" && pwd -P)" ]] || fail "physical path alias identity test failed"
    echo "ALIAS PASS: expected and physical bundle paths refer to same file"
    touch "$work/prepared"
    echo "PREPARE PASS: existing probe verified; original unchanged; no rebuild"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/launch-started" ]] || fail "not prepared or launch already attempted"
    original; zero
    codesign --verify --strict "$app"
    [[ "$(digest "$exe")" == "$expected_digest" ]] || fail "probe digest mismatch"
    "$work/inventory" biometrics || fail "biometric availability not negative"
    [[ -f "$log" ]] || fail "previous probe log missing"
    stat -f '%d:%i' "$log" >"$work/start-inode"
    stat -f '%z' "$log" >"$work/start-offset"
    touch "$work/launch-started"
    open -a "$app" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do sleep 1; [[ "$("$work/inventory" probe)" == 0 ]] || break; done
    status status paused
    printf '%s\n' "$pid" >"$work/pid"
    [[ "$(stat -f '%d:%i' "$log")" == "$(cat "$work/start-inode")" ]] || fail "startup log replaced"
    offset="$(cat "$work/start-offset")"
    [[ "$(stat -f '%z' "$log")" -ge "$offset" ]] || fail "startup log truncated"
    tail -c "+$((offset+1))" "$log" >"$work/start-log"
    grep -F "pid=$pid " "$work/start-log" | grep -F "buildRevision=$expected_revision " | grep -F "buildSourceSHA256=$expected_manifest " | grep -F "revisionSource=instrumentedNegativeProbe" || fail "fresh probe provenance missing"
    original
    touch "$work/startup"
    echo "STARTUP PASS: distinct paused probe; original unchanged"
    ;;
controls)
    [[ -f "$work/startup" && ! -e "$work/menu-ready" ]] || fail "startup missing or controls already run"
    original
    status status paused
    set +e
    "$exe" --control preserve
    result=$?
    set -e
    [[ "$result" == 64 ]] || fail "unsupported control exit=$result"
    echo "UNSUPPORTED CLI EXIT=64"
    status observe observe
    status pause paused
    first="$generation"
    status pause paused
    [[ "$generation" -gt "$first" ]] || fail "Pause generation unchanged"
    status status paused
    "$work/inventory" biometrics || fail "biometric availability not negative"
    stat -f '%d:%i' "$log" >"$work/log-inode"
    stat -f '%z' "$log" >"$work/log-offset"
    printf '%s\n' "$generation" >"$work/menu-generation"
    touch "$work/menu-ready"
    echo "CONTROLS PASS: probe IPC; menu test ready"
    ;;
check)
    [[ -f "$work/menu-ready" && ! -e "$work/checked" ]] || fail "menu not ready or already checked"
    status status paused
    [[ "$generation" -gt "$(cat "$work/menu-generation")" ]] || fail "menu generation unchanged"
    [[ "$(stat -f '%d:%i' "$log")" == "$(cat "$work/log-inode")" ]] || fail "log replaced"
    offset="$(cat "$work/log-offset")"
    [[ "$(stat -f '%z' "$log")" -ge "$offset" ]] || fail "log truncated"
    tail -c "+$((offset+1))" "$log" >"$work/menu-log"
    grep -F 'Paused — awaiting recovery authentication' "$work/menu-log" || fail "request not observed"
    grep -F 'Paused — recovery authorization denied, unavailable or expired' "$work/menu-log" || fail "denial not observed"
    if grep -E 'Recovery activation committed|Recovery authorized|Native mutation token accounting failed' "$work/menu-log"; then fail "unexpected authorization/accounting fault"; fi
    status pause paused
    status status paused
    original
    touch "$work/checked"
    echo "CHECK PASS: real probe menu denial and IPC verified"
    ;;
pause)
    status pause paused
    status status paused
    echo "PAUSE PASS: distinct probe paused"
    ;;
finish)
    zero
    original
    echo "FINISH PASS: probe gone; original singleton unchanged"
    ;;
inspect)
    helper="$work/inventory"
    if [[ ! -x "$helper" ]]; then helper="$base/inventory"; fi
    [[ -x "$helper" ]] || fail "no inventory helper available"
    "$helper" original
    "$helper" probe
    ;;
*) fail "usage: reconcile, prepare, launch, controls, check, pause, finish, inspect";;
esac
