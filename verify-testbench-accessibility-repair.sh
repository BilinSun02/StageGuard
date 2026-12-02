#!/bin/bash
# 15a Accessibility repair: one normal GUI re-enrollment and one controlled relaunch.
# No recovery activation, re-signing, bundle modification, or TCC reset.
set -euo pipefail
base=/Users/personal/sg15-testbench
prior=$base/readiness
work=$prior/ax-repair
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
inventory="$prior/inventory"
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
        printf '%s\n' "$entry" | grep -F "bundleID=\"local.stageguard.autonomoustestbench\" " | grep -F "bundlePath=\"$app\" " | grep -F "executablePath=\"$exe\" " >/dev/null || fail "permission identity mismatch"
    fi
    for item in axTrusted postEvent listenEvent; do field "$entry" "$item=(true|false)"; done
    printf '%s\n' "$entry" | tee "$work/$tag.permissions"
}
launch_exact() {
    zero
    open -a "$1" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do sleep 1; [[ "$(inv "$2")" == 0 ]] || break; done
}
[[ -x "$inventory" ]] || fail "prior inventory unavailable"
case "${1:-}" in
prepare)
    [[ -f "$prior/startup" && -f "$prior/relaunched" && -f "$prior/manual.permissions" && ! -e "$prior/ready" && ! -e "$prior/restored" ]] || fail "prior readiness phase mismatch"
    [[ "$(cat "$prior/pid")" == 6364 ]] || fail "prior PID changed"
    old_integrity; integrity
    snapshot testbench "$app" "$rev" original status
    [[ "$pid" == 6364 ]] || fail "unexpected current PID"
    entry="$(cat "$prior/manual.permissions")"
    for item in reason=manual pid=6364 buildRevision="$rev" buildSourceSHA256="$manifest" axTrusted=false postEvent=false listenEvent=true; do field "$entry" "$item"; done
    printf '%s\n' "$entry" | grep -F "bundleID=\"local.stageguard.autonomoustestbench\" " | grep -F "bundlePath=\"$app\" " | grep -F "executablePath=\"$exe\" " >/dev/null || fail "prior permission identity mismatch"
    mkdir -m 700 "$work" || fail "preserve previous repair evidence"
    cp "$prior/manual.permissions" "$work/before.permissions"
    printf '%s\n' "$result" >"$work/before.status"
    touch "$work/prepared"
    echo "REPAIR PREPARE PASS: exact paused PID6364; normal Quit and exact Accessibility UI re-enrollment permitted"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/launched" && ! -e "$prior/ready" && ! -e "$prior/restored" ]] || fail "wrong repair launch phase"
    old_integrity; integrity; zero
    mark "$log" launch
    touch "$work/launched"
    launch_exact "$app" testbench
    snapshot testbench "$app" "$rev" original status
    printf '%s\n' "$pid" >"$work/pid"
    permissions "$log" launch launch "$rev"
    printf '%s\n' "$pid" >"$prior/pid"
    touch "$work/startup"
    echo "REPAIR STARTUP PASS: exact sole testbench paused; inspect reported permission values"
    ;;
mark)
    [[ -f "$work/startup" && ! -e "$work/manual.inode" && ! -e "$prior/ready" ]] || fail "wrong repair mark phase"
    integrity
    snapshot testbench "$app" "$rev" original status
    mark "$log" manual
    echo "REPAIR MARK PASS: select Log Permission Diagnostics once"
    ;;
check)
    [[ -f "$work/manual.inode" && ! -e "$work/checked" && ! -e "$prior/ready" ]] || fail "wrong repair check phase"
    integrity
    snapshot testbench "$app" "$rev" original status
    permissions "$log" manual manual "$rev"
    touch "$work/checked"
    for item in axTrusted=true postEvent=true listenEvent=true; do field "$(cat "$work/manual.permissions")" "$item"; done
    old_integrity
    [[ "$(cat "$prior/pid")" == "$pid" ]] || fail "parent PID mismatch"
    touch "$work/ready" "$prior/ready"
    echo "READINESS PASS: repaired exact signed testbench paused; all three permissions confirmed"
    ;;
inspect)
    for role in original testbench probe witness; do echo "INVENTORY $role"; inv "$role"; done
    ;;
*) fail "usage: prepare, launch, mark, check, inspect";;
esac
