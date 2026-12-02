#!/bin/bash
# 14c: preserve failed trial evidence and restore original paused singleton only.
set -euo pipefail
base=/tmp/sg14-testbench
prior=/tmp/sg14b-reconciled
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
oldexe="$old/Contents/MacOS/StageGuard"
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
log="$HOME/Library/Logs/StageGuard.log"
fail() { echo "RESTORE BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing field $2"; }
[[ -x "$prior/inventory" && -f "$prior/startup" && -f "$prior/armed" && ! -e "$prior/checked" ]] || fail "unexpected prior phase state"
[[ "$(cat "$prior/pid")" == 23024 ]] || fail "unexpected prior testbench PID"
work="$(mktemp -d /tmp/sg14c-restore.XXXXXX)"
echo "RESTORE EVIDENCE=$work"
for name in manifest generation active-status paused-status activation-log; do
    [[ -f "$prior/$name" ]] || fail "missing prior evidence $name"
    cp "$prior/$name" "$work/$name"
    echo "PRIOR $name"
    cat "$work/$name"
done
if [[ -f "$log" ]]; then
    tail -n 80 "$log" >"$work/original-log-before"
    echo "ORIGINAL LOG TAIL BEFORE"
    cat "$work/original-log-before"
fi
[[ "$(digest "$oldexe")" == "$(cat /tmp/sg11d-isolated/old-digest)" ]] || fail "original digest changed"
codesign --verify --strict --verbose=2 -R '=identifier "local.stageguard" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$old"
inventory="$prior/inventory"
inventory_all() {
    for role in original testbench probe; do
        "$inventory" "$role" >"$work/$role.inventory"
        echo "INVENTORY $role"
        cat "$work/$role.inventory"
    done
}
inventory_all
[[ "$(cat "$work/testbench.inventory")" == 0 && "$(cat "$work/probe.inventory")" == 0 ]] || fail "unexpected testbench or probe remains; no launch"
count="$(sed -n '1p' "$work/original.inventory")"
if [[ "$count" == 0 ]]; then
    # Recheck immediately before the only permitted launch.
    [[ "$("$inventory" original)" == 0 && "$("$inventory" testbench)" == 0 && "$("$inventory" probe)" == 0 ]] || fail "inventory changed"
    echo "RESTORING ORIGINAL ONLY"
    open -a "$old" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do
        sleep 1
        [[ "$("$inventory" original)" == 0 ]] || break
    done
elif [[ "$count" == 1 ]]; then
    echo "ORIGINAL ALREADY RUNNING: verify only; no launch"
else
    fail "original inventory ambiguous"
fi
inventory_all
[[ "$(cat "$work/testbench.inventory")" == 0 && "$(cat "$work/probe.inventory")" == 0 ]] || fail "unexpected other instance"
data="$(cat "$work/original.inventory")"
[[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "original singleton not restored"
pid="$(printf '%s\n' "$data" | sed -n '2p')"
[[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$old" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$oldexe" ]] || fail "wrong running identity"
result="$("$oldexe" --control status)" || fail "status unconfirmed"
printf '%s\n' "$result" | tee "$work/restored-status"
for item in result=ok command=status pid="$pid" revision="$oldrev" mode=paused baselineReady=false timerActive=false pending=false probeStopped=true; do field "$result" "$item"; done
[[ "$(digest "$oldexe")" == "$(cat /tmp/sg11d-isolated/old-digest)" ]] || fail "original digest changed"
if [[ -f "$log" ]]; then
    grep -F "permission reason=launch pid=$pid " "$log" | tail -n 1 >"$work/restored-permissions" || true
    echo "RESTORED PERMISSIONS"
    cat "$work/restored-permissions"
fi
echo "RESTORE PASS: original exact bundle paused; testbench and probe absent"
echo "RESTORE EXIT=0"
