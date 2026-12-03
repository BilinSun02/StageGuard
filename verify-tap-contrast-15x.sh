#!/bin/bash
# 15x: creation-only contrast; never posts events.
set -euo pipefail
fail() { echo "15X BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
inv="$base/readiness/inventory"
work="$HOME/sg15or-preparation"
app="$work/StageGuardLifecycleProbe.app"
probe="$app/Contents/MacOS/StageGuardLifecycleProbe"
log="$work/lifecycle.log"
marker="$work/15ol-run-once"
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
check_bundle() {
    [[ -d "$app" && -f "$work/complete" && -f "$probe" ]] || fail "missing prepared artifacts"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecycleprobe"' "$app" || fail "probe signature mismatch"
    local sig
    sig="$(codesign -dv --verbose=4 "$app" 2>&1)" || fail "signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx 'CDHash=625ad7640a14595498f5a8e1147ca116a447488b' || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$probe" | awk '{print $1}')" == 7609bcfabf6b5b8b3ed73683c43ea882e1c612448a5af6aa11132c5039a9e12b ]] || fail "probe digest mismatch"
    echo "PINNED IMMUTABLE PROBE MATCH"
}
check_no_probe() {
    local rc
    if pgrep -fl '/StageGuardLifecycleProbe[.]app/Contents/MacOS/StageGuardLifecycleProbe($| )'; then
        fail "probe process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check failed"
    fi
    echo "NO MATCHING PROBE PROCESS"
}
# 15oW: independent Terminal receipt, no probe launch or permission change.
# Keep the original trial log and single-launch marker untouched.
check_previous() {
    [[ -f "$log" && ! -L "$log" && -d "$marker" && ! -L "$marker" ]] || fail "missing prior trial evidence"
    grep -Fx '15O START bundle=local.stageguard.lifecycleprobe pid=17462' "$log" || fail "prior start mismatch"
    grep -Fx '15N REGISTERED pid=17462 id=2114738097 effectiveMaskComplete=true requestedMask=264248574' "$log" || fail "prior registration mismatch"
    grep -Fx '15N QUIET END clean=true keyboard=0 pointer=0 scroll=0 disabled=0' "$log" || fail "prior quiet mismatch"
    grep -Fx '15N INPUT END healthy=true keyboardPairObserved=false keyboard=0 pointer=0 scroll=0 disabled=0' "$log" || fail "prior input mismatch"
    grep -Fx '15N RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' "$log" || fail "prior retirement mismatch"
    grep -Fx '15N BLOCKED: lifecycle or stimulus evidence incomplete' "$log" || fail "prior verdict mismatch"
    [[ "$(shasum -a 256 "$log" | awk '{print $1}')" == 8ede92433e61f43d28803555853a7c4dfe5bf10b2d79420f5123a9e2c09ad290 ]] || fail "prior log digest mismatch"
    shasum -a 256 "$log"
}
check_contrast_absent() {
    local rc
    if pgrep -fl '/StageGuardLifecycleContrast[.]app/Contents/MacOS/StageGuardLifecycleContrast($| )'; then
        fail "contrast process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "contrast process check failed"
    fi
}
scratch="$HOME/sg15oc-preparation"
contrast="$scratch/StageGuardLifecycleContrast.app"
bin="$contrast/Contents/MacOS/StageGuardLifecycleContrast"
clog="$scratch/lifecycle.log"
once="$scratch/15ocr-run-once"
wlog="$scratch/terminal-receipt.log"
umask 077
check_contrast() {
    [[ -d "$contrast" && -f "$scratch/complete" && -f "$bin" ]] || fail "contrast preparation missing"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecyclecontrast"' "$contrast" || fail "contrast signature mismatch"
    local sig
    sig="$(codesign -dv --verbose=4 "$contrast" 2>&1)" || fail "contrast signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "contrast not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx 'CDHash=ece9ef3c3d8c5599aa6407f5c9ae2e6c272d8b7e' || fail "contrast CDHash mismatch"
    [[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == da6bdf0f5419018542b65b8a17614dd6eda696f7a7ac01fd6e1fe570cc01da65 ]] || fail "contrast executable mismatch"
    echo "PINNED IMMUTABLE CONTRAST MATCH"
}
check_prior_base() {
    check_paused
    check_bundle
    check_no_probe
    check_previous
    check_contrast
    check_contrast_absent
}
twork="$HOME/sg15ot-preparation"
tapp="$twork/StageGuardLifecycleTiming.app"
texe="$tapp/Contents/MacOS/StageGuardLifecycleTiming"
tlog="$twork/lifecycle.log"
tonce="$twork/15ot-run-once"
twlog="$twork/terminal-receipt.log"
check_prior_trials() {
    check_prior_base
    [[ -d "$once" && ! -L "$once" && -f "$clog" && ! -L "$clog" && -f "$wlog" && ! -L "$wlog" ]] || fail "15oCR evidence missing"
    [[ "$(shasum -a 256 "$clog" | awk '{print $1}')" == f991ff26f0c5c3dec5649975a0a139027c698a2b4f899e459b5085eb8fd9eedb ]] || fail "15oCR lifecycle digest mismatch"
    [[ "$(shasum -a 256 "$wlog" | awk '{print $1}')" == f0246e19314a32bf3cf319273f7ddb916c6d9d738e751ea741296173ecf9017f ]] || fail "15oCR receipt digest mismatch"
    shasum -a 256 "$clog" "$wlog"
}
check_timing_absent() {
    local rc
    if pgrep -fl '/StageGuardLifecycleTiming[.]app/Contents/MacOS/StageGuardLifecycleTiming($| )'; then
        fail "timing process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "timing process check failed"
    fi
    echo "NO MATCHING TIMING PROCESS"
}
check_timing() {
    [[ -d "$tapp" && -f "$twork/complete" && -f "$texe" && -f "$twork/identity" && ! -L "$twork/identity" ]] || fail "timing preparation missing"
    local sig cdhash digest
    cdhash="$(sed -n '1p' "$twork/identity")"
    digest="$(sed -n '2p' "$twork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid preparation identity"
    codesign --verify --strict -R '=identifier "local.stageguard.lifecycletiming"' "$tapp" || fail "timing signature mismatch"
    sig="$(codesign -dv --verbose=4 "$tapp" 2>&1)" || fail "timing signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "timing not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "timing CDHash mismatch"
    [[ "$(shasum -a 256 "$texe" | awk '{print $1}')" == "$digest" ]] || fail "timing executable mismatch"
    echo "TIMING CDHash=$cdhash SHA256=$digest"
}
check_old_all() {
    check_prior_trials
    check_timing
    check_timing_absent
}
check_accepted() {
    check_old_all
    [[ "$(sed -n '1p' "$twork/identity")" == 8d9536f8515aa6fad651a2979502675232fb588b &&
       "$(sed -n '2p' "$twork/identity")" == 55d744644a02203c8debb048ea57a959ddafb181fc8ba6187a56e9ba20d92e69 ]] || fail "accepted timing identity mismatch"
    [[ -d "$tonce" && ! -L "$tonce" && -f "$tlog" && ! -L "$tlog" && -f "$twlog" && ! -L "$twlog" ]] || fail "accepted timing evidence missing"
    [[ "$(shasum -a 256 "$tlog" | awk '{print $1}')" == 7db15dc367b41b9246bc00504416dfa4c27885508ec66a26b77fbeddf9ce4426 &&
       "$(shasum -a 256 "$twlog" | awk '{print $1}')" == 7f3e375cdd35c62767bdf56c74eb35c8fa94d06a24d26923e81e5ce7062959cd ]] || fail "accepted timing evidence digest mismatch"
    grep -Fx '15T PASS: registration and keyboard-category callback lifecycle only' "$tlog" || fail "timing PASS missing"
    grep -F '15OT RECEIPT: expected q; input phase still open;' "$twlog" || fail "timing receipt missing"
    shasum -a 256 "$tlog" "$twlog"
}
rwork="$HOME/sg15r-preparation"
rapp="$rwork/StageGuardBridgeVeto.app"
rexe="$rapp/Contents/MacOS/StageGuardBridgeVeto"
rlog="$rwork/lifecycle.log"
ronce="$rwork/15r-run-once"
rwlog="$rwork/terminal-receipt.log"
check_prior_accepted() {
    check_accepted
    [[ -f "$HOME/sg15p-sourcecheck/complete" && -f "$HOME/sg15q-sourcecheck/complete" ]] || fail "prior bridge gate missing"
    [[ "$(shasum -a 256 "$HOME/sg15q-sourcecheck/libNativeIngress.dylib" | awk '{print $1}')" == bd00fc7861163d28e88fe9596a9389755871409121b8d4cf84f3123eb9cdace1 ]] || fail "15q library digest mismatch"
    grep -Fx '15T REGISTERED pid=19871 id=1469834481 effectiveMaskComplete=true requestedMask=264248574' "$tlog" || fail "prior registration mismatch"
}
check_bridge_absent() {
    local rc
    if pgrep -fl '/StageGuardBridgeVeto[.]app/Contents/MacOS/StageGuardBridgeVeto($| )'; then
        fail "bridge veto process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "bridge veto process check failed"
    fi
    echo "NO MATCHING BRIDGE VETO PROCESS"
}
check_bridge() {
    [[ -d "$rapp" && -f "$rwork/complete" && -f "$rexe" && -f "$rwork/identity" && ! -L "$rwork/identity" ]] || fail "bridge preparation missing"
    local sig cdhash digest
    cdhash="$(sed -n '1p' "$rwork/identity")"
    digest="$(sed -n '2p' "$rwork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid bridge identity"
    codesign --verify --strict -R '=identifier "local.stageguard.bridgeveto"' "$rapp" || fail "bridge signature mismatch"
    sig="$(codesign -dv --verbose=4 "$rapp" 2>&1)" || fail "bridge signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "bridge not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "bridge CDHash mismatch"
    [[ "$(shasum -a 256 "$rexe" | awk '{print $1}')" == "$digest" ]] || fail "bridge executable mismatch"
    echo "BRIDGE VETO CDHash=$cdhash SHA256=$digest"
}
check_veto_bundle_and_prior() {
    check_prior_accepted
    check_bridge
    check_bridge_absent
}

