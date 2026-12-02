#!/bin/bash
# SG-HOLD-RESTORE-02R: reconcile incomplete restoration; never launch hold or activate recovery.
# Guest only. Observe/pause controls only; never select recovery.
set -euo pipefail
base=/Users/personal/sg15-testbench
ready="$base/readiness"
prior="$base/hold-deploy-02"
work="$base/hold-restore-02r"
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
    local role="$1" app="$2"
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
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal && -x "$inv" ]] || fail "unexpected guest or missing inventory"
# No observe or hold launch. Preserve original launch boundaries and failed markers.
prior_gate() {
    [[ -f "$ready/ready" && "$(cat "$ready/pid")" == 6773 && -f "$prior/prepared" && -f "$prior/hold.started" && -f "$prior/restore.started" && ! -e "$prior/restored" && ! -e "$prior/trial.started" && -f "$prior/restore.inode" && -f "$prior/restore.offset" ]] || fail "unexpected prior phase; preserve evidence"
    tb_integrity
}
begin() {
    [[ ! -e "$work" && ! -L "$work" ]] || fail "reconciliation already attempted; no blind repeat"
    mkdir -m 700 "$work"
    cp "$ready/pid" "$work/previous-readiness.pid"
    cp "$prior/restore.inode" "$prior/restore.offset" "$work/"
}
finish() {
    one testbench "$tb"
    [[ "$pid" != 6773 && "$pid" == "$(cat "$work/candidate.pid")" ]] || fail "restoration PID changed"
    status "$tb" "$tbrev" status paused
    no_probe_child
    printf '%s\n' "$result" >"$work/restored.status"
    perm "$tlog" restore "$tbrev" "$tbsource" local.stageguard.autonomoustestbench "$tb" launch
    tb_integrity
    one testbench "$tb"
    [[ "$pid" == "$(cat "$work/candidate.pid")" ]] || fail "restoration PID changed after verification"
    [[ "$(cat "$ready/pid")" == 6773 ]] || fail "parent readiness PID changed"
    printf '%s\n' "$pid" >"$work/restored.pid"
    cp "$work/restore.permissions" "$ready/last-restored.permissions"
    printf '%s\n' "$pid" >"$ready/pid"
    touch "$work/restored"
    echo "RESTORE RECONCILED PASS: exact durable testbench paused; all three permissions confirmed"
}
case "${1:-}" in
inspect)
    inventory
    ;;
adopt)
    prior_gate
    one testbench "$tb"
    [[ "$pid" != 6773 ]] || fail "unexpected historical PID"
    status "$tb" "$tbrev" status paused
    no_probe_child
    begin
    printf '%s\n' "$pid" >"$work/candidate.pid"
    echo "Adopting already launched PID $pid; no launch or termination"
    finish
    ;;
launch-if-absent)
    prior_gate
    zero
    sleep 2
    zero
    begin
    # Preserve prior boundary separately before marking the one new launch.
    mv "$work/restore.inode" "$work/previous-restore.inode"
    mv "$work/restore.offset" "$work/previous-restore.offset"
    mark "$tlog" restore
    touch "$work/launch.requested"
    start testbench "$tb"
    printf '%s\n' "$pid" >"$work/candidate.pid"
    finish
    ;;
*) fail "usage: inspect, adopt, launch-if-absent";;
esac
