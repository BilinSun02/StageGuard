#!/bin/bash
# Standalone signature/policy prototype only. No app, UI, IPC or real keys.
set -euo pipefail
cd -P /tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
if [[ "$(git hash-object Sources/RecoverySessionPolicy.swift)" != 052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 ]]; then
    echo "EXTERNAL BLOCKED: policy hash mismatch"; exit 2
fi
work="$(mktemp -d /tmp/sg11-external.XXXXXX)"
echo "EXTERNAL DIRECTORY=$work"
curl --fail --location --proto-default https --output "$work/main.swift" raw.githubusercontent.com/bilinsun02/stageguard/3d261c4c9e949fac97e99fcdbc9d84d9a06ed9b0/Tests/ExternalApproval/main.swift
if [[ "$(git hash-object "$work/main.swift")" != fdd4d491bf58d3f382accc5ba59b6856bb592776 ]]; then
    echo "EXTERNAL BLOCKED: prototype hash mismatch"; exit 2
fi
echo "VERIFY PASS: exact prototype and policy blobs"
xcrun swiftc -swift-version 5 -O -framework CryptoKit Sources/RecoverySessionPolicy.swift "$work/main.swift" -o "$work/external-tests"
echo "EXTERNAL COMPILE PASS"
set +e
"$work/external-tests" >"$work/output.log" 2>&1
result=$?
set -e
cat "$work/output.log"
awk '/^PASS: / {p++} /^FAIL: / {f++} END {printf "EXTERNAL COUNTS pass=%d fail=%d\n",p,f}' "$work/output.log"
printf 'EXTERNAL EXIT=%d LOG=%s\n' "$result" "$work/output.log"
exit "$result"
