#!/bin/bash
# 15aq: one no-posting geometry contrast, no permission requests.
set -euo pipefail
fail() { echo "15AQ BLOCKED: $*"; exit 2; }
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
ap="$HOME/sg15ap-preparation"
[[ -d "$ap/15ap-run-once" && ! -L "$ap/15ap-run-once" && ! -e "$ap/runtime-arm" && ! -L "$ap/runtime-arm" && -f "$ap/lifecycle.log" && ! -L "$ap/lifecycle.log" ]] || fail "15ap prior evidence state"
[[ "$(shasum -a 256 "$ap/lifecycle.log" | awk '{print $1}')" == c97fb725336539a647a18950856d819fe3a059ea2f21f3d56cbb892442e9048f ]] || fail "15ap lifecycle digest"
for phase in settled plus1s plus3s; do
    grep -Fxq "15AP GEOMETRY phase=$phase cursorOK=true dx=0.12109375 dy=0.36328125" "$ap/lifecycle.log" || fail "15ap geometry"
    grep -Fxq "15AP CANDIDATE phase=$phase rowIndex=0 ownerPresent=true numberPresent=true layerPresent=true own=false exactWindow=false normalLayer=false" "$ap/lifecycle.log" || fail "15ap candidate"
    grep -Fxq "15AP POINT phase=$phase result=false reason=candidateMismatch" "$ap/lifecycle.log" || fail "15ap predicate"
done
grep -Fxq '15AP COMPLETE samples=false,false,false closed=true noPosting=true' "$ap/lifecycle.log" || fail "15ap completion"
work="$HOME/sg15aq-preparation"
app="$work/StageGuardHitContrast.app"
bin="$app/Contents/MacOS/StageGuardHitContrast"
log="$work/lifecycle.log"
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve existing evidence"
mkdir -m 700 "$work"
mkdir -p "$app/Contents/MacOS"
cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.stageguard.hitcontrast</string>
<key>CFBundleExecutable</key><string>StageGuardHitContrast</string>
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
let work = fm.homeDirectoryForCurrentUser.appendingPathComponent("sg15aq-preparation")
guard Thread.isMainThread, Bundle.main.bundleIdentifier == "local.stageguard.hitcontrast",
      fm.fileExists(atPath: work.appendingPathComponent("runtime-arm").path) else { exit(2) }
