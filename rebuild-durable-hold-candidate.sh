#!/bin/bash
# SG-HOLD-REBUILD-01: recreate exact source revision in durable guest home.
# No installation replacement, launch, quit, or TCC change.
set -euo pipefail
base=/Users/personal/sg15-testbench
ready="$base/readiness"
inv="$ready/inventory"
tb="$base/StageGuardTestbench.app"
tbrev=e2366053c93069cd468a33a59cb2936e0100098a
tbhash=4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b
tbsource=43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd
rev=b475c2fd3546af8767bc45fe727908796b0caa0b
expectedsource=cb431525236d1762979a9bbd1f641d296a164b12121a00c56d8b6bf19d218848
historicalhash=524d1e205685b7d8b5f43b94a711c86f4a849137be3f5c989439f61c663fbdf1
leaf=3c517723307f1994bfdd33dc5391bd47e4cb6b9c
work=/Users/personal/sghold01r
root="$work/StageGuard-$rev"
app="$root/build/StageGuard.app"
fail() { echo "HOLD REBUILD BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing $2"; }
check_live() {
    local data status entry role
    [[ -f "$ready/ready" && "$(cat "$ready/pid")" == 6773 ]] || fail "readiness PID or marker changed"
    [[ "$(digest "$tb/Contents/MacOS/StageGuard")" == "$tbhash" && "$(digest "$base/source-manifest")" == "$tbsource" ]] || fail "durable testbench integrity mismatch"
    codesign --verify --strict -R "=identifier \"local.stageguard.autonomoustestbench\" and certificate leaf = H\"$leaf\"" "$tb"
    for role in original probe witness; do [[ "$("$inv" "$role")" == 0 ]] || fail "nonzero $role"; done
    data="$("$inv" testbench)"
    printf '%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 6773 && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$tb" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$tb/Contents/MacOS/StageGuard" ]] || fail "live identity changed"
    status="$("$tb/Contents/MacOS/StageGuard" --control status)" || fail "status unavailable"
    printf '%s\n' "$status"
    for item in result=ok command=status pid=6773 revision="$tbrev" mode=paused timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$status" "$item"; done
    entry="$(cat "$ready/ax-repair/manual.permissions")"
    for item in pid=6773 buildRevision="$tbrev" buildSourceSHA256="$tbsource" axTrusted=true postEvent=true listenEvent=true; do field "$entry" "$item"; done
}
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal && -x "$inv" ]] || fail "unexpected guest or missing inventory"
sw_vers
check_live
[[ ! -e "$work" && ! -L "$work" ]] || fail "durable destination exists; preserve evidence"
mkdir -m 700 "$work"
mkdir -p "$root/Sources" "$root/Tests"
cd "$root"
while read -r expected path; do
    curl --fail --location --proto-default https --output "$path" "raw.githubusercontent.com/bilinsun02/stageguard/$rev/$path"
    [[ "$(git hash-object "$path")" == "$expected" ]] || fail "source blob mismatch $path"
    echo "SOURCE PASS $path"
done <<'BLOBS'
abd72ebb4dd8d106229ced1864cf68afc6697468 Sources/Policy.swift
183ca7ed775389f6ecc7e11763fc1386f40bff20 Sources/MacStage.swift
71709ea9933e339106192905c99c331920b4a907 Sources/main.swift
3a3240ad776e1a115a40cf5d513d817ff99407d4 Info.plist
28e6c958c078bd155f23a66f2f6d2bb80a4931e3 build.sh
74bb24a50df755059a1e22a145538e8854059c13 test.sh
a4f7fd093157a4e469995248c53fe4be7aa737b3 Tests/main.swift
BLOBS
sourcehash="$(shasum -a 256 Sources/Policy.swift Sources/MacStage.swift Sources/main.swift Info.plist build.sh | shasum -a 256 | awk '{print $1}')"
echo "SOURCE SHA256=$sourcehash"
[[ "$sourcehash" == "$expectedsource" ]] || fail "historical source digest mismatch"
bash test.sh | tee "$work/tests.log"
security find-identity -v -p codesigning | grep -iF "$leaf" || fail "expected guest signer unavailable"
STAGEGUARD_SIGN_IDENTITY="$leaf" bash build.sh | tee "$work/build.log"
codesign --verify --strict --verbose=2 -R "=identifier \"local.stageguard\" and certificate leaf = H\"$leaf\"" "$app"
grep -F "Build provenance: revision=$rev source=archiveDirectory sourceSHA256=$sourcehash" "$work/build.log" || fail "build provenance missing"
actual="$(digest "$app/Contents/MacOS/StageGuard")"
printf '%s\n' "$actual" >"$work/executable.sha256"
printf '%s\n' "$sourcehash" >"$work/source.sha256"
echo "CANDIDATE=$app"
echo "REVISION=$rev"
echo "SOURCE SHA256=$sourcehash"
echo "EXECUTABLE SHA256=$actual"
if [[ "$actual" == "$historicalhash" ]]; then
    echo "HISTORICAL EXECUTABLE MATCH=true"
else
    echo "HISTORICAL EXECUTABLE MATCH=false (fresh build; requires new digest pin)"
fi
check_live
touch "$work/build-complete"
echo "HOLD REBUILD PASS: pinned source and signed artifact; PID6773 unchanged paused; no launch"
