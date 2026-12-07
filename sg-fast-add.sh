#!/bin/bash
# Disposable-VM-only AXAddToStage experiment. Build a separate app, not StageGuard.
# Usage: bash sg-fast-add.sh
# Optional argument: an already usable guest-only signing identity.
set -eu
work=/tmp/sg-fast-add
app="$work/probe.app"
mkdir "$work"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.fastadd</string>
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

var transcript = ""
func log(_ line: String) {
    print(line)
    transcript += line + "\n"
    do {
        try transcript.write(toFile: "/tmp/sg-fast-add/result", atomically: true, encoding: .utf8)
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
    fail("Supply exact disposable TextEdit window ID.")
}
log("Target TextEdit window ID=\(target)")
guard AXIsProcessTrusted() else { fail("Accessibility unavailable for exact probe app.") }

// Let the tester leave Terminal and activate the disposable Notes destination.
let deadline = ProcessInfo.processInfo.systemUptime + 45
log("Waiting for Notes foreground (45 seconds maximum)")
while NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.Notes" {
    if ProcessInfo.processInfo.systemUptime >= deadline { fail("Notes not activated.") }
    Thread.sleep(forTimeInterval: 0.25)
}
Thread.sleep(forTimeInterval: 2)
guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Notes" else {
    fail("Notes is no longer foreground.")
}

guard let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
      let row = rows.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == target }),
      let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.TextEdit" else {
    fail("Target ID does not currently resolve to TextEdit.")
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
guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Notes" else {
    fail("Destination changed; no action performed.")
}
let result = AXUIElementPerformAction(matches[0], "AXAddToStage" as CFString)
log("AXAddToStage returned=\(result.rawValue); inspect desktop for actual grouping.")
SWIFT
swiftc "$work/probe.swift" -o "$app/Contents/MacOS/probe"
codesign --force --sign "${1:-stageguard local development}" "$app"
echo "Built $app"
echo "Grant Accessibility to this exact app if required."
echo "Launch with: open /tmp/sg-fast-add/probe.app --args WINDOWID"
echo "Then activate Notes. Read: cat /tmp/sg-fast-add/result"
