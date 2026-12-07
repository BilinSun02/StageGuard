#!/bin/bash
# One-shot AXAddToStage then AXPress materialization experiment.
set -eu
work="$HOME/Downloads/sg-live-press"
app="$work/livepress.app"
if [ "${1:-}" = run ]; then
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
<key>CFBundleIdentifier</key><string>local.stageguard.experiment.livepress</string>
<key>CFBundleName</key><string>StageGuard Live Group Press</string>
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
let directory = "/tmp/sg-live-press"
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
func ids(_ e: AXUIElement) -> Set<UInt32> {
    Set((attribute(e, "AXWindowsIDs") as? [NSNumber] ?? []).map { $0.uint32Value }.filter { $0 != 0 })
}
log("Live group AXAddToStage / AXPress experiment")
guard AXIsProcessTrusted() else { fail("Accessibility unavailable.") }
RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
guard let notes = NSWorkspace.shared.frontmostApplication,
      notes.bundleIdentifier?.lowercased() == "com.apple.notes" else {
    fail("Notes must be foreground; no action.")
}
let notesPID = notes.processIdentifier
let allowed = ["com.apple.calculator", "com.apple.dictionary", "com.apple.weather", "com.apple.reminders",
               "local.stageguard.experiment.cleansource"]
guard let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
    ?? NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "WindowManager" }) else {
    fail("WindowManager unavailable.")
}
func owners() -> [UInt32: String] {
    let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var map: [UInt32: String] = [:]
    for row in rows {
        if let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
           let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
           let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier {
            map[id] = bundle.lowercased()
        }
    }
    return map
}
typealias Candidate = (element: AXUIElement, ids: Set<UInt32>, owner: String, rank: Int, actions: [String])
func scan(_ label: String) -> [Candidate] {
    let map = owners()
    let root = AXUIElementCreateApplication(manager.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.20)
    var stack = [root]
    var candidates: [Candidate] = []
    var visited = 0
    while let e = stack.popLast() {
        visited += 1
        if visited > 400 { fail("Incomplete AX traversal; stopping.") }
        let group = ids(e)
        if !group.isEmpty {
            let names = group.sorted().map { "\($0):\(map[$0] ?? "unresolved")" }
            var raw: CFArray?
            let rc = AXUIElementCopyActionNames(e, &raw)
            let actions = rc == .success ? raw as? [String] ?? [] : []
            log("\(label) group=\(names) actions=\(actions)")
            let bundleSet = Set(group.map { map[$0] ?? "unresolved" })
            if bundleSet.count == 1, let bundle = bundleSet.first,
               let rank = allowed.firstIndex(of: bundle),
               (actions.contains("AXAddToStage") || actions.contains("AXPress")) {
                candidates.append((e, group, bundle, rank, actions))
            }
        }
        if let children = attribute(e, "AXChildren") as? [AXUIElement] {
            stack.append(contentsOf: children)
        }
    }
    log("\(label) visited=\(visited) candidates=\(candidates.count)")
    return candidates
}
let candidates = scan("before").filter { $0.actions.contains("AXAddToStage") && $0.actions.contains("AXPress") }.sorted { $0.rank < $1.rank }
guard let choice = candidates.first else { fail("No permitted exposed group; no action.") }
guard candidates.filter({ $0.rank == choice.rank }).count == 1 else {
    fail("Ambiguous preferred group; no action.")
}
let current = owners()
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == notesPID,
      ids(choice.element) == choice.ids,
      choice.ids.allSatisfy({ current[$0] == choice.owner }) else {
    fail("Destination or exact source membership changed; no action.")
}
func checkpoint(_ label: String) {
    log("\(label) foreground=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown")")
    let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    for id in choice.ids.sorted() {
        if let row = rows.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }) {
            log("\(label) id=\(id) bounds=\(row[kCGWindowBounds as String] ?? "unavailable") onScreen=\(row[kCGWindowIsOnscreen as String] ?? "unknown")")
        } else {
            log("\(label) id=\(id) absent from CG")
        }
    }
}
log("Selected owner=\(choice.owner) ids=\(choice.ids.sorted())")
checkpoint("before add")
let result = AXUIElementPerformAction(choice.element, "AXAddToStage" as CFString)
log("AXAddToStage returned=\(result.rawValue)")
RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
checkpoint("after add")
let after = scan("after add")
let matching = after.filter { $0.ids == choice.ids && $0.owner == choice.owner && $0.actions.contains("AXPress") }
let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased()
if result == .success, matching.count == 1, let fresh = matching.first,
   front == "com.apple.notes" || front == choice.owner,
   ids(fresh.element) == choice.ids {
    // A still-exposed exact group is the trigger for this exploratory press.
    // CG bounds are logged, not treated as independent membership evidence.
    let press = AXUIElementPerformAction(fresh.element, "AXPress" as CFString)
    log("AXPress returned=\(press.rawValue)")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
    checkpoint("after press")
} else {
    log("AXPress not attempted: add failed, exact group no longer exposed, or unexpected foreground.")
}
let finalFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased()
if finalFront == choice.owner {
    log("Restore Notes activation accepted=\(notes.activate(options: []))")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
} else if finalFront != "com.apple.notes" {
    fail("Unexpected foreground; no focus restoration.")
}
checkpoint("final")
_ = scan("final")
log("DONE: inspect visible coexistence; API return and CG bounds are not grouping proof.")

SWIFT
swiftc "$work/probe.swift" -o "$app/Contents/MacOS/probe"
codesign --force --sign - "$app"
echo "Built $app"
echo "Run after exact-app authorization: bash /tmp/sg-live-press.sh run"
echo "Use ordinary exact-app Accessibility authorization if required."
echo "Result: cat /tmp/sg-live-press/result"
