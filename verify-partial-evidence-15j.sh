#!/bin/bash
# SG-CONTROL-POLICY-15j: isolated source regression and ad-hoc build only.
set -euo pipefail
fail() { echo "SOURCE CHECK BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
revision=c8f6764e3799ef37eb2034ad058adc44e734b2cd
work="$HOME/sg15j-sourcecheck"
check_paused() {
    local status item
    status="$("$tb/Contents/MacOS/StageGuard" --control status)" || fail "status unavailable"
    printf '%s\n' "$status"
    for item in result=ok command=status pid=9273 revision=e2366053c93069cd468a33a59cb2936e0100098a mode=paused generation=20 timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
        printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
    done
}
[[ "$(shasum -a 256 "$tb/Contents/MacOS/StageGuard" | awk '{print $1}')" == 4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b ]] || fail "testbench executable mismatch"
check_paused
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve previous scratch evidence"
mkdir -m 700 "$work"
curl --fail --location --output "$work/source.zip" "https://codeload.github.com/BilinSun02/StageGuard/zip/$revision"
unzip -t "$work/source.zip" >"$work/archive.log"
unzip -q "$work/source.zip" -d "$work"
cd "$work/StageGuard-$revision"
while read -r expected path; do
    actual="$(git hash-object "$path")"
    [[ "$actual" == "$expected" ]] || fail "source mismatch $path"
    printf '%s %s\n' "$actual" "$path"
done <<'PINS' | tee "$work/source-pins.log"
abd72ebb4dd8d106229ced1864cf68afc6697468 Sources/Policy.swift
052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 Sources/RecoverySessionPolicy.swift
bcd0a17b257ae899076afa77f4604d86ecde3fb6 Sources/RecoveryApprovalProvider.swift
5a59912a0edcd9dcba641a45245fe452a35fe5d2 Sources/MacStage.swift
5daef0a0ab16e49a024c9547b3cd3c18655b5b90 Sources/main.swift
d8fb9d826af68ff2efb7299021626462195178f9 Tests/main.swift
746071b5659928f965a073cb9f6222d4c90f5254 Tests/RecoverySessionPolicy/main.swift
ec2c625b20c3d94b832957bd93e84344ae835350 test.sh
47f74944e3a59cd9305c0edb1673a85bba123731 build.sh
3a3240ad776e1a115a40cf5d513d817ff99407d4 Info.plist
PINS
if bash test.sh >"$work/tests.log" 2>&1; then echo "TEST EXIT 0"; else tail -n 30 "$work/tests.log"; fail "tests failed"; fi
awk '/^PASS/{p++} /^FAIL/{f++} /^SKIP/{s++} END{printf "PASS=%d FAIL=%d SKIP=%d\n",p,f,s; exit !(p>0 && f==0)}' "$work/tests.log"
grep -F '15g modeled partial drag' "$work/tests.log" || fail "modeled test records absent"
if STAGEGUARD_SIGN_IDENTITY=- bash build.sh >"$work/build.log" 2>&1; then cat "$work/build.log"; else tail -n 30 "$work/build.log"; fail "build failed"; fi
codesign --verify --strict build/StageGuard.app
check_paused
touch "$work/complete"
echo "SOURCE CHECK PASS: scratch build only; never launch or install it"
