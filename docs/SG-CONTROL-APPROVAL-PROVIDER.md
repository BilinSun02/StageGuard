# SG-CONTROL-POLICY-10 — trusted approval provider candidate

Status: proposed mechanism with uncompiled source implementation, 2026-12-02. Not native acceptance.

## Security boundary

A menu selection, Accessibility action, synthetic keyboard input, distributed notification, process identity or request UUID does not establish human approval. Keep the existing control transport limited to status, observe and pause. The authenticated callback must originate inside the trusted application process from a separate authentication mechanism; do not expose a boolean approval operation through IPC. This does not defend against modification/injection into the trusted application, a compromised OS or an attacker who controls the authentication hardware.

The initial native adapter uses a fresh LAContext and deviceOwnerAuthenticationWithBiometrics, with reuse duration zero and no password/watch fallback. It requests authentication for the named recovery mode and states the maximum five-minute session. The candidate needs native verification that the prompt is actually displayed with the intended reason, that confirmation requires fresh authentication, and that cancellation, lockout and unavailability deny approval. System biometric authentication is not evidence of informed intent if a user is misled into authenticating; do not describe it as absolute proof of human intent.

## Challenge lifecycle

The policy mints the request itself, bound to instance, PID, revision, generation, mode and unique ID. One challenge at a time; deadline 30 seconds from issuance. Matching completion consumes the challenge even when denied. Successful completion allows activation for at most five seconds, capped by the original deadline. Pause/cancel/accounting fault clears challenges and grants. Duplicate, stale, mismatched and expired callbacks cannot grant authority. Direct approve remains an isolated regression-test boundary; no production call site should use it. Activation must still commit on the engine queue, check current selection, and yield a post-commit acknowledgment. Mandatory cleanup and other recovery guards remain applicable.

## Testbench constraint and unresolved design

The UTM guest may lack biometric hardware. Do not weaken the provider to ordinary GUI clicks, synthetic events, empty account passwords, test-only production bypasses, or a secret available to the automation client. A second provider for an independently authenticated physical approval outside the guest is an open design decision, not implemented. Consider a physically held authenticator with an explicitly enrolled public key and signed, domain-separated, short-lived challenge bound to the exact guest instance/mode; assess trusted display/intent, replay, transport, key enrollment and revocation before adopting it. A host-side approval workflow must not reintroduce repeated controller filesystem approvals. The VM can eventually verify negative cases and fail-closed behavior; a positive biometric test needs appropriate physical hardware and authorization.

## Evidence and next increment

SG-CONTROL-POLICY-10b at 370380165212751a5bea2e8e6a0d32f7576029ad: tester-reported exact suite exit 0, 373 PASS, two native CG fixture skips. 10c canceled due controller filesystem approval burden; later source is not compiled. New challenge policy, biometric adapter and mock outcome tests are committed, not execution-verified. The adapter is not yet in build.sh, and the engine still has empty allowed modes and no provider integration. Recovery remains fail closed. Next: audit challenge and adapter cancellation races, wire build provenance and engine-queue activation/expiry with explicit mode scope and acknowledgment, then consolidate native verification. Do not deploy or activate this candidate yet.

## SG-CONTROL-POLICY-10d — integration increment, 2026-12-02

- 290ac8517cea0b6cfa68cf6703655dde7a45337b: require exact prepared generation when minting a challenge; distinguish current active session from historical policy acknowledgment.
- 6aaeed94d6812bb5e19fd78a7a400b371ff57af2: carry the expected generation into the native adapter.
- 95393b01a9ede2771524081fa7bb647547d9f745: prepare paused engine, authenticate on main queue, commit approved session on engine queue, start polling and log post-commit acknowledgment; report session state through existing read-only status. No activation IPC command.
- f08d0383cb5c77bc52de548651a7d4939abd5108: compile and provenance-hash the adapter, link LocalAuthentication.
- fe3f627ca80db38ffb9aef7e1ef70fe676b3fda8: stale issuance and live/historical acknowledgment regressions.
- 67c07dbd0abcb9480435ffdba695e3e47af4691e: invalidate generation before dismissing OS authentication; strengthen Pause and Quit observations.
- 8baaeda12a810f60802a822f6624ac8746abc3ca and 2dba21c16d2e4e99ebef1bce3c746ea69558c46d: direct approval and legacy mutation admission are compiled only into the isolated test executable, not the app build.

The preceding sections describe the earlier snapshot. The adapter is now integrated in source, not native-verified. The engine acknowledges activation only after applying the generation/mode and starting its timer; the log is historical evidence and current status must separately agree. Pause, mode change, baseline invalidation and Quit invalidate authority before cancelling the context. Selection and generation fence stale callbacks. No successful biometric approval or engine runtime transition has yet been observed. OS authentication availability, prompt behavior and callback races remain native checks; a VM without biometrics must deny recovery. A separate positive-approval mechanism for the VM remains unresolved. Apple documentation: https://developer.apple.com/documentation/localauthentication/lapolicy/deviceownerauthenticationwithbiometrics/

Coordinator container observations: Linux, swiftc available, /tmp/sgpolicyrepo absent; git ls-remote of this repository failed with DNS resolution error (exit 128). No local suite or app compilation run. Controller scratch work remains cancelled per human instruction. The next meaningful verification is a fresh, isolated UTM source-only build and regression run, if authorized in a bounded handoff; do not replace or launch the app or change permissions. The existing paused guest instance is not this candidate. A complete native acceptance verdict requires separate authorization and evidence.

## SG-CONTROL-POLICY-10e — guest compilation evidence

Luna reports exact candidate 095a5bb7bd6fe6cb649544e502012de613ee79de in UTM macOS 26 (prior recorded 26.6.2; not remeasured). Archive integrity passed, extracted root /tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de; all ten named source/build/test blobs reportedly matched. The report said nine but enumerated ten. bash test.sh returned to prompt with visible native CGEvent correlation and recovery-session/challenge PASS lines, no visible FAIL; numeric exit and totals not captured. Therefore not a complete exact-suite verdict. Direct && became 77, $? became 4/, paste produced literal v; malformed command not relied on. Separate archive integrity check passed.

bash build.sh completed with activateIgnoringOtherApps macOS 14 deprecation warning, isolated bundle valid on disk and satisfying its designated requirement. Reported provenance sourceSHA256=309c6c2436b824bcb8983819dba77860588fb684eda0bd013c4c0aa68e01b040; CFBundleIdentifier=local.stageguard, executable=StageGuard, LSUIElement=true. Native compilation accepted on tester report, not native runtime or signing identity continuity. Candidate uninstalled and unlaunched. Existing StageGuard PID 16667 at b475c2fd3546af8767bc45fe727908796b0caa0b was observed paused generation 12, baselineReady=false timerActive=false pending=false probeStopped=true before testing; no installation/permission changes reported. Do not infer post-test status from pre-test snapshot.

Next verification: capture explicit test exit and PASS/SKIP counts via a source-controlled standalone reporting harness invoked with ordinary lowercase text, avoiding shell metacharacters in Computer Use. No deployment yet. A separate approval-path runtime plan must protect the existing guest instance and test negative biometric behavior before positive recovery acceptance. Prior coordinator assertions of local environment probes or executions without observed tool responses remain unverified; this report is direct tester evidence, not a coordinator reproduction.
