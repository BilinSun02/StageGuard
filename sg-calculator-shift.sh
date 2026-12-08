#!/bin/bash
# One-shot Calculator-to-Notes synthetic Shift-click control.
set -eu
work="$HOME/Downloads/sg-calculator-shift"
app="$work/calculatorshift.app"
if [ "${1:-}" = run ]; then
    open -b com.apple.calculator
    sleep 3
    open -b com.apple.Notes
    sleep 5
    open -g "$app"
    exit
fi
mkdir "$work"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.calculatorshift</string>
<key>CFBundleName</key><string>StageGuard Calculator Shift-click</string>
<key>CFBundleExecutable</key><string>probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
cat > "$work/probe.swift" <<'SWIFT'
import AppKit
import ApplicationServices

_ = NSApplication.shared
let directory = "/tmp/sg-calculator-shift"
try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
var lines: [String] = []
func log(_ s: String) {
    lines.append(s)
    print(s)
    try! (lines.joined(separator: "\n") + "\n").write(toFile: directory + "/result", atomically: true, encoding: .utf8)
}
func fail(_ s: String) -> Never { log(s); exit(1) }
func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attribute(e, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}
func frame(_ e: AXUIElement) -> CGRect? {
    guard let p = attribute(e, "AXPosition"), let s = attribute(e, "AXSize"),
          CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
          AXValueGetValue(s as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { return nil }
    return CGRect(origin: origin, size: size)
}
func ids(_ e: AXUIElement) -> Set<UInt32> {
    Set((attribute(e, "AXWindowsIDs") as? [NSNumber] ?? []).map { $0.uint32Value }.filter { $0 != 0 })
}
log("Calculator-to-Notes reveal and Shift-click control")
guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
    fail("Exact Shift-click app lacks Accessibility or event-posting permission.")
}
// Start only after Notes is foreground. No activation polling loop.
RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
guard let notes = NSWorkspace.shared.frontmostApplication,
      notes.bundleIdentifier?.lowercased() == "com.apple.notes" else {
    fail("Notes must be foreground at launch. No click.")
}
let notesPID = notes.processIdentifier
guard let calculator = NSWorkspace.shared.runningApplications.first(where: {
    $0.bundleIdentifier?.lowercased() == "com.apple.calculator"
}) else { fail("Calculator not running.") }
let pid = calculator.processIdentifier
guard let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
    fail("Window inventory unavailable.")
}
guard let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
    ?? NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "WindowManager" }) else {
    fail("WindowManager unavailable.")
}
let screen = CGDisplayBounds(CGMainDisplayID())
let system = AXUIElementCreateSystemWide()
AXUIElementSetMessagingTimeout(system, 0.20)
typealias Match = (AXUIElement, CGRect, Set<UInt32>)
func scan(_ label: String) -> [Match] {
    let root = AXUIElementCreateApplication(manager.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.20)
    let fresh = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let sourceIDs = Set(fresh.compactMap { item -> UInt32? in
        guard (item[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid else { return nil }
        return (item[kCGWindowNumber as String] as? NSNumber)?.uint32Value
    })
    var stack = [root]
    var matches: [Match] = []
    var count = 0
    var targetNodes = 0
    log("\(label) Calculator IDs=\(sourceIDs.sorted())")
    while let e = stack.popLast() {
        count += 1
        if count > 400 { fail("AX traversal incomplete; no click.") }
        let group = ids(e)
        if !group.isEmpty {
            log("\(label) group=\(group.sorted())")
            if !group.isDisjoint(with: sourceIDs) {
                targetNodes += 1
                if group.count == 1, group.isSubset(of: sourceIDs), let bounds = frame(e), bounds.width >= 12, bounds.height >= 12,
                   screen.contains(bounds) {
                    var hit: AXUIElement?
                    let rc = AXUIElementCopyElementAtPosition(system, Float(bounds.midX), Float(bounds.midY), &hit)
                    if rc == .success, let hit, CFEqual(hit, e) {
                        matches.append((e, bounds, group))
                    }
                }
            }
        }
        if let children = attribute(e, "AXChildren") as? [AXUIElement] { stack.append(contentsOf: children) }
    }
    log("\(label) visited=\(count) targetNodes=\(targetNodes) usableMatches=\(matches.count)")
    return matches
}
func idle() -> Bool {
    let state: CGEventSourceStateID = .combinedSessionState
    let modifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
    return CGEventSource.flagsState(state).intersection(modifiers).isEmpty &&
        !CGEventSource.buttonState(state, button: .left) &&
        !CGEventSource.buttonState(state, button: .right) &&
        !CGEventSource.buttonState(state, button: .center)
}
var matches = scan("before reveal")
if matches.count != 1 {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID, idle(),
          let source = CGEventSource(stateID: .privateState),
          let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                             mouseCursorPosition: CGPoint(x: screen.minX, y: screen.midY), mouseButton: .left) else {
        fail("Reveal unavailable; no click.")
    }
    move.flags = []
    move.post(tap: .cghidEventTap)
    log("Left-edge reveal move submitted")
    for i in 1...4 {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID, idle() else {
            fail("Foreground or input changed; no click.")
        }
        matches = scan("after reveal \(i)")
        if matches.count == 1 { break }
    }
}
guard matches.count == 1, let match = matches.first else {
    fail("No unique hit-tested Calculator-only group after bounded discovery; no click.")
}
let (button, thumbnail, selectedIDs) = match
log("Selected Calculator group=\(selectedIDs.sorted())")
let start = CGPoint(x: thumbnail.midX, y: thumbnail.midY)
func exactOwnerStillValid() -> Bool {
    guard let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
          let id = selectedIDs.first, selectedIDs.count == 1 else { return false }
    let matches = rows.filter { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
    return matches.count == 1 && (matches[0][kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && NSRunningApplication(processIdentifier: pid)?.bundleIdentifier?.lowercased() == "com.apple.calculator"
}
var hit: AXUIElement?
guard AXUIElementCopyElementAtPosition(system, Float(start.x), Float(start.y), &hit) == .success,
      let hit, CFEqual(hit, button), ids(button) == selectedIDs, exactOwnerStillValid(),
      NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID else {
    fail("Exact thumbnail is not the actual hit target, or destination changed. No click.")
}
guard let source = CGEventSource(stateID: .privateState),
      let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left),
      let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: start, mouseButton: .left),
      let release = CGEvent(keyboardEventSource: source, virtualKey: 56, keyDown: false) else {
    fail("Cannot allocate click events.")
}
for event in [down, up] {
    event.flags = [.maskShift]
    event.setIntegerValueField(.mouseEventClickState, value: 1)
}
log("Shift-click at \(start), two events with Shift flags plus release, tap=HID")
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID,
      exactOwnerStillValid(), idle() else {
    fail("Destination changed or mouse already held; no click.")
}
release.type = .flagsChanged
release.flags = []
down.post(tap: .cghidEventTap)
Thread.sleep(forTimeInterval: 0.08)
up.post(tap: .cghidEventTap)
release.post(tap: .cghidEventTap)
log("Shift-click submitted including mouse-up; native grouping not established.")
RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
log("Post-click foreground=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown")")
SWIFT
swiftc "$work/probe.swift" -o "$app/Contents/MacOS/probe"
codesign --force --sign - "$app"
echo "Built $app"
echo "Run after exact-app authorization: bash /tmp/sg-calculator-shift.sh run"
echo "Use ordinary exact-app Accessibility authorization if required."
echo "Result: cat /tmp/sg-calculator-shift/result"
