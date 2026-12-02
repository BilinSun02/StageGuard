#!/bin/bash
# 15a durable candidate readiness; no witness termination or recovery activation.
# No recovery activation, re-signing, bundle modification, or TCC reset.
set -euo pipefail
base=/Users/personal/sg15-testbench
work=$base/readiness
root=$base/base
manifest=43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd
app="$base/StageGuardTestbench.app"
exe="$app/Contents/MacOS/StageGuard"
log="$base/testbench.log"
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
oldexe="$old/Contents/MacOS/StageGuard"
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
rev=e2366053c93069cd468a33a59cb2936e0100098a
hash=4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b
inventory="$work/inventory"
fail() { echo "READINESS BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing field $2"; }
inv() { "$inventory" "$1"; }
zero() { [[ "$(inv original)" == 0 && "$(inv testbench)" == 0 && "$(inv probe)" == 0 && "$(inv witness)" == 0 ]] || fail "require zero StageGuard instances including witness"; }
one() {
    local role="$1" bundle="$2" other="$3" data
    data="$(inv "$role")"
    printf 'INVENTORY %s\n%s\n' "$role" "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(inv "$other")" == 0 && "$(inv probe)" == 0 && "$(inv witness)" == 0 ]] || fail "require exact sole instance"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    [[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$bundle" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$bundle/Contents/MacOS/StageGuard" ]] || fail "running file identity mismatch"
}
old_integrity() {
    [[ "$(digest "$oldexe")" == "$(cat "$base/original-before.sha256")" ]] || fail "original digest changed"
    codesign --verify --strict -R '=identifier "local.stageguard" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$old"
}
integrity() {
    [[ -f "$base/prepared" ]] || fail "build completion marker absent"
    [[ "$manifest" =~ ^[0-9a-f]{64}$ && "$(digest "$base/source-manifest")" == "$manifest" ]] || fail "reconciled manifest mismatch"
    [[ "$(digest "$exe")" == "$hash" && "$(cat "$base/revision")" == "$rev" ]] || fail "testbench digest or revision mismatch"
    [[ "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == "$rev" ]] || fail "manifest revision mismatch"
    (cd -P "$root" && shasum -a 256 -c "$base/source-manifest") || fail "source mismatch"
    codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$app"
}
snapshot() {
    local role="$1" bundle="$2" revision="$3" other="$4" cmd="$5"
    one "$role" "$bundle" "$other"
    result="$("$bundle/Contents/MacOS/StageGuard" --control "$cmd")" || fail "control $cmd unconfirmed"
    printf '%s\n' "$result"
    for item in result=ok command="$cmd" pid="$pid" revision="$revision" mode=paused baselineReady=false timerActive=false pending=false probeStopped=true; do field "$result" "$item"; done
    if [[ "$role" == testbench ]]; then
        for item in accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
        if [[ -f "$work/pid" ]]; then [[ "$pid" == "$(cat "$work/pid")" ]] || fail "testbench PID changed"; fi
    fi
}
mark() {
    if [[ -f "$1" ]]; then
        stat -f '%d:%i' "$1" >"$work/$2.inode"
        stat -f '%z' "$1" >"$work/$2.offset"
    elif [[ ! -e "$1" && "$2" == launch ]]; then
        echo absent >"$work/$2.inode"; echo 0 >"$work/$2.offset"
    else
        fail "log missing"
    fi
}
permissions() {
    local file="$1" tag="$2" reason="$3" revision="$4" offset entry
    [[ -f "$file" ]] || fail "fresh log missing"
    if [[ "$(cat "$work/$tag.inode")" != absent ]]; then
        [[ "$(stat -f '%d:%i' "$file")" == "$(cat "$work/$tag.inode")" ]] || fail "log replaced"
    fi
    offset="$(cat "$work/$tag.offset")"
    [[ "$(stat -f '%z' "$file")" -ge "$offset" ]] || fail "log truncated"
    entry="$(tail -c "+$((offset+1))" "$file" | grep -F "permission reason=$reason pid=$pid " | grep -F "buildRevision=$revision " | tail -n 1)" || fail "fresh permission observation missing"
    [[ -n "$entry" ]] || fail "fresh permission observation missing"
    if [[ "$revision" == "$rev" ]]; then
        field "$entry" buildSourceSHA256="$manifest"
        field "$entry" revisionSource=autonomousTestbench
    fi
    for item in axTrusted postEvent listenEvent; do field "$entry" "$item=(true|false)"; done
    printf '%s\n' "$entry" | tee "$work/$tag.permissions"
}
launch_exact() {
    zero
    open -a "$1" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do sleep 1; [[ "$(inv "$2")" == 0 ]] || break; done
}
case "${1:-}" in
prepare)
    old_integrity; integrity
    mkdir -m 700 "$work" || fail "preserve existing readiness evidence"
    cat >"$work/inventory.swift" <<'SWIFT'
import AppKit
import Darwin
let ids = ["original":"local.stageguard", "testbench":"local.stageguard.autonomoustestbench", "probe":"local.stageguard.negativeprobe", "witness":"local.stageguard.inputwitness"]
guard CommandLine.arguments.count == 2, let id = ids[CommandLine.arguments[1]] else { exit(2) }
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
print(apps.count)
for app in apps {
    print(app.processIdentifier)
    print(app.bundleURL?.resolvingSymlinksInPath().path ?? "unknown")
    print(app.executableURL?.resolvingSymlinksInPath().path ?? "unknown")
}
SWIFT
    xcrun swiftc -swift-version 5 -framework AppKit "$work/inventory.swift" -o "$inventory"
    for role in original testbench probe witness; do echo "INVENTORY $role"; inv "$role"; done
    [[ "$(inv original)" == 0 && "$(inv testbench)" == 0 && "$(inv probe)" == 0 ]] || fail "unexpected recovery instance"
    touch "$work/prepared"
    echo "PREPARE PASS: exact durable candidate verified; launch requires witness absent and separate assignment"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/launched" && ! -e "$work/restored" ]] || fail "wrong phase"
    old_integrity; integrity; zero
    [[ -f "$work/prepared" ]] || fail "preparation missing"
    mark "$log" launch
    touch "$work/launched"
    launch_exact "$app" testbench
    snapshot testbench "$app" "$rev" original status
    printf '%s\n' "$pid" >"$work/pid"
    permissions "$log" launch launch "$rev"
    touch "$work/startup"
    echo "STARTUP PASS: sole testbench paused"
    ;;
pause)
    integrity
    snapshot testbench "$app" "$rev" original pause
    snapshot testbench "$app" "$rev" original status
    echo "PAUSE PASS"
    ;;
