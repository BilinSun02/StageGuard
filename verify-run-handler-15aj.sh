#!/bin/bash
# 15ajV: one own-PID stationary handler trial; disposable window only.
set -euo pipefail
fail() { echo "15AJ BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
inv="$base/readiness/inventory"
check_paused() {
    local data role status item
    [[ -x "$inv" && -f "$exe" && -f "$HOME/sg15j-sourcecheck/complete" && -f "$HOME/sg15l-sourcecheck/complete" && -f "$HOME/sg15m-sourcecheck/complete" ]] || fail "missing prior artifacts"
    data="$("$inv" testbench)" || fail "inventory unavailable"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 9273 ]] || fail "running inventory mismatch"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$tb" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$exe" ]] || fail "running path mismatch"
    for role in original probe witness; do
        [[ "$("$inv" "$role")" == 0 ]] || fail "unexpected running $role"
    done
    [[ "$(shasum -a 256 "$exe" | awk '{print $1}')" == 4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b ]] || fail "executable digest mismatch"
    codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$tb" || fail "signature mismatch"
    [[ "$(shasum -a 256 "$base/source-manifest" | awk '{print $1}')" == 43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd && "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == e2366053c93069cd468a33a59cb2936e0100098a ]] || fail "manifest mismatch"
    status="$("$exe" --control status)" || fail "status unavailable"
    printf '%s\n' "$status"
    for item in result=ok command=status pid=9273 revision=e2366053c93069cd468a33a59cb2936e0100098a mode=paused generation=20 baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
        printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
    done
    echo "PINNED PAUSED IDENTITY AND QUIESCENCE MATCH"
}
umask 077
work="$HOME/sg15aj-preparation"
app="$work/StageGuardHandlerContrastCorrected.app"
bin="$app/Contents/MacOS/StageGuardHandlerContrastCorrected"
arm="$work/runtime-arm"
once="$work/15aj-run-once"
log="$work/lifecycle.log"
snapshot="$work/window-snapshot"
check_identity() {
    [[ -d "$work" && ! -L "$work" && -f "$work/complete" && -f "$work/identity" && ! -L "$work/identity" && -f "$bin" && ! -L "$bin" ]] || fail "missing preparation"
    local sig
    codesign --verify --strict -R '=identifier "local.stageguard.handlercontrastcorrected"' "$app" || fail "bundle signature"
    sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    awk '{printf "15AJ IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "15AJ GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
    [[ "$(sed -n '1p' "$work/identity")" == 1c9edaee7f161a5180d13667ac1bc2f8ff084b2d &&
       "$(sed -n '2p' "$work/identity")" == 69577d0297a34dba2f8d9f7a5736f8b2d84231fb6c6536f7eab5810565fc820d ]] || fail "reported identity mismatch"
    printf '%s\n' "$sig" | grep -Fx 'CDHash=1c9edaee7f161a5180d13667ac1bc2f8ff084b2d' || fail "actual CDHash mismatch"
    [[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == 69577d0297a34dba2f8d9f7a5736f8b2d84231fb6c6536f7eab5810565fc820d ]] || fail "actual executable mismatch"
}
check_absent() {
    local rc
    if pgrep -fl '/StageGuardHandlerContrastCorrected[.]app/Contents/MacOS/StageGuardHandlerContrastCorrected($| )'; then
        fail "fixture process present; no force termination or relaunch"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check unavailable"
    fi
}
check_prior() {
    local prior="$HOME/sg15aa-preparation"
    [[ -f "$prior/lifecycle.log" && ! -L "$prior/lifecycle.log" && -d "$prior/15aa-run-once" && ! -e "$prior/runtime-arm" && ! -L "$prior/runtime-arm" ]] || fail "prior evidence state"
    [[ "$(shasum -a 256 "$prior/lifecycle.log" | awk '{print $1}')" == 028fd54c869edcb98a8495c1bc3f0fdd8fff6b466837baa7c010247a09769eae ]] || fail "prior lifecycle digest"
    grep -Fxq '15AA PASS: own-PID delivery and annotated-observer route contrast only' "$prior/lifecycle.log" || fail "prior verdict"
    local ah="$HOME/sg15ah-preparation" ai="$HOME/sg15ai-preparation" dir
    for dir in "$ah" "$ai"; do
        [[ -d "$dir" && ! -L "$dir" && -f "$dir/lifecycle.log" && ! -L "$dir/lifecycle.log" && ! -e "$dir/runtime-arm" && ! -L "$dir/runtime-arm" ]] || fail "prior activation evidence state"
        [[ "$(stat -f '%Lp %Su' "$dir/lifecycle.log")" == '600 personal' ]] || fail "prior activation log owner/mode"
    done
    [[ -d "$ah/15ah-run-once" && ! -L "$ah/15ah-run-once" && -d "$ai/15ai-run-once" && ! -L "$ai/15ai-run-once" ]] || fail "prior activation markers"
    [[ "$(shasum -a 256 "$ah/lifecycle.log" | awk '{print $1}')" == bc9f6c7d6cbabc1bd0a89fd101ff130c66ca2dc38155dce3710c7f29d9c01721 ]] || fail "15ah lifecycle digest"
    [[ "$(shasum -a 256 "$ai/lifecycle.log" | awk '{print $1}')" == 64182143fb5f8d1d6568715f177208e6649312a3f87ad0a6c8cd781621efd617 ]] || fail "15ai lifecycle digest"
    grep -Fxq '15AH BLOCKED: accessory activation policy refused' "$ah/lifecycle.log" || fail "15ah verdict"
    grep -Fxq '15AI COMPLETE initialAccessory=true setterResult=false finalAccessoryWindowlessInactive=true' "$ai/lifecycle.log" || fail "15ai verdict"
}
check_fresh() {
    local p
    for p in "$arm" "$once" "$log" "$work/window-before.log" "$work/window-after.log" "$work/window-final.log"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "preserve existing runtime evidence: $p"
    done
}
check_snapshot() {
    [[ -x "$snapshot" && ! -L "$snapshot" && -f "$work/window-snapshot.sha256" && ! -L "$work/window-snapshot.sha256" ]] || fail "read-only snapshot tool missing"
    [[ "$(shasum -a 256 "$snapshot" | awk '{print $1}')" == "$(cat "$work/window-snapshot.sha256")" ]] || fail "snapshot tool digest mismatch"
}
capture() {
    check_snapshot
    [[ ! -e "$1" && ! -L "$1" ]] || fail "preserve prior snapshot"
    (set -o noclobber; "$snapshot" >"$1") || fail "snapshot unavailable"
    cat "$1"
}
show_log() {
    if [[ -f "$log" && ! -L "$log" ]]; then
        cat "$log"
        stat -f 'mode=%Lp owner=%Su' "$log"
        shasum -a 256 "$log" | awk '{printf "15AJ LOG SHA256 ";for(i=1;i<=8;i++)printf "%s%s",substr($1,(i-1)*8+1,8),(i==8?"\n":" ")}'
    else
        echo "15AJ LOG ABSENT"
    fi
}
disarm() {
    if [[ -d "$arm" && ! -L "$arm" ]]; then
        rmdir "$arm" || echo "15AJ DISARM INCOMPLETE"
    fi
}
# Run arguments are tester attestations of visually verified exact-app grants.
# They do not inspect TCC or substitute for native preflight inside the app.
[[ $# -ge 1 ]] || fail "expected preflight, run im-on ax-on, or final"
case "$1" in
    preflight|final) [[ $# == 1 ]] || fail "unexpected arguments" ;;
    run) [[ $# == 3 && "$2" == im-on && "$3" == ax-on ]] || fail "verify both exact-app grants in Settings before run" ;;
    *) fail "expected preflight, run im-on ax-on, or final" ;;
esac
check_paused
check_prior
check_identity
case "$1" in
    preflight)
        check_absent
        check_fresh
        [[ ! -e "$snapshot" && ! -L "$snapshot" && ! -e "$work/window-snapshot.swift" && ! -L "$work/window-snapshot.swift" && ! -e "$work/window-snapshot.sha256" && ! -L "$work/window-snapshot.sha256" ]] || fail "preserve existing snapshot preparation"
        (set -o noclobber; cat >"$work/window-snapshot.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Darwin
// Read-only, no title/content, no accessibility request or window mutation.
guard let front = NSWorkspace.shared.frontmostApplication,
      let bundle = front.bundleIdentifier,
      let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { exit(2) }
print("frontmost=\(bundle) pid=\(front.processIdentifier)")
var result = [String]()
for row in rows {
    guard let layer = row[kCGWindowLayer as String] as? NSNumber, layer.intValue == 0,
          let owner = row[kCGWindowOwnerPID as String] as? NSNumber,
          let number = row[kCGWindowNumber as String] as? NSNumber else { continue }
    result.append("visibleNormal ownerPID=\(owner) windowID=\(number)")
}
for line in result.sorted() { print(line) }
print("visibleNormalCount=\(result.count)")
SWIFT
        )
        xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/window-snapshot.swift" -o "$snapshot"
        shasum -a 256 "$snapshot" | awk '{print $1}' >"$work/window-snapshot.sha256"
        check_snapshot
        "$snapshot"
        check_paused
        echo "15AJ RUNTIME PREFLIGHT PASS: no launch or grants"
        ;;
    run)
        check_absent
        check_fresh
        echo "15AJ TESTER ATTESTATION: exact-app IM and AX on; native preflight still required"
        capture "$work/window-before.log"
        grep -Eq '^frontmost=com[.]apple[.]Terminal pid=[0-9]+$' "$work/window-before.log" || fail "Terminal must be foreground before launch"
        mkdir -m 700 "$once"
        mkdir -m 700 "$arm"
        trap disarm EXIT
        echo "15AJ LAUNCH ONCE: hands off; fixture opens own window"
        open -g -W "$app" &
        opener=$!
        start=$SECONDS
        while kill -0 "$opener" 2>/dev/null; do
            if (( SECONDS - start >= 45 )); then
                show_log
                fail "wait exceeded 45s; do not force terminate or relaunch; consult coordinator before permission cleanup"
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        echo "15AJ OPEN WAIT EXIT $rc (not app exit code)"
        disarm
        trap - EXIT
        [[ ! -e "$arm" && ! -L "$arm" ]] || fail "arm remains"
        check_absent
        check_paused
        check_identity
        capture "$work/window-after.log"
        if cmp -s "$work/window-before.log" "$work/window-after.log"; then
            echo "15AJ POSTEXIT SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15AJ POSTEXIT SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-after.log" || true
        fi
        show_log
        echo "15AJ RUN RETURNED: restore only new grants; return to original Terminal window"
        ;;
    final)
        check_absent
        [[ -d "$once" && ! -L "$once" && ! -e "$arm" && ! -L "$arm" && -f "$work/window-before.log" && ! -L "$work/window-before.log" ]] || fail "marker/arm/baseline mismatch"
        capture "$work/window-final.log"
        if cmp -s "$work/window-before.log" "$work/window-final.log"; then
            echo "15AJ FINAL SNAPSHOT MATCH: foreground and visible normal IDs only"
        else
            echo "15AJ FINAL SNAPSHOT DIFF: report, not membership evidence"
            diff -u "$work/window-before.log" "$work/window-final.log" || true
        fi
        show_log
        check_paused
        echo "15AJ FINAL READ-ONLY CHECK COMPLETE"
        ;;
    *) fail "expected preflight, run im-on ax-on, or final" ;;
esac
