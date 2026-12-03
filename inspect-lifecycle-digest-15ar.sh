#!/bin/bash
# 15ar: read-only digest reconciliation; no launch or mutation.
set -euo pipefail
fail() { echo "15AR BLOCKED: $*"; exit 2; }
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
[[ $# == 0 ]] || fail "no arguments"
check_paused
helper=/tmp/sg15aq.sh
ap="$HOME/sg15ap-preparation"
log="$ap/lifecycle.log"
expected=c97fb725336539a647a18950856d819fe3a059ea2f21f3d56cbb89244e29048f
[[ -f "$helper" && ! -L "$helper" ]] || fail "15aq helper missing"
[[ "$(git hash-object "$helper")" == a915b48a1fd4c1e1cfea9665861b21ec9511a3b0 ]] || fail "15aq helper identity"
bash -n "$helper"
grep -F 'fail "15ap lifecycle digest"' "$helper"
[[ -d "$ap/15ap-run-once" && ! -L "$ap/15ap-run-once" && ! -e "$ap/runtime-arm" && ! -L "$ap/runtime-arm" && -f "$log" && ! -L "$log" ]] || fail "15ap evidence state"
[[ ! -e "$HOME/sg15aq-preparation" && ! -L "$HOME/sg15aq-preparation" ]] || fail "15aq preparation exists"
printf '15AR LOG PATH %s\n' "$log"
before="$(/usr/bin/stat -f 'inode=%i bytes=%z mode=%Lp owner=%Su mtime=%m ctime=%c' "$log")"
printf '15AR BEFORE %s\n' "$before"
actual="$(shasum -a 256 "$log" | awk '{print $1}')"
direct="$(/usr/bin/shasum -a 256 "$log" | /usr/bin/awk '{print $1}')"
openssl="$(/usr/bin/openssl dgst -sha256 "$log" | /usr/bin/awk '{print $NF}')"
printf '%s\n%s\n%s\n%s\n' "$expected" "$actual" "$direct" "$openssl" | /usr/bin/awk '{printf "15AR DIGEST line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "15AR GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}'
echo "15AR DIGEST LABELS 1=expected 2=original-command 3=absolute-command 4=openssl"
if [[ "$expected" == "$actual" ]]; then echo "15AR ORIGINAL COMPARISON MATCH"; else echo "15AR ORIGINAL COMPARISON MISMATCH"; fi
if [[ "$actual" == "$direct" && "$direct" == "$openssl" ]]; then echo "15AR HASH IMPLEMENTATIONS AGREE"; else echo "15AR HASH IMPLEMENTATIONS DIFFER"; fi
echo "15AR LIFECYCLE BEGIN"
cat "$log"
echo "15AR LIFECYCLE END"
after="$(/usr/bin/stat -f 'inode=%i bytes=%z mode=%Lp owner=%Su mtime=%m ctime=%c' "$log")"
printf '15AR AFTER %s\n' "$after"
again="$(/usr/bin/shasum -a 256 "$log" | /usr/bin/awk '{print $1}')"
if [[ "$before" == "$after" && "$direct" == "$again" ]]; then echo "15AR READ WINDOW STABLE"; else echo "15AR READ WINDOW CHANGED"; fi
check_paused
echo "15AR READ-ONLY RETURNED: no launch, permissions, arm or posting"
