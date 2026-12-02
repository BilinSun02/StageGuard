#!/bin/bash
# Isolated SG-CONTROL-POLICY-11a negative engine/OS-provider probe.
# Never launches the StageGuard app, replaces it, grants TCC permissions,
# posts input, or offers a production authorization bypass.
set -euo pipefail
cd -P /tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
while read -r expected path; do
    actual="$(git hash-object "$path")"
    if [[ "$actual" != "$expected" ]]; then
        printf 'BLOCKED: source hash %s expected=%s actual=%s\n' "$path" "$expected" "$actual"
        exit 2
    fi
done <<'BLOBS'
abd72ebb4dd8d106229ced1864cf68afc6697468 Sources/Policy.swift
052ba7dc57f3378e91e9a77e0f21cfaff38bffa2 Sources/RecoverySessionPolicy.swift
bcd0a17b257ae899076afa77f4604d86ecde3fb6 Sources/RecoveryApprovalProvider.swift
5a59912a0edcd9dcba641a45245fe452a35fe5d2 Sources/MacStage.swift
9a6579a2febe795324598efe6b3c932142e2a022 Sources/main.swift
BLOBS
echo "VERIFY PASS: 5 exact application source blobs"
work="$(mktemp -d /tmp/sg11-negative.XXXXXX)"
echo "PROBE DIRECTORY=$work"
export SG_NEGATIVE_LOG="$work/engine.log"
# Derive a standalone test executable from the pinned production source.
# Exactly three instrumentation edits: redirect logging, suppress polling
# callbacks (so an unexpected grant cannot run recovery), replace app entry
# point with the test driver. Keep the actual policy, engine state transitions,
# native authentication adapter, timer creation and snapshot code.
awk '
    /^let invocation = TestControlInvocation.parse/ {entry++; exit}
    $0 == "    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(\"Library/Logs/StageGuard.log\")" {
        print "    let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment[\"SG_NEGATIVE_LOG\"]!)"
        logs++; next
    }
    $0 == "        timer.setEventHandler { [weak self] in self?.tick() }" {
        print "        timer.setEventHandler { } // probe: suppress all polling work"
        ticks++; next
    }
    {print}
    END {if (entry != 1 || logs != 1 || ticks != 1) exit 2}
' Sources/main.swift >"$work/main.swift"
cat >>"$work/main.swift" <<'SWIFT'

import LocalAuthentication

func probeFail(_ reason: String) -> Never {
    print("PROBE FAIL: \(reason)")
    exit(2)
}

func probeQuiescent(_ fields: [String: String], command: TestControlCommand) -> Bool {
    fields["result"] == "ok" && fields["command"] == command.rawValue &&
    fields["mode"] == "paused" && fields["timerActive"] == "false" &&
    fields["baselineReady"] == "false" && fields["pending"] == "false" &&
    fields["probeStopped"] == "true" && fields["operationInFlight"] == "false" &&
    fields["accountingFault"] == "false" && fields["approvalPending"] == "false" &&
    fields["sessionRequest"] == "none" && fields["sessionDeadlineUptime"] == "none"
}

func probePrint(_ label: String, _ fields: [String: String]) {
    print("PROBE \(label) " + fields.keys.sorted().map { "\($0)=\(fields[$0]!)" }.joined(separator: " "))
}

DispatchQueue.main.async {
    let preflight = LAContext()
    preflight.touchIDAuthenticationAllowableReuseDuration = 0
    var error: NSError?
    let available = preflight.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    preflight.invalidate()
    print("PROBE BIOMETRICS available=\(available) errorDomain=\(error?.domain ?? "none") errorCode=\(error?.code ?? 0)")
    guard !available else {
        print("PROBE BLOCKED: biometrics available; negative-only trial not authorized to authenticate")
        exit(3)
    }
    let engine = Engine()
    var initialGeneration: UInt64?
    var denied = false

    func snapshot(_ command: TestControlCommand, _ completion: @escaping ([String: String]) -> Void) {
        let request = TestControlRequest(id: UUID(), command: command,
            deadline: ProcessInfo.processInfo.systemUptime + TestControlRequest.timeout)
        engine.testControlSnapshot(request, completion: completion)
    }

    engine.onStatus = { status in
        print("PROBE ENGINE \(status)")
        guard status == "Paused — recovery authorization denied, unavailable or expired", !denied else { return }
        denied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            snapshot(.status) { after in
                probePrint("DENIED", after)
                guard probeQuiescent(after, command: .status),
                      let first = initialGeneration,
                      let generation = after["generation"].flatMap({ UInt64($0) }),
                      generation > first else { probeFail("denied recovery did not remain quiescent") }
                engine.setMode(.paused)
                snapshot(.pause) { paused in
                    probePrint("PAUSE", paused)
                    guard probeQuiescent(paused, command: .pause),
                          let next = paused["generation"].flatMap({ UInt64($0) }),
                          next > generation else { probeFail("repeated Pause did not invalidate generation") }
                    snapshot(.status) { final in
                        probePrint("FINAL", final)
                        guard probeQuiescent(final, command: .status),
                              final["generation"] == paused["generation"] else { probeFail("fresh status disagrees with Pause") }
                        print("PROBE PASS: real unavailable-biometric adapter, engine denial and repeated Pause")
                        exit(0)
                    }
                }
            }
        }
    }
    engine.setMode(.paused)
    snapshot(.status) { baseline in
        probePrint("BASELINE", baseline)
        guard probeQuiescent(baseline, command: .status),
              let generation = baseline["generation"].flatMap({ UInt64($0) }) else { probeFail("baseline not quiescent") }
        initialGeneration = generation
        engine.setMode(.preserve)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
    probeFail("timeout; no complete negative authorization result")
}
dispatchMain()
SWIFT
xcrun swiftc -swift-version 5 -O \
    -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework LocalAuthentication \
    Sources/Policy.swift Sources/RecoverySessionPolicy.swift Sources/RecoveryApprovalProvider.swift \
    Sources/MacStage.swift "$work/main.swift" -o "$work/negative-probe"
echo "PROBE COMPILE PASS"
set +e
"$work/negative-probe" >"$work/output.log" 2>&1
result=$?
set -e
cat "$work/output.log"
printf 'PROBE EXIT=%d LOG=%s\n' "$result" "$work/output.log"
exit "$result"
