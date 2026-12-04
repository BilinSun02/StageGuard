#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swiftc Sources/Policy.swift Tests/main.swift -o "$TMP/policy-tests"
"$TMP/policy-tests"
swiftc -D RECOVERY_POLICY_TESTS Sources/RecoverySessionPolicy.swift Tests/RecoverySessionPolicy/main.swift -o "$TMP/recovery-session-tests"
"$TMP/recovery-session-tests"
swiftc Sources/ContinuousDragObservationPolicy.swift Tests/ContinuousDragObservationPolicy/main.swift -o "$TMP/continuous-drag-tests"
"$TMP/continuous-drag-tests"
swiftc Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Tests/ContinuousDragRegistration/main.swift -o "$TMP/continuous-drag-registration-tests"
"$TMP/continuous-drag-registration-tests"
