# Derived requirements

Status: initial proposals derived from [root demands](10-root-demands.md), not a claim of implementation or acceptance. IDs are stable identifiers for discussion; examples are not exhaustive.

## Behavior and evidence

### DER-01 — Additive result (ROOT-01, ROOT-02)

When intervention applies, aim to bring the newly activated window and the prior working windows into a usable working context. Record what was intended and what actually occurred. The exact trigger policy and how deliberate stage switching is distinguished are [open](90-open-questions.md).

### DER-02 — Separate success dimensions (ROOT-01, ROOT-02, ROOT-05)

Evaluate stage membership, final window bounds, visual occlusion, foreground application and keyboard focus independently where observable. API acceptance, event submission and membership alone do not establish complete user-visible success. Explicitly label unobserved or ambiguous dimensions.

### DER-03 — Unrelated windows and uncertain targets (ROOT-02)

Do not knowingly select an unrelated window or guess a target. If a required target or precondition cannot be established with the evidence the chosen mechanism needs, refuse that action and report the limitation. The exact-thumbnail hit test is an explicit constraint for the current synthetic drag investigation, not a mandate that every future approach use thumbnails.

### DER-04 — Cancellation and control (ROOT-02, ROOT-03)

Pause must prevent new intervention; Observe must not perform recovery. During an armed attempt, relevant user input or a changed stage can invalidate assumptions. A pending action must stop when its safety conditions are invalidated. An in-flight OS call may not be revocable; report what was actually done and do not imply rollback.

### DER-05 — Modifier-free option (ROOT-03, ROOT-04)

Offer a route that does not require the user to press Shift. Where testing a synthetic modifier-free gesture, verify both event execution and actual resulting grouping. Retain user choice and do not assume one unverified mechanism is the only possible implementation.

### DER-06 — Honest compatibility and permissions (ROOT-05, ROOT-06)

Record exact macOS version, app build and permission diagnostics for native tests. Separate accessibility trust from input-posting and monitoring capability. Respect OS authorization; persistent identity may reduce reauthorization but does not guarantee it. Do not infer support for one OS version from results on another.

### DER-07 — Truthful unknowns (ROOT-02, ROOT-05)

Window identity, a desktop Space mapping, and presence in the exposed Stage Manager strip are different facts. Missing from an exposed list does not prove absence from a stage. A partial or uncertain result must not be reported as complete recovery.

### DER-08 — Bounded experiments (ROOT-02, ROOT-03)

Tests that can modify native window arrangements use disposable windows, capture preconditions and outcomes, and leave the agent paused afterward. Retain exact commit and environment. A one-off testing restriction does not automatically become a permanent product rule.
