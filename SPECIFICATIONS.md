# StageGuard specifications

Status: initial proposal for review, 2026-11-30. It does not assert that the current app satisfies these requirements or settle questions the user has not decided.

## Read this first

StageGuard exists because, with Stage Manager enabled, opening or activating a window can cause the windows the user was working with to be moved out of the current stage. The project explores additive activation: bringing the desired window into the working context while retaining the existing windows. See [root demands](specs/10-root-demands.md) for the user problem and [derived requirements](specs/20-derived-requirements.md) for consequences.

A “stage” is a group of windows managed together by macOS. A “destination” is the window or stage activated after leaving the previous working group. A window can be a stage member and still be covered or lack keyboard focus.

## Document map and authority

- [Root demands](specs/10-root-demands.md): underlying needs and the evidence supporting them.
- [Derived requirements](specs/20-derived-requirements.md): proposed behavioral and safety consequences, linked to their roots.
- [Open questions](specs/90-open-questions.md): unresolved product decisions and platform knowledge.
- [Contributor guide](DEVELOPING.md): orientation, source, build, tests and evidence standards.
- [Development frontier](docs/FRONTIER.md): current candidate, evidence, unresolved investigations and next work. It is a dated, changeable snapshot, not a specification.

Root demands and derived requirements are proposed specifications, subject to review; citations to conversation and project material explain provenance. Implementation, tests, old README passages, observations and handoffs are evidence, not requirements solely because they exist. No document establishes successful behavior without relevant verification.

For a behavioral problem: record observation and environment; identify the relevant requirement; classify implementation defect, deficient specification, changed platform behavior or unknown; revise the proposed specification where necessary before choosing a fix; verify the requirement and disclose limitations. Keep user intent, observations, technical hypotheses and implementation decisions distinct.
