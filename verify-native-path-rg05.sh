#!/bin/bash
# SG-RECEIPT-GATE-05: native object construction only; no posting or app launch.
set -euo pipefail
fail() { echo "RG05 BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
check_os() {
    local version build
    version="$(/usr/sbin/sysctl -n kern.osproductversion)" || fail "guest product version unavailable"
    build="$(/usr/sbin/sysctl -n kern.osversion)" || fail "guest build unavailable"
    printf 'RG05 GUEST version=%s build=%s\n' "$version" "$build"
    [[ "$version" == 26.6.2 && "$build" == 25G83 ]] || fail "unexpected guest OS"
}
check_os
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
    for item in result=ok command=status pid=9273 revision=e2366053c93069cd468a33a59cb2936e0100098a mode=paused generation=30 baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
        printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
    done
    echo "PINNED PAUSED IDENTITY AND QUIESCENCE MATCH"
}
umask 077
work="$HOME/sg15bar-preparation"
app="$work/StageGuardExplicitIdentityContrast.app"
bin="$app/Contents/MacOS/StageGuardExplicitIdentityContrast"
arm="$work/runtime-arm"
once="$work/15ba-run-once"
log="$work/lifecycle.log"
snapshot="$work/window-snapshot"
check_identity() {
    [[ -d "$work" && ! -L "$work" && -f "$work/complete" && -f "$work/identity" && ! -L "$work/identity" && -f "$bin" && ! -L "$bin" ]] || fail "missing preparation"
    local sig
    codesign --verify --strict -R '=identifier "local.stageguard.explicitidentitycontrast"' "$app" || fail "bundle signature"
    sig="$(codesign -dv --verbose=4 "$app" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    awk '{printf "RG05 IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "RG05 IDENTITY_GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
    local cdhash digest
    cdhash="$(sed -n '1p' "$work/identity")"
    digest="$(sed -n '2p' "$work/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ && "$(wc -l <"$work/identity" | tr -d ' ')" == 2 ]] || fail "saved identity format"
    [[ "$cdhash" == 330dfd644ae218e1bfc0fbdb31ec9aa59762d415 && "$digest" == 51a851053eb83452378848f5e97759b4ed127fee654cc764c353e0afee854ed5 ]] || fail "coordinator artifact pins mismatch"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "actual CDHash mismatch"
    [[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == "$digest" ]] || fail "actual executable mismatch"

}
check_absent() {
    local rc
    if pgrep -fl '/StageGuardExplicitIdentityContrast[.]app/Contents/MacOS/StageGuardExplicitIdentityContrast($| )'; then
        fail "fixture process present; no force termination or relaunch"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check unavailable"
    fi
}
check_fresh() {
    local p
    for p in "$arm" "$once" "$log" "$work/window-before.log" "$work/window-after.log" "$work/window-final.log"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "preserve existing runtime evidence: $p"
    done
}
check_buttons() {
    [[ -x "$work/buttons" && ! -L "$work/buttons" && -f "$work/buttons.sha256" && ! -L "$work/buttons.sha256" ]] || fail "button sampler unavailable"
    [[ "$(shasum -a 256 "$work/buttons" | awk '{print $1}')" == "$(cat "$work/buttons.sha256")" ]] || fail "button sampler digest"
    "$work/buttons" || fail "button state not idle; no GUI interaction or retry"
}

