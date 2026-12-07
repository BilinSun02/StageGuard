#!/bin/bash
# One-shot synthetic drag experiment for the dedicated disposable source.
set -eu
work="$HOME/Downloads/sg-m2-drag-v2"
app="$work/drag2.app"
mkdir "$work"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.cleandrag2</string>
<key>CFBundleName</key><string>StageGuard Clean Drag V2</string>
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
let directory = "/tmp/sg-m2-drag-v2"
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
log("Clean drag v2 target=\(target)")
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
// Inspect all ID-bearing nodes, irrespective of role or advertised actions.
// A group may include ancillary windows of the dedicated source app,
// but never include windows of an unrelated process.
let sourceIDs = Set(rows.compactMap { item -> UInt32? in
    guard (item[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid else { return nil }
    return (item[kCGWindowNumber as String] as? NSNumber)?.uint32Value
})
log("Dedicated source-owned IDs=\(sourceIDs.sorted())")
let screen = CGDisplayBounds(CGMainDisplayID())
let system = AXUIElementCreateSystemWide()
AXUIElementSetMessagingTimeout(system, 0.20)
var stack = [root]
var matches: [(AXUIElement, CGRect, Set<UInt32>)] = []
var count = 0
var targetNodes = 0
while let e = stack.popLast() {
    count += 1
    if count > 400 { fail("AX traversal incomplete; no drag.") }
    let group = ids(e)
    if !group.isEmpty {
        let role = attribute(e, "AXRole") as? String ?? "unknown"
        var raw: CFArray?
        let actionResult = AXUIElementCopyActionNames(e, &raw)
        let actions = actionResult == .success ? (raw as? [String] ?? []) : []
        let bounds = frame(e)
        log("AX group=\(group.sorted()) role=\(role) actions=\(actions) frame=\(String(describing: bounds))")
        if group.contains(target) {
            targetNodes += 1
            if group.isSubset(of: sourceIDs), let bounds, bounds.width >= 12, bounds.height >= 12,
               screen.contains(bounds) {
                var hit: AXUIElement?
                let rc = AXUIElementCopyElementAtPosition(system, Float(bounds.midX), Float(bounds.midY), &hit)
                if rc == .success, let hit, CFEqual(hit, e) {
                    matches.append((e, bounds, group))
                } else {
                    log("Target node center hit not identical rc=\(rc.rawValue)")
                }
            } else {
                log("Target node includes unrelated/unresolved IDs or lacks usable frame")
            }
        }
    }
    if let children = attribute(e, "AXChildren") as? [AXUIElement] { stack.append(contentsOf: children) }
}
log("AX traversal visited=\(count) targetNodes=\(targetNodes) usableMatches=\(matches.count)")
guard matches.count == 1, let match = matches.first else {
    fail("No unique hit-tested source group; no drag.")
}
let (button, thumbnail, selectedIDs) = match
log("Selected source group=\(selectedIDs.sorted())")
let notesAX = AXUIElementCreateApplication(notesPID)
guard let focused = element(notesAX, "AXFocusedWindow"), let destination = frame(focused) else {
    fail("Notes destination frame unavailable.")
}
let start = CGPoint(x: thumbnail.midX, y: thumbnail.midY)
let end = CGPoint(x: destination.midX, y: destination.midY)
guard screen.contains(thumbnail), screen.contains(end), abs(end.x - start.x) >= 80 else {
    fail("Thumbnail or destination outside usable drag geometry.")
}
var hit: AXUIElement?
guard AXUIElementCopyElementAtPosition(system, Float(start.x), Float(start.y), &hit) == .success,
      let hit, CFEqual(hit, button), ids(button) == selectedIDs,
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
echo "Result: cat /tmp/sg-m2-drag-v2/result"
