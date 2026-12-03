#!/bin/bash
# 15aa: dual-observer route contrast; own-PID posting only.
set -euo pipefail
fail() { echo "15AB BLOCKED: $*"; exit 2; }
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

check_x_accepted() {
    check_prior_x
    check_x_identity
    [[ "$(sed -n '1p' "$xwork/identity")" == fee87d4f8c869754ff1e5eb0a5d16f2d88f440d5 &&
       "$(sed -n '2p' "$xwork/identity")" == cb353aeee069231498aceedd7af255052bf94560cd7e424950659fe472647e81 ]] || fail "15x identity mismatch"
    [[ -d "$xonce" && ! -L "$xonce" && ! -e "$xarm" && ! -L "$xarm" && -f "$xlog" && ! -L "$xlog" ]] || fail "15x evidence or arm mismatch"
    [[ "$(stat -f '%Lp %Su' "$xlog")" == '600 personal' ]] || fail "15x log mode/owner"
    local actual_x_digest
    actual_x_digest="$(shasum -a 256 "$xlog" | awk '{print $1}')" || fail "15x log digest unavailable"
    [[ "$actual_x_digest" =~ ^[0-9a-f]{64}$ ]] || fail "15x digest format"
    printf '%s\n' "$actual_x_digest" | awk '{printf "15X ACTUAL LOG SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
    [[ "$actual_x_digest" == fe17cfaf78a1efeacec8ea4f3c22bcbbc7049017a3f3f6714b4f51b16998209b ]] || fail "15x log digest differs from independently reconstructed exact lifecycle"
    [[ "$(wc -c <"$xlog" | tr -d ' ')" == 626 && "$(wc -l <"$xlog" | tr -d ' ')" == 8 ]] || fail "15x log size or line count mismatch"
    for line in \
        '15X START pid=33030 listen=true post=false mask=70 noPosting=true' \
        '15X CREATE processBeforeAppKit port=false ownerRowsUnchanged=true' \
        '15X APPKIT initialized=true windows=0' \
        '15X CREATE processAfterAppKit port=true valid=true registrationMatched=true id=1631518149' \
        '15X RETIRE processAfterAppKit portInvalidated=true ownerRowsRestored=true sourceCreated=false' \
        '15X CREATE annotatedSessionControl port=true valid=true registrationMatched=true id=200747796' \
        '15X RETIRE annotatedSessionControl portInvalidated=true ownerRowsRestored=true sourceCreated=false' \
        '15X COMPLETE: creation contrast only; nil results are observations, no posting'; do
        grep -Fxq "$line" "$xlog" || fail "15x evidence mismatch: $line"
    done
}
ywork="$HOME/sg15y-preparation"
yapp="$ywork/StageGuardInitializedReceipt.app"
yexe="$yapp/Contents/MacOS/StageGuardInitializedReceipt"
yarm="$ywork/runtime-arm"
ylog="$ywork/lifecycle.log"
yonce="$ywork/15y-run-once"
check_y_absent() {
    local rc
    if pgrep -fl '/StageGuardInitializedReceipt[.]app/Contents/MacOS/StageGuardInitializedReceipt($| )'; then
        fail "initialized receipt process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check failed"
    fi
}
check_prior_y() {
    local output
    if output="$(check_x_accepted 2>&1)"; then
        printf '%s\n' "$output" | grep -E 'control result=ok|PINNED PAUSED IDENTITY AND QUIESCENCE MATCH|15X PRIOR EVIDENCE MATCH|15X ACTUAL LOG SHA256'
        echo "15Y PRIOR EVIDENCE MATCH"
    else
        printf '%s\n' "$output"
        fail "prior evidence mismatch"
    fi
    check_y_absent
}
check_y_identity() {
    [[ -f "$ywork/complete" && -f "$ywork/identity" && ! -L "$ywork/identity" && -f "$yexe" && ! -L "$yexe" ]] || fail "preparation missing"
    local cdhash digest sig
    cdhash="$(sed -n '1p' "$ywork/identity")"
    digest="$(sed -n '2p' "$ywork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
    codesign --verify --strict -R '=identifier "local.stageguard.initializedreceipt"' "$yapp" || fail "15y signature mismatch"
    sig="$(codesign -dv --verbose=4 "$yapp" 2>&1)" || fail "15y signature details unavailable"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$yexe" | awk '{print $1}')" == "$digest" ]] || fail "executable mismatch"
    echo "15Y CDHash=$cdhash"
    printf '%s\n' "$digest" | awk '{printf "15Y EXECUTABLE SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
}