[[ $# == 0 ]] || fail "no arguments accepted"
[[ -f /tmp/sg15bav.sh && ! -L /tmp/sg15bav.sh && "$(git hash-object /tmp/sg15bav.sh)" == 7308028d480256e058de2a5620a81b05c307fe88 ]] || fail "original runtime helper changed"
check_paused
check_identity
check_absent
check_fresh
check_buttons
echo "RG05 OLD TRIAL ARTIFACTS UNCONSUMED; original generation-20 authorization NOT restored"
[[ -f /tmp/sgrg01.sh && ! -L /tmp/sgrg01.sh && "$(git hash-object /tmp/sgrg01.sh)" == 8d825e13eaa8e0f7481c182c47a7c336342b70ff ]] || fail "RG01 helper identity"
[[ -f /tmp/sgrg02.sh && ! -L /tmp/sgrg02.sh && "$(git hash-object /tmp/sgrg02.sh)" == dc583aec5a9a3a180ee959498ee14f4232804c81 ]] || fail "RG02 helper identity"
[[ -f /tmp/sgrg03.sh && ! -L /tmp/sgrg03.sh && "$(git hash-object /tmp/sgrg03.sh)" == 94ac26044275e90a27f34b272259a1c3cb59be61 ]] || fail "RG03 helper identity"
[[ -f /tmp/sgrg04.sh && ! -L /tmp/sgrg04.sh && "$(git hash-object /tmp/sgrg04.sh)" == dd4715a79cc6a10b4d1a9facc9b4288d5a818639 ]] || fail "RG04 helper identity"
prior="$HOME/sgrg04-preparation"
policy="$prior/StageGuard-a590c67bf254bd175d3f6dad979fe319e5266d5a/Sources/Policy.swift"
[[ -f "$policy" && ! -L "$policy" && "$(git hash-object "$policy")" == 9f5c57d025eb1df0e0b758546f9ee0b391ef66a5 ]] || fail "RG04 policy source"
[[ -f "$prior/tests.log" && ! -L "$prior/tests.log" ]] || fail "RG04 test evidence"
for label in "exact submitted path correlates" "inclusive coordinate tolerance on both axes" "duplicate intermediate coordinate cannot replace missing point" "swapped same-type drag points refused" "out-of-tolerance point refused" "touching same-type tolerance boxes refused even when exact" "missing submitted payload refused" "submitted type mismatch refused" "nonfinite receipt or submission coordinates refused" "invalid coordinate tolerance refused"; do
    grep -Fx "PASS: $label" "$prior/tests.log" || fail "RG04 spatial assertion $label"
done
scratch="$HOME/sgrg05-offline"
[[ ! -e "$scratch" && ! -L "$scratch" ]] || fail "preserve workspace"
mkdir -m 700 "$scratch"
/usr/bin/curl --fail --location --proto '=https' --proto-redir '=https' --silent --show-error --output "$scratch/main.swift" "https://raw.githubusercontent.com/BilinSun02/StageGuard/559a267ca8e246c196214e97fb425c50d00df440/Tests/DragNativePathOffline/main.swift" || fail "fixture transfer"
[[ "$(git hash-object "$scratch/main.swift")" == 121081038e3df058482168d58545c768023d16fb && "$(wc -c <"$scratch/main.swift" | tr -d ' ')" == 4970 ]] || fail "fixture source identity"
cp "$policy" "$scratch/Policy.swift"
[[ "$(git hash-object "$scratch/Policy.swift")" == 9f5c57d025eb1df0e0b758546f9ee0b391ef66a5 ]] || fail "copied policy source identity"
check_os
check_paused
if xcrun swiftc -swift-version 5 "$scratch/Policy.swift" "$scratch/main.swift" -o "$scratch/native-path-offline" >"$scratch/compile.log" 2>&1; then
    echo "RG05 COMPILE exit=0"
else
    rc=$?
    tail -n 30 "$scratch/compile.log"
    check_paused
    fail "compile exit=$rc"
fi
if "$scratch/native-path-offline" >"$scratch/offline.log" 2>&1; then
    cat "$scratch/offline.log"
else
    rc=$?
    tail -n 30 "$scratch/offline.log"
    check_paused
    fail "offline contrast exit=$rc"
fi
grep -Fxq "RG05 OFFLINE COMPLETE: native objects, simulated receipts, no event posting" "$scratch/offline.log" || fail "missing marker"
[[ "$(grep -c '^RG05 LOCAL index=' "$scratch/offline.log")" == 14 ]] || fail "native object count"
shasum -a 256 "$scratch/compile.log" "$scratch/offline.log" "$scratch/native-path-offline"
check_os
check_identity
check_absent
check_fresh
check_paused
echo "RG05 COMPLETE: nonposting native-object contrast; protected state unchanged"
