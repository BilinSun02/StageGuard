#!/bin/bash
set -euo pipefail
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
cd -P "$root"
[[ "$(git hash-object Sources/RecoverySessionPolicy.swift)" == 052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 ]] || { echo "TRANSPORT BLOCKED: policy hash"; exit 2; }
work="$(mktemp -d /tmp/sg12-transport.XXXXXX)"
echo "TRANSPORT EVIDENCE=$work"
base=raw.githubusercontent.com/bilinsun02/stageguard/dc9f0e794bd8600c29239e5851b70f9c808f72e3/Tests/TargetBoundTransport
curl --fail --location --proto-default https --output "$work/TargetBoundApproval.swift" "$base/TargetBoundApproval.swift"
curl --fail --location --proto-default https --output "$work/main.swift" "$base/main.swift"
[[ "$(git hash-object "$work/TargetBoundApproval.swift")" == 179a4483da4dd661ad45a8e012c64ba293fdcb70 ]] || { echo "TRANSPORT BLOCKED: binding hash"; exit 2; }
[[ "$(git hash-object "$work/main.swift")" == 243ab1a08797fa8e52abaf89cbe12687b7804339 ]] || { echo "TRANSPORT BLOCKED: test hash"; exit 2; }
xcrun swiftc -swift-version 5 -O -framework CryptoKit Sources/RecoverySessionPolicy.swift "$work/TargetBoundApproval.swift" "$work/main.swift" -o "$work/transport-tests"
set +e
"$work/transport-tests" >"$work/output.log" 2>&1
result=$?
set -e
cat "$work/output.log"
passed="$(grep -c '^PASS:' "$work/output.log" || true)"
failed="$(grep -c '^FAIL:' "$work/output.log" || true)"
echo "TRANSPORT COUNTS pass=$passed fail=$failed"
echo "TRANSPORT EXIT=$result"
[[ "$result" == 0 && "$passed" == 26 && "$failed" == 0 ]] || exit 2
