#!/bin/bash
# 15a: sole autonomous testbench instance, ordinary guest permission setup.
# No recovery activation, re-signing, bundle modification, or TCC reset.
set -euo pipefail
base=/tmp/sg14-testbench
prior=/tmp/sg14b-reconciled
work=/tmp/sg15a-ready
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
app="$base/StageGuardTestbench.app"
exe="$app/Contents/MacOS/StageGuard"
log="$base/testbench.log"
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
oldexe="$old/Contents/MacOS/StageGuard"
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
rev=36c115a8db568831f2074faa375aa6cf3a75971a
hash=9e1bae699b694c333ddb48bb19fb432bb2968f91b48228d463608dc194a91b94
inventory="$prior/inventory"
fail() { echo "READINESS BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing field $2"; }
inv() { "$inventory" "$1"; }
zero() { [[ "$(inv original)" == 0 && "$(inv testbench)" == 0 && "$(inv probe)" == 0 ]] || fail "require zero StageGuard instances"; }
one() {
    local role="$1" bundle="$2" other="$3" data
    data="$(inv "$role")"
    printf 'INVENTORY %s\n%s\n' "$role" "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(inv "$other")" == 0 && "$(inv probe)" == 0 ]] || fail "require exact sole instance"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    [[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$bundle" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$bundle/Contents/MacOS/StageGuard" ]] || fail "running file identity mismatch"
}
old_integrity() {
    [[ "$(digest "$oldexe")" == "$(cat /tmp/sg11d-isolated/old-digest)" ]] || fail "original digest changed"
    codesign --verify --strict -R '=identifier "local.stageguard" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$old"
}
integrity() {
    local manifest
    manifest="$(cat "$prior/manifest")"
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
    [[ -f "$1" ]] || fail "log missing"
    stat -f '%d:%i' "$1" >"$work/$2.inode"
    stat -f '%z' "$1" >"$work/$2.offset"
}
permissions() {
    local file="$1" tag="$2" reason="$3" revision="$4" offset entry
    [[ "$(stat -f '%d:%i' "$file")" == "$(cat "$work/$tag.inode")" ]] || fail "log replaced"
    offset="$(cat "$work/$tag.offset")"
    [[ "$(stat -f '%z' "$file")" -ge "$offset" ]] || fail "log truncated"
    entry="$(tail -c "+$((offset+1))" "$file" | grep -F "permission reason=$reason pid=$pid " | grep -F "buildRevision=$revision " | tail -n 1)" || fail "fresh permission observation missing"
    [[ -n "$entry" ]] || fail "fresh permission observation missing"
    if [[ "$revision" == "$rev" ]]; then
        field "$entry" buildSourceSHA256="$(cat "$prior/manifest")"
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
[[ -x "$inventory" ]] || fail "inventory missing"
case "${1:-}" in
prepare)
    old_integrity; integrity
    snapshot original "$old" "$oldrev" testbench status
    [[ "$pid" == 23428 ]] || fail "original PID changed"
    mkdir -m 700 "$work" || fail "preserve existing readiness evidence"
    for name in manifest generation active-status paused-status activation-log; do
        [[ -f "$prior/$name" ]] || fail "prior evidence missing $name"
        cp "$prior/$name" "$work/prior-$name"
        echo "PRIOR $name"; cat "$work/prior-$name"
    done
    touch "$work/prepared"
    echo "PREPARE PASS: original paused; normal Quit permitted"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/launched" && ! -e "$work/restored" ]] || fail "wrong phase"
    old_integrity; integrity; zero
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
    for role in original testbench probe; do echo "INVENTORY $role"; inv "$role"; done
    ;;
*) fail "usage: prepare, launch, pause, relaunch, mark, check, restore, inspect";;
esac
