#!/bin/bash
# SG-RE-SKYLIGHT-GROUP-BOUNDARY-15: separate read-only authorization; never runs the candidate.
set -euo pipefail
fail() { echo "RE15 BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
check_os() {
    local version build
    version="$(/usr/sbin/sysctl -n kern.osproductversion)" || fail "guest product version unavailable"
    build="$(/usr/sbin/sysctl -n kern.osversion)" || fail "guest build unavailable"
    printf 'RE15 GUEST version=%s build=%s\n' "$version" "$build"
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
    awk '{printf "RE15 IDENTITY line=%d length=%d\n",NR,length($0);for(i=1;i<=length($0);i+=8)printf "RE15 RE12_IMAGE_SHA256_GROUP %d/8 %s\n",(i-1)/8+1,substr($0,i,8)}' "$work/identity"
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
echo "RE15 OLD TRIAL ARTIFACTS UNCONSUMED; original generation-20 authorization NOT restored"
target=/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager
check_target() {
    local path
    path="$(ps -ww -p 403 -o comm=)" || fail "WindowManager PID unavailable"
    [[ "$path" == "$target" && -f "$target" && -r "$target" ]] || fail "WindowManager identity/path changed"
    printf 'RE15 TARGET pid=403 path=%s\n' "$path"
}
check_target
[[ -f /tmp/sgre14r.sh && ! -L /tmp/sgre14r.sh && "$(git hash-object /tmp/sgre14r.sh)" == b5c9f8af2a5d4b86e0a6b79fe631b3fd00487a9c ]] || fail "RE14R helper identity"
[[ -f /tmp/sgre14.sh && ! -L /tmp/sgre14.sh && "$(git hash-object /tmp/sgre14.sh)" == 21f8ebd20d376885ad44183be2940b0505ce310c ]] || fail "RE14 helper identity"
[[ -f /tmp/sgre13.sh && ! -L /tmp/sgre13.sh && "$(git hash-object /tmp/sgre13.sh)" == a7c50dbb2bb55795ee72bcf8d5c62e4428cb31cb ]] || fail "RE13 helper identity"
[[ -f /tmp/sgre12.sh && ! -L /tmp/sgre12.sh && "$(git hash-object /tmp/sgre12.sh)" == bf6c3d3bbfd99bf2d9ba1cf95bad248a3130fd9c ]] || fail "RE12 helper identity"
[[ -f /tmp/sgre11.sh && ! -L /tmp/sgre11.sh && "$(git hash-object /tmp/sgre11.sh)" == 31430b7ea012054413c020e45efff5fe89d67e4a ]] || fail "RE11 helper identity"
[[ -f /tmp/sgre10.sh && ! -L /tmp/sgre10.sh && "$(git hash-object /tmp/sgre10.sh)" == d5150212294636ec932cba96566452501db315dc ]] || fail "RE10 helper identity"
[[ -f /tmp/sgre09.sh && ! -L /tmp/sgre09.sh && "$(git hash-object /tmp/sgre09.sh)" == 5df90147249059dceb43a8ee0991e1855c073423 ]] || fail "RE09 helper identity"
[[ -f /tmp/sgre08.sh && ! -L /tmp/sgre08.sh && "$(git hash-object /tmp/sgre08.sh)" == e07d8979039894f21f415d1cc51de4df9ffedebe ]] || fail "RE08 helper identity"
[[ -f /tmp/sgre07.sh && ! -L /tmp/sgre07.sh && "$(git hash-object /tmp/sgre07.sh)" == 958782a1e26576874750a903c323174ef75dd30e ]] || fail "RE07 helper identity"
[[ -f /tmp/sgre06r.sh && ! -L /tmp/sgre06r.sh && "$(git hash-object /tmp/sgre06r.sh)" == c77967637184dbe4b23c980a42571325cfaafc8d ]] || fail "RE06R helper identity"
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
printf 'RE15 PRIMARY MACH-O ARCHITECTURES %s\n' "$archs"
# Select the actual ARM-family slice, not uname -m. Require a unique choice.
arch="$(printf '%s\n' "$archs" | awk '{for(i=1;i<=NF;i++) if($i=="arm64e" || $i=="arm64") {n++; a=$i}} END {if(n==1) print a; else exit 2}')" || fail "primary ARM slice ambiguous or absent"
[[ "$arch" == arm64e ]] || fail "slice label conflicts with RE03 arm64 rejection; report inventory"
echo "RE15 PRIMARY SELECTED ARCH $arch"
# No guessed paths: only exact framework install names from the primary dependency list.
deps="$(printf '%s\n' "$identity" | awk '{for(i=1;i<=NF;i++) if($i ~ /^\/System\/Library\/(PrivateFrameworks|Frameworks)\/(WindowManagement|WindowManager)[.]framework\// && !seen[$i]++) print $i}')"
printf 'RE15 DISCOVERED FRAMEWORK INSTALL NAMES\n%s\n' "$deps"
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
    echo "RE15 PRIOR $name CONTENT MATCH"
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
echo "RE15 PRIOR RE04/RE05 EVIDENCE MATCH"
finish() {
    check_os
    check_target
    check_absent
    check_fresh
    check_paused
}
cache=/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e
check_cache() {
    [[ -f "$cache" && -r "$cache" ]] || fail "cache unavailable"
    [[ "$(stat -f '%d %i %z' "$cache")" == '16777230 10890 573440' ]] || fail "cache identity changed"
    [[ "$(LC_ALL=C head -c 16 "$cache")" == dyld_v1*arm64e* ]] || fail "cache magic changed"
}
check_cache
old="$HOME/sgre07-evidence"
[[ -d "$old" && ! -L "$old" && "$(stat -f '%Lp %Su' "$old")" == '700 personal' ]] || fail "RE07 workspace"
archive="$old/ipsw_3.1.758_macOS_arm64.tar.gz"
parser="$old/ipsw"
[[ -f "$archive" && ! -L "$archive" && -f "$parser" && ! -L "$parser" && -x "$parser" ]] || fail "RE07 parser files"
[[ "$(stat -f '%z' "$archive")" == 38739555 && "$(shasum -a 256 "$archive" | awk '{print $1}')" == 82e994644123e88eb1f036d3f34bd08156916c3cd56f420c469f40c662be7a3a ]] || fail "archive identity"
member="$(tar -tzf "$archive" | awk '$0=="ipsw" || $0=="./ipsw" {n++;m=$0} END{if(n==1)print m;else exit 2}')" || fail "archive member"
expected="$(tar -xOzf "$archive" "$member" | shasum -a 256 | awk '{print $1}')" || fail "archive member hash"
[[ "$expected" =~ ^[0-9a-f]{64}$ && "$(shasum -a 256 "$parser" | awk '{print $1}')" == "$expected" ]] || fail "parser identity"
echo "RE15 PARSER SHA256 $expected"
for label in version image stage snapshot; do
    f="$old/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE07 evidence $label"
    shasum -a 256 "$f"
done
grep -Fxq 'Version: 3.1.758, BuildCommit: b7c78d3da084aaab765a526bbda30dc6785eec20' "$old/version.log" || fail "prior version"
grep -Fiq '6ECD36F7-0A2E-3631-A57F-FD0152173454' "$old/image.log" || fail "prior image"
grep -Eq '@interface[[:space:]]+WMStage([[:space:]:{]|$)' "$old/stage.log" || fail "prior stage"
grep -Eq '@interface[[:space:]]+WMWindowAgentPropertySnapshot([[:space:]:{]|$)' "$old/snapshot.log" || fail "prior snapshot"
for term in inUserWindowSet windowIdentifier propertiesByMergingProperties; do
    grep -Fq "$term" "$old/snapshot.log" || fail "prior snapshot term $term"
done
echo "RE15 SAVED SNAPSHOT DECLARATION"
head -n 100 "$old/snapshot.log"
prior08="$HOME/sgre08-evidence"
[[ -d "$prior08" && ! -L "$prior08" && "$(stat -f '%Lp %Su' "$prior08")" == '700 personal' ]] || fail "RE08 workspace"
for label in classes image WMClientWindowManager _WMReplaceWindowSetWindowActionInfo; do
    f="$prior08/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE08 evidence $label"
    shasum -a 256 "$f"
done
grep -Fxq 'EXPORT_CLASS_PROTOCOL_LINES 32' "$prior08/classes.log" || fail "prior inventory count"
grep -Fiq '6ECD36F7-0A2E-3631-A57F-FD0152173454' "$prior08/image.log" || fail "prior image UUID"
for term in WMClientWindowManager applyAgentPropertySnapshots _cachedWindowIdentifierToWindowSnapshot; do
    grep -Fq "$term" "$prior08/WMClientWindowManager.log" || fail "prior client declaration $term"
done
for term in _WMReplaceWindowSetWindowActionInfo fromWindowIdentifier toWindowIdentifier; do
    grep -Fq "$term" "$prior08/_WMReplaceWindowSetWindowActionInfo.log" || fail "prior replacement declaration $term"
done
echo "RE15 SAVED CLIENT DECLARATION (historical RE08)"
head -n 120 "$prior08/WMClientWindowManager.log"
echo "RE15 SAVED REPLACEMENT DECLARATION (historical RE08)"
head -n 80 "$prior08/_WMReplaceWindowSetWindowActionInfo.log"
prior09="$HOME/sgre09-evidence"
[[ -d "$prior09" && ! -L "$prior09" && "$(stat -f '%Lp %Su' "$prior09")" == '700 personal' ]] || fail "RE09 workspace"
for label in primary-symbols primary-objc wm-symbols wmanager-symbols wm.identity wmanager.identity; do
    f="$prior09/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE09 evidence $label"
    shasum -a 256 "$f"
done
grep -Fxq 'COUNTS set=6 snapshot=2 group=4 connection=11 inputLines=23534' "$prior09/primary-objc.log" || fail "prior primary ObjC counts"
grep -Fxq 'COUNTS set=100 snapshot=45 group=0 connection=228 inputLines=1740' "$prior09/wm-symbols.log" || fail "prior WM counts"
grep -Fxq 'COUNTS set=3 snapshot=0 group=7 connection=608 inputLines=2787' "$prior09/wmanager-symbols.log" || fail "prior WindowManager counts"
grep -Fiq '6ECD36F7-0A2E-3631-A57F-FD0152173454' "$prior09/wm.identity.log" || fail "prior WM UUID"
grep -Fiq '4E771390-4C27-37D5-99B8-158B161846DD' "$prior09/wmanager.identity.log" || fail "prior WindowManager UUID"
# Recover source stream attribution rather than presume a reported name belongs
# to a particular image. Report exact lines from saved evidence.
echo "RE15 HISTORICAL MODEL LEADS"
found=0
for label in primary-symbols primary-objc wm-symbols wmanager-symbols; do
    echo "RE15 SOURCE $label"
    if grep -Ei 'StageManagerWindowSetModelComponent|windowSetRegistry|windowSetModelComponent|windowGroupComponent' "$prior09/$label.log"; then found=1; fi
done
[[ "$found" == 1 ]] || fail "model lead not retained in RE09 excerpts"
prior10="$HOME/sgre10-evidence"
[[ -d "$prior10" && ! -L "$prior10" && "$(stat -f '%Lp %Su' "$prior10")" == '700 personal' ]] || fail "RE10 workspace"
for label in primary-swift primary-objc; do
    f="$prior10/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE10 evidence $label"
    shasum -a 256 "$f"
done
grep -Fxq 'MODEL_CONTEXT hits=70 inputLines=27688' "$prior10/primary-swift.log" || fail "prior Swift counts"
grep -Fxq 'MODEL_CONTEXT hits=8 inputLines=23534' "$prior10/primary-objc.log" || fail "prior ObjC counts"
for term in StageManagerUserWindowSetRegistry StageManagerWindowSetModelComponent StageManagerWindowGroupComponent; do
    grep -Fq "$term" "$prior10/primary-swift.log" || fail "prior model reference $term"
done
echo "RE15 SAVED RE10 MODEL REFERENCE LINES (historical)"
grep -E 'StageManagerUserWindowSetRegistry|StageManagerWindowSetModelComponent|StageManagerWindowGroupComponent' "$prior10/primary-swift.log" | awk 'NR<=24{print}'
prior11="$HOME/sgre11-evidence"
[[ -d "$prior11" && ! -L "$prior11" && "$(stat -f '%Lp %Su' "$prior11")" == '700 personal' ]] || fail "RE11 workspace"
for label in models models.errors; do
    f="$prior11/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE11 evidence $label"
    if [[ "$label" == models ]]; then
        expected=2151a40ffc53c515ae0e31d38a722a07aa23fba09bdb05e4c73ed646a2f6b2f7
    else
        expected=01ba4719c80b6fe911b091a7c05124b64eeece964e09c058ef8f9805daca546b
    fi
    [[ "$(shasum -a 256 "$f" | awk '{print $1}')" == "$expected" ]] || fail "RE11 digest $label"
done
echo "RE15 PRIOR RE11 DIGESTS MATCH"
for term in windowIdentifierToWindowSetIdentifier windowSetIdentifierToWindowIdentifiers containerGroups inUserWindowSetWindowIDs; do
    grep -Fq "$term" "$prior11/models.log" || fail "prior membership field $term"
done
echo "RE15 HISTORICAL MEMBERSHIP FIELDS"
awk '/^[0-9]+: / && /windowIdentifierToWindowSetIdentifier|windowSetIdentifierToWindowIdentifiers|containerGroups|inUserWindowSetWindowIDs|userWindowSets|expectedKeyWindowID/ {if(++n<=24)print}' "$prior11/models.log"
prior12="$HOME/sgre12-evidence"
[[ -d "$prior12" && ! -L "$prior12" && "$(stat -f '%Lp %Su' "$prior12")" == '700 personal' ]] || fail "RE12 workspace"
for label in interfaces interfaces.errors types types.errors wm.identity wm.identity.errors; do
    f="$prior12/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE12 evidence $label"
    case "$label" in
        interfaces) expected=6d61355952c3a54b430223d7b958fd351dbbae21e01b5c3626ed355d9aa0b97d;;
        types) expected=06d26e775a04ddda5aebe7d5e336c3d5fb2c5f02a69b2f11ef2d5ee33d8b9ad2;;
        types.errors) expected=01ba4719c80b6fe911b091a7c05124b64eeece964e09c058ef8f9805daca546b;;
        interfaces.errors|wm.identity.errors) expected=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855;;
        wm.identity) expected=5dd8bbb9601235fe051e0ec2b49225a250b6d14862c705340e72f7354e48f71a;;
    esac
    actual="$(shasum -a 256 "$f" | awk '{print $1}')"
    [[ "$actual" =~ ^[0-9a-f]{64}$ ]] || fail "RE12 digest format $label"
    [[ "$actual" == "$expected" ]] || fail "RE12 digest $label"
    if [[ "$label" == wm.identity ]]; then
        grep -Fiq '6ECD36F7-0A2E-3631-A57F-FD0152173454' "$f" || fail "prior image UUID"
    fi
