#!/bin/bash
# One-shot synthetic drag experiment for the dedicated disposable source.
set -eu
work="$HOME/Downloads/sg-m2-drag"
app="$work/probe.app"
mkdir "$work"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.cleandrag</string>
<key>CFBundleName</key><string>StageGuard Clean Drag Probe</string>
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
let directory = "/tmp/sg-m2-drag"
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
guard CommandLine.arguments.count == 2, let target = UInt32(CommandLine.arguments[1]), target != 0 else {
    fail("Supply the current verified dedicated source ID.")
}
log("Clean drag target=\(target)")
guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
    fail("Exact drag app lacks Accessibility or event-posting permission.")
}
// Start only after Notes is foreground. No activation polling loop.
RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
guard let notes = NSWorkspace.shared.frontmostApplication,
      notes.bundleIdentifier?.lowercased() == "com.apple.notes" else {
    fail("Notes must be foreground at launch. No drag.")
}
let notesPID = notes.processIdentifier
guard let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
      let row = rows.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == target }),
      let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "local.stageguard.experiment.cleansource" else {
    fail("Target does not resolve to the dedicated source.")
}
guard let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
    ?? NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "WindowManager" }) else {
    fail("WindowManager unavailable.")
}
let root = AXUIElementCreateApplication(manager.processIdentifier)
AXUIElementSetMessagingTimeout(root, 0.20)
var stack = [root]
var matches: [AXUIElement] = []
var count = 0
while let e = stack.popLast() {
    count += 1
    if count > 400 { fail("AX traversal incomplete.") }
    if attribute(e, "AXRole") as? String == "AXButton", ids(e) == Set([target]) {
        var actions: CFArray?
        if AXUIElementCopyActionNames(e, &actions) == .success,
           (actions as? [String])?.contains("AXAddToStage") == true {
            matches.append(e)
        }
    }
    if let children = attribute(e, "AXChildren") as? [AXUIElement] { stack.append(contentsOf: children) }
}
guard matches.count == 1, let button = matches.first, let thumbnail = frame(button),
      thumbnail.width >= 12, thumbnail.height >= 12 else {
    fail("Exact actionable singleton thumbnail unavailable; matches=\(matches.count)")
}
let notesAX = AXUIElementCreateApplication(notesPID)
guard let focused = element(notesAX, "AXFocusedWindow"), let destination = frame(focused) else {
    fail("Notes destination frame unavailable.")
}
let start = CGPoint(x: thumbnail.midX, y: thumbnail.midY)
let end = CGPoint(x: destination.midX, y: destination.midY)
let screen = CGDisplayBounds(CGMainDisplayID())
guard screen.contains(thumbnail), screen.contains(end), abs(end.x - start.x) >= 80 else {
    fail("Thumbnail or destination outside usable drag geometry.")
}
let system = AXUIElementCreateSystemWide()
AXUIElementSetMessagingTimeout(system, 0.20)
var hit: AXUIElement?
guard AXUIElementCopyElementAtPosition(system, Float(start.x), Float(start.y), &hit) == .success,
      let hit, CFEqual(hit, button), ids(button) == Set([target]),
      NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID else {
    fail("Exact thumbnail is not the actual hit target, or destination changed. No drag.")
}
guard let source = CGEventSource(stateID: .privateState),
      let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left),
      let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: end, mouseButton: .left) else {
    fail("Cannot allocate drag events.")
}
var events = [down]
for i in 1...24 {
    let fraction = CGFloat(i) / 24
    let point = CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
    guard let event = CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left) else {
        fail("Cannot allocate drag motion.")
    }
    events.append(event)
}
events.append(up)
for event in events {
    event.flags = []
    event.setIntegerValueField(.mouseEventClickState, value: 1)
}
log("Drag start=\(start) end=\(end) events=\(events.count) tap=session")
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID,
      !CGEventSource.buttonState(.combinedSessionState, button: .left) else {
    fail("Destination changed or mouse already held; no drag.")
}
for (index, event) in events.enumerated() {
    if index > 0 { Thread.sleep(forTimeInterval: 0.025) }
    event.post(tap: .cgSessionEventTap)
}
log("Drag submitted including mouse-up; native grouping not established.")
RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
log("Post-drag foreground=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown")")
SWIFT
swiftc "$work/probe.swift" -o "$app/Contents/MacOS/probe"
codesign --force --sign - "$app"
echo "Built $app"
echo "Use ordinary exact-app Accessibility authorization if required."
echo "Result: cat /tmp/sg-m2-drag/result"