check_y_partial() {
    check_prior_y
    check_y_identity || fail "15y identity"
    [[ "$(sed -n '1p' "$ywork/identity")" == 27590873e25f7fa481c1b8e31094752adc1658b7 &&
       "$(sed -n '2p' "$ywork/identity")" == 05787130f7818a6022478b3965f84a43bfbd319bbc724808ca93805fc41799c1 ]] || fail "15y identity mismatch"
    [[ -d "$yonce" && ! -L "$yonce" && ! -e "$yarm" && ! -L "$yarm" && -f "$ylog" && ! -L "$ylog" ]] || fail "15y evidence or arm mismatch"
    [[ "$(stat -f '%Lp %Su' "$ylog")" == '600 personal' ]] || fail "15y log mode/owner"
    local digest
    digest="$(shasum -a 256 "$ylog" | awk '{print $1}')" || fail "15y digest unavailable"
    printf '%s\n' "$digest" | awk '{printf "15Y ACTUAL LOG SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
    if [[ "$digest" != f7519ed2351bc285b7446da44da8fb5c97bac16457b7f9279b2a68a1a8cfcbfb ]]; then
        cat "$ylog"
        fail "15y log digest mismatch"
    fi
    [[ "$(wc -l <"$ylog" | tr -d ' ')" == 7 ]] || fail "15y line count"
    grep -Fxq '15Y START pid=35150 target=self route=processDirected' "$ylog" || fail "15y start"
    for line in \
        '15Y APPKIT initialized=true windows=0 listen=true post=true' \
        '15Y REGISTERED id=289700723 ownerAndTargetSelf=true mask=70' \
        '15Y QUIET clean=true scope=processLocal' \
        '15Y DELIVERY attempted=14 received=14 exact=false releaseAttempted=true unexpected=0 disabled=0 tagMismatch=0 sourceMismatch=0 targetMismatch=0 orderMismatch=0' \
        '15Y RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' \
        '15Y BLOCKED: process-directed delivery or retirement incomplete'; do
        grep -Fxq "$line" "$ylog" || fail "15y evidence mismatch: $line"
    done
}
zwork="$HOME/sg15z-preparation"
zapp="$zwork/StageGuardReleaseContrast.app"
zexe="$zapp/Contents/MacOS/StageGuardReleaseContrast"
zarm="$zwork/runtime-arm"
zlog="$zwork/lifecycle.log"
zonce="$zwork/15z-run-once"
check_z_absent() {
    local rc
    if pgrep -fl '/StageGuardReleaseContrast[.]app/Contents/MacOS/StageGuardReleaseContrast($| )'; then
        fail "release contrast process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check failed"
    fi
}
check_prior_z() {
    local output
    if output="$(check_y_partial 2>&1)"; then
        printf '%s\n' "$output" | grep -E 'control result=ok|PINNED PAUSED IDENTITY AND QUIESCENCE MATCH|15Y PRIOR EVIDENCE MATCH|15Y ACTUAL LOG SHA256'
        echo "15Z PRIOR EVIDENCE MATCH"
    else
        printf '%s\n' "$output"
        fail "prior evidence mismatch"
    fi
    check_z_absent
}
check_z_identity() {
    [[ -f "$zwork/complete" && -f "$zwork/identity" && ! -L "$zwork/identity" && -f "$zexe" && ! -L "$zexe" ]] || fail "preparation missing"
    local cdhash digest sig
    cdhash="$(sed -n '1p' "$zwork/identity")"
    digest="$(sed -n '2p' "$zwork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
    codesign --verify --strict -R '=identifier "local.stageguard.releasecontrast"' "$zapp" || fail "signature mismatch"
    sig="$(codesign -dv --verbose=4 "$zapp" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$zexe" | awk '{print $1}')" == "$digest" ]] || fail "executable mismatch"
    echo "15Z CDHash=$cdhash"
    printf '%s\n' "$digest" | awk '{printf "15Z EXECUTABLE SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
}

