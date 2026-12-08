# Contributor onboarding

The [contributor entry](CONTRIBUTING.md) and [integration manifest](contributique.json) establish the work-entry route into [Contributique](https://github.com/BilinSun02/contributique) on published main. Resolve the maintained [scope profile](docs/contributique/scope.json), load the applicable rules and local adaptation, and consult the [undertaking-checklist contract](https://github.com/BilinSun02/contributique/blob/main/docs/undertaking-checklists.md) and branch-local checklist before commit-producing work. This file owns StageGuard-specific technical workflow, not shared contributor methodology. See [adoption and validation](docs/contributique/adoption.md).

Start with [SPECIFICATIONS.md](SPECIFICATIONS.md), then read the root demands, derived requirements and open questions. Read [the development frontier](docs/FRONTIER.md) for the current investigation. Specifications are proposals pending review; the frontier and old README are evidence and implementation context, not independent authority for the product.

For the current experiment-first workflow, read [Experimental development principles](docs/DEVELOPMENT-PRINCIPLES.md). The default is VM-first: build, launch, try one useful operation, inspect actual failures, then fix or revert. Do not delay the first useful run for speculative host-fidelity analysis or broad defensive reviews. Keep experimental bypasses isolated; host permissions, protected guest actions and deployment remain separately authorized.

## What the app currently explores

The existing branch describes a native Swift menu-bar agent that observes Stage Manager and attempts reactive repair after a stage transition. It reads window and accessibility metadata and uses accessibility actions, with experimental input-based fallbacks. A successful action return or posted input does not establish that windows grouped correctly. Current implementation behavior can differ from the desired result.

The branch README documents current menus, permissions and evolving implementation; its long experimental history may describe candidate-specific behavior. Consult code and the exact commit before asserting it applies.

## Source and local checks

At the examined branch, Sources contains the policy, macOS integration and menu/agent entry point; Tests contains policy checks; Tools contains diagnostic helpers. Use ./test.sh for automated checks and ./build.sh for the native bundle. Run on an appropriate macOS environment and report commands, exact commit, output and unrun gates. Do not imply tests that were not run passed.

Accessibility trust, event posting and input monitoring are separate capabilities. The existing build supports STAGEGUARD_SIGN_IDENTITY for a persistent identity. Verify signing identity, app path and trust for the actual build; a stable signature may reduce but does not guarantee reauthorization. Do not bypass system permission checks.

## Native testing

Use the current authorized test bench and disposable windows. Record macOS version, exact build, mode, actual stage membership, bounds, foreground and observable focus before and after. Keep input idle during baseline trials. Test interruption separately and establish that input reached the guest during the relevant interval. Pause between or after trials. Never substitute a guessed target or treat a window’s appearance as proof of stage membership.

When Computer Use operates a VM or Screen Sharing session, ordinary app lookups such as `getApp("Console")` or `getApp("Terminal")` resolve on the controller Mac, even when that app is visible inside the guest. Retain the UTM or authorized Screen Sharing window as the Computer Use target; open the required app through the guest/remote desktop UI and keep subsequent screenshots, clicks, typing and log retrieval on that remote surface. For example, a request to run a Terminal command on the test machine means opening Terminal *inside* the VM and executing it there, not opening controller Terminal through app lookup. Verify the guest OS/build, running candidate/PID and fresh log interval. Prefer the guest's own flat StageGuard log when feasible. Controller Console is appropriate for explicitly host-side crash investigation, not as a substitute for guest runtime evidence. If target access fails, report the blocker rather than switch machines. See the detailed controller/target procedure and examples in [AGENTS.md](AGENTS.md#computer-use-controller-and-target-are-different-machines); the current UTM-only guest surface and other test constraints remain in force.

On 2026-12-07 the human trialed Screen Sharing to VMTestBench, then shelved it and restored **plain UTM** as the guest-control interface. See the [comparative input findings](docs/VM-INPUT-2026-12-07.md). Do not use Screen Sharing unless the human reauthorizes it; leave its existing configuration and saved connections unchanged. Use inspected direct typing and targeted guest Accessibility Keyboard for failed characters/modifiers as described in [AGENTS.md](AGENTS.md#utm-guest). Verify the complete command before execution. No host configuration changes or credential/keychain access are authorized. The one-off restriction against standalone Shift input in the current test assignment is not a general prohibition on the product’s existing Shift fallback.

## Changes and evidence

Diagnose against requirements before choosing an implementation. Classify a problem as implementation defect, specification gap, changed observed macOS behavior or unknown. Amend proposed requirements when needed and distinguish product choices from OS observations. Preserve exact experiment and provenance in an evidence record; update the frontier separately. Do not promote a test observation or historical workaround into a requirement without a reason.