check_veto_accepted() {
    check_veto_bundle_and_prior
    [[ "$(sed -n '1p' "$rwork/identity")" == 46baa8012335d42c4a10fada2ab697d30e793063 &&
       "$(sed -n '2p' "$rwork/identity")" == c1ec0fd9f56d62ea6b5fb16629ccf27848d79e45d56824f24a3c425686ffdac5 ]] || fail "15r identity mismatch"
    [[ -d "$ronce" && ! -L "$ronce" && -f "$rlog" && ! -L "$rlog" && -f "$rwlog" && ! -L "$rwlog" ]] || fail "15r evidence missing"
    [[ "$(shasum -a 256 "$rlog" | awk '{print $1}')" == 3301ddc0ea2886f0f78c1d2f4c18878700b1e31364d19f3caae8d55759bcff15 &&
       "$(shasum -a 256 "$rwlog" | awk '{print $1}')" == de06cf925ed08a0c4fbb52d0c0f427d2b621761d2bccf1e79b041d3c70d18750 ]] || fail "15r evidence digest mismatch"
    grep -Fx '15R PASS: native keyboard-category veto and retirement only' "$rlog" || fail "15r PASS missing"
    grep -F '15R RECEIPT: expected q; input phase still open;' "$rwlog" || fail "15r receipt missing"
    grep -Fx '815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift' "$rwork/source-pins.log" || fail "15r registration source pin mismatch"
    grep -Fx '86c6b16a15e4f5a6419f3730c3fb5d851171667b Tools/ContinuousDragBridgeVeto/Info.plist' "$rwork/source-pins.log" || fail "15r plist pin mismatch"
    shasum -a 256 "$rlog" "$rwlog"
}
uwork="$HOME/sg15u-preparation"
uapp="$uwork/StageGuardBridgeCommon.app"
uexe="$uapp/Contents/MacOS/StageGuardBridgeCommon"
ulog="$uwork/lifecycle.log"
uonce="$uwork/15u-run-once"
uwlog="$uwork/terminal-receipt.log"
check_classification_accepted() {
    check_veto_accepted
    local s="$HOME/sg15s-sourcecheck"
    [[ -f "$s/complete" && -f "$s/classification-tests.log" && ! -L "$s/classification-tests.log" ]] || fail "15s evidence missing"
    [[ "$(shasum -a 256 "$s/classification-tests.log" | awk '{print $1}')" == d905315500b8bec1574caeb5904189382949c03b30d4849a51c1f0cd3af4622d ]] || fail "15s fixture log digest differs from exact expected PASS lines"
    [[ "$(grep -c '^PASS ' "$s/classification-tests.log")" == 17 ]] || fail "15s fixture count mismatch"
    echo "15U 15S ACCEPTED LOG MATCH"
    shasum -a 256 "$s/classification-tests.log"
}
check_common_absent() {
    local rc
    if pgrep -fl '/StageGuardBridgeCommon[.]app/Contents/MacOS/StageGuardBridgeCommon($| )'; then
        fail "common-mode diagnostic process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "common-mode process check failed"
    fi
    echo "NO MATCHING COMMON-MODE PROCESS"
}
check_common() {
    [[ -d "$uapp" && -f "$uwork/complete" && -f "$uexe" && -f "$uwork/identity" && ! -L "$uwork/identity" ]] || fail "common-mode preparation missing"
    local sig cdhash digest
    cdhash="$(sed -n '1p' "$uwork/identity")"
    digest="$(sed -n '2p' "$uwork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "invalid common-mode identity"
    codesign --verify --strict -R '=identifier "local.stageguard.bridgecommon"' "$uapp" || fail "common-mode signature mismatch"
    sig="$(codesign -dv --verbose=4 "$uapp" 2>&1)" || fail "common-mode signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "common-mode not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "common-mode CDHash mismatch"
    [[ "$(shasum -a 256 "$uexe" | awk '{print $1}')" == "$digest" ]] || fail "common-mode executable mismatch"
    echo "COMMON MODE CDHash=$cdhash SHA256=$digest"
    printf '%s\n' "$digest" | awk '{for(i=1;i<=8;i++) printf "15U EXECUTABLE SHA256 GROUP %d: %s\n", i, substr($0,(i-1)*8+1,8)}'
}
check_all() {
    check_classification_accepted
    check_common
    check_common_absent
}

