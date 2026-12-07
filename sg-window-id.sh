#!/bin/bash
# Read-only, guest-native TextEdit window metadata. No AX, screen images or signing.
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
    try? lines.joined(separator: "\n").appending("\n").write(toFile: output, atomically: true, encoding: .utf8)
}
func waitFor(_ bundle: String) -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + 60
    while ProcessInfo.processInfo.systemUptime < deadline {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle {
            Thread.sleep(forTimeInterval: 1)
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle { return true }
        }
        Thread.sleep(forTimeInterval: 0.25)
    }
    log("Timed out waiting for \(bundle)")
    return false
}
func inventory(_ label: String) -> Set<UInt32> {
    let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").map { $0.processIdentifier })
    log("\(label) TextEdit pids=\(pids.sorted())")
    guard let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
          let onscreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        log("CG window inventory unavailable")
        return []
    }
    let visible = Set(onscreen.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value })
    var ids = Set<UInt32>()
    for row in all {
        guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              pids.contains(pid),
              let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let bounds = row[kCGWindowBounds as String] as? [String: Any],
              let w = (bounds["Width"] as? NSNumber)?.doubleValue,
              let h = (bounds["Height"] as? NSNumber)?.doubleValue,
              w >= 100, h >= 80 else { continue }
        ids.insert(id)
        log("id=\(id) pid=\(pid) onScreenList=\(visible.contains(id)) width=\(Int(w)) height=\(Int(h))")
    }
    log("\(label) ids=\(ids.sorted())")
    return ids
}
log("Activate TextEdit within 60 seconds. Keep only the intended disposable document open if possible; do not close unrelated documents.")
guard waitFor("com.apple.TextEdit") else { exit(1) }
let before = inventory("TextEdit foreground")
log("Now activate Notes within 60 seconds.")
guard waitFor("com.apple.Notes") else { exit(1) }
let after = inventory("Notes foreground")
log("TextEdit IDs surviving switch=\(before.intersection(after).sorted())")
SWIFT
swiftc "$work/inventory.swift" -o "$work/inventory"
"$work/inventory"
