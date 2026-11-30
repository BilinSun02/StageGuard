# Open questions

Status: unresolved. These are not answers to be guessed from existing implementation.

- **OPEN-01 — Trigger and intent.** Which activation events should trigger additive behavior? How can deliberate stage switching be distinguished, and what should happen when intent is ambiguous?
- **OPEN-02 — Complete user-facing result.** What visibility, geometry, focus and stacking guarantees are mandatory versus best effort? How should conflicts and partial results be communicated?
- **OPEN-03 — Scope.** What should happen with multiple displays, multiple Spaces, full-screen, minimized or unusual windows, and excluded applications?
- **OPEN-04 — Defaults and choices.** Which recovery modes should be exposed and selected by default after acceptance? The current Observe launch default is an implementation behavior, not a final product decision inferred here.
- **OPEN-05 — Stage inventory.** Can hidden or overflow Stage Manager groups be independently enumerated or their continuity verified on supported macOS versions? Four exposed thumbnails in particular VM tests do not prove a universal capacity or loss of a hidden group.
- **OPEN-06 — Mechanism.** Can accessibility actions, modifier-free drag, another native approach, or a combination achieve the required behavior reliably without unacceptable side effects? How does each behave on macOS 26 and 27?
- **OPEN-07 — Authorization friction.** Does persistent signing suffice across relevant updates, or is a stable permission-bearing component with a separate frequently changing component warranted? What security and compatibility boundaries would such a design require?
- **OPEN-08 — Verification and support.** What native acceptance matrix, platforms and OS versions constitute a supported release? A policy suite alone is insufficient.

For each question, identify the decision needed, evidence, platform/version and what remains ambiguous. New platform facts should cite their source or exact experiment; they are not automatically product requirements.