check_common_accepted() {
    check_all
    [[ "$(sed -n '1p' "$uwork/identity")" == 1447933363f2843c1e29714d81d093bccdf2f255 &&
       "$(sed -n '2p' "$uwork/identity")" == 3ef7b2030da5eb17638966eed3bf56a4769d8e05890aa1590e6ffe25df1ac222 ]] || fail "15u identity mismatch"
    [[ -d "$uonce" && ! -L "$uonce" && -f "$ulog" && ! -L "$ulog" && -f "$uwlog" && ! -L "$uwlog" ]] || fail "15u evidence missing"
    [[ "$(shasum -a 256 "$ulog" | awk '{print $1}')" == c63f35066c72783d36a4633d4956eee0946f8f593dfe4363e853c4360aa3a4ee &&
       "$(shasum -a 256 "$uwlog" | awk '{print $1}')" == 10c782ea1fc48cd7a33dd4b57099bf1ea5c82c132028fb550b0790e668dce12c ]] || fail "15u evidence digest mismatch"
    grep -Fx '15U PASS: native common-mode callback veto and retirement only' "$ulog" || fail "15u PASS missing"
    grep -Fx '15U CALLBACK MODE nonDiagnostic=0 total=2' "$ulog" || fail "15u callback mode mismatch"
    grep -Fx '15U MODE RETIREMENT allRemoved=true' "$ulog" || fail "15u retirement mismatch"
    grep -Fx '15U RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true cleanupConfirmed=true stickyRejection=true evidenceComplete=false' "$ulog" || fail "15u cleanup mismatch"
    grep -Fx '15U RECEIPT: expected q; input phase still open; elapsed=18s since launch; since READY=8s' "$uwlog" || fail "15u receipt mismatch"
}

