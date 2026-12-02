#!/bin/bash
# Read-only source verification and exact test.sh execution with a concise
# summary suitable for the UTM Computer Use terminal. No app launch.
set -u
set -o pipefail
if [[ "$#" -ne 0 ]]; then echo "Usage: bash /path/to/verify-tests.sh (from pinned source root)"; exit 64; fi
# Deliberately pinned to SG-CONTROL-POLICY-10e, not the moving branch.
expected_root=StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
if [[ "$(basename "$PWD")" != "$expected_root" ]]; then
    echo "VERIFY BLOCKED: wrong archive root"; exit 2
fi
while read -r expected path; do
    actual="$(git hash-object "$path")" || exit 2
    if [[ "$actual" != "$expected" ]]; then
        printf 'VERIFY BLOCKED: %s expected=%s actual=%s\n' "$path" "$expected" "$actual"
        exit 2
    fi
done <<'BLOBS'
abd72ebb4dd8d106229ced1864cf68afc6697468 Sources/Policy.swift
052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 Sources/RecoverySessionPolicy.swift
bcd0a17b257ae899076afa77f4604d86ecde3fb6 Sources/RecoveryApprovalProvider.swift
5a59912a0edcd9dcba641a45245fe452a35fe5d2 Sources/MacStage.swift
9a6579a2febe795324598efe6b3c932142e2a022 Sources/main.swift
53359336fda800e5541ad8e5e576e9ec836ed3ec Tests/main.swift
746071b5659928f965a073cb9f6222d4c90f5254 Tests/RecoverySessionPolicy/main.swift
ec2c625b20c3d94b832957bd93e84344ae835350 test.sh
47f74944e3a59cd9305c0edb1673a85bba123731 build.sh
3a3240ad776e1a115a40cf5d513d817ff99407d4 Info.plist
BLOBS
echo "VERIFY PASS: all 10 source blobs"
log="$(mktemp /tmp/sg10e-tests.XXXXXX)" || exit 2
bash test.sh >"$log" 2>&1
result=$?
awk '/^PASS: / {p++} /^SKIP: / {s++} /FAIL: / {f++} END {printf "TEST COUNTS pass=%d skip=%d fail=%d\n", p,s,f}' "$log"
grep -E '^SKIP: |^PASS: (real CGEvent|native CGEvent|bound authentication challenges)|warning:|error:|FAIL:' "$log" || :
printf 'TEST EXIT=%d LOG=%s\n' "$result" "$log"
exit "$result"
