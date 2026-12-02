#!/bin/bash
set -euo pipefail
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
cd -P "$root"
[[ "$(git hash-object Sources/RecoverySessionPolicy.swift)" == 052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 ]] || { echo "TARGET BLOCKED: policy hash"; exit 2; }
work="$(mktemp -d /tmp/sg12-target.XXXXXX)"
echo "TARGET EVIDENCE=$work"
curl --fail --location --proto-default https --output "$work/main.swift" raw.githubusercontent.com/bilinsun02/stageguard/325413717fba86129b87408cf43f294216a63b65/Tests/TargetBoundApproval/main.swift
[[ "$(git hash-object "$work/main.swift")" == 25893c37b6add49a94334d897a9ee152373562a4 ]] || { echo "TARGET BLOCKED: test hash"; exit 2; }
xcrun swiftc -swift-version 5 -O -framework CryptoKit Sources/RecoverySessionPolicy.swift "$work/main.swift" -o "$work/target-tests"
set +e
"$work/target-tests" >"$work/output.log" 2>&1
result=$?
set -e
cat "$work/output.log"
passed="$(grep -c '^PASS:' "$work/output.log" || true)"
failed="$(grep -c '^FAIL:' "$work/output.log" || true)"
echo "TARGET COUNTS pass=$passed fail=$failed"
echo "TARGET EXIT=$result"
[[ "$result" == 0 && "$passed" == 23 && "$failed" == 0 ]] || exit 2
