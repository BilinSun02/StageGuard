#!/bin/bash
# SG-CONTROL-POLICY-11d-isolated: distinct ad hoc app; original remains running.
# No keychain private key, installed-bundle change, TCC change, or real recovery.
set -euo pipefail
work=/tmp/sg11d-isolated
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
app="$work/StageGuardNegativeProbe.app"
exe="$app/Contents/MacOS/StageGuard"
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
oldrev=b475c2fd3546af8767bc45fe727908796b0caa0b
log="$work/negative.log"
fail() { echo "ISOLATED BLOCKED: $*"; exit 2; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing field $2"; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
original() {
    local data result
    data="$("$work/inventory" original)"
    printf 'ORIGINAL INVENTORY\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 16667 ]] || fail "original singleton changed"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" == "$(cd -P "$old" && pwd -P)" ]] || fail "original path changed"
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat "$work/old-digest")" ]] || fail "original digest changed"
    result="$("$old/Contents/MacOS/StageGuard" --control status)" || fail "original status unconfirmed"
    printf '%s\n' "$result"
    for item in result=ok pid=16667 revision="$oldrev" mode=paused timerActive=false pending=false probeStopped=true; do field "$result" "$item"; done
}
target() {
    local data
    data="$("$work/inventory" probe)"
    printf 'PROBE INVENTORY\n%s\n' "$data"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 ]] || fail "probe singleton absent or ambiguous"
    pid="$(printf '%s\n' "$data" | sed -n '2p')"
    [[ "$pid" =~ ^[0-9]+$ && "$(printf '%s\n' "$data" | sed -n '3p')" == "$(cd -P "$app" && pwd -P)" ]] || fail "wrong probe target"
    [[ "$(digest "$exe")" == "$(cat "$work/probe-digest")" ]] || fail "probe digest changed"
}
zero() { [[ "$("$work/inventory" probe)" == 0 ]] || fail "probe is already running"; }
status() {
    local command="$1" mode="$2" result
    target
    result="$("$exe" --control "$command")" || fail "probe $command not confirmed"
    printf '%s\n' "$result"
    for item in result=ok command="$command" pid="$pid" revision="$(cat "$work/revision")" mode="$mode" pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$result" "$item"; done
    if [[ "$mode" == paused ]]; then field "$result" timerActive=false; field "$result" baselineReady=false
    else field "$result" timerActive=true; fi
    generation="$(printf '%s\n' "$result" | tr ' ' '\n' | sed -n 's/^generation=//p')"
    [[ "$generation" =~ ^[0-9]+$ ]] || fail "generation unavailable"
}
case "$1" in
prepare)
    cd -P "$root"
    while read -r expected path; do
        [[ "$(git hash-object "$path")" == "$expected" ]] || fail "source mismatch $path"
    done <<'BLOBS'
abd72ebb4dd8d106229ced1864cf68afc6697468 Sources/Policy.swift
052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 Sources/RecoverySessionPolicy.swift
bcd0a17b257ae899076afa77f4604d86ecde3fb6 Sources/RecoveryApprovalProvider.swift
5a59912a0edcd9dcba641a45245fe452a35fe5d2 Sources/MacStage.swift
9a6579a2febe795324598efe6b3c932142e2a022 Sources/main.swift
3a3240ad776e1a115a40cf5d513d817ff99407d4 Info.plist
BLOBS
    echo "VERIFY PASS: six exact base blobs"
    mkdir -m 700 "$work" || fail "scratch exists; preserve evidence"
    cat >"$work/inventory.swift" <<'SWIFT'
import AppKit
import LocalAuthentication
let arg = CommandLine.arguments.last
if arg == "biometrics" {
    let context = LAContext()
    var error: NSError?
    let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    context.invalidate()
    print("BIOMETRICS available=\(available) errorCode=\(error?.code ?? 0)")
    exit(available ? 3 : 0)
}
guard arg == "original" || arg == "probe" else { exit(2) }
let id = arg == "original" ? "local.stageguard" : "local.stageguard.negativeprobe"
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
print(apps.count)
if apps.count == 1, let app = apps.first, let bundle = app.bundleURL {
    print(app.processIdentifier)
    print(bundle.resolvingSymlinksInPath().path)
}
SWIFT
    xcrun swiftc -swift-version 5 -framework AppKit -framework LocalAuthentication "$work/inventory.swift" -o "$work/inventory"
    digest "$old/Contents/MacOS/StageGuard" >"$work/old-digest"
    original
    zero
    "$work/inventory" biometrics || fail "biometric availability not negative"
    # Derive new files only, exact checked substitutions.
    awk '
    $0 == "    static let identifier = \"local.stageguard\"" {
        print "    static let identifier = \"local.stageguard.negativeprobe\""; changed++; next
    }
    {print}
    END {if (changed != 1) exit 2}
    ' Sources/Policy.swift >"$work/Policy.swift"
    awk '
    $0 == "    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(\"Library/Logs/StageGuard.log\")" {
        print "    let url = URL(fileURLWithPath: \"/tmp/sg11d-isolated/negative.log\")"; logs++; next
    }
    $0 == "        timer.setEventHandler { [weak self] in self?.tick() }" {
        print "        timer.setEventHandler { } // diagnostic only: no polling work"; ticks++; next
    }
    /static let request = Notification.Name\("local.stageguard.test-control.request.v1"\)/ {
        sub(/local.stageguard.test-control.request.v1/, "local.stageguard.negativeprobe.test-control.request.v1"); requests++
    }
    /static let reply = Notification.Name\("local.stageguard.test-control.reply.v1"\)/ {
        sub(/local.stageguard.test-control.reply.v1/, "local.stageguard.negativeprobe.test-control.reply.v1"); replies++
    }
    /item.button\?\.title = value.preserves/ {
        print "        item.button?.title = \"SG11-TEST\""; titles++; next
    }
    /item.button\?\.toolTip = "StageGuard:/ {
        sub(/StageGuard:/, "SG11-TEST:")
    }
    {print}
    END {if (logs != 1 || ticks != 1 || requests != 1 || replies != 1 || titles != 1) exit 2}
    ' Sources/main.swift >"$work/main.swift"
    mkdir -p "$app/Contents/MacOS"
    cp Info.plist "$app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.stageguard.negativeprobe' "$app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set :CFBundleName StageGuardNegativeProbe' "$app/Contents/Info.plist"
    shasum -a 256 "$work/Policy.swift" Sources/RecoverySessionPolicy.swift Sources/RecoveryApprovalProvider.swift Sources/MacStage.swift "$work/main.swift" "$app/Contents/Info.plist" >"$work/source-manifest"
    revision="$(shasum -a 1 "$work/source-manifest" | awk '{print $1}')"
    sourcehash="$(digest "$work/source-manifest")"
    printf '%s\n' "$revision" >"$work/revision"
    cat >"$work/BuildProvenance.swift" <<SWIFT
