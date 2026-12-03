#!/bin/bash
# 15m: compile isolated registration adapter and execute modeled row tests only. Never launch an app or create a tap.
set -euo pipefail
fail() { echo "15M BLOCKED: $*"; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
sw_vers
base="$HOME/sg15-testbench"
tb="$base/StageGuardTestbench.app"
exe="$tb/Contents/MacOS/StageGuard"
inv="$base/readiness/inventory"
revision=f7b08935803997e9a5bf9fa9e00e37d08c93f93c
work="$HOME/sg15m-sourcecheck"
check_paused() {
    local data role status item
    [[ -x "$inv" && -f "$exe" && -f "$HOME/sg15j-sourcecheck/complete" && -f "$HOME/sg15l-sourcecheck/complete" ]] || fail "missing prior artifacts"
    data="$("$inv" testbench)" || fail "inventory unavailable"
    [[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 9273 ]] || fail "running inventory mismatch"
    [[ "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$tb" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$exe" ]] || fail "running path mismatch"
    for role in original probe witness; do
        [[ "$("$inv" "$role")" == 0 ]] || fail "unexpected running $role"
    done
    [[ "$(shasum -a 256 "$exe" | awk '{print $1}')" == 4c618efb96128980a20c7e8f317cfcf5ba71b032236631d89cadbcca80484c9b ]] || fail "executable digest mismatch"
    codesign --verify --strict -R '=identifier "local.stageguard.autonomoustestbench" and certificate leaf = H"3c517723307f1994bfdd33dc5391bd47e4cb6b9c"' "$tb" || fail "signature mismatch"
    [[ "$(shasum -a 256 "$base/source-manifest" | awk '{print $1}')" == 43b1fbfccfa6b8525ea7cfd250439ce306c941fa95e6a872a74f44d87a178afd && "$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')" == e2366053c93069cd468a33a59cb2936e0100098a ]] || fail "manifest mismatch"
    status="$("$exe" --control status)" || fail "status unavailable"
    printf '%s\n' "$status"
    for item in result=ok command=status pid=9273 revision=e2366053c93069cd468a33a59cb2936e0100098a mode=paused generation=20 baselineReady=false timerActive=false pending=false probeStopped=true accountingFault=false operationInFlight=false approvalPending=false sessionRequest=none sessionDeadlineUptime=none; do
        printf '%s\n' "$status" | grep -Eq "(^| )$item( |$)" || fail "missing $item"
    done
    echo "PINNED PAUSED IDENTITY AND QUIESCENCE MATCH"
}
check_paused
[[ ! -e "$work" && ! -L "$work" ]] || fail "preserve existing scratch evidence"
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
3342ac2fb0dff21939a7f39a903cbedf7a515d77 Sources/ContinuousDragObservationPolicy.swift
474e13c2cb82e1469978fabf0ca4090c39109fab Tests/ContinuousDragObservationPolicy/main.swift
cbfbc75d944a6dc47b961e6cb986941757c8a4e2 test.sh
47f74944e3a59cd9305c0edb1673a85bba123731 build.sh
3a3240ad776e1a115a40cf5d513d817ff99407d4 Info.plist
5698bd7d4bef46ba47c278cb7eefc9324c8e3702 docs/SG-CONTROL-POLICY-15l.md
815f0c6149509c26ac69154345c5329aa4338c91 Tools/ContinuousDragRegistration.swift
76cfb7b9720b0a747a1e451274d6c86ec1b09dfa Tests/ContinuousDragRegistration/main.swift
d45df44eeb6bc8adacdebb0957d9dd96088999c5 docs/SG-CONTROL-POLICY-15m.md
PINS
[[ "$(wc -l <"$work/source-pins.log" | tr -d ' ')" == 16 ]] || fail "pin count mismatch"
echo "16 SOURCE PINS MATCH"
if xcrun swiftc -swift-version 5 -framework CoreGraphics Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Tests/ContinuousDragRegistration/main.swift -o "$work/registration-tests" >"$work/compile.log" 2>&1; then echo "COMPILE EXIT 0"; else cat "$work/compile.log"; fail "compile failed"; fi
if "$work/registration-tests" >"$work/tests.log" 2>&1; then echo "TEST EXIT 0"; else cat "$work/tests.log"; fail "modeled tests failed"; fi
cat "$work/tests.log"
awk '/^PASS 15m registration /{p++} /^FAIL/{f++} /^SKIP/{s++} END{printf "PASS=%d FAIL=%d SKIP=%d\n",p,f,s; exit !(p==23 && f==0 && s==0)}' "$work/tests.log" || fail "test count mismatch"
check_paused
touch "$work/complete"
echo "15M PASS: registration adapter compiled; modeled rows only; no native tap or app launch"
