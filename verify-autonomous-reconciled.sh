#!/bin/bash
# 14b retry: reconcile manifest with pinned revision and executable before witness activation.
set -euo pipefail
base=/tmp/sg14-testbench
prior=/tmp/sg14b-activation
work=/tmp/sg14b-reconciled
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
app="$base/StageGuardTestbench.app"
exe="$app/Contents/MacOS/StageGuard"
log="$base/testbench.log"
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
revision=36c115a8db568831f2074faa375aa6cf3a75971a
reported_manifest=b2f52ba945b3beb800dbf198cd4a2bbe481d12efeac1d630656b4660d57b8cb2
hash=9e1bae699b694c333ddb48bb19fb432bb2968f91b48228d463608dc194a91b94
fail() { echo "ACTIVATION BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing field $2"; }
value() { printf '%s\n' "$1" | tr ' ' '\n' | sed -n "s/^$2=//p"; }
inv() { "$work/inventory" "$1"; }
original() {
    local data result
    data="$(inv original)"
    printf 'ORIGINAL\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 22627 ]] || fail "original singleton changed"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$old" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$old/Contents/MacOS/StageGuard" ]] || fail "original identity changed"
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat /tmp/sg11d-isolated/old-digest)" ]] || fail "original digest changed"
    result="$("$old/Contents/MacOS/StageGuard" --control status)"
    printf '%s\n' "$result"
    for item in result=ok pid=22627 revision=b475c2fd3546af8767bc45fe727908796b0caa0b mode=paused timerActive=false pending=false probeStopped=true baselineReady=false; do field "$result" "$item"; done
    [[ "$(inv probe)" == 0 ]] || fail "negative probe running"
}
integrity() {
    [[ "$(digest "$exe")" == "$hash" && "$(cat "$base/revision")" == "$revision" && "$(cat "$base/executable-digest")" == "$hash" ]] || fail "binary provenance mismatch"
    local actual_revision
    actual_revision="$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')"
    manifest="$(digest "$base/source-manifest")"
    printf 'REPORTED MANIFEST=%s\nACTUAL MANIFEST=%s\nPINNED REVISION=%s\nACTUAL REVISION=%s\n' "$reported_manifest" "$manifest" "$revision" "$actual_revision"
    [[ "$actual_revision" == "$revision" && "$manifest" =~ ^[0-9a-f]{64}$ ]] || fail "manifest revision mismatch; do not substitute revision"
    grep -Fx "let stageGuardBuildRevision = \"$revision\"" "$base/BuildProvenance.swift" || fail "generated revision mismatch"
    grep -Fx 'let stageGuardBuildRevisionSource = "autonomousTestbench"' "$base/BuildProvenance.swift" || fail "generated revision source mismatch"
    grep -Fx "let stageGuardBuildSourceSHA256 = \"$manifest\"" "$base/BuildProvenance.swift" || fail "generated manifest hash mismatch"
    # Check the actual pinned signed executable also contains the build constants.
    LC_ALL=C /usr/bin/strings -a "$exe" >"$work/executable-strings"
    grep -Fq "$manifest" "$work/executable-strings" || fail "manifest SHA256 absent from pinned executable"
    grep -Fq "$revision" "$work/executable-strings" || fail "revision absent from pinned executable"
    if [[ -f "$work/manifest" ]]; then
        [[ "$(cat "$work/manifest")" == "$manifest" ]] || fail "reconciled manifest changed"
    fi
    if [[ "$manifest" != "$reported_manifest" ]]; then echo "REPORT MISMATCH: actual hash corroborated by pinned revision and binary"; fi
    [[ "$(wc -l <"$base/source-manifest" | tr -d ' ')" == 6 ]] || fail "unexpected manifest entry count"
    (cd -P "$root" && shasum -a 256 -c "$base/source-manifest") || fail "source mismatch"
    codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$app"
    printf '%s\n' "$manifest" >"$work/manifest"
    echo "RECONCILE PASS: pinned revision, signed binary, generated constants and six source hashes"
}
target() {
    local data
    data="$(inv testbench)"
    printf 'TESTBENCH\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "testbench singleton absent or ambiguous"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    [[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$app" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$exe" ]] || fail "wrong testbench files"
    if [[ -f "$work/pid" ]]; then [[ "$pid" == "$(cat "$work/pid")" ]] || fail "testbench PID changed"; fi
    [[ "$(digest "$exe")" == "$hash" ]] || fail "testbench digest changed"
}
snapshot() {
    target
    result="$("$exe" --control "$1")" || fail "unconfirmed $1"
    printf '%s\n' "$result"
}
paused() {
    for item in result=ok command="$1" pid="$pid" revision="$revision" mode=paused baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
}
mark() {
    stat -f '%d:%i' "$log" >"$work/log-inode"
    stat -f '%z' "$log" >"$work/log-offset"
}
case "${1:-}" in
prepare)
    [[ -f "$base/prepared" && ! -e "$log" ]] || fail "unexpected prior launch state"
    [[ -x "$prior/inventory" && ! -e "$prior/prepared" && ! -e "$prior/launched" ]] || fail "unexpected failed phase state"
    mkdir -m 700 "$work" || fail "state already exists"
    cat >"$work/inventory.swift" <<'SWIFT'
