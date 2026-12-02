#!/bin/bash
# SG-CONTROL-POLICY-11c: inventory only; no app launch/quit/re-sign/install.
# Existing --control status is read-only for engine behavior but logs a snapshot.
set -euo pipefail
work="$(mktemp -d /tmp/sg11-singleton.XXXXXX)"
echo "PREFLIGHT DIRECTORY=$work"
candidate=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de/build/StageGuard.app
cat >"$work/inventory.swift" <<'SWIFT'
import AppKit
import Foundation
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.stageguard").filter { !$0.isTerminated }
guard apps.count == 1, let app = apps.first, let bundle = app.bundleURL, let executable = app.executableURL else {
    fputs("PREFLIGHT BLOCKED: running StageGuard count=\(apps.count)\n", stderr)
    exit(2)
}
print(app.processIdentifier)
print(bundle.path)
print(executable.path)
SWIFT
xcrun swiftc -swift-version 5 -framework AppKit "$work/inventory.swift" -o "$work/inventory"
"$work/inventory" >"$work/before"
pid="$(sed -n '1p' "$work/before")"
old="$(sed -n '2p' "$work/before")"
exe="$(sed -n '3p' "$work/before")"
printf 'CURRENT PID=%s BUNDLE=%s EXECUTABLE=%s\n' "$pid" "$old" "$exe"
[[ "$pid" == 16667 ]] || { echo "PREFLIGHT BLOCKED: existing PID changed"; exit 2; }
[[ "$exe" == "$old/Contents/MacOS/StageGuard" && -x "$exe" && -d "$candidate" ]] || { echo "PREFLIGHT BLOCKED: unexpected executable or missing candidate"; exit 2; }
[[ "$(cd -P "$old" && pwd -P)" != "$(cd -P "$candidate" && pwd -P)" ]] || { echo "PREFLIGHT BLOCKED: candidate equals installed bundle"; exit 2; }
echo "CURRENT STATUS BEFORE"
"$exe" --control status >"$work/status-before"
cat "$work/status-before"
for field in result=ok mode=paused pid=16667 revision=b475c2fd3546af8767bc45fe727908796b0caa0b baselineReady=false timerActive=false pending=false probeStopped=true; do
    grep -Eq "(^| )$field( |$)" "$work/status-before" || { echo "PREFLIGHT BLOCKED: status missing $field"; exit 2; }
done
for bundle in "$old" "$candidate"; do
    printf 'BUNDLE INSPECT=%s\n' "$bundle"
    codesign --verify --strict --verbose=2 "$bundle"
    codesign -d -r- --verbose=4 "$bundle" 2>&1
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$bundle/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$bundle/Contents/Info.plist"
    shasum -a 256 "$bundle/Contents/MacOS/StageGuard"
done
echo "CURRENT AVAILABLE SIGNING IDENTITIES"
security find-identity -v -p codesigning
echo "CURRENT STATUS AFTER"
"$exe" --control status >"$work/status-after"
cat "$work/status-after"
for field in result=ok mode=paused pid=16667 revision=b475c2fd3546af8767bc45fe727908796b0caa0b baselineReady=false timerActive=false pending=false probeStopped=true; do
    grep -Eq "(^| )$field( |$)" "$work/status-after" || { echo "PREFLIGHT BLOCKED: final status missing $field"; exit 2; }
done
"$work/inventory" >"$work/after"
cmp "$work/before" "$work/after" || { echo "PREFLIGHT BLOCKED: running identity changed"; exit 2; }
echo "PREFLIGHT PASS: original singleton unchanged; candidate inventory collected"
echo "PREFLIGHT EXIT=0"