let fd = Darwin.open(work.appendingPathComponent("lifecycle.log").path,
    O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
guard fd >= 0 else { exit(2) }
let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
func report(_ s: String) {
    do { try output.write(contentsOf: Data((s + "\n").utf8)) }
    catch { exit(2) }
}
// Count only left-button events in our own fixture, no raw event payload.
final class ClickView: NSView {
    var capture = false
    var kinds: [String] = []
    var invalid = false
    var upSeen = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func observe(_ kind: String, _ event: NSEvent) {
        guard capture else { invalid = true; return }
        if kinds.count >= 32 { invalid = true; return }
        if upSeen || event.window !== window ||
            !bounds.contains(convert(event.locationInWindow, from: nil)) { invalid = true }
        kinds.append(kind)
        if kind == "up" { upSeen = true }
    }
    override func mouseDown(with event: NSEvent) { observe("down", event) }
    override func mouseDragged(with event: NSEvent) { observe("drag", event) }
    override func mouseUp(with event: NSEvent) { observe("up", event) }
}
func run() -> Int32 {
    report("15AQ START pid=\(pid) noPosting=true noPermissionRequests=true")
    let app = NSApplication.shared
    guard app.activationPolicy() == .accessory, app.windows.isEmpty, !app.isActive else {
        report("15AQ BLOCKED: initial state"); return 2
    }
    app.finishLaunching()
    guard app.activationPolicy() == .accessory, app.windows.isEmpty, !app.isActive else {
        report("15AQ BLOCKED: post-finish state"); return 2
    }
    // These are non-prompting observations only, not runtime admission.
    report("15AQ PREFLIGHT listen=\(CGPreflightListenEventAccess()) post=\(CGPreflightPostEventAccess())")
    var fixtureWindow: NSWindow?
    let fixtureView = ClickView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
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
            report("15AQ POINT phase=\(phase) result=false reason=windowReady"); return false
        }
        guard let cursor = CGEvent(source: nil)?.location else {
            report("15AQ POINT phase=\(phase) result=false reason=cursorUnavailable"); return false
        }
        let dx = abs(cursor.x - point.x), dy = abs(cursor.y - point.y)
        let cursorOK = dx < 0.5 && dy < 0.5
        report("15AQ GEOMETRY phase=\(phase) cursorOK=\(cursorOK) dx=\(dx) dy=\(dy)")
        // Observe the remaining predicates independently even if cursor fails;
        // original aggregate decision still requires cursorOK.
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]], !rows.isEmpty else {
            report("15AQ POINT phase=\(phase) result=false reason=windowListUnavailable cursorOK=\(cursorOK)"); return false
        }
        // Read-only supplemental comparison. This is NOT an admission rule:
        // record first normal-layer candidate and exact fixture position separately.
        var firstNormal: Int? = nil
        var fixtureIndex: Int? = nil
        var incomplete = false
        for (i, row) in rows.enumerated() {
            guard let raw = row[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  let alpha = row[kCGWindowAlpha as String] as? NSNumber else {
                incomplete = true; continue
            }
            if alpha.doubleValue <= 0 || !bounds.contains(point) { continue }
            guard let owner = row[kCGWindowOwnerPID as String] as? NSNumber,
                  let number = row[kCGWindowNumber as String] as? NSNumber,
                  let layer = row[kCGWindowLayer as String] as? NSNumber else {
                incomplete = true; continue
            }
            if owner.int32Value == pid && number.intValue == window.windowNumber {
                fixtureIndex = i
            }
            if layer.intValue == 0 && firstNormal == nil {
                firstNormal = i
                report("15AQ NORMAL phase=\(phase) rowIndex=\(i) own=\(owner.int32Value == pid) exactWindow=\(number.intValue == window.windowNumber)")
            }
        }
        report("15AQ ORDER phase=\(phase) fixtureIndex=\(fixtureIndex ?? -1) firstNormalIndex=\(firstNormal ?? -1) incomplete=\(incomplete)")
        for (i, row) in rows.enumerated() {
            let bounds = (row[kCGWindowBounds as String] as? [String: Any])
                .flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
            let alpha = row[kCGWindowAlpha as String] as? NSNumber
            guard let bounds, let alpha else {
                report("15AQ POINT phase=\(phase) result=false reason=rowMetadata rowIndex=\(i) boundsPresent=\(bounds != nil) alphaPresent=\(alpha != nil) cursorOK=\(cursorOK)")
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
            let ownerPID = owner?.int32Value ?? -1
            let ownerBundle = ownerPID > 0 ?
                NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier ?? "unavailable" : "unavailable"
            report("15AQ BLOCKER phase=\(phase) ownerPID=\(ownerPID) ownerBundle=\(ownerBundle) layer=\(layer?.intValue ?? -999) alpha=\(alpha.doubleValue) width=\(bounds.width) height=\(bounds.height)")
            report("15AQ CANDIDATE phase=\(phase) rowIndex=\(i) ownerPresent=\(owner != nil) numberPresent=\(number != nil) layerPresent=\(layer != nil) own=\(own) exactWindow=\(exact) normalLayer=\(normal)")
            report("15AQ POINT phase=\(phase) result=\(cursorOK && candidateOK) reason=\(!cursorOK ? "cursorMismatch" : (candidateOK ? "ready" : "candidateMismatch"))")
            return cursorOK && candidateOK
        }
        report("15AQ POINT phase=\(phase) result=false reason=noContainingRow cursorOK=\(cursorOK)")
        return false
    }
    guard let screen = NSScreen.screens.first, NSScreen.screens.count == 1,
          screen.frame.origin == .zero, CGDisplayBounds(CGMainDisplayID()).origin == .zero,
          abs(screen.frame.width - CGDisplayBounds(CGMainDisplayID()).width) < 0.5,
          abs(screen.frame.height - CGDisplayBounds(CGMainDisplayID()).height) < 0.5,
          screen.visibleFrame.width >= 440, screen.visibleFrame.height >= 320,
          let cursor = CGEvent(source: nil)?.location else {
        report("15AQ BLOCKED: display or cursor setup"); return 2
    }
    let rect = NSRect(x: cursor.x - 160, y: screen.frame.maxY - cursor.y - 100,
                      width: 320, height: 200)
    let clear = screen.visibleFrame.contains(rect.insetBy(dx: -20, dy: -60))
    report("15AQ CLEARANCE ready=\(clear) left=\(rect.minX - 20 - screen.visibleFrame.minX) right=\(screen.visibleFrame.maxX - rect.maxX - 20) bottom=\(rect.minY - 60 - screen.visibleFrame.minY) top=\(screen.visibleFrame.maxY - rect.maxY - 60)")
    guard clear else {
        report("15AQ BLOCKED: placement clearance"); return 2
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
        report("15AQ PLACEMENT centerDeltaX=\(abs(point.x - cursor.x)) centerDeltaY=\(abs(point.y - cursor.y))")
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
    // Ordinary guest input only; no synthesized event or global observer.
    // Never require a click when the fixture is not positively visible and key.
    var controlExact = false
    if windowReady() && !fixtureView.invalid &&
        [CGMouseButton.left, .right, .center].allSatisfy({
            !CGEventSource.buttonState(.combinedSessionState, button: $0) &&
            !CGEventSource.buttonState(.hidSystemState, button: $0)
        }) {
        fixtureView.capture = true
        window.title = "CONTROL READY - click blank center once"
        report("15AQ CONTROL READY: one ordinary blank-center click")
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while ProcessInfo.processInfo.systemUptime < deadline && windowReady() &&
            !fixtureView.upSeen && !fixtureView.invalid {
            pump(0.05)
        }
        pump(0.3)
        fixtureView.capture = false
        let kinds = fixtureView.kinds
        controlExact = !fixtureView.invalid && kinds.count >= 2 &&
            kinds.first == "down" && kinds.last == "up" &&
            kinds.dropFirst().dropLast().allSatisfy { $0 == "drag" } &&
            windowReady() &&
            [CGMouseButton.left, .right, .center].allSatisfy {
                !CGEventSource.buttonState(.combinedSessionState, button: $0) &&
                !CGEventSource.buttonState(.hidSystemState, button: $0)
            }
        report("15AQ CONTROL received=\(kinds.count) order=\(kinds.joined(separator: ",")) invalid=\(fixtureView.invalid) completeGesture=\(controlExact)")
        _ = inspect("afterControl")
    } else {
        report("15AQ CONTROL skipped: fixture or idle prerequisite")
    }
    window.orderOut(nil)
    window.close()
    fixtureWindow = nil
    report("15AQ COMPLETE samples=\(first),\(second),\(third) controlGesture=\(controlExact) closed=\(app.windows.allSatisfy { !$0.isVisible }) noPosting=true")
    return 0
}
let result = run()
try? output.close()
exit(result)
SWIFT
plutil -lint "$app/Contents/Info.plist"
if ! xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/main.swift" -o "$bin" >"$work/compile.log" 2>&1; then cat "$work/compile.log"; fail "compile failed"; fi
codesign --force --sign - "$app"
codesign --verify --strict -R '=identifier "local.stageguard.hitcontrast"' "$app"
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
    print("15AQ PRELAUNCH BLOCKED: Terminal/display/cursor"); exit(2)
}
let rect = NSRect(x: cursor.x - 160, y: screen.frame.maxY - cursor.y - 100, width: 320, height: 200)
let f = screen.visibleFrame
let clear = f.contains(rect.insetBy(dx: -20, dy: -60))
print("15AQ PRELAUNCH CLEARANCE ready=\(clear) left=\(rect.minX - 20 - f.minX) right=\(f.maxX - rect.maxX - 20) bottom=\(rect.minY - 60 - f.minY) top=\(f.maxY - rect.maxY - 60)")
exit(clear ? 0 : 2)
SWIFT
xcrun swiftc -swift-version 5 -framework AppKit -framework CoreGraphics "$work/clearance.swift" -o "$work/clearance"
check_paused
"$work/clearance" | tee "$work/clearance.log"
mkdir -m 700 "$work/15aq-run-once"
mkdir -m 700 "$work/runtime-arm"
trap 'rmdir "$work/runtime-arm" || true' EXIT
echo "15AQ LAUNCH ONCE: hands off until exact CONTROL READY title, then one ordinary blank-center click"
open -g -W "$app" &
opener=$!
start=$SECONDS
while kill -0 "$opener" 2>/dev/null; do
    if (( SECONDS - start >= 40 )); then
        [[ ! -f "$log" ]] || cat "$log"
        fail "wait exceeded 40s; no force termination or relaunch"
    fi
    sleep 0.2
done
rc=0
wait "$opener" || rc=$?
echo "15AQ OPEN WAIT EXIT $rc (not app exit code)"
rmdir "$work/runtime-arm"
trap - EXIT
if pgrep -fl '/StageGuardHitContrast[.]app/Contents/MacOS/StageGuardHitContrast($| )'; then fail "fixture still running"; else [[ $? == 1 ]] || fail "process check unavailable"; fi
[[ -f "$log" && ! -L "$log" ]] || fail "missing lifecycle"
cat "$log"
stat -f 'mode=%Lp owner=%Su' "$log"
shasum -a 256 "$log" | awk '{printf "15AQ LOG SHA256 ";for(i=1;i<=8;i++)printf "%s%s",substr($1,(i-1)*8+1,8),(i==8?"\n":" ")}'
check_paused
echo "15AQ ACQUISITION RETURNED: no permission requests, taps or event posting"
