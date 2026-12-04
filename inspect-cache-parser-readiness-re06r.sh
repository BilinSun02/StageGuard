#!/bin/bash
# SG-RE-CACHE-PARSER-READINESS-06R: separate read-only authorization; never runs the candidate.
set -euo pipefail
fail() { echo "RE06R BLOCKED: $*"; exit 2; }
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
    awk '{printf "RE06R IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "RE06R GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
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
echo "RE06R OLD TRIAL ARTIFACTS UNCONSUMED; original generation-20 authorization NOT restored"
target=/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager
check_target() {
    local path
    path="$(ps -ww -p 403 -o comm=)" || fail "WindowManager PID unavailable"
    [[ "$path" == "$target" && -f "$target" && -r "$target" ]] || fail "WindowManager identity/path changed"
    printf 'RE06R TARGET pid=403 path=%s\n' "$path"
}
check_target
[[ -f /tmp/sgre05.sh && ! -L /tmp/sgre05.sh && "$(git hash-object /tmp/sgre05.sh)" == 5945d4511b9d04385ded3b8d5ddab656c637116c ]] || fail "RE05 helper identity"
[[ -f /tmp/sgre04.sh && ! -L /tmp/sgre04.sh && "$(git hash-object /tmp/sgre04.sh)" == 377ab87a77a7fd54713de0b887a241071ed711d1 ]] || fail "RE04 helper identity"
[[ -f /tmp/sgre03r.sh && ! -L /tmp/sgre03r.sh && "$(git hash-object /tmp/sgre03r.sh)" == 55a990ccb270d2b88e5b21c6c9f947f8adb3099f ]] || fail "RE03R helper identity"
[[ -f /tmp/sgre03.sh && ! -L /tmp/sgre03.sh && "$(git hash-object /tmp/sgre03.sh)" == c833b5afdfca7189d5090cb588aa7f5aa2ca8483 ]] || fail "original RE03 helper identity"
[[ -f /tmp/sgre02.sh && ! -L /tmp/sgre02.sh && "$(git hash-object /tmp/sgre02.sh)" == ad5a918de5f48909c945051b8ba396b9e4255766 ]] || fail "RE02 helper identity"
dyld="$(xcrun --find dyld_info)"
nmtool="$(xcrun --find nm)"
otool="$(xcrun --find otool)"
demangle="$(xcrun --find swift-demangle)"
lipo="$(xcrun --find lipo)" || fail "lipo unavailable; report, do not guess slice"
for tool in "$dyld" "$nmtool" "$otool" "$demangle" "$lipo"; do
    [[ -x "$tool" && "$tool" == /Library/Developer/CommandLineTools/usr/bin/* ]] || fail "tool provenance changed"
done
identity="$("$dyld" -uuid -linked_dylibs "$target")" || fail "primary identity"
printf '%s\n' "$identity" | grep -Fi '681EB9BC-8AC8-3638-B633-0F2DF68449F5' || fail "primary native UUID absent"
printf '%s\n' "$identity" | grep -Fi '77B419C0-5AF3-331B-AFB3-EF123E6E0551' || fail "primary x86_64 UUID absent"
archs="$("$lipo" -archs "$target")" || fail "primary architecture inventory"
printf 'RE06R PRIMARY MACH-O ARCHITECTURES %s\n' "$archs"
# Select the actual ARM-family slice, not uname -m. Require a unique choice.
arch="$(printf '%s\n' "$archs" | awk '{for(i=1;i<=NF;i++) if($i=="arm64e" || $i=="arm64") {n++; a=$i}} END {if(n==1) print a; else exit 2}')" || fail "primary ARM slice ambiguous or absent"
[[ "$arch" == arm64e ]] || fail "slice label conflicts with RE03 arm64 rejection; report inventory"
echo "RE06R PRIMARY SELECTED ARCH $arch"
# No guessed paths: only exact framework install names from the primary dependency list.
deps="$(printf '%s\n' "$identity" | awk '{for(i=1;i<=NF;i++) if($i ~ /^\/System\/Library\/(PrivateFrameworks|Frameworks)\/(WindowManagement|WindowManager)[.]framework\// && !seen[$i]++) print $i}')"
printf 'RE06R DISCOVERED FRAMEWORK INSTALL NAMES\n%s\n' "$deps"
wm=/System/Library/PrivateFrameworks/WindowManagement.framework/Versions/A/WindowManagement
wmanager=/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager
[[ "$(printf '%s\n' "$deps" | awk 'NF{n++}END{print n+0}')" == 2 ]] || fail "framework dependency count changed"
printf '%s\n' "$deps" | grep -Fxq "$wm" || fail "WindowManagement dependency changed"
printf '%s\n' "$deps" | grep -Fxq "$wmanager" || fail "WindowManager dependency changed"
prior="$HOME/sgre04-evidence"
[[ -d "$prior" && ! -L "$prior" && "$(stat -f '%Lp %Su' "$prior")" == '700 personal' ]] || fail "prior evidence directory"
for name in primary-nm wm-exports wm-imports wmanager-exports wmanager-imports; do
    f="$prior/$name.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "prior evidence file $name"
    case "$name" in
        primary-nm) expected=31108633a405249c855cadffaa5f0b85912228fae012bb8de41a2f62ee444d06; counts='COUNTS stage=1 snapshot=1 group=15 inputLines=2594';;
        wm-exports) expected=01a8a23c8d7c29fe2766372cbf369776edea01213e68477c3d45e525d9c93a4b; counts='COUNTS stage=2 snapshot=2 group=0 inputLines=71';;
        wm-imports) expected=8c5eedd1bff5d362af3cf3c44c5b92cccb232c573bb765a61db5c04260165521; counts='COUNTS stage=0 snapshot=0 group=0 inputLines=145';;
        wmanager-exports) expected=edb1752bc86d28ac0de11ecd276cd521966242a6490d7035ab022f09d1f876df; counts='COUNTS stage=0 snapshot=0 group=45 inputLines=2551';;
        wmanager-imports) expected=7e1b4e6482de60a57d2b39533cbc5c7625444455cd8d3b0fa9c58778a34e8d7d; counts='COUNTS stage=0 snapshot=0 group=0 inputLines=146';;
    esac
    grep -Fxq "$counts" "$f" || fail "prior counts $name"
    actual="$(shasum -a 256 "$f" | awk '{print $1}')"
    [[ "$actual" =~ ^[0-9a-f]{64}$ ]] || fail "digest format $name"
    [[ "$actual" == "$expected" ]] || fail "prior digest $name"
    echo "RE06R PRIOR $name CONTENT MATCH"
done
for image in "$wm" "$wmanager"; do
    if [[ "$image" == "$wm" ]]; then
        expected=6ECD36F7-0A2E-3631-A57F-FD0152173454
    else
        expected=4E771390-4C27-37D5-99B8-158B161846DD
    fi
    fwidentity="$("$dyld" -uuid -linked_dylibs "$image")" || fail "framework identity unavailable"
    printf '%s\n' "$fwidentity" | grep -Fi "$expected" || fail "framework UUID changed"
done
prior05="$HOME/sgre05-evidence"
[[ -d "$prior05" && ! -L "$prior05" && "$(stat -f '%Lp %Su' "$prior05")" == '700 personal' ]] || fail "RE05 evidence directory"
for name in otool.log otool.errors.log; do
    f="$prior05/$name"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE05 evidence file $name"
    if [[ "$name" == otool.log ]]; then
        expected=ebd8042bb46740aa228637897ecd97c7e3cc7d01530665341cfd0044354a010d
    else
        expected=2bb094816182ae2934195d3a1d2880530a269899a2890865ab35406dda1aea2f
    fi
    [[ "$(shasum -a 256 "$f" | awk '{print $1}')" == "$expected" ]] || fail "RE05 digest $name"
done
echo "RE06R PRIOR RE04/RE05 EVIDENCE MATCH"
finish() {
    check_target
    check_absent
    check_fresh
    check_paused
}
# Inspect only a short set of conventional OS-cache paths. Require a unique file
# (aliases to the same inode are OK). Do not search user data or copy a cache.
cache=
for p in /System/Library/dyld/dyld_shared_cache_arm64e \
    /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
    /System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e; do
    if [[ -f "$p" && -r "$p" ]]; then
        printf 'RE06R CACHE CANDIDATE %s\n' "$p"
        stat -f 'device=%d inode=%i size=%z' "$p"
        if [[ -z "$cache" ]]; then cache="$p"
        elif [[ ! "$cache" -ef "$p" ]]; then
            finish
            fail "multiple distinct cache candidates; report, no parsing"
        fi
    fi
done
if [[ -z "$cache" ]]; then
    finish
    fail "no readable cache at bounded conventional paths"
fi
magic="$(LC_ALL=C head -c 16 "$cache")"
printf 'RE06R CACHE MAGIC %s\n' "$magic"
[[ "$magic" == dyld_v1*arm64e* ]] || fail "unexpected cache magic"
echo "RE06R CACHE PATH $cache"
# Do not install a new tool, request privileges, or execute an unverified download.
ipsw="$(command -v ipsw || true)"
if [[ -z "$ipsw" ]]; then
    echo "RE06R IPSW NOT FOUND ON PATH; no installation"
    finish
    echo "RE06R PREFLIGHT RETURNED: cache located; parser absent; no metadata claim"
    exit 0
fi
[[ "$ipsw" == /* && -f "$ipsw" && -x "$ipsw" ]] || fail "ipsw is not a regular executable path"
printf 'RE06R IPSW PATH %s\n' "$ipsw"
ls -ld "$ipsw"
shasum -a 256 "$ipsw"
# Version/provenance only. A new parser executable is not yet pinned by the coordinator.
echo "RE06R IPSW FOUND: report identity; do not run this unpinned executable"
finish
echo "RE06R PREFLIGHT RETURNED: cache located; parser identity pending approval; no metadata claim"
