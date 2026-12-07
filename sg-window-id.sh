#!/bin/bash
# Read-only guest window metadata. No AX, screenshots, signing or permission changes.
set -eu
work=$(mktemp -d /tmp/sg-window-id.XXXXXX)
trap 'rm -rf "$work"' EXIT
cat > "$work/inventory.swift" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation

let output = "/tmp/sg-window-id-result"
var lines = [String]()
func log(_ line: String) {
    lines.append(line)
    print(line)
    do {
        try (lines.joined(separator: "\n") + "\n").write(toFile: output, atomically: true, encoding: .utf8)
    } catch {
        fputs("Cannot write result: \(error)\n", stderr)
        exit(1)
    }
}
func inventory() -> String {
    let front = NSWorkspace.shared.frontmostApplication
    let pids = Set(NSWorkspace.shared.runningApplications.filter {
        $0.bundleIdentifier?.lowercased() == "com.apple.textedit" ||
        $0.localizedName?.lowercased() == "textedit"
    }.map { $0.processIdentifier })
    var result = ["front=\(front?.bundleIdentifier ?? front?.localizedName ?? "unknown") pid=\(front?.processIdentifier ?? -1) TextEditPIDs=\(pids.sorted())"]
    guard let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return (result + ["CG inventory unavailable"]).joined(separator: "\n")
    }
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    let visible = onScreen.map { rows in Set(rows.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }) }
    var count = 0
    for row in all {
        guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
        let owner = (row[kCGWindowOwnerName as String] as? String) ?? ""
        guard pids.contains(pid) || owner.lowercased() == "textedit" else { continue }
        count += 1
        let layer = (row[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
        let bounds = row[kCGWindowBounds as String] as? [String: Any] ?? [:]
        let w = (bounds["Width"] as? NSNumber)?.intValue ?? -1
        let h = (bounds["Height"] as? NSNumber)?.intValue ?? -1
        let shown = visible.map { String($0.contains(id)) } ?? "unknown"
        result.append("id=\(id) pid=\(pid) layer=\(layer) onScreenList=\(shown) width=\(w) height=\(h)")
    }
    if count == 0 { result.append("No TextEdit CG rows") }
    return result.joined(separator: "\n")
}
log("READY: sampling for 45 seconds. Activate TextEdit, wait 5 seconds, activate Notes, wait 5 seconds. No foreground gate.")
let start = ProcessInfo.processInfo.systemUptime
var last = ""
while ProcessInfo.processInfo.systemUptime - start < 45 {
    let current = inventory()
    if current != last {
        let elapsed = Int(ProcessInfo.processInfo.systemUptime - start)
        log("t=\(elapsed)s\n" + current)
        last = current
    }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
}
log("DONE")
SWIFT
swiftc "$work/inventory.swift" -o "$work/inventory"
"$work/inventory"