relaunch)
    [[ -f "$work/startup" && ! -e "$work/relaunched" && ! -e "$work/ready" && ! -e "$work/restored" ]] || fail "wrong relaunch phase"
    integrity; zero
    mv "$work/pid" "$work/first-pid"
    mark "$log" relaunch
    touch "$work/relaunched"
    launch_exact "$app" testbench
    snapshot testbench "$app" "$rev" original status
    printf '%s\n' "$pid" >"$work/pid"
    permissions "$log" relaunch launch "$rev"
    echo "RELAUNCH PASS: sole testbench paused"
    ;;
mark)
    [[ -f "$work/startup" && ! -e "$work/manual.inode" && ! -e "$work/restored" ]] || fail "wrong mark phase"
    snapshot testbench "$app" "$rev" original status
    mark "$log" manual
    echo "MARK PASS: select Log Permission Diagnostics once"
    ;;
check)
    [[ -f "$work/manual.inode" && ! -e "$work/ready" && ! -e "$work/restored" ]] || fail "wrong check phase"
    integrity
    snapshot testbench "$app" "$rev" original status
    permissions "$log" manual manual "$rev"
    for item in axTrusted=true postEvent=true listenEvent=true; do
        field "$(cat "$work/manual.permissions")" "$item"
    done
    old_integrity
    touch "$work/ready"
    echo "READINESS PASS: sole signed testbench paused; all three permissions confirmed"
    ;;
restore)
    [[ -f "$work/prepared" && ! -e "$work/restored" ]] || fail "wrong restore phase"
    old_integrity; zero
    touch "$work/restored"
    launch_exact "$old" original
    snapshot original "$old" "$oldrev" testbench status
    echo "RESTORE PASS: original exact bundle paused"
    ;;
inspect)
    for role in original testbench probe witness; do echo "INVENTORY $role"; inv "$role"; done
    ;;
*) fail "usage: prepare, launch, pause, relaunch, mark, check, restore, inspect";;
esac