import AppKit
import Foundation
let arg = CommandLine.arguments.last
if arg == "uptime" { print(ProcessInfo.processInfo.systemUptime); exit(0) }
let ids = ["original":"local.stageguard", "probe":"local.stageguard.negativeprobe", "testbench":"local.stageguard.autonomoustestbench"]
guard let id = ids[arg ?? ""] else { exit(2) }
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
print(apps.count)
if apps.count == 1, let app = apps.first, let bundle = app.bundleURL, let executable = app.executableURL {
    print(app.processIdentifier)
    print(bundle.resolvingSymlinksInPath().path)
    print(executable.resolvingSymlinksInPath().path)
}
SWIFT
    xcrun swiftc -swift-version 5 -framework AppKit "$work/inventory.swift" -o "$work/inventory"
    integrity; original
    [[ "$(inv testbench)" == 0 ]] || fail "testbench already running"
    touch "$work/prepared"
    echo "PREPARE PASS"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/launched" && ! -e "$log" ]] || fail "wrong launch phase"
    integrity; original
    [[ "$(inv testbench)" == 0 ]] || fail "testbench already running"
    touch "$work/launched"
    open -a "$app" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do sleep 1; [[ "$(inv testbench)" == 0 ]] || break; done
    target
    printf '%s\n' "$pid" >"$work/pid"
    snapshot status; paused status
    grep -F "permission reason=launch pid=$pid " "$log" | grep -F "buildRevision=$revision " | grep -F "revisionSource=autonomousTestbench " | grep -F "buildSourceSHA256=$manifest " || fail "startup provenance missing"
    original
    touch "$work/startup"
    echo "STARTUP PASS: distinct paused testbench"
    ;;
arm)
    [[ -f "$work/startup" && ! -e "$work/armed" ]] || fail "wrong arm phase"
    original; snapshot status; paused status
    generation="$(value "$result" generation)"
    [[ "$generation" =~ ^[0-9]+$ ]] || fail "generation unavailable"
    printf '%s\n' "$generation" >"$work/generation"
    mark
    inv uptime >"$work/arm-uptime"
    touch "$work/armed"
    echo "ARM PASS: select Input witness test (8-second wait, no recovery) once"
    ;;
check)
    [[ -f "$work/armed" && ! -e "$work/checked" ]] || fail "wrong check phase"
    # Save live evidence, then immediately revoke authority before evaluating it.
    snapshot status
    printf '%s\n' "$result" >"$work/active-status"
    inv uptime >"$work/active-uptime"
    snapshot pause; paused pause
    snapshot status; paused status
    printf '%s\n' "$result" >"$work/paused-status"
    [[ "$(stat -f '%d:%i' "$log")" == "$(cat "$work/log-inode")" ]] || fail "log replaced"
    offset="$(cat "$work/log-offset")"
    [[ "$(stat -f '%z' "$log")" -ge "$offset" ]] || fail "log truncated"
    tail -c "+$((offset+1))" "$log" >"$work/activation-log"
    cat "$work/activation-log"
    active="$(cat "$work/active-status")"
    for item in result=ok command=status pid="$pid" revision="$revision" mode=dragWitnessOnly timerActive=true probeStopped=true accountingFault=false operationInFlight=false approvalPending=false; do field "$active" "$item"; done
    generation="$(value "$active" generation)"
    request="$(value "$active" sessionRequest)"
    deadline="$(value "$active" sessionDeadlineUptime)"
    [[ "$generation" =~ ^[0-9]+$ && "$request" =~ ^[0-9a-fA-F-]{36}$ && "$deadline" =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "active session fields invalid"
    [[ "$generation" -eq "$(( $(cat "$work/generation") + 2 ))" ]] || fail "expected selection plus commit generation advances"
    awk -v d="$deadline" -v a="$(cat "$work/arm-uptime")" -v n="$(cat "$work/active-uptime")" 'BEGIN {exit !(d>n && d<=n+300.01 && d>=a)}' || fail "active deadline invalid"
    [[ "$(grep -Fc 'Recovery activation committed request=' "$work/activation-log")" == 1 ]] || fail "expected one commit"
    grep -F "Recovery activation committed request=$request pid=$pid revision=$revision mode=dragWitnessOnly generation=$generation sessionDeadlineUptime=$deadline timerActive=true pending=false probeStopped=true" "$work/activation-log" || fail "commit and live status disagree"
    if grep -E 'Native mutation token accounting failed|Merge requested|Drag posted|Shift-click posted' "$work/activation-log"; then fail "unexpected mutation evidence"; fi
    original
    touch "$work/checked"
    echo "CHECK PASS: autonomous witness session committed; Pause revoked session"
    ;;
pause)
    snapshot pause; paused pause
    snapshot status; paused status
    echo "PAUSE PASS"
    ;;
finish)
    [[ "$(inv testbench)" == 0 ]] || fail "testbench still running"
    original
    echo "FINISH PASS: testbench gone; original unchanged"
    ;;
inspect)
    inv original; inv testbench; inv probe
    ;;
*) fail "usage: prepare, launch, arm, check, pause, finish, inspect";;
esac
