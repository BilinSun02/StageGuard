#!/bin/bash
# 15as: one no-posting geometry contrast, no permission requests.
set -euo pipefail
fail() { echo "15AS BLOCKED: $*"; exit 2; }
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
[[ $# == 1 && "$1" == blank-point ]] || fail "expected blank-point after visually verifying harmless stationary Terminal point"
umask 077
check_paused
prior="$HOME/sg15an-preparation"
app="$prior/StageGuardSessionDispatchContrast.app"
bin="$app/Contents/MacOS/StageGuardSessionDispatchContrast"
[[ -d "$prior/15an-run-once" && ! -L "$prior/15an-run-once" && ! -e "$prior/runtime-arm" && ! -L "$prior/runtime-arm" && -f "$prior/lifecycle.log" && ! -L "$prior/lifecycle.log" ]] || fail "prior evidence state"
[[ "$(shasum -a 256 "$prior/lifecycle.log" | awk '{print $1}')" == 1dfda07cf26adf10e01367f6e95739cb2ddf089c0165d81e8e6ab9ecf3404598 ]] || fail "prior lifecycle digest"
grep -Fxq '15AN QUIET clean=false scope=dualObserved fixtureReady=true pointReady=false' "$prior/lifecycle.log" || fail "prior admission evidence"
grep -Fxq '15AN RESULT syntheticHandlerPass=false syntheticTapPass=false retirement=true fixtureClosed=true' "$prior/lifecycle.log" || fail "prior result"
codesign --verify --strict -R '=identifier "local.stageguard.sessiondispatchcontrast"' "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep -Fx 'CDHash=de939d9bce2d6757b35df3ba98f9b624153a7923'
[[ "$(shasum -a 256 "$bin" | awk '{print $1}')" == 809c6912249ebe23e1513cfc9e1592c8e97b010547ac9061cdc161392113be3f ]] || fail "prior executable digest"
if pgrep -fl '/StageGuardSessionDispatchContrast[.]app/Contents/MacOS/StageGuardSessionDispatchContrast($| )'; then fail "prior fixture running"; else [[ $? == 1 ]] || fail "process check unavailable"; fi
ao="$HOME/sg15ao-preparation"
[[ -d "$ao/15ao-run-once" && ! -L "$ao/15ao-run-once" && ! -e "$ao/runtime-arm" && ! -L "$ao/runtime-arm" && -f "$ao/lifecycle.log" && ! -L "$ao/lifecycle.log" ]] || fail "15ao prior evidence state"
[[ "$(shasum -a 256 "$ao/lifecycle.log" | awk '{print $1}')" == 855c522c62f9e946220f3319d9edc38fd50d0c6d993f5fa1d33c95f018e6d384 ]] || fail "15ao lifecycle digest"
grep -Fxq '15AO BLOCKED: placement clearance' "$ao/lifecycle.log" || fail "15ao prior verdict"
aq="$HOME/sg15aq-preparation"
[[ -d "$aq/15aq-run-once" && ! -L "$aq/15aq-run-once" && ! -e "$aq/runtime-arm" && ! -L "$aq/runtime-arm" && -f "$aq/lifecycle.log" && ! -L "$aq/lifecycle.log" ]] || fail "15aq evidence state"
[[ "$(shasum -a 256 "$aq/lifecycle.log" | awk '{print $1}')" == 7890d0fc684febedc1a6689a02803c28505bbc22fb88b6d4d430c423140ce04e ]] || fail "15aq lifecycle digest"
grep -Fxq '15AQ CONTROL received=3 order=down,drag,up invalid=false completeGesture=true' "$aq/lifecycle.log" || fail "15aq ordinary gesture"
grep -Fxq '15AQ COMPLETE samples=false,false,false controlGesture=true closed=true noPosting=true' "$aq/lifecycle.log" || fail "15aq completion"
work="$HOME/sg15as-preparation"
app="$work/StageGuardNativeHitContrast.app"
bin="$app/Contents/MacOS/StageGuardNativeHitContrast"
log="$work/lifecycle.log"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve existing evidence"
mkdir -m 700 "$work"
mkdir -p "$app/Contents/MacOS"
cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.stageguard.nativehitcontrast</string>
<key>CFBundleExecutable</key><string>StageGuardNativeHitContrast</string>
<key>CFBundleName</key><string>StageGuard Point Contrast</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
cat >"$work/main.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Darwin
// No event taps, event posting, permission requests, pointer warping or external window mutation.
let pid = ProcessInfo.processInfo.processIdentifier
let fm = FileManager.default
let work = fm.homeDirectoryForCurrentUser.appendingPathComponent("sg15as-preparation")
guard Thread.isMainThread, Bundle.main.bundleIdentifier == "local.stageguard.nativehitcontrast",
      fm.fileExists(atPath: work.appendingPathComponent("runtime-arm").path) else { exit(2) }
let fd = Darwin.open(work.appendingPathComponent("lifecycle.log").path,
    O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
guard fd >= 0 else { exit(2) }
let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
func report(_ s: String) {
    do { try output.write(contentsOf: Data((s + "\n").utf8)) }
    catch { exit(2) }
}
func run() -> Int32 {
    report("15AS START pid=\(pid) noPosting=true noPermissionRequests=true")
    let app = NSApplication.shared
    guard app.activationPolicy() == .accessory, app.windows.isEmpty, !app.isActive else {
        report("15AS BLOCKED: initial state"); return 2
    }
    app.finishLaunching()
    guard app.activationPolicy() == .accessory, app.windows.isEmpty, !app.isActive else {
        report("15AS BLOCKED: post-finish state"); return 2
    }
    // These are non-prompting observations only, not runtime admission.
    report("15AS PREFLIGHT listen=\(CGPreflightListenEventAccess()) post=\(CGPreflightPostEventAccess())")
    var fixtureWindow: NSWindow?
    let fixtureView = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    var fixturePoint: CGPoint?
    var fixtureFrame: NSRect?
    func windowReady() -> Bool {
        guard let window = fixtureWindow, let frame = fixtureFrame,
              let point = fixturePoint, let screen = NSScreen.screens.first,
              NSScreen.screens.count == 1,
              app.activationPolicy() == .accessory, app.isActive,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              window.isVisible, window.isKeyWindow, window.isOnActiveSpace,
              window.occlusionState.contains(.visible),
              window.windowNumber > 0, window.frame == frame,
              app.windows.filter({ $0.isVisible }).count == 1,
              window.contentView === fixtureView else { return false }
        let localCenter = NSPoint(x: fixtureView.bounds.midX, y: fixtureView.bounds.midY)
        let screenCenter = window.convertPoint(toScreen: fixtureView.convert(localCenter, to: nil))
        return abs(screenCenter.x - point.x) < 0.5 &&
            abs(screen.frame.maxY - screenCenter.y - point.y) < 0.5
    }
    // Replicate original predicate ordering and strict threshold; explain
    // first failure without logging unrelated window IDs, titles, or contents.
    func inspect(_ phase: String) -> Bool {
        guard windowReady(), let point = fixturePoint, let window = fixtureWindow else {
            report("15AS POINT phase=\(phase) result=false reason=windowReady"); return false
        }
        guard let cursor = CGEvent(source: nil)?.location else {
            report("15AS POINT phase=\(phase) result=false reason=cursorUnavailable"); return false
        }
        let dx = abs(cursor.x - point.x), dy = abs(cursor.y - point.y)
        let cursorOK = dx < 0.5 && dy < 0.5
        report("15AS GEOMETRY phase=\(phase) cursorOK=\(cursorOK) dx=\(dx) dy=\(dy)")
        let appKitPoint = window.convertPoint(toScreen: fixtureView.convert(
            NSPoint(x: fixtureView.bounds.midX, y: fixtureView.bounds.midY), to: nil))
        let hit = NSWindow.windowNumber(at: appKitPoint, belowWindowWithWindowNumber: 0)
        report("15AS NATIVE HIT phase=\(phase) positive=\(hit > 0) fixture=\(hit == window.windowNumber)")
        // Observe the remaining predicates independently even if cursor fails;
        // original aggregate decision still requires cursorOK.
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]], !rows.isEmpty else {
            report("15AS POINT phase=\(phase) result=false reason=windowListUnavailable cursorOK=\(cursorOK)"); return false
        }
        for (i, row) in rows.enumerated() {
            let bounds = (row[kCGWindowBounds as String] as? [String: Any])
                .flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
            let alpha = row[kCGWindowAlpha as String] as? NSNumber
            guard let bounds, let alpha else {
                report("15AS POINT phase=\(phase) result=false reason=rowMetadata rowIndex=\(i) boundsPresent=\(bounds != nil) alphaPresent=\(alpha != nil) cursorOK=\(cursorOK)")
                return false
            }
            if alpha.doubleValue <= 0 || !bounds.contains(point) { continue }
            let owner = row[kCGWindowOwnerPID as String] as? NSNumber
            let number = row[kCGWindowNumber as String] as? NSNumber
            let layer = row[kCGWindowLayer as String] as? NSNumber
            let own = owner?.int32Value == pid
            let exact = number?.intValue == window.windowNumber
            let normal = layer?.intValue == 0
            let candidateOK = own && exact && normal
            report("15AS CANDIDATE phase=\(phase) rowIndex=\(i) ownerPresent=\(owner != nil) numberPresent=\(number != nil) layerPresent=\(layer != nil) own=\(own) exactWindow=\(exact) normalLayer=\(normal)")
            report("15AS POINT phase=\(phase) result=\(cursorOK && candidateOK) reason=\(!cursorOK ? "cursorMismatch" : (candidateOK ? "ready" : "candidateMismatch"))")
            return cursorOK && candidateOK
        }
        report("15AS POINT phase=\(phase) result=false reason=noContainingRow cursorOK=\(cursorOK)")
        return false
    }
    guard let screen = NSScreen.screens.first, NSScreen.screens.count == 1,
          screen.frame.origin == .zero, CGDisplayBounds(CGMainDisplayID()).origin == .zero,
          abs(screen.frame.width - CGDisplayBounds(CGMainDisplayID()).width) < 0.5,
          abs(screen.frame.height - CGDisplayBounds(CGMainDisplayID()).height) < 0.5,
          screen.visibleFrame.width >= 440, screen.visibleFrame.height >= 320,
          let cursor = CGEvent(source: nil)?.location else {
        report("15AS BLOCKED: display or cursor setup"); return 2
    }
    let rect = NSRect(x: cursor.x - 160, y: screen.frame.maxY - cursor.y - 100,
                      width: 320, height: 200)
    let clear = screen.visibleFrame.contains(rect.insetBy(dx: -20, dy: -60))
    report("15AS CLEARANCE ready=\(clear) left=\(rect.minX - 20 - screen.visibleFrame.minX) right=\(screen.visibleFrame.maxX - rect.maxX - 20) bottom=\(rect.minY - 60 - screen.visibleFrame.minY) top=\(screen.visibleFrame.maxY - rect.maxY - 60)")
    guard clear else {
        report("15AS BLOCKED: placement clearance"); return 2
    }
    let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable],
        backing: .buffered, defer: false, screen: screen)
    window.isReleasedWhenClosed = false
    window.title = "StageGuard disposable geometry contrast - no posting"
    window.contentView = fixtureView
    fixtureWindow = window
    app.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    fixtureFrame = window.frame
    let center = window.convertPoint(toScreen: fixtureView.convert(
        NSPoint(x: fixtureView.bounds.midX, y: fixtureView.bounds.midY), to: nil))
    fixturePoint = CGPoint(x: center.x, y: screen.frame.maxY - center.y)
    if let point = fixturePoint {
        report("15AS PLACEMENT centerDeltaX=\(abs(point.x - cursor.x)) centerDeltaY=\(abs(point.y - cursor.y))")
    }
    func pump(_ seconds: Double) {
        let until = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < until {
            if let event = app.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.05),
                inMode: .default, dequeue: true) { app.sendEvent(event) }
            app.updateWindows()
        }
    }
    pump(1)
    let first = inspect("settled")
    pump(1)
    let second = inspect("plus1s")
    pump(2)
    let third = inspect("plus3s")
    // Two known own-window controls at the same screen point. No input is
    // generated, and only the new diagnostic's own overlay is mutated.
    var controlsOK = false
    if windowReady() {
        let point = window.convertPoint(toScreen: fixtureView.convert(
            NSPoint(x: fixtureView.bounds.midX, y: fixtureView.bounds.midY), to: nil))
        let overlay = NSWindow(contentRect: NSRect(x: point.x - 40, y: point.y - 40,
            width: 80, height: 80), styleMask: [.borderless], backing: .buffered,
            defer: false, screen: screen)
        overlay.isReleasedWhenClosed = false
        overlay.level = .floating
        overlay.isOpaque = true
        overlay.backgroundColor = .gray
        overlay.alphaValue = 1
        overlay.ignoresMouseEvents = false
        overlay.orderFront(nil)
        pump(0.3)
        func measure(_ phase: String) -> (fixture: Bool, overlay: Bool, healthy: Bool) {
            let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            let healthy = app.isActive && window.isKeyWindow && window.isVisible &&
                overlay.isVisible && overlay.windowNumber > 0 && overlay.frame.contains(point) &&
                NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            let result = (fixture: hit == window.windowNumber, overlay: hit == overlay.windowNumber, healthy: healthy)
            report("15AS HIT CONTROL phase=\(phase) fixture=\(result.fixture) overlay=\(result.overlay) healthy=\(healthy) ignoresMouse=\(overlay.ignoresMouseEvents)")
            return result
        }
        let intercepting = measure("intercepting")
        overlay.ignoresMouseEvents = true
        pump(0.3)
        let ignoring = measure("ignoring")
        overlay.orderOut(nil)
        overlay.close()
        pump(0.3)
        let restored = windowReady() &&
            NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window.windowNumber
        controlsOK = intercepting.healthy && intercepting.overlay && !intercepting.fixture &&
            ignoring.healthy && ignoring.fixture && !ignoring.overlay && restored
        report("15AS HIT CONTROLS exact=\(controlsOK) overlayClosed=\(!overlay.isVisible) fixtureHitAfterClose=\(restored)")
    } else {
        report("15AS HIT CONTROLS skipped: fixture readiness")
    }
    window.orderOut(nil)
    window.close()
    fixtureWindow = nil
    report("15AS COMPLETE samples=\(first),\(second),\(third) nativeControls=\(controlsOK) closed=\(app.windows.allSatisfy { !$0.isVisible }) noPosting=true")
    return 0
}
let result = run()
try? output.close()
exit(result)
SWIFT
plutil -lint "$app/Contents/Info.plist"
if ! xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/main.swift" -o "$bin" >"$work/compile.log" 2>&1; then cat "$work/compile.log"; fail "compile failed"; fi
codesign --force --sign - "$app"
codesign --verify --strict -R '=identifier "local.stageguard.nativehitcontrast"' "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep -E '^CDHash=|^Signature='
shasum -a 256 "$bin"
# Check exact clearance before consuming the launch marker. No window or post.
cat >"$work/clearance.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Darwin
guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Terminal",
      let screen = NSScreen.screens.first, NSScreen.screens.count == 1,
      screen.frame.origin == .zero, CGDisplayBounds(CGMainDisplayID()).origin == .zero,
      abs(screen.frame.width - CGDisplayBounds(CGMainDisplayID()).width) < 0.5,
      abs(screen.frame.height - CGDisplayBounds(CGMainDisplayID()).height) < 0.5,
      screen.visibleFrame.width >= 440, screen.visibleFrame.height >= 320,
      let cursor = CGEvent(source: nil)?.location else {
    print("15AS PRELAUNCH BLOCKED: Terminal/display/cursor"); exit(2)
}
let rect = NSRect(x: cursor.x - 160, y: screen.frame.maxY - cursor.y - 100, width: 320, height: 200)
let f = screen.visibleFrame
let clear = f.contains(rect.insetBy(dx: -20, dy: -60))
print("15AS PRELAUNCH CLEARANCE ready=\(clear) left=\(rect.minX - 20 - f.minX) right=\(f.maxX - rect.maxX - 20) bottom=\(rect.minY - 60 - f.minY) top=\(f.maxY - rect.maxY - 60)")
exit(clear ? 0 : 2)
SWIFT
xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/clearance.swift" -o "$work/clearance"
check_paused
"$work/clearance" | tee "$work/clearance.log"
mkdir -m 700 "$work/15as-run-once"
mkdir -m 700 "$work/runtime-arm"
trap 'rmdir "$work/runtime-arm" || true' EXIT
open -g -W "$app" &
opener=$!
start=$SECONDS
while kill -0 "$opener" 2>/dev/null; do
    if (( SECONDS - start >= 20 )); then
        [[ ! -f "$log" ]] || cat "$log"
        fail "wait exceeded 20s; no force termination or relaunch"
    fi
    sleep 0.2
done
rc=0
wait "$opener" || rc=$?
echo "15AS OPEN WAIT EXIT $rc (not app exit code)"
rmdir "$work/runtime-arm"
trap - EXIT
if pgrep -fl '/StageGuardNativeHitContrast[.]app/Contents/MacOS/StageGuardNativeHitContrast($| )'; then fail "fixture still running"; else [[ $? == 1 ]] || fail "process check unavailable"; fi
[[ -f "$log" && ! -L "$log" ]] || fail "missing lifecycle"
cat "$log"
stat -f 'mode=%Lp owner=%Su' "$log"
shasum -a 256 "$log" | awk '{printf "15AS LOG SHA256 ";for(i=1;i<=8;i++)printf "%s%s",substr($1,(i-1)*8+1,8),(i==8?"\n":" ")}'
check_paused
echo "15AS ACQUISITION RETURNED: no permission requests, taps or event posting"
