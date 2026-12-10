# Experimental development principles

Status: current working approach, adopted 2026-12-06. These principles guide exploratory development; task-specific human instructions and product requirements remain controlling.

## Objective

Optimize for the shortest path to useful, running StageGuard software. Prefer learning from a small real experiment over spending time proving that unexecuted code is safe against hypothetical failures.

The immediate development question is usually: **Can we build it, launch it, and make one useful operation work?** Answer that before expanding into broad compatibility studies, architecture reviews, or defensive frameworks.

## Default loop: VM first, fail fast

Use an available disposable macOS VM as the primary environment for early implementation and experimentation.

The default loop is:

1. Make the smallest change that could enable or expose the desired behavior.
2. Build the app.
3. Launch it in the VM.
4. Try one useful end-to-end operation.
5. Inspect what actually happened and capture the specific failure if it did not work.
6. Fix the observed blocker, simplify the experiment, or revert the VM snapshot and try another approach.

Keep loops short. Prefer direct observations, simple assertions, ordinary logs and debugger output over elaborate instrumentation built in advance. A crash or a broken experimental VM state is acceptable when the environment is disposable and the result is informative.

Do not delay the first useful VM run to investigate whether behavior will differ on a physical Mac. Investigate VM limitations when an actual experiment encounters one, or when a specific decision depends on it. Host-specific verification comes later, when the VM has demonstrated useful behavior or a concrete host-only question must be answered.

## Experimental builds may be deliberately under-guarded

“Zero-safeguard” describes the experimental application path, not the environment containing the experiment.

In an isolated experimental branch, worktree or source copy, it is acceptable to temporarily bypass selected production authorization checks, defensive fallbacks, retry logic or recovery machinery when they obstruct learning about the core operation. It is also acceptable to replace speculative handling with a direct assertion, explicit failure or crash.

Do not spend experimental time making every failure recover gracefully. Let the failure occur, capture enough information to reproduce it, and then decide whether to fix, simplify or discard the experiment.

The minimum containment remains:

- Keep experiments separate from the production candidate and preserve a known source baseline.
- Use a disposable VM or other explicitly designated disposable environment; take a snapshot when rollback is useful.
- Keep experimental bypasses in the experimental build. Never silently carry them into the production candidate.
- Do not use this policy to bypass macOS permission controls or to authorize changes to the host, a protected guest, signing/deployment state or released software.

Within a task that explicitly assigns work in the disposable VM, routine reversible edits, builds, launches and retries are part of the experiment; they should not require a new approval for every iteration. Stop and seek direction when the next action crosses the task's environment, permission, guest-interaction or deployment boundary.

## Keep the experiment simple

Do not add speculative safeguards to the experimental path. Keep it focused on the core operation; let failures surface in the disposable VM, capture what happened, then fix, simplify, or revert.

Experimental simplification and production hardening are separate activities. Do not carry experimental bypasses into the production candidate.

## Keep experiments separate from production

Experimental code exists to discover what works. It may be incomplete, under-guarded, noisy or disposable.

When an experiment succeeds:

- Reproduce the useful behavior before treating it as established.
- Identify the smallest implementation change worth keeping.
- Port it deliberately to the production candidate.
- Preserve product-required checks and add only the safeguards justified by requirements or observed failures.
- Verify the production path separately; an experimental success is not automatic release or deployment acceptance.

When an experiment fails, retain the concise failure evidence and revert or revise it. Do not preserve a failed design merely because it has accumulated reviews or tests.

## Plan and track experimental effort

Before a substantive undertaking, state the desired observable result, expected route, alternatives, milestone budgets and reconsideration conditions. Keep a fixed original estimate and compare actual progress and expenditure throughout the work, including unsuccessful preparation and coordination. Plan exhaustion is normal: Sol autonomously identifies avoidable effort and useful learning, compares alternative routes, changes the approach where warranted, records revised observable acceptance, allocation and reconsideration conditions, and continues authorized work. Retain original and cumulative figures and track each renewed phase separately; no routine human reapproval of a revised plan. Do not treat an owner's reaffirmation of planning guidance as an end to an active loop; preserve explicit human pauses and the current reservation. Binding approvals and actual environment boundaries remain controlling. A short action is not fail-fast if the overall undertaking is not converging. StageGuard's concrete [mandatory effort and progress check](HANDOFF-TEMPLATES.md#mandatory-effort-and-progress-check) runs at each operational exchange using the active undertaking ledger. Keep it lightweight; estimates are working budgets for reconsideration, not promises or authority to expand scope.

## Lightweight evidence, not paperwork

For each meaningful experiment, record enough to reproduce and interpret it:

- Source revision or exact working-tree identity.
- VM macOS version/build.
- Build or launch command, if relevant.
- Operation attempted and observed result.
- The relevant error, log excerpt or screenshot.
- The next concrete change or question.

Do not produce a comprehensive qualification report for every small iteration. Use focused tests when they answer the current question; run broader suites when the change warrants them. Unit and policy tests are useful, but do not substitute for trying the actual operation in macOS.

Commission a source review, compatibility survey or threat analysis when it can resolve a concrete consequential question or change the next action—not as a ritual prerequisite to experimentation.

## Approval boundaries

These principles set the preferred development tempo; they are not blanket authorization for every environment or action. The human's current task instructions continue to control.

In particular, this document does not itself authorize:

- Changes to host permissions, TCC settings, signing identities or system configuration.
- Interaction with a protected or non-disposable guest.
- Deployment to a protected host or guest, merging into a production branch, or releasing software.
- Destructive actions outside the explicitly designated disposable environment.

Ask for the relevant authorization when an experiment needs to cross one of those boundaries. Do not pause ordinary reversible iterations inside an explicitly assigned disposable VM merely to seek repeated approval.

## Working rule

**Get StageGuard running in the VM. Make it do something useful. Learn from what breaks.**
