#!/bin/bash
# Disposable-VM-only AXAddToStage experiment. Build a separate app, not StageGuard.
# Usage: bash sg-fast-add.sh
# Optional argument: an already usable guest-only signing identity; default ad hoc.
set -eu
work="$HOME/Downloads/sg-m2-clean"
app="$work/probe.app"
fixture="$work/source.app"
mkdir "$work"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.cleanadd</string>
<key>CFBundleName</key><string>StageGuard Fast Add Probe</string>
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
let resultDirectory = "/tmp/sg-m2-clean"
do {
    try FileManager.default.createDirectory(atPath: resultDirectory, withIntermediateDirectories: true)
} catch {
    fputs("Cannot create result directory: \(error)\n", stderr)
    exit(1)
}
var transcript = ""
func log(_ line: String) {
    print(line)
    transcript += line + "\n"
    do {
        try transcript.write(toFile: resultDirectory + "/result", atomically: true, encoding: .utf8)
    } catch {
        fputs("Cannot write result: \(error)\n", stderr)
        exit(1)
    }
}
func fail(_ line: String) -> Never {
    log(line)
    exit(1)
}

guard CommandLine.arguments.count == 2,
      let target = UInt32(CommandLine.arguments[1]), target != 0 else {
    fail("Supply exact disposable source window ID.")
}
log("Clean probe target source window ID=\(target)")
guard AXIsProcessTrusted() else { fail("Accessibility unavailable for exact probe app.") }

// Let the tester leave Terminal and activate the disposable Notes destination.
let deadline = ProcessInfo.processInfo.systemUptime + 60
log("Waiting for Notes foreground (60 seconds maximum)")
var lastForeground = ""
var notesSince: TimeInterval?
func notesForeground() -> Bool {
    let app = NSWorkspace.shared.frontmostApplication
    let bundle = app?.bundleIdentifier ?? "unknown"
    let description = "bundle=\(bundle) pid=\(app?.processIdentifier ?? -1)"
    if description != lastForeground {
        log("Foreground " + description)
        lastForeground = description
    }
    return bundle.lowercased() == "com.apple.notes"
}
while true {
    let now = ProcessInfo.processInfo.systemUptime
    if notesForeground() {
        if notesSince == nil { notesSince = now }
        if let since = notesSince, now - since >= 2 { break }
    } else {
        notesSince = nil
    }
    if now >= deadline { fail("Notes foreground not observed for two continuous seconds.") }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
}

guard let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
      let row = rows.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == target }),
      let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "local.stageguard.experiment.cleansource" else {
    fail("Target ID does not currently resolve to the dedicated source app.")
}
let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
    ?? NSWorkspace.shared.runningApplications.first { $0.localizedName == "WindowManager" }
guard let manager else { fail("WindowManager unavailable.") }
let root = AXUIElementCreateApplication(manager.processIdentifier)
AXUIElementSetMessagingTimeout(root, 0.20)

func attribute(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, key as CFString, &value) == .success ? value : nil
}
var stack = [root]
var visited = 0
var matches: [AXUIElement] = []
while let e = stack.popLast() {
    visited += 1
    if visited > 400 { fail("AX tree traversal incomplete.") }
    if attribute(e, "AXRole") as? String == "AXButton" {
        var rawActions: CFArray?
        if AXUIElementCopyActionNames(e, &rawActions) == .success,
           let actions = rawActions as? [String], actions.contains("AXAddToStage"),
           let numbers = attribute(e, "AXWindowsIDs") as? [NSNumber] {
            let ids = Set(numbers.map { $0.uint32Value }.filter { $0 != 0 })
            log("Actionable strip group=\(ids.sorted())")
            if ids == Set([target]) { matches.append(e) }
        }
    }
    if let children = attribute(e, "AXChildren") as? [AXUIElement] {
        stack.append(contentsOf: children)
    }
}
guard matches.count == 1 else {
    fail("Exact singleton target match count=\(matches.count); no action performed.")
}
guard notesForeground() else {
    fail("Destination changed; no action performed.")
}
let result = AXUIElementPerformAction(matches[0], "AXAddToStage" as CFString)
log("AXAddToStage returned=\(result.rawValue); inspect desktop for actual grouping.")
SWIFT
swiftc "$work/probe.swift" -o "$app/Contents/MacOS/probe"
codesign --force --sign "${1:--}" "$app"

mkdir -p "$fixture/Contents/MacOS"
cat > "$fixture/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.cleansource</string>
<key>CFBundleName</key><string>StageGuard Disposable Source</string>
<key>CFBundleExecutable</key><string>source</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
cat > "$work/source.swift" <<'SWIFT'
import AppKit
import CoreGraphics

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 250, y: 250, width: 480, height: 320),
                      styleMask: [.titled, .closable, .miniaturizable, .resizable],
                      backing: .buffered, defer: false)
window.title = "StageGuard Disposable Source"
window.isReleasedWhenClosed = false
let label = NSTextField(labelWithString: "StageGuard M2 — disposable source")
label.frame = NSRect(x: 24, y: 220, width: 430, height: 40)
window.contentView?.addSubview(label)
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    let pid = ProcessInfo.processInfo.processIdentifier
    let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let ids = rows.compactMap { row -> UInt32? in
        guard (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 else { return nil }
        return (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value
    }
    let number = window.windowNumber
    let verified = number > 0 && number <= Int(UInt32.max) && ids.contains(UInt32(number))
    let report = "pid=\(pid) windowNumber=\(number) CGIDs=\(ids.sorted()) verified=\(verified)\n"
    try? report.write(toFile: "/tmp/sg-m2-source-id", atomically: true, encoding: .utf8)
    if window.isVisible { label.stringValue = "M2 source ID: \(number) — CG verified: \(verified)" }
}
app.run()
SWIFT
swiftc "$work/source.swift" -o "$fixture/Contents/MacOS/source"
codesign --force --sign - "$fixture"
echo "Built $fixture and $app"
echo "Launch source.app first. Read: cat /tmp/sg-m2-source-id"
echo "Probe requires its own normal Accessibility authorization, if applicable."
echo "Launch probe with exact verified source window ID and activate Notes."
echo "Result: cat /tmp/sg-m2-clean/result"
