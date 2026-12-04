#!/bin/bash
# SG-RECEIPT-GATE-07: isolated source preparation/test/build only; never launches or installs app.
set -euo pipefail
fail() { echo "RG07 BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
check_os() {
    local version build
    version="$(/usr/sbin/sysctl -n kern.osproductversion)" || fail "guest product version unavailable"
    build="$(/usr/sbin/sysctl -n kern.osversion)" || fail "guest build unavailable"
    printf 'RG07 GUEST version=%s build=%s\n' "$version" "$build"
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
    awk '{printf "RG07 IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "RG07 IDENTITY_GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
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
echo "RG07 OLD TRIAL ARTIFACTS UNCONSUMED; original generation-20 authorization NOT restored"
[[ -f /tmp/sgrg01.sh && ! -L /tmp/sgrg01.sh && "$(git hash-object /tmp/sgrg01.sh)" == 8d825e13eaa8e0f7481c182c47a7c336342b70ff ]] || fail "RG01 helper identity"
[[ -f /tmp/sgrg02.sh && ! -L /tmp/sgrg02.sh && "$(git hash-object /tmp/sgrg02.sh)" == dc583aec5a9a3a180ee959498ee14f4232804c81 ]] || fail "RG02 helper identity"
[[ -f /tmp/sgrg03.sh && ! -L /tmp/sgrg03.sh && "$(git hash-object /tmp/sgrg03.sh)" == 94ac26044275e90a27f34b272259a1c3cb59be61 ]] || fail "RG03 helper identity"
[[ -f /tmp/sgrg04.sh && ! -L /tmp/sgrg04.sh && "$(git hash-object /tmp/sgrg04.sh)" == dd4715a79cc6a10b4d1a9facc9b4288d5a818639 ]] || fail "RG04 helper identity"
[[ -f /tmp/sgrg05.sh && ! -L /tmp/sgrg05.sh && "$(git hash-object /tmp/sgrg05.sh)" == eeb6100ee7fef1d58a870f3535e5c9f8d1a1900c ]] || fail "RG05 helper identity"
[[ -f "$HOME/sgrg05-offline/offline.log" && ! -L "$HOME/sgrg05-offline/offline.log" ]] || fail "RG05 evidence absent"
grep -Fxq 'RG05 OFFLINE COMPLETE: native objects, simulated receipts, no event posting' "$HOME/sgrg05-offline/offline.log" || fail "RG05 marker absent"
[[ -f /tmp/sgrg06.sh && ! -L /tmp/sgrg06.sh && "$(git hash-object /tmp/sgrg06.sh)" == 0a3834b110e8efce0ae30687ae504e3ad224deb7 ]] || fail "RG06 helper identity"
scratch="$HOME/sgrg07-preparation"
[[ ! -e "$scratch" && ! -L "$scratch" ]] || fail "preserve existing preparation"
mkdir -m 700 "$scratch"
revision=495575bf5a1fd2de0b79d4ba8467a434a8e454a7
source="$scratch/StageGuard-$revision"
mkdir -m 700 "$source"
# Fetch only inputs used by the exact pinned build and tests, not a full repo.
# Every file is verified against its Git blob before any source is executed.
fetch_source() {
    local path="$1" expected="$2" actual
    mkdir -p "$source/$(dirname "$path")"
    /usr/bin/curl --fail --location --proto '=https' --proto-redir '=https' --silent --show-error --output "$source/$path" "https://raw.githubusercontent.com/BilinSun02/StageGuard/$revision/$path" || fail "source transfer $path"
    actual="$(git hash-object "$source/$path")"
    [[ "$actual" == "$expected" ]] || fail "source blob $path"
    printf 'RG07 SOURCE MATCH %s %s\n' "$actual" "$path"
}
fetch_source Sources/Policy.swift effc920dee8196caefcc2877b61856aafe628891
fetch_source Sources/RecoverySessionPolicy.swift 052ba7dc57f3378e91e9a77e0f21cfaff38bffa2
fetch_source Sources/RecoveryApprovalProvider.swift bcd0a17b257ae899076afa77f4604d86ecde3fb6
fetch_source Sources/MacStage.swift f3d639800de9611fd9ecea3fc9242e9a2780f461
fetch_source Sources/main.swift 4c2a07226bb4ee9fb9d2668d7418eea1d2c561d4
fetch_source Sources/ContinuousDragObservationPolicy.swift 3342ac2fb0dff21939a7f39a903cbedf7a515d77
fetch_source Tools/ContinuousDragRegistration.swift d9b81a35d08618521b12b56820322befb31e1ba7
fetch_source Tests/main.swift 20c0f5dccb3bdd4110bc84ba5a38d6dfe2bdff37
fetch_source Tests/RecoverySessionPolicy/main.swift 746071b5659928f965a073cb9f6222d4c90f5254
fetch_source Tests/ContinuousDragObservationPolicy/main.swift 474e13c2cb82e1469978fabf0ca4090c39109fab
fetch_source Tests/ContinuousDragRegistration/main.swift a2d4e30658f05fd0fb589638083e822dd6e4402b
fetch_source Info.plist 3a3240ad776e1a115a40cf5d513d817ff99407d4
fetch_source test.sh b91645da2f4432a82ad2096dff10cdd8857539dc
fetch_source build.sh 4bfcb1fde18bea6260bde8a99d448f8be2ddd768
fetch_source Tests/DragNativePathOffline/main.swift 3e572f3f1801581ca0b6ba2e84fdc9a876750ebb
echo "RG07 ALL 15 SOURCE INPUTS MATCH"
check_os
check_paused
check_absent
check_fresh
if (cd "$source" && bash test.sh) >"$scratch/tests.log" 2>&1; then
    echo "RG07 TEST exit=0"
    tail -n 25 "$scratch/tests.log"
else
    rc=$?
    tail -n 50 "$scratch/tests.log"
    check_paused
    check_absent
    check_fresh
    fail "test exit=$rc; preserve evidence"
fi
if [[ "$(grep -c '^PASS: RG07 ' "$scratch/tests.log")" == 8 ]]; then
    grep '^PASS: RG07 ' "$scratch/tests.log"
else
    check_paused
    fail "expected eight RG07 assertions"
fi
if xcrun swiftc -swift-version 5 "$source/Sources/Policy.swift" "$source/Tests/DragNativePathOffline/main.swift" -o "$scratch/native-path-offline" >"$scratch/offline-compile.log" 2>&1; then
    echo "RG07 OFFLINE COMPILE exit=0"
else
    rc=$?
    tail -n 30 "$scratch/offline-compile.log"
    check_paused
    fail "offline compile exit=$rc"
fi
if "$scratch/native-path-offline" >"$scratch/offline.log" 2>&1; then
    grep -Fx 'RG05 PASS: RG06 native prepared path admissible' "$scratch/offline.log" || fail "native path assertion"
    grep -Fx 'RG05 PASS: RG06 native prepared flags and click state' "$scratch/offline.log" || fail "native flags assertion"
    grep -Fx 'RG05 OFFLINE COMPLETE: native objects, simulated receipts, no event posting' "$scratch/offline.log" || fail "offline marker"
    echo "RG07 OFFLINE exit=0"
else
    rc=$?
    tail -n 30 "$scratch/offline.log"
    check_paused
    fail "offline contrast exit=$rc"
fi
if (cd "$source" && STAGEGUARD_SIGN_IDENTITY=- bash build.sh) >"$scratch/build.log" 2>&1; then
    echo "RG07 BUILD exit=0"
    tail -n 25 "$scratch/build.log"
else
    rc=$?
    tail -n 50 "$scratch/build.log"
    check_paused
    check_absent
    check_fresh
    fail "build exit=$rc; preserve evidence"
fi
candidate="$source/build/StageGuard.app"
[[ -f "$candidate/Contents/MacOS/StageGuard" && ! -L "$candidate" ]] || fail "built candidate absent"
codesign --verify --strict --verbose=2 "$candidate" || fail "built signature"
sig="$(codesign -dv --verbose=4 "$candidate" 2>&1)"
printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "expected isolated ad-hoc signature"
printf '%s\n' "$sig" | grep -E '^(Identifier|CDHash|Signature)='
grep -Fq "Build provenance: revision=$revision source=archiveDirectory" "$scratch/build.log" || fail "build provenance"
shasum -a 256 "$candidate/Contents/MacOS/StageGuard" "$scratch/tests.log" "$scratch/build.log" "$scratch/offline-compile.log" "$scratch/offline.log" "$scratch/native-path-offline"
check_os
check_identity
check_absent
check_fresh
check_paused
echo "RG07 COMPLETE: exact source tests and isolated build; app not launched or installed"