check_z_accepted() {
    check_prior_z
    check_z_identity
    [[ "$(sed -n '1p' "$zwork/identity")" == 12f1547bd218c0df39dbcf9b898cd2e3797353a7 &&
       "$(sed -n '2p' "$zwork/identity")" == 84e4463f12174b692725d263d4fc4467eeb5fffbeeda63686c0f7556dc638579 ]] || fail "15z identity mismatch"
    [[ -d "$zonce" && ! -L "$zonce" && ! -e "$zarm" && ! -L "$zarm" && -f "$zlog" && ! -L "$zlog" ]] || fail "15z evidence or arm mismatch"
    [[ "$(stat -f '%Lp %Su' "$zlog")" == '600 personal' ]] || fail "15z log mode/owner"
    local digest
    digest="$(shasum -a 256 "$zlog" | awk '{print $1}')" || fail "15z digest unavailable"
    printf '%s\n' "$digest" | awk '{printf "15Z ACTUAL LOG SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
    [[ "$digest" == 292245b920ac6277d2a9eaaf73f055e40f0ea2ef9a1951e41dfc9699b04ab150 ]] || fail "15z log digest mismatch"
    [[ "$(wc -c <"$zlog" | tr -d ' ')" == 744 && "$(wc -l <"$zlog" | tr -d ' ')" == 8 ]] || fail "15z log size or line count"
    [[ -f "$zwork/submission-tests.log" && ! -L "$zwork/submission-tests.log" ]] || fail "15z fixture log missing"
    [[ "$(grep -c '^PASS ' "$zwork/submission-tests.log")" == 27 && "$(wc -l <"$zwork/submission-tests.log" | tr -d ' ')" == 27 ]] || fail "15z fixture count"
    for line in \
        '15Z START pid=36991 target=self route=processDirected' \
        '15Z APPKIT initialized=true windows=0 listen=true post=true' \
        '15Z REGISTERED id=168002245 ownerAndTargetSelf=true mask=70' \
        '15Z QUIET clean=true scope=processLocal' \
        '15Z GATES releaseGateCalled=true releaseGateHealthy=true pendingAtRelease=1 submission=submitted attemptedExact=true receivedExact=true rejected=false drained=true combinedIdle=true hidIdle=true finalLive=true windowless=true evidenceHealthy=true' \
        '15Z DELIVERY attempted=14 received=14 exact=true releaseAttempted=true unexpected=0 disabled=0 tagMismatch=0 sourceMismatch=0 targetMismatch=0 orderMismatch=0' \
        '15Z RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' \
        '15Z PASS: process-directed tagged delivery only'; do
        grep -Fxq "$line" "$zlog" || fail "15z evidence mismatch: $line"
    done
}
aawork="$HOME/sg15aa-preparation"
aaapp="$aawork/StageGuardRouteContrast.app"
aaexe="$aaapp/Contents/MacOS/StageGuardRouteContrast"
aaarm="$aawork/runtime-arm"
aalog="$aawork/lifecycle.log"
aaonce="$aawork/15aa-run-once"
check_aa_absent() {
    local rc
    if pgrep -fl '/StageGuardRouteContrast[.]app/Contents/MacOS/StageGuardRouteContrast($| )'; then
        fail "route contrast process present"
    else
        rc=$?
        [[ "$rc" == 1 ]] || fail "process check failed"
    fi
}
check_prior_aa() {
    local output
    if output="$(check_z_accepted 2>&1)"; then
        printf '%s\n' "$output" | grep -E 'control result=ok|PINNED PAUSED IDENTITY AND QUIESCENCE MATCH|15Z PRIOR EVIDENCE MATCH|15Z ACTUAL LOG SHA256'
        echo "15AA PRIOR EVIDENCE MATCH"
    else
        printf '%s\n' "$output"
        fail "prior evidence mismatch"
    fi
    check_aa_absent
}
check_aa_identity() {
    [[ -f "$aawork/complete" && -f "$aawork/identity" && ! -L "$aawork/identity" && -f "$aaexe" && ! -L "$aaexe" ]] || fail "preparation missing"
    local cdhash digest sig
    cdhash="$(sed -n '1p' "$aawork/identity")"
    digest="$(sed -n '2p' "$aawork/identity")"
    [[ "$cdhash" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "identity format"
    codesign --verify --strict -R '=identifier "local.stageguard.routecontrast"' "$aaapp" || fail "signature mismatch"
    sig="$(codesign -dv --verbose=4 "$aaapp" 2>&1)"
    printf '%s\n' "$sig" | grep -Fx 'Signature=adhoc' || fail "not ad-hoc"
    printf '%s\n' "$sig" | grep -Fx "CDHash=$cdhash" || fail "CDHash mismatch"
    [[ "$(shasum -a 256 "$aaexe" | awk '{print $1}')" == "$digest" ]] || fail "executable mismatch"
    echo "15AA CDHash=$cdhash"
    printf '%s\n' "$digest" | awk '{printf "15AA EXECUTABLE SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
}
# Read-only investigation of public event-routing APIs and their SkyLight delegates.
# No app launch, posting, permission request, attachment, system writes or cache extraction.
[[ $# == 0 ]] || fail "no arguments expected"
check_prior_aa
check_aa_identity
# Resolve the truncated historical CDHash only against the locally verified
# bundle identity, not a guessed missing nibble. Keep the exact executable pin.
[[ "$(sed -n '2p' "$aawork/identity")" == 213b6d23074a0034ad4aeec1fe3cd07ae0a22c3c32e87a1be1fe83df484f1f73 ]] || fail "15aa exact executable pin mismatch"
abactual="$(sed -n '1p' "$aawork/identity")"
abshort=897f357633d076e864989858d9fc6b0d57a6419
[[ "$abactual" =~ ^[0-9a-f]{40}$ && "$abshort" =~ ^[0-9a-f]{39}$ ]] || fail "15aa CDHash format"
printf '%s\n' "$abactual" | awk '{
    printf "15AA ACTUAL CDHASH length=%d\n", length($0)
    for (i=1;i<=5;i++) printf "15AA CDHASH GROUP %d %s\n", i, substr($0,(i-1)*8+1,8)
}'
# Candidate check is a single deletion from the actual signed CDHash.
# Adjacent identical characters can give several deletion positions but
# there is only one locally verified actual signed value.
if ! printf '%s\n' "$abactual" | awk -v reported="$abshort" '{
    for(i=1;i<=length($0);i++) {
        candidate=substr($0,1,i-1) substr($0,i+1)
        if(candidate==reported) {
            printf "15AA OMITTED CHARACTER position=%d value=%s\n", i, substr($0,i,1)
            hits++
        }
    }
    printf "15AA SINGLE-DELETION MATCHES %d\n", hits+0
    exit (hits>0 ? 0 : 1)
}'; then
    fail "15aa CDHash not a one-character omission; report actual indexed groups"
fi
echo "15AA LOCAL CDHASH RECONCILED: strict signature and exact executable checked; lifecycle pin still required"
[[ -d "$aaonce" && ! -L "$aaonce" && ! -e "$aaarm" && ! -L "$aaarm" &&
   -f "$aalog" && ! -L "$aalog" ]] || fail "15aa lifecycle missing or arm remains"
[[ "$(stat -f '%Lp %Su' "$aalog")" == '600 personal' ]] || fail "15aa log mode/owner"
aadigest="$(shasum -a 256 "$aalog" | awk '{print $1}')"
printf '%s\n' "$aadigest" | awk '{printf "15AA ACTUAL LOG SHA256 "; for(i=1;i<=8;i++) printf "%s%s", substr($0,(i-1)*8+1,8), (i==8?"\n":" ")}'
cat "$aalog"
[[ "$aadigest" == 028fd54c869edcb98a8495c1bc3f0fdd8fff6b466837baa7c010247a09769eae ]] || fail "15aa log digest mismatch"
grep -Fxq '15AA PASS: own-PID delivery and annotated-observer route contrast only' "$aalog" || fail "15aa verdict mismatch"
grep -Eq '^15AA SESSION matched=14 foreign=0 disabled=0 beforeBridge=0 targetSelf=[0-9]+ targetOther=[0-9]+ phase=verifying failure=nil route=visible$' "$aalog" || fail "15aa session evidence mismatch"
grep -Fxq '15AA SESSION RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true cleanupConfirmed=true evidenceComplete=false' "$aalog" || fail "15aa session retirement mismatch"
grep -Fxq '15AA RETIRED portInvalidated=true sourceRemoved=true registrationAbsent=true' "$aalog" || fail "15aa process retirement mismatch"
grep -Fxq '15AA DELIVERY attempted=14 received=14 exact=true releaseAttempted=true unexpected=0 disabled=0 tagMismatch=0 sourceMismatch=0 targetMismatch=0 orderMismatch=0' "$aalog" || fail "15aa delivery mismatch"
echo "15AB PRIOR ROUTE EVIDENCE MATCH"
abwork="$HOME/sg15ab-re"
[[ ! -e "$abwork" && ! -L "$abwork" ]] || fail "preserve existing RE workspace"
mkdir -m 700 "$abwork"
umask 077
cg='/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics'
sl='/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight'
{
    sw_vers
    uname -m
    xcode-select -p
    xcrun --find dyld_info || true
    xcrun --find otool || true
} | tee "$abwork/environment.log"
if ! abtool="$(xcrun --find dyld_info 2>/dev/null)"; then
    fail "dyld_info unavailable; report environment, no installation"
fi
# dyld_info can resolve cached framework paths even without standalone Mach-O files.
# Keep only small relevant symbol excerpts, preserving tool status.
for framework in cg sl; do
    if [[ "$framework" == cg ]]; then image="$cg"; else image="$sl"; fi
    echo "15AB IMAGE $image"
    if "$abtool" -uuid -linked_dylibs "$image" >"$abwork/$framework.identity.log" 2>&1; then
        echo "15AB IDENTITY $framework exit=0"
        head -n 45 "$abwork/$framework.identity.log"
    else
        echo "15AB IDENTITY $framework failed"
        head -n 15 "$abwork/$framework.identity.log"
    fi
    if "$abtool" -exports -imports "$image" 2>"$abwork/$framework.symbol-errors.log" |
        awk '/CGEventPost|CGEventTapCreate|CGEventTapPostEvent|CGEventSource|SLEventPost|SLEventTap|CGSPostEvent|CGS.*EventPost|SL.*PostEvent|SL.*Event.*Pid|CGS.*Event.*Pid/ {
            if (++n <= 100) print
        } END { print "15AB MATCH COUNT " n+0 }' >"$abwork/$framework.symbols.log"; then
        echo "15AB SYMBOLS $framework exit=0"
        cat "$abwork/$framework.symbols.log"
    else
        echo "15AB SYMBOLS $framework failed"
        head -n 15 "$abwork/$framework.symbol-errors.log"
    fi
done
# Only CG public routing wrappers in first pass. No full framework dump saved.
# Capture bounded windows after symbol definition labels; report count and status.
if "$abtool" -disassemble "$cg" 2>"$abwork/cg.disassembly-errors.log" |
    awk '/^[[:space:]]*(_?CGEventPost(ToPid|ToPSN)?|_?CGEventTapCreate(ForPid|ForPSN)?):[[:space:]]*$/ {
        print "15AB FUNCTION " $0; remaining=48; hits++; next
    } remaining>0 { print; remaining-- }
    END { print "15AB FUNCTION LABELS " hits+0 }' >"$abwork/cg.routing.log"; then
    echo "15AB DISASSEMBLY cg exit=0"
    cat "$abwork/cg.routing.log"
else
    echo "15AB DISASSEMBLY cg failed"
    head -n 15 "$abwork/cg.disassembly-errors.log"
fi
check_prior_aa
check_aa_identity
[[ "$(sed -n '1p' "$aawork/identity")" == "$abactual" &&
   "$(sed -n '2p' "$aawork/identity")" == 213b6d23074a0034ad4aeec1fe3cd07ae0a22c3c32e87a1be1fe83df484f1f73 ]] || fail "15aa identity changed during acquisition"
[[ "$(shasum -a 256 "$aalog" | awk '{print $1}')" == 028fd54c869edcb98a8495c1bc3f0fdd8fff6b466837baa7c010247a09769eae ]] || fail "15aa lifecycle changed during acquisition"
[[ ! -e "$aaarm" && ! -L "$aaarm" ]] || fail "15aa arm appeared"
echo "15AB READ-ONLY ACQUISITION RETURNED: report actual symbol/disassembly availability, no posting"
