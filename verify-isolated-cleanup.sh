#!/bin/bash
# SG-CONTROL-POLICY-11e isolated cleanup fallback; normal termination only.
set -euo pipefail
base=/tmp/sg11d-isolated
app="$base/StageGuardNegativeProbe.app"
exe="$app/Contents/MacOS/StageGuard"
state=/tmp/sg11e-retry
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
expected_pid=20582
expected_revision=e0284e57f1b5c69e787cd1d4a4d46af3bbfec4b1
expected_digest=2969ed724c0ed96bde59e242b9a3f96b95fa841aebc03dd5f8cb66c6267d1c29
fail() { echo "CLEANUP BLOCKED: $*"; exit 2; }
field() { printf '%s\n' "$1" | grep -Eq "(^| )$2( |$)" || fail "missing status field $2"; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
[[ "$(cat "$state/pid")" == "$expected_pid" && -f "$state/startup" && -f "$state/menu-ready" ]] || fail "unexpected prior trial state"
[[ "$(digest "$exe")" == "$expected_digest" ]] || fail "probe digest changed"
[[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat "$base/old-digest")" ]] || fail "original digest changed"
codesign --verify --strict "$app" || fail "probe signature invalid"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == local.stageguard.negativeprobe ]] || fail "probe bundle ID changed"
work="$(mktemp -d /tmp/sg11e-quit.XXXXXX)"
echo "CLEANUP EVIDENCE=$work"
cat >"$work/terminate.swift" <<'SWIFT'
import AppKit
import Foundation
func sameFile(_ a: URL?, _ b: URL) -> Bool {
    guard let a,
          let x = try? FileManager.default.attributesOfItem(atPath: a.resolvingSymlinksInPath().path),
          let y = try? FileManager.default.attributesOfItem(atPath: b.resolvingSymlinksInPath().path),
          let xd = x[.systemNumber] as? NSNumber, let yd = y[.systemNumber] as? NSNumber,
          let xi = x[.systemFileNumber] as? NSNumber, let yi = y[.systemFileNumber] as? NSNumber else { return false }
    return xd == yd && xi == yi
}
func unique(_ id: String, pid: pid_t, path: String) -> NSRunningApplication? {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
    let bundle = URL(fileURLWithPath: path)
    let executable = bundle.appendingPathComponent("Contents/MacOS/StageGuard")
    guard apps.count == 1, let app = apps.first, app.processIdentifier == pid,
          sameFile(app.bundleURL, bundle), sameFile(app.executableURL, executable) else { return nil }
    return app
}
let oldPath = "/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app"
let probePath = "/tmp/sg11d-isolated/StageGuardNegativeProbe.app"
guard unique("local.stageguard", pid: 16667, path: oldPath) != nil,
      let probe = unique("local.stageguard.negativeprobe", pid: 20582, path: probePath) else {
    print("CLEANUP BLOCKED: running identity mismatch"); exit(2)
}
guard CommandLine.arguments.last == "terminate" else {
    print("IDENTITY PASS: exact original and probe"); exit(0)
}
guard probe.terminate() else {
    print("CLEANUP BLOCKED: normal termination request not accepted"); exit(2)
}
print("NORMAL TERMINATION REQUEST ACCEPTED: PID 20582")
SWIFT
xcrun swiftc -swift-version 5 -framework AppKit "$work/terminate.swift" -o "$work/terminate"
"$work/terminate" inspect
original="$("$old/Contents/MacOS/StageGuard" --control status)"
printf '%s\n' "$original"
for item in result=ok pid=16667 revision=b475c2fd3546af8767bc45fe727908796b0caa0b mode=paused timerActive=false pending=false probeStopped=true; do field "$original" "$item"; done
snapshot="$("$exe" --control status)"
printf '%s\n' "$snapshot"
for item in result=ok pid="$expected_pid" revision="$expected_revision" mode=paused baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do field "$snapshot" "$item"; done
"$work/terminate" terminate
for n in 1 2 3 4 5 6 7 8; do
    sleep 1
    if [[ "$("$state/inventory" probe)" == 0 ]]; then
        echo "TERMINATION PASS: no running diagnostic instance"
        exit 0
    fi
done
fail "normal termination not observed; do not force terminate or repeat"