check_submission_accepted() {
    check_common_accepted
    local s="$HOME/sg15v-sourcecheck"
    [[ -f "$s/complete" && -f "$s/submission-tests.log" && ! -L "$s/submission-tests.log" ]] || fail "15v evidence missing"
    [[ "$(shasum -a 256 "$s/submission-tests.log" | awk '{print $1}')" == 0c23c57501c795a1475d625be76ff6d6ef7560be28525fc1f2db83061f027a91 ]] || fail "15v log digest mismatch"
    [[ "$(grep -c '^PASS ' "$s/submission-tests.log")" == 24 ]] || fail "15v fixture count mismatch"
}
check_prior_compact() {
    local result
    if result="$(check_submission_accepted 2>&1)"; then
        printf '%s\n' "$result" | grep -E 'control result=ok|PINNED PAUSED IDENTITY AND QUIESCENCE MATCH|NO MATCHING COMMON-MODE PROCESS'
        echo "15W ALL PRIOR ACCEPTED EVIDENCE MATCH"
    else
        printf '%s\n' "$result"
        fail "prior evidence check failed"
    fi
}
wwork="$HOME/sg15w-preparation"
wapp="$wwork/StageGuardSelfReceipt.app"
wexe="$wapp/Contents/MacOS/StageGuardSelfReceipt"
check_self_absent() {
    local rc
    if pgrep -fl '/StageGuardSelfReceipt[.]app/Contents/MacOS/StageGuardSelfReceipt($| )'; then
        fail "self-receipt diagnostic process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "self-receipt process check failed"
    fi
    echo "NO MATCHING SELF-RECEIPT PROCESS"
}
check_unarmed() {
    local p
    for p in "$wwork/runtime-arm" "$wwork/lifecycle.log"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "unexpected runtime evidence or arm"
    done
}
warm="$wwork/runtime-arm"
selflog="$wwork/lifecycle.log"
wonce="$wwork/15wr-run-once"
check_prepared() {
    check_prior_compact
    check_self_absent
    [[ -f "$wwork/complete" && -f "$wwork/identity" && ! -L "$wwork/identity" && -f "$wexe" && ! -L "$wexe" ]] || fail "preparation identity missing"
    [[ "$(sed -n '1p' "$wwork/identity")" == ff03dce1676e0aa4f8a0eadeb14f1a3724326c3f &&
       "$(sed -n '2p' "$wwork/identity")" == 4a0f2c5ee9f596cc9873797d7a8fb3e1b1aeb99c0654fccb91e6a894e1a8ac38 ]] || fail "saved identity mismatch"
    codesign --verify --strict -R '=identifier "local.stageguard.selfreceipt"' "$wapp" || fail "signature mismatch"
    sig="$(codesign -dv --verbose=4 "$wapp" 2>&1)" || fail "signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "signature not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx 'CDHash=ff03dce1676e0aa4f8a0eadeb14f1a3724326c3f' || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$wexe" | awk '{print $1}')" == 4a0f2c5ee9f596cc9873797d7a8fb3e1b1aeb99c0654fccb91e6a894e1a8ac38 ]] || fail "executable digest mismatch"
    echo "15WR EXACT PREPARED IDENTITY MATCH"
}
check_self_failed() {
    check_prepared
    [[ -d "$wonce" && ! -L "$wonce" && ! -e "$warm" && ! -L "$warm" &&
       -f "$selflog" && ! -L "$selflog" ]] || fail "15w trial evidence missing or arm remains"
    [[ "$(stat -f '%Lp %Su' "$selflog")" == '600 personal' ]] || fail "15w log mode or owner mismatch"
    [[ "$(shasum -a 256 "$selflog" | awk '{print $1}')" == 47fca389a934c849b65aa1ab2d2870069797bb034601603dc3705b9ce7dd888e ]] || fail "15w trial log digest mismatch"
    grep -Fx '15W START pid=31691 target=self route=processDirected' "$selflog" || fail "15w start mismatch"
    grep -Fx '15W BLOCKED: process tap create' "$selflog" || fail "15w blocker mismatch"
    [[ "$(wc -l <"$selflog" | tr -d ' ')" == 2 ]] || fail "15w unexpected additional log entries"
}
xwork="$HOME/sg15x-preparation"
xapp="$xwork/StageGuardTapContrast.app"
xexe="$xapp/Contents/MacOS/StageGuardTapContrast"
xarm="$xwork/runtime-arm"
xlog="$xwork/lifecycle.log"
xonce="$xwork/15x-run-once"
check_x_absent() {
    local rc
    if pgrep -fl '/StageGuardTapContrast[.]app/Contents/MacOS/StageGuardTapContrast($| )'; then
        fail "tap contrast process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "tap contrast process check failed"
    fi
}
check_prior_x() {
    local output
    if output="$(check_self_failed 2>&1)"; then
        printf '%s\n' "$output" | grep -E 'control result=ok|PINNED PAUSED IDENTITY AND QUIESCENCE MATCH|15W ALL PRIOR ACCEPTED EVIDENCE MATCH|15W BLOCKED: process tap create'
        echo "15X PRIOR EVIDENCE MATCH"
    else
        printf '%s\n' "$output"
        fail "prior evidence mismatch"
    fi
    check_x_absent
}
check_x_identity() {
    [[ -f "$xwork/complete" && -f "$xwork/identity" && ! -L "$xwork/identity" &&
       -f "$xexe" && ! -L "$xexe" ]] || fail "tap contrast preparation missing"
    local cdhash digest sig
    cdhash="$(sed -n '1p' "$xwork/identity")"
    digest="$(sed -n '2p' "$xwork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
    codesign --verify --strict -R '=identifier "local.stageguard.tapcontrast"' "$xapp" || fail "signature mismatch"
    sig="$(codesign -dv --verbose=4 "$xapp" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$xexe" | awk '{print $1}')" == "$digest" ]] || fail "executable mismatch"
    echo "15X CDHash=$cdhash"
    printf '%s\n' "$digest" | awk '{printf "15X EXECUTABLE SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
}
fresh_x() {
    local p
    for p in "$xarm" "$xlog" "$xonce"; do
        [[ ! -e "$p" && ! -L "$p" ]] || fail "not fresh: $p"
    done
}
disarm_x() {
    if [[ -d "$xarm" && ! -L "$xarm" ]]; then
        rmdir "$xarm" || echo "15X DISARM INCOMPLETE"
    fi
}
show_x() {
    if [[ -f "$xlog" && ! -L "$xlog" ]]; then
        cat "$xlog"
        stat -f 'mode=%Lp owner=%Su' "$xlog"
        shasum -a 256 "$xlog" | awk '{printf "15X LOG SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($1,(i-1)*8+1,8), (i==8?"\n":" ")}'
    else
        echo "15X LOG ABSENT"
    fi
}
[[ $# == 1 ]] || fail "expected prepare, run, or final"
case "$1" in
    prepare)
        check_prior_x
        [[ ! -e "$xwork" && ! -L "$xwork" ]] || fail "preserve existing preparation"
        mkdir -m 700 "$xwork"
        revision=3b71980a649ca1795ce27fd5c752f5740fa2e2d9
        curl --fail --location --output "$xwork/source.zip" "https://codeload.github.com/BilinSun02/StageGuard/zip/$revision"
        unzip -t "$xwork/source.zip" >"$xwork/archive.log"
        unzip -q "$xwork/source.zip" -d "$xwork"
        cd "$xwork/StageGuard-$revision"
        while read -r expected path; do
            actual="$(git hash-object "$path")"
            [[ "$actual" == "$expected" ]] || fail "source mismatch $path"
            printf '%s %s\n' "$actual" "$path"
        done <<'PINS' | tee "$xwork/source-pins.log"
3342ac2fb0dff21939a7f39a903cbedf7a515d77 Sources/ContinuousDragObservationPolicy.swift
815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift
1be9572bed328a0a9ca7d88def04fcb34abf66ca Tools/ContinuousDragTapContrast/main.swift
eddd99309183888467e6c566a8ddd25e3f959775 Tools/ContinuousDragTapContrast/Info.plist
PINS
        [[ "$(wc -l <"$xwork/source-pins.log" | tr -d ' ')" == 4 ]] || fail "source pin count"
        mkdir -p "$xapp/Contents/MacOS"
        cp Tools/ContinuousDragTapContrast/Info.plist "$xapp/Contents/Info.plist"
        plutil -lint "$xapp/Contents/Info.plist"
        if xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Tools/ContinuousDragTapContrast/main.swift -o "$xexe" >"$xwork/compile.log" 2>&1; then
            echo "15X COMPILE EXIT 0"
        else
            cat "$xwork/compile.log"
            fail "compile failed"
        fi
        codesign --force --sign - "$xapp"
        codesign --verify --strict -R '=identifier "local.stageguard.tapcontrast"' "$xapp"
        cdhash="$(codesign -dv --verbose=4 "$xapp" 2>&1 | sed -n 's/^CDHash=//p')"
        digest="$(shasum -a 256 "$xexe" | awk '{print $1}')"
        [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
        (set -o noclobber; printf '%s\n%s\n' "$cdhash" "$digest" >"$xwork/identity")
        fresh_x
        check_prior_x
        touch "$xwork/complete"
        check_x_identity
        echo "15X PREPARE PASS: no launch or permission change"
        ;;
    run)
        check_prior_x
        check_x_identity
        fresh_x
        mkdir -m 700 "$xonce"
        mkdir -m 700 "$xarm"
        trap disarm_x EXIT
        echo "15X LAUNCH ONCE: no external stimulus"
        open -g -W "$xapp" &
        opener=$!
        start=$SECONDS
        while kill -0 "$opener" 2>/dev/null; do
            if (( SECONDS - start >= 30 )); then
                show_x
                fail "wait exceeded 30s; do not force terminate or relaunch"
            fi
            sleep 0.2
        done
        rc=0
        wait "$opener" || rc=$?
        echo "15X OPEN WAIT EXIT $rc (not app exit code)"
        disarm_x
        trap - EXIT
        [[ ! -e "$xarm" && ! -L "$xarm" ]] || fail "arm remains"
        check_prior_x
        check_x_identity
        show_x
        echo "15X RUN RETURNED: restore only new grant"
        ;;
    final)
        check_prior_x
        check_x_identity
        [[ ! -e "$xarm" && ! -L "$xarm" && -d "$xonce" && ! -L "$xonce" ]] || fail "arm or marker mismatch"
        show_x
        echo "15X FINAL READ-ONLY CHECK COMPLETE"
        ;;
    *) fail "expected prepare, run, or final" ;;
esac