let stageGuardBuildRevision = "$revision"
let stageGuardBuildRevisionSource = "instrumentedNegativeProbe"
let stageGuardBuildSourceSHA256 = "$sourcehash"
SWIFT
    xcrun swiftc -swift-version 5 -O -D STAGEGUARD_BUILD_PROVENANCE \
      -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework LocalAuthentication \
      "$work/Policy.swift" Sources/RecoverySessionPolicy.swift Sources/RecoveryApprovalProvider.swift Sources/MacStage.swift "$work/main.swift" "$work/BuildProvenance.swift" -o "$exe"
    codesign --force --sign - "$app"
    codesign --verify --strict --verbose=2 "$app"
    digest "$exe" >"$work/probe-digest"
    printf 'PROBE BASE=095a5bb7bd6fe6cb649544e502012de613ee79de INSTRUMENTED REVISION=%s DIGEST=%s\n' "$revision" "$(cat "$work/probe-digest")"
    original
    zero
    touch "$work/prepared"
    echo "PREPARE PASS: distinct ad hoc probe; original unchanged"
    ;;
launch)
    [[ -f "$work/prepared" && ! -e "$work/launch-started" ]] || fail "not prepared or launch already attempted"
    original; zero
    codesign --verify --strict "$app"
    [[ "$(digest "$exe")" == "$(cat "$work/probe-digest")" ]] || fail "probe digest mismatch"
    "$work/inventory" biometrics || fail "biometric availability not negative"
    touch "$work/launch-started"
    open -a "$app" --args --test-controls
    for n in 1 2 3 4 5 6 7 8; do sleep 1; [[ "$("$work/inventory" probe)" == 0 ]] || break; done
    status status paused
    grep -F "revisionSource=instrumentedNegativeProbe" "$log" || fail "probe provenance missing"
    original
    touch "$work/startup"
    echo "STARTUP PASS: distinct paused probe; original unchanged"
    ;;
controls)
    [[ -f "$work/startup" && ! -e "$work/menu-ready" ]] || fail "startup missing or controls already run"
    original
    status status paused
    set +e
    "$exe" --control preserve
    result=$?
    set -e
    [[ "$result" == 64 ]] || fail "unsupported control exit=$result"
    echo "UNSUPPORTED CLI EXIT=64"
    status observe observe
    status pause paused
    first="$generation"
    status pause paused
    [[ "$generation" -gt "$first" ]] || fail "Pause generation unchanged"
    status status paused
    "$work/inventory" biometrics || fail "biometric availability not negative"
    stat -f '%d:%i' "$log" >"$work/log-inode"
    stat -f '%z' "$log" >"$work/log-offset"
    printf '%s\n' "$generation" >"$work/menu-generation"
    touch "$work/menu-ready"
    echo "CONTROLS PASS: probe IPC; menu test ready"
    ;;
check)
    [[ -f "$work/menu-ready" && ! -e "$work/checked" ]] || fail "menu not ready or already checked"
    status status paused
    [[ "$generation" -gt "$(cat "$work/menu-generation")" ]] || fail "menu generation unchanged"
    [[ "$(stat -f '%d:%i' "$log")" == "$(cat "$work/log-inode")" ]] || fail "log replaced"
    offset="$(cat "$work/log-offset")"
    [[ "$(stat -f '%z' "$log")" -ge "$offset" ]] || fail "log truncated"
    tail -c "+$((offset+1))" "$log" >"$work/menu-log"
    grep -F 'Paused — awaiting recovery authentication' "$work/menu-log" || fail "request not observed"
    grep -F 'Paused — recovery authorization denied, unavailable or expired' "$work/menu-log" || fail "denial not observed"
    if grep -E 'Recovery activation committed|Recovery authorized|Native mutation token accounting failed' "$work/menu-log"; then fail "unexpected authorization/accounting fault"; fi
    status pause paused
    status status paused
    original
    touch "$work/checked"
    echo "CHECK PASS: real probe menu denial and IPC verified"
    ;;
pause)
    status pause paused
    status status paused
    echo "PAUSE PASS: distinct probe paused"
    ;;
finish)
    zero
    original
    echo "FINISH PASS: probe gone; original singleton unchanged"
    ;;
inspect)
    "$work/inventory" original
    "$work/inventory" probe
    ;;
*) fail "usage: prepare, launch, controls, check, pause, finish, inspect";;
esac