done
echo "RE15 RE12 ALL SIX EXACT DIGESTS MATCH"
grep -Fxq 'INTERFACE_COUNTS declarations=41 membership=69 connection=84 inputLines=1392' "$prior12/interfaces.log" || fail "prior interface counts"
for term in windowIdentifiers WindowIDTable cgWindowID processIdentifier; do
    grep -Fq "$term" "$prior12/types.log" || fail "prior identity term $term"
done
echo "RE15 SAVED INTERFACE LEADS"
grep -E 'retrieveStagesWithReply|applyAgentPropertySnapshots|updateStages:displayChangeSeed:|BSServiceConnection' "$prior12/interfaces.log" | awk 'NR<=20{print}' || true
prior13="$HOME/sgre13-evidence"
[[ -d "$prior13" && ! -L "$prior13" && "$(stat -f '%Lp %Su' "$prior13")" == '700 personal' ]] || fail "RE13 workspace"
for label in strings strings.errors persistence persistence.errors server-protocol server-protocol.errors wm.identity wm.identity.errors; do
    f="$prior13/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE13 evidence $label"
    shasum -a 256 "$f"
done
grep -Fxq 'STRING_COUNTS hits=72 inputLines=12606' "$prior13/strings.log" || fail "prior string counts"
grep -Fq 'retrieveStagesWithReply:' "$prior13/server-protocol.log" || fail "prior server selector"
grep -Fiq '6ECD36F7-0A2E-3631-A57F-FD0152173454' "$prior13/wm.identity.log" || fail "prior cache image UUID"
for term in WindowIDTable SkyLightPersistableSpaceStateStore; do
    grep -Fq "$term" "$prior13/persistence.log" "$prior13/strings.log" || fail "prior confirmed lead $term"
