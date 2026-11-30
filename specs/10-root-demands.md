# Root demands: why StageGuard exists

Status: proposed reconstruction. This document separates directly stated needs from inferences. Unresolved scope belongs in [open questions](90-open-questions.md).

## The user problem

Apple Stage Manager organizes windows into groups called stages. In the situation motivating this project, opening or activating a different window can cause the windows a person was using to move out of the current stage. The person wants to work with the newly activated window alongside the existing windows instead of losing the working context.

Example: Terminal, TextEdit and System Settings are being used together. The person activates a Finder window on another stage. The intended additive experience is for Finder to be usable with the earlier windows, rather than the earlier working group disappearing. This is a motivating example, not a claim that all four windows will be unobscured or that the current implementation accomplishes it.

## Demands

### ROOT-01 — Preserve the working context during additive activation

**Source:** [repository description](https://github.com/BilinSun02/StageGuard) says “don't minimize all windows when opening a new window”; the branch README calls the goal additive activation. The user’s acceptance scenario asks to restore the previous group when Finder is activated.

**Demand:** make the newly activated window usable without unnecessarily losing the windows the person was already working with. The feature should address the user experience, not merely return a successful API status.

### ROOT-02 — Avoid collateral changes

**Source:** the user requested original/final bounds, visibility, focus, stage membership and unrelated-window checks. The current test instructions prohibit guessed thumbnail clicks.

**Demand:** preserve the user’s intended windows, arrangement and control as far as feasible; avoid unintentionally involving unrelated windows or acting on an uncertain target. Do not claim full success when membership, geometry, visual visibility or focus has not been established.

### ROOT-03 — Preserve user control

**Source:** the user requested Observe, Preserve and Pause comparisons, and interruption trials. The README notes intentional stage changes and incidental switches can look alike.

**Demand:** make intervention controllable and stop unsafe pending intervention when user activity invalidates its assumptions. How the product should distinguish deliberate switching from incidental activation remains open.

### ROOT-04 — A path without Shift

**Source:** after attempts to test an existing Shift-click fallback, the user requested a pathway that does not use Shift, both for testing and for users who dislike it. Modifier delivery and release were difficult to establish through the remote testing setup.

**Demand:** provide a practical recovery path that does not require the user to use Shift. A synthetic no-modifier drag is an experimental candidate, not the demand itself. Whether a particular mechanism should be the default remains undecided.

### ROOT-05 — Compatible, verifiable macOS behavior

**Source:** the user stated that macOS 26 and 27, and likely other versions, are desired targets. They asked for native verification and precise per-test evidence.

**Demand:** investigate compatibility across those versions and report actual support and failures accurately. A passing policy test or a posted gesture alone is not evidence of native recovery. The supported version matrix and release criteria remain open.

### ROOT-06 — Minimize repeated authorization friction

**Source:** the user described repeated reauthorization after rebuilds as a major slowdown and asked the coder to consider a stable permission-bearing part with separately changeable behavior. Persistent signing has helped on the VM; a refactor or its necessity has not been established.

**Demand:** reduce unnecessary repeated permission and authentication work while respecting macOS permission boundaries. Do not infer permission to bypass platform security.

These needs do not establish that StageGuard must intercept Dock actions, inject code, use a private API, or preserve the current architecture. Those are design questions. See [derived requirements](20-derived-requirements.md).
