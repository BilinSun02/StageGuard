#!/bin/bash
# SG-RE-WINDOWMANAGER-METADATA-03R: separate read-only authorization; never runs the candidate.
set -euo pipefail
fail() { echo "RE03R BLOCKED: $*"; exit 2; }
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
    awk '{printf "RE03R IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "RE03R GROUP %d %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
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
echo "RE03R OLD TRIAL ARTIFACTS UNCONSUMED; original generation-20 authorization NOT restored"
target=/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager
check_target() {
    local path
    path="$(ps -ww -p 403 -o comm=)" || fail "WindowManager PID unavailable"
    [[ "$path" == "$target" && -f "$target" && -r "$target" ]] || fail "WindowManager identity/path changed"
    printf 'RE03R TARGET pid=403 path=%s\n' "$path"
}
check_target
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
printf 'RE03R PRIMARY MACH-O ARCHITECTURES %s\n' "$archs"
# Select the actual ARM-family slice, not uname -m. Require a unique choice.
arch="$(printf '%s\n' "$archs" | awk '{for(i=1;i<=NF;i++) if($i=="arm64e" || $i=="arm64") {n++; a=$i}} END {if(n==1) print a; else exit 2}')" || fail "primary ARM slice ambiguous or absent"
[[ "$arch" == arm64e ]] || fail "slice label conflicts with RE03 arm64 rejection; report inventory"
echo "RE03R PRIMARY SELECTED ARCH $arch"
# No guessed paths: only exact framework install names from the primary dependency list.
deps="$(printf '%s\n' "$identity" | awk '{for(i=1;i<=NF;i++) if($i ~ /^\/System\/Library\/(PrivateFrameworks|Frameworks)\/(WindowManagement|WindowManager)[.]framework\// && !seen[$i]++) print $i}')"
printf 'RE03R DISCOVERED FRAMEWORK INSTALL NAMES\n%s\n' "$deps"
wm=/System/Library/PrivateFrameworks/WindowManagement.framework/Versions/A/WindowManagement
wmanager=/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager
[[ "$(printf '%s\n' "$deps" | awk 'NF{n++}END{print n+0}')" == 2 ]] || fail "framework dependency count changed"
printf '%s\n' "$deps" | grep -Fxq "$wm" || fail "WindowManagement dependency changed"
printf '%s\n' "$deps" | grep -Fxq "$wmanager" || fail "WindowManager dependency changed"
filter() {
    local limit="$1"
    awk -v cap="$limit" '
      NR<=8 { print "FORMAT " substr($0,1,500) }
      tolower($0) ~ /stagemanager|stage.?group|window.?group|group.?window|group.?member|member.?window|membership|stage.?window|window.?stage|active.?stage|stage.?id|stage.?identifier|stage.?scene|group.?identifier|group.?id|stage.?model|stage.?controller|stage.?state|stage.?set|stage.?collection/ {
        n++; if(n<=cap) print "MATCH " substr($0,1,500)
      }
      END { printed=n+0; if (printed > cap) printed=cap; printf "MATCH_COUNT %d PRINTED %d\n", n+0, printed }
    '
}
# Exercise the actual guest awk filter on controlled input before native metadata.
filtertest="$(printf '%s\n' StageGroup ordinary WindowGroup | filter 1)" || fail "portable filter self-test execution"
printf '%s\n' "$filtertest" | grep -Fxq 'MATCH_COUNT 2 PRINTED 1' || fail "portable filter self-test counts"
[[ "$(printf '%s\n' "$filtertest" | grep -c '^MATCH ')" == 1 ]] || fail "portable filter self-test cap"
echo "RE03R FILTER SELFTEST PASS"
failed=0
echo "RE03R PRIMARY $arch NM DEMANGLED BEGIN"
if "$nmtool" -arch "$arch" -m "$target" | "$demangle" | filter 60; then
    echo "RE03R PRIMARY $arch NM DEMANGLED exit=0"
else
    echo "RE03R PRIMARY $arch NM DEMANGLED unavailable or failed; discard partial counts"
    failed=$((failed + 1))
fi
echo "RE03R PRIMARY $arch OBJC METADATA BEGIN"
if "$otool" -arch "$arch" -ov "$target" | filter 60; then
    echo "RE03R PRIMARY $arch OBJC METADATA exit=0"
else
    echo "RE03R PRIMARY $arch OBJC METADATA unavailable or failed; discard partial counts"
    failed=$((failed + 1))
fi
while IFS= read -r image; do
    [[ -n "$image" ]] || continue
    echo "RE03R FRAMEWORK IMAGE $image"
    if [[ "$image" == "$wm" ]]; then
        expected=6ECD36F7-0A2E-3631-A57F-FD0152173454
    elif [[ "$image" == "$wmanager" ]]; then
        expected=4E771390-4C27-37D5-99B8-158B161846DD
    else
        fail "unexpected framework image"
    fi
    fwidentity="$("$dyld" -uuid -linked_dylibs "$image")" || fail "framework identity unavailable"
    printf '%s\n' "$fwidentity" | grep -Fi "$expected" || fail "framework UUID changed"
    printf '%s\n' "$fwidentity" | awk 'NR<=35{print}END{print "IDENTITY_LINES " NR}'
    echo "RE03R FRAMEWORK IDENTITY MATCH; symbol slice attribution follows tool output"
    if "$dyld" -exports -imports "$image" | "$demangle" | filter 60; then
        echo "RE03R FRAMEWORK SYMBOLS exit=0"
    else
        echo "RE03R FRAMEWORK SYMBOLS unavailable or failed; discard partial counts"
        failed=$((failed + 1))
    fi
done <<< "$deps"
check_target
check_absent
check_fresh
check_paused
[[ "$failed" == 0 ]] || fail "metadata pipelines failed=$failed; partial evidence only"
echo "RE03R COMPLETE: bounded static metadata only; no candidate execution or authorization change"