done
# A reported exploratory name is not an artifact identity or safety prerequisite.
# Record its presence or absence without asserting a concrete storage mechanism.
if grep -Fn 'PersistentFileStateStore' "$prior13/persistence.log" "$prior13/strings.log"; then
    echo "RE15 OPTIONAL FILE-STORE LEAD PRESENT IN SAVED EXCERPTS; semantics unproven"
else
    rc=$?
    [[ "$rc" == 1 ]] || fail "file-store lead inspection error"
    echo "RE15 OPTIONAL FILE-STORE LEAD NOT FOUND IN SAVED EXCERPTS; unconfirmed, not absence from binary"
fi
echo "RE15 SAVED STORAGE STRINGS (all 72 bounded hits)"
cat "$prior13/strings.log"
echo "RE15 SAVED SERVER PROTOCOL"
head -n 80 "$prior13/server-protocol.log"
prior14="$HOME/sgre14r-evidence"
[[ -d "$prior14" && ! -L "$prior14" && "$(stat -f '%Lp %Su' "$prior14")" == '700 personal' ]] || fail "RE14R workspace"
for label in method method.errors storage-symbols storage-symbols.errors; do
    f="$prior14/$label.log"
    [[ -f "$f" && ! -L "$f" && "$(stat -f '%Lp %Su' "$f")" == '600 personal' ]] || fail "RE14R evidence $label"
    case "$label" in
        method) expected=3c3248b611d4fe32819ee8e819acbc3352d333cb85be342970a77fb90de49ebb;;
        storage-symbols) expected=2d520ef54a16dc4f2a66ada3c63b02e1e3cfb57b4a5df7fe9b4d88c9dab480b8;;
        *.errors) expected=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855;;
    esac
    [[ "$(shasum -a 256 "$f" | awk '{print $1}')" == "$expected" ]] || fail "RE14R digest $label"
