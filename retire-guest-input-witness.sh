#!/bin/bash
# Request normal termination of the exact obsolete guest InputWitness only.
# Invoke only after witness source inspection confirms no other active assignment.
set -euo pipefail
base=/Users/personal/sg15-testbench
work="$base/readiness"
app=/Users/personal/StageGuard-12a82a0fee18e8435d9fb3dbb6e4d25fe2919445/build/StageGuardInputWitness.app
exe="$app/Contents/MacOS/StageGuardInputWitness"
inv="$work/inventory"
fail() { echo "WITNESS RETIREMENT BLOCKED: $*"; exit 2; }
[[ -f "$work/prepared" && -x "$inv" ]] || fail "readiness preflight missing"
for role in original testbench probe; do [[ "$("$inv" "$role")" == 0 ]] || fail "unexpected $role"; done
data="$("$inv" witness)"
printf '%s\n' "$data"
[[ "$(printf '%s\n' "$data" | sed -n '1p')" == 1 && "$(printf '%s\n' "$data" | sed -n '2p')" == 429 && "$(printf '%s\n' "$data" | sed -n '3p')" -ef "$app" && "$(printf '%s\n' "$data" | sed -n '4p')" -ef "$exe" ]] || fail "witness identity changed"
codesign --verify --strict -R '=identifier "local.stageguard.inputwitness" and cdhash H"b80c5514f8e43d727ef22e4f37fb7abc83f360ec"' "$app"
evidence="$work/witness-retirement"
mkdir -m 700 "$evidence" || fail "prior attempt exists; no blind retry"
cat >"$evidence/quit.swift" <<'SWIFT'
import AppKit
import Darwin
let ids = ["local.stageguard", "local.stageguard.autonomoustestbench", "local.stageguard.negativeprobe"]
guard ids.allSatisfy({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).filter { !$0.isTerminated }.isEmpty }) else { exit(2) }
let witnesses = NSRunningApplication.runningApplications(withBundleIdentifier: "local.stageguard.inputwitness").filter { !$0.isTerminated }
guard witnesses.count == 1, let app = witnesses.first, app.processIdentifier == 429, let bundle = app.bundleURL, let exe = app.executableURL, CommandLine.arguments.count == 3,
      bundle.resolvingSymlinksInPath().path == URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path,
      exe.resolvingSymlinksInPath().path == URL(fileURLWithPath: CommandLine.arguments[2]).resolvingSymlinksInPath().path else { exit(2) }
guard app.terminate() else { print("Normal termination request rejected"); exit(2) }
print("Normal termination requested for exact witness PID 429")
SWIFT
xcrun swiftc -swift-version 5 -framework AppKit "$evidence/quit.swift" -o "$evidence/quit"
"$evidence/quit" "$app" "$exe" | tee "$evidence/request"
for n in 1 2 3 4 5; do
    sleep 1
    [[ "$("$inv" witness)" != 0 ]] || break
done
for role in original testbench probe witness; do
    data="$("$inv" "$role")"
    printf 'INVENTORY %s\n%s\n' "$role" "$data"
    [[ "$data" == 0 ]] || fail "nonzero $role; no forced quit or launch"
done
touch "$evidence/complete"
echo "RETIREMENT PASS: all four app identities absent; no launch"
