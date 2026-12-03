#!/bin/bash
# 15ai: isolated activation policy observation; no windows, taps or posts.
set -euo pipefail
fail() { echo "15AI BLOCKED: $*"; exit 2; }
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
umask 077
[[ $# == 0 ]] || fail "no arguments expected"
check_paused
prior="$HOME/sg15ah-preparation"
priorapp="$prior/StageGuardHandlerContrast.app"
priorbin="$priorapp/Contents/MacOS/StageGuardHandlerContrast"
[[ -f "$prior/complete" && -d "$prior/15ah-run-once" && ! -L "$prior/15ah-run-once" && ! -e "$prior/runtime-arm" && ! -L "$prior/runtime-arm" && -f "$prior/lifecycle.log" && ! -L "$prior/lifecycle.log" ]] || fail "prior evidence state"
codesign --verify --strict -R '=identifier "local.stageguard.handlercontrast"' "$priorapp"
codesign -dv --verbose=4 "$priorapp" 2>&1 | grep -Fx 'CDHash=002ab7370635d1707ab32de2d8e2b5042d7c9248'
[[ "$(shasum -a 256 "$priorbin" | awk '{print $1}')" == 86d5914f71df7a7387ed2cc357080975c8c4f773a195812945dacb5e5995ced7 ]] || fail "prior executable"
[[ "$(shasum -a 256 "$prior/lifecycle.log" | awk '{print $1}')" == bc9f6c7d6cbabc1bd0a89fd101ff130c66ca2dc38155dce3710c7f29d9c01721 ]] || fail "prior lifecycle digest"
grep -Fxq '15AH BLOCKED: accessory activation policy refused' "$prior/lifecycle.log" || fail "prior blocker"
cat "$prior/lifecycle.log"
work="$HOME/sg15ai-preparation"
app="$work/StageGuardActivationContrast.app"
bin="$app/Contents/MacOS/StageGuardActivationContrast"
log="$work/lifecycle.log"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve prior diagnostic"
mkdir -m 700 "$work"
mkdir -p "$app/Contents/MacOS"
cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.stageguard.activationcontrast</string>
<key>CFBundleExecutable</key><string>StageGuardActivationContrast</string>
<key>CFBundleName</key><string>StageGuard Activation Contrast</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
cat >"$work/main.swift" <<'SWIFT'
import AppKit
import Foundation
import Darwin
// No windows, activation request, event taps, event posting or permission requests.
let home = FileManager.default.homeDirectoryForCurrentUser
let dir = home.appendingPathComponent("sg15ai-preparation")
let arm = dir.appendingPathComponent("runtime-arm")
guard Bundle.main.bundleIdentifier == "local.stageguard.activationcontrast",
      Thread.isMainThread, FileManager.default.fileExists(atPath: arm.path) else { exit(2) }
let fd = Darwin.open(dir.appendingPathComponent("lifecycle.log").path,
    O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
guard fd >= 0 else { exit(2) }
let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
func report(_ s: String) {
    do { try output.write(contentsOf: Data((s + "\n").utf8)) }
    catch { exit(2) }
}
let app = NSApplication.shared
let initial = app.activationPolicy()
func state(_ label: String) {
    report("15AI \(label) policy=\(app.activationPolicy().rawValue) accessory=\(app.activationPolicy() == .accessory) windows=\(app.windows.count) active=\(app.isActive)")
}
report("15AI START pid=\(ProcessInfo.processInfo.processIdentifier) LSUIElement=\(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)")
state("INITIAL")
// Replicate exactly the original setter timing, observe result independently.
let changed = app.setActivationPolicy(.accessory)
report("15AI SETTER_BEFORE_FINISH result=\(changed)")
state("AFTER_SETTER")
guard app.windows.isEmpty else { report("15AI BLOCKED: unexpected window"); exit(2) }
app.finishLaunching()
state("AFTER_FINISH")
if app.activationPolicy() != .accessory && app.windows.isEmpty && !app.isActive {
    let retry = app.setActivationPolicy(.accessory)
    report("15AI SETTER_AFTER_FINISH result=\(retry)")
    state("AFTER_LATE_SETTER")
} else {
    report("15AI LATE_SETTER skipped")
}
let ready = app.activationPolicy() == .accessory && app.windows.isEmpty && !app.isActive
report("15AI COMPLETE initialAccessory=\(initial == .accessory) setterResult=\(changed) finalAccessoryWindowlessInactive=\(ready)")
try? output.close()
exit(ready ? 0 : 2)
SWIFT
plutil -lint "$app/Contents/Info.plist"
if ! xcrun swiftc -swift-version 5 -framework AppKit "$work/main.swift" -o "$bin" >"$work/compile.log" 2>&1; then
    cat "$work/compile.log"
    fail "compile failed"
fi
codesign --force --sign - "$app"
codesign --verify --strict -R '=identifier "local.stageguard.activationcontrast"' "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep -E '^CDHash=|^Signature='
shasum -a 256 "$bin"
check_paused
mkdir -m 700 "$work/15ai-run-once"
mkdir -m 700 "$work/runtime-arm"
trap 'rmdir "$work/runtime-arm" || true' EXIT
open -g -W "$app" &
opener=$!
start=$SECONDS
while kill -0 "$opener" 2>/dev/null; do
    if (( SECONDS - start >= 20 )); then
        [[ ! -f "$log" ]] || cat "$log"
        fail "launch wait exceeded 20s; do not force terminate or relaunch"
    fi
    sleep 0.2
done
rc=0
wait "$opener" || rc=$?
echo "15AI OPEN WAIT EXIT $rc (not app exit code)"
rmdir "$work/runtime-arm"
trap - EXIT
if pgrep -fl '/StageGuardActivationContrast[.]app/Contents/MacOS/StageGuardActivationContrast($| )'; then
    fail "probe still running"
fi
[[ -f "$log" && ! -L "$log" ]] || fail "missing lifecycle"
cat "$log"
stat -f 'mode=%Lp owner=%Su' "$log"
shasum -a 256 "$log" | awk '{printf "15AI LOG SHA256 ";for(i=1;i<=8;i++)printf "%s%s",substr($1,(i-1)*8+1,8),(i==8?"\n":" ")}'
check_paused
echo "15AI ACQUISITION RETURNED: no permissions, window creation or event posting"