done
echo "RE15 PRIOR RE14R FOUR EXACT DIGESTS MATCH"
scratch="$HOME/sgre15-evidence"
[[ ! -e "$scratch" && ! -L "$scratch" ]] || fail "preserve workspace"
mkdir -m 700 "$scratch"
mkdir -m 700 "$scratch/home" "$scratch/tmp"
sky=/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
run_parser() (
    cd "$scratch"
    ulimit -f 4096
    env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$scratch/home" \
        XDG_CONFIG_HOME="$scratch/home" TMPDIR="$scratch/tmp/" LANG=C LC_ALL=C \
        "$parser" "$@" </dev/null
)
# Obtain native image UUID, independently match the cache load-command UUID.
# No SkyLight functions invoked, only dyld_info and the existing parser.
"$dyld" -uuid "$sky" >"$scratch/sky.native-identity.log" 2>"$scratch/sky.native-identity.errors.log" || { finish; fail "SkyLight native UUID"; }
cat "$scratch/sky.native-identity.log"
uuid="$(awk '{for(i=1;i<=NF;i++){s=$i;gsub(/[^0-9A-Fa-f-]/,"",s);if(length(s)==36 && s ~ /^[0-9A-Fa-f-]+$/ && substr(s,9,1)=="-" && substr(s,14,1)=="-" && substr(s,19,1)=="-" && substr(s,24,1)=="-" && !seen[s]++)print s}}' "$scratch/sky.native-identity.log")"
[[ "$(printf '%s\n' "$uuid" | awk 'NF{n++}END{print n+0}')" == 1 ]] || fail "unique SkyLight native UUID not established"
run_parser dyld macho "$cache" "$sky" --loads --no-color >"$scratch/sky.cache-identity.log" 2>"$scratch/sky.cache-identity.errors.log" || { finish; fail "SkyLight cache identity"; }
grep -Fi "$uuid" "$scratch/sky.cache-identity.log" || fail "SkyLight UUID mismatch"
echo "RE15 SKYLIGHT UUID MATCH $uuid"
# Prioritize group nouns, exclude WindowSet<Property> verbs. Keep separate
# exact Stage Manager names and potential getters; no guessed prototypes.
group_filter() {
    awk '
    {
        l=tolower($0)
        if(l ~ /stagemanager|stage.manager|userwindowset|persistablespacestate|windowgroup|window.group|containergroup|windowassociation|window.association/){
            g++;if(g<=90) print "GROUP " substr($0,1,1200)
        }
        if(l ~ /[ _](sls|cgs)(copy|get|query|enumerate|list)[[:alnum:]_]*(group|set|stage|association|persist|spacestate)/){
            r++;if(r<=60) print "READ_NAME " substr($0,1,1200)
        }
        if(l ~ /[ _](sls|cgs)windowsetshadowproperties/){x++}
    }
    END{printf "COUNTS group=%d readName=%d shadowFalsePositive=%d inputLines=%d\n",g+0,r+0,x+0,NR}'
}
testout="$(printf '%s\n' '_SLSCopyWindowGroup' '_CGSWindowSetShadowProperties' '_SLSCopySpacesForWindows' 'StageManagerUserWindowSet' | group_filter)" || fail "group filter selftest"
printf '%s\n' "$testout" | grep -Fxq 'COUNTS group=2 readName=1 shadowFalsePositive=1 inputLines=4' || fail "group filter count"
echo "RE15 GROUP FILTER SELFTEST PASS"
finish
check_cache
failed=0
survey() {
    local label="$1" rc
    shift
    if "$@" 2>"$scratch/$label.errors.log" | group_filter >"$scratch/$label.log"; then
        echo "RE15 $label exit=0"
        awk '/^GROUP /{if(++g<=20)print;next} /^READ_NAME /{if(++r<=25)print;next} /^COUNTS /{print}' "$scratch/$label.log"
    else
        rc=$?
        echo "RE15 $label FAILED exit=$rc; partial counts invalid"
        head -n 15 "$scratch/$label.errors.log"
        failed=$((failed+1))
    fi
    shasum -a 256 "$scratch/$label.log" "$scratch/$label.errors.log"
}
survey sky-exports "$dyld" -exports "$sky"
survey primary-imports "$dyld" -imports "$target"
# Only metadata search of two already identified client frameworks, no calls.
# Record actual selector occurrences without assuming otool method-record syntax.
selector_filter() {
    awk '
    {
        ring[NR%9]=$0
        if($0 ~ /retrieveStagesWithReply:|updateStages:displayChangeSeed:|applyAgentPropertySnapshots:/){
            hits++
            if(hits<=12){
                lo=NR-8;if(lo<1)lo=1
                for(i=lo;i<NR;i++)if(i>last){print i ": " substr(ring[i%9],1,1200);last=i}
                until=NR+12
            }
        }
        if(NR<=until && NR>last){print NR ": " substr($0,1,1200);last=NR}
    }
    END{printf "SELECTOR_CONTEXT hits=%d inputLines=%d\n",hits+0,NR}'
}
for image in "$wm" "$wmanager"; do
    if [[ "$image" == "$wm" ]]; then label=wm; expectedUUID=6ECD36F7-0A2E-3631-A57F-FD0152173454
    else label=wmanager; expectedUUID=4E771390-4C27-37D5-99B8-158B161846DD; fi
    run_parser dyld macho "$cache" "$image" --loads --no-color >"$scratch/$label.identity.log" 2>"$scratch/$label.identity.errors.log" || { finish; fail "cache image $label"; }
    grep -Fi "$expectedUUID" "$scratch/$label.identity.log" || fail "cache image UUID $label"
    if run_parser dyld macho "$cache" "$image" --symbols --demangle --no-color 2>"$scratch/$label.selectors.errors.log" | selector_filter >"$scratch/$label.selectors.log"; then
        echo "RE15 $label SELECTORS exit=0"
        grep -E 'retrieveStagesWithReply:|updateStages:displayChangeSeed:|applyAgentPropertySnapshots:|^SELECTOR_CONTEXT' "$scratch/$label.selectors.log" | awk 'NR<=20{print}'
    else
        rc=$?
        echo "RE15 $label SELECTORS FAILED exit=$rc"
        head -n 12 "$scratch/$label.selectors.errors.log"
        failed=$((failed+1))
    fi
done
for f in "$scratch"/*.log; do shasum -a 256 "$f"; done
check_cache
finish
[[ "$failed" == 0 ]] || fail "static survey failures=$failed"
echo "RE15 COMPLETE: SkyLight grouping export and selector attribution leads; no live calls"
