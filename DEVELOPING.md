# Contributor onboarding

Start with [SPECIFICATIONS.md](SPECIFICATIONS.md), then read the root demands, derived requirements and open questions. Read [the development frontier](docs/FRONTIER.md) for the current investigation. Specifications are proposals pending review; the frontier and old README are evidence and implementation context, not independent authority for the product.

## What the app currently explores

The existing branch describes a native Swift menu-bar agent that observes Stage Manager and attempts reactive repair after a stage transition. It reads window and accessibility metadata and uses accessibility actions, with experimental input-based fallbacks. A successful action return or posted input does not establish that windows grouped correctly. Current implementation behavior can differ from the desired result.

The branch README documents current menus, permissions and evolving implementation; its long experimental history may describe candidate-specific behavior. Consult code and the exact commit before asserting it applies.

## Source and local checks

At the examined branch, Sources contains the policy, macOS integration and menu/agent entry point; Tests contains policy checks; Tools contains diagnostic helpers. Use ./test.sh for automated checks and ./build.sh for the native bundle. Run on an appropriate macOS environment and report commands, exact commit, output and unrun gates. Do not imply tests that were not run passed.

Accessibility trust, event posting and input monitoring are separate capabilities. The existing build supports STAGEGUARD_SIGN_IDENTITY for a persistent identity. Verify signing identity, app path and trust for the actual build; a stable signature may reduce but does not guarantee reauthorization. Do not bypass system permission checks.

## Native testing

Use the current authorized test bench and disposable windows. Record macOS version, exact build, mode, actual stage membership, bounds, foreground and observable focus before and after. Keep input idle during baseline trials. Test interruption separately and establish that input reached the guest during the relevant interval. Pause between or after trials. Never substitute a guessed target or treat a window’s appearance as proof of stage membership.

The user currently prefers UTM rather than Screen Sharing. The user has explicitly said never to turn off Screen Sharing High Performance mode, which affects dynamic resolution. The one-off restriction against standalone Shift input in the current test assignment is not a general prohibition on the product’s existing Shift fallback.

For UTM input and agent relay procedures see [AGENTS.md](AGENTS.md#utm-guest). Prefer inspected direct entry; use the guest Accessibility Keyboard sparingly for problematic keys or modifiers and check for latched modifiers afterward. Control+C arriving as printable `c` was reported once and not reproduced by the human; verify delivery rather than assume a general bug. Prefer the existing Safari chat for relays because MCP message-sending required manual approval on every send in the observed session; verify delivery and honor all required approvals. For status-menu actions, visually confirm Home/End or arrow-key highlight and press Return once; in SG-CONTROL-POLICY-11e coordinate row clicks dismissed the menu without dispatch, whereas the keyboard-only 11f trial passed. This is an input incident, not an app failure.

## Changes and evidence

Diagnose against requirements before choosing an implementation. Classify a problem as implementation defect, specification gap, changed observed macOS behavior or unknown. Amend proposed requirements when needed and distinguish product choices from OS observations. Preserve exact experiment and provenance in an evidence record; update the frontier separately. Do not promote a test observation or historical workaround into a requirement without a reason.

## Opt-in testbench safe mode control

The testbench build supports a narrowly scoped Terminal alternative to status-menu input. It is disabled on ordinary launch; ordinary launch continues to select Observe. For this explicit testbench launch only, start the exact installed candidate when no StageGuard instance is running:

```sh
open -g build/StageGuard.app --args --test-controls
```

It starts paused. From that same verified bundle's installation root, execute each command separately, using exact paths or a verified unique wildcard expansion:

```sh
build/StageGuard.app/Contents/MacOS/StageGuard --control status
build/StageGuard.app/Contents/MacOS/StageGuard --control observe
build/StageGuard.app/Contents/MacOS/StageGuard --control pause
```

These are separate short-lived client invocations, not new GUI instances. The client requires a known embedded revision and exactly one running instance of the expected bundle identifier (excluding itself). It derives the enclosing application bundle from the OS-reported executable path, validates the local Info.plist and declared executable, and compares filesystem device/inode identities of both the bundle and executable with the running application's URLs. It does not rely on the direct CLI process's implicit Bundle.main identifier or its argv[0]. Different installed copies are rejected even if their bytes match. Separate errors identify unknown revision, unavailable executable path, invalid enclosing bundle, ambiguous running instance count or mismatched target. An isolated candidate invoked with --control status while the old stable-path instance is running should fail with a target-identity mismatch without posting a request; this is a useful negative preflight, not positive IPC acceptance. The receiver is opt-in, addressed to that PID, accepts only status/observe/pause and fresh UUID requests with at most five seconds of validity, and suppresses duplicate IDs within that window. Replies are snapshots taken on the serial engine queue, not acknowledgments of notification submission. Compare the printed PID, revision, generation, mode, timer, pending-work and probe-stop fields with the current installed candidate and the matching Test control snapshot log. A mode selection succeeds only with a matching reply and appropriate engine state. Observe initially may report baselineReady=false; a later status query after settling can establish a baseline. Pause requires timerActive=false, pending=false, probeStopped=true. A timeout or unconfirmed reply is not proof that the requested change did not occur; do not blindly retry or proceed to a trial. One status-only query can resolve uncertainty if the channel works; otherwise use the normal UI or leave the trial blocked.

The local-session distributed notification transport is not authenticated and may lose or delay notifications. UUID/PID/revision/expiry checks correlate messages, not authenticate another same-session process. This is an explicit disposable-testbench facility, not a production security boundary. No command can select any recovery mode, drag diagnostic, stage-evidence probe or quit; do not extend the allowlist to mutation-capable modes without a separate authorization/security design. This does not bypass macOS accessibility or input permissions. There is no external network listener, new entitlement, or system preference change. Native build and IPC behavior must be verified on the exact candidate before using this interface in experiments.
