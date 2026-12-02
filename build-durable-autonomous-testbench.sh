#!/bin/bash
# SG-CONTROL-POLICY-15a durable rebuild: same pinned provider and engine; fresh artifact.
# No app launch, installed bundle replacement, TCC or keychain ACL change.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || { echo "BUILD BLOCKED: unexpected guest environment"; exit 2; }
sw_vers
work=/Users/personal/sg15-testbench
root="$work/base"
app="$work/StageGuardTestbench.app"
exe="$app/Contents/MacOS/StageGuard"
old=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/stageguard.app
fail() { echo "HOME BUILD BLOCKED: $*"; exit 2; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
[[ ! -e "$work" && ! -L "$work" ]] || fail "new destination exists; do not overwrite"
[[ -f "$old/Contents/MacOS/StageGuard" ]] || fail "original executable missing"
codesign --verify --strict -R '=identifier "local.stageguard" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$old"
mkdir -m 700 "$work"
mkdir -p "$root/Sources"
digest "$old/Contents/MacOS/StageGuard" >"$work/original-before.sha256"
cat >"$work/inventory.swift" <<'SWIFT'
import AppKit
let ids = ["local.stageguard", "local.stageguard.autonomoustestbench", "local.stageguard.negativeprobe", "local.stageguard.inputwitness"]
var blocked = false
for id in ids {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
    print("\(id) count=\(apps.count)")
    for app in apps {
        print("pid=\(app.processIdentifier) bundle=\(app.bundleURL?.path ?? "unknown")")
    }
    if id != "local.stageguard.inputwitness" && !apps.isEmpty { blocked = true }
}
exit(blocked ? 2 : 0)
SWIFT
xcrun swiftc -swift-version 5 -framework AppKit "$work/inventory.swift" -o "$work/inventory"
original() {
    "$work/inventory" || fail "original, autonomous testbench, or negative probe running"
    [[ "$(digest "$old/Contents/MacOS/StageGuard")" == "$(cat "$work/original-before.sha256")" ]] || fail "original executable changed during build"
    codesign --verify --strict -R '=identifier "local.stageguard" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$old"
}
original
cd -P "$root"
while read -r expected path; do
    curl --fail --location --proto-default https --output "$path" "raw.githubusercontent.com/bilinsun02/stageguard/095a5bb7bd6fe6cb649544e502012de613ee79de/$path"
    [[ "$(git hash-object "$path")" == "$expected" ]] || fail "base source mismatch $path"
done <<'BLOBS'
abd72ebb4dd8d106229ced1864cf68afc6697468 Sources/Policy.swift
052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 Sources/RecoverySessionPolicy.swift
bcd0a17b257ae899076afa77f4604d86ecde3fb6 Sources/RecoveryApprovalProvider.swift
5a59912a0edcd9dcba641a45245fe452a35fe5d2 Sources/MacStage.swift
9a6579a2febe795324598efe6b3c932142e2a022 Sources/main.swift
3a3240ad776e1a115a40cf5d513d817ff99407d4 Info.plist
BLOBS
curl --fail --location --proto-default https --output "$work/TestbenchRecoveryApprovalProvider.swift" raw.githubusercontent.com/bilinsun02/stageguard/818e787ddc46f38054cb7d5a87b5b84ceff9d94f/Tests/AutonomousTestbench/TestbenchRecoveryApprovalProvider.swift
[[ "$(git hash-object "$work/TestbenchRecoveryApprovalProvider.swift")" == ffef40d5565b0dad5f06d1e3dcfeecffb732520c ]] || fail "test provider source mismatch"
awk '
$0 == "    static let identifier = \"local.stageguard\"" {
    print "    static let identifier = \"local.stageguard.autonomoustestbench\""; changed++; next
}
{print}
END {if (changed != 1) exit 2}
' Sources/Policy.swift >"$work/Policy.swift"
awk '
$0 == "    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(\"Library/Logs/StageGuard.log\")" {
    print "    let url = URL(fileURLWithPath: \"/Users/personal/sg15-testbench/testbench.log\")"; logs++; next
}
/private lazy var approvalProvider = RecoveryApprovalProvider\(policy: cancellation\)/ {
    sub(/RecoveryApprovalProvider/, "TestbenchRecoveryApprovalProvider"); providers++
}
/static let request = Notification.Name\("local.stageguard.test-control.request.v1"\)/ {
    sub(/local.stageguard.test-control.request.v1/, "local.stageguard.autonomoustestbench.test-control.request.v1"); requests++
}
/static let reply = Notification.Name\("local.stageguard.test-control.reply.v1"\)/ {
    sub(/local.stageguard.test-control.reply.v1/, "local.stageguard.autonomoustestbench.test-control.reply.v1"); replies++
}
/item.button\?\.title = value.preserves/ {
    print "        item.button?.title = \"SG-TEST \" + value.rawValue"; titles++; next
}
/item.button\?\.toolTip = "StageGuard:/ {sub(/StageGuard:/, "Autonomous testbench:")}
/Paused — awaiting recovery authentication/ {sub(/Paused — awaiting recovery authentication/, "Paused — preparing testbench recovery authorization"); pending++}
/Paused — recovery authorization denied, unavailable or expired/ {sub(/Paused — recovery authorization denied, unavailable or expired/, "Paused — testbench authorization refused or expired"); denied++}
/Recovery authorized — / {sub(/Recovery authorized — /, "Testbench recovery authorized — "); authorized++}
$0 == "case .normalLaunch, .testLaunch:" {
    print "case .normalLaunch:"; print "    print(\"Testbench requires explicit --test-controls launch\")"; print "    exit(64)"; print "case .testLaunch:"; launch++; next
}
{print}
END {if (logs != 1 || providers != 1 || requests != 1 || replies != 1 || titles != 1 || pending != 1 || denied != 1 || authorized != 1 || launch != 1) exit 2}
' Sources/main.swift >"$work/main.swift"
# Real polling and native operation guards are intentionally unchanged.
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.stageguard.autonomoustestbench' "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName StageGuardTestbench' "$app/Contents/Info.plist"
shasum -a 256 "$work/Policy.swift" Sources/RecoverySessionPolicy.swift "$work/TestbenchRecoveryApprovalProvider.swift" Sources/MacStage.swift "$work/main.swift" "$app/Contents/Info.plist" >"$work/source-manifest"
revision="$(shasum -a 1 "$work/source-manifest" | awk '{print $1}')"
sourcehash="$(digest "$work/source-manifest")"
printf '%s\n' "$revision" >"$work/revision"
cat >"$work/BuildProvenance.swift" <<SWIFT
let stageGuardBuildRevision = "$revision"
let stageGuardBuildRevisionSource = "autonomousTestbench"
let stageGuardBuildSourceSHA256 = "$sourcehash"
SWIFT
xcrun swiftc -swift-version 5 -O -D STAGEGUARD_BUILD_PROVENANCE \
  -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework LocalAuthentication \
  "$work/Policy.swift" Sources/RecoverySessionPolicy.swift "$work/TestbenchRecoveryApprovalProvider.swift" Sources/MacStage.swift "$work/main.swift" "$work/BuildProvenance.swift" -o "$exe"
identity=3C517723307F1994BFDD33DC5391BD47E4CB6B9C
security find-identity -v -p codesigning | grep -F "$identity" || fail "expected guest signer unavailable"
codesign --force --sign "$identity" "$app"
codesign --verify --strict --verbose=2 -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$app"
shasum -a 256 -c "$work/source-manifest"
codesign -d -r- "$app" 2>&1
digest "$exe" >"$work/executable-digest"
printf 'TESTBENCH REVISION=%s SOURCE SHA256=%s EXECUTABLE SHA256=%s\n' "$revision" "$sourcehash" "$(cat "$work/executable-digest")"
original
touch "$work/prepared"
echo "BUILD PASS: fresh signed durable testbench; original unchanged; no launch"
echo "BUILD EXIT=0"
