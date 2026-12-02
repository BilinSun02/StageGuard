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
