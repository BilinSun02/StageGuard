#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swiftc Sources/Policy.swift Tests/main.swift -o "$TMP/policy-tests"
"$TMP/policy-tests"
swiftc Sources/RecoverySessionPolicy.swift Tests/RecoverySessionPolicy/main.swift -o "$TMP/recovery-session-tests"
"$TMP/recovery-session-tests"
