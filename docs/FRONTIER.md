# Development frontier: additive recovery

Snapshot: 2026-11-30. This is a work-in-progress record, not a normative specification. Verify branch state and test environment before action.

The experimental recovery candidates below are on `fix/no-shift-recovery`. This document can be read from `main`. Use the exact candidate revision for a trial.

See the [provisional agent arrangement](PROVISIONAL-AGENT-ARRANGEMENT.md) for the proposed assignments for this round.

## Current problem

The initial recovery approach used an accessibility action to move windows into the destination stage. An experimental Shift-click fallback was also used when the action did not group windows. When a recovered window covers the Stage Manager strip, a later thumbnail can be inaccessible. A bounded strip-reveal and retry was explored. The user requested a modifier-free alternative after modifier delivery and release were difficult to test, and for users who dislike Shift. A no-Shift drag is experimental; no end-to-end native success is established by the evidence summarized here.

## Candidates and status

- SG-DIAG-01 candidate: a712746643c43f9b2054766eb247dbaad8d54eb7 on fix/no-shift-recovery, verified 2026-11-30; three documentation-only commits after 999193ae229b66581c06d4b9fbe1e20166e0c6aa. Test the pinned revision, not a moving branch. Source review found no recovery path from the new read-only diagnostic. Policy tests, signed native build, installation and initial read-only native switch have passed; see SG-DIAG-01 below. Pause child cleanup and full evidence review remain pending.
- cec37a735c04376bc5ab9767e63ffd93e901f6cc was built and tested on the UTM macOS 26.6.2 guest. Its automated suite and native build passed; launch reported Accessibility, event-posting and input-listening permissions. Observe was launch default.
- The previous coder reported that 999193a adds opt-in read-only stage evidence, including desktop Space, ordering, an accessibility survey and WindowManagement log observation. It reported focused Swift checks, but not full test.sh, native build or runtime. Inspect the implementation and verify it on macOS before relying on it.
- Earlier f3b755a testing observed three-window AX recovery with fewer unrelated stages. This is not proof that a modifier-free drag succeeded.

## SG-DIAG-01: initial native read-only diagnostic

Luna reports (2026-11-30, UTM guest macOS 26.6.2 build 25G83) successful policy tests, native build, original signing identity restored with user-domain Code Signing-only trust, stable-path installation, and all three permission diagnostics true. The pinned candidate is a712746643c43f9b2054766eb247dbaad8d54eb7. One ordinary stage switch was observed in read-only mode after arming, then Pause visibly selected. Recovered original 22:52Z transition logs reportedly showed AX visited=7/failures=0, SkyLight 7/7 and matching desktop brackets, continuity unproven, no recovery actions. Full raw baseline/transition/comparison and UnifiedLog status are still requested. A later host UTM 5.0.9 crash followed a scroll while guest Console displayed the log; reported Virtualization HID stack and timing favor a host input-path failure, but indirect StageGuard contribution is not excluded. Guest rebooted. No deliberate crash reproduction.

Post-relaunch baseline at 23:19:44Z visible [109,160], groups [[59],[75],[65],[115]], SkyLight 6/6, activeSpace 1 before/after, bracketMatches=true, AX visited=7/truncated=false/failures=0, stageGroupContinuity=unproven. Luna reports StageGuard PID 914 and log-stream child PID 989 absent after Quit (PID roles not independently confirmed in raw output); InputWitness PID 485 remains. This is post-relaunch evidence only. A Pause mode log alone does not prove the specific child exited. Next bounded check: retrieve original full diagnostic interval and verify one fresh Pause child lifecycle with PID/PPID before and after; no repeat of the native switch required. Do not infer membership from Space or ordering data.

## Latest saturated observation: R21

On cec37a7, baseline visible source IDs were [161,879,940], with witness 1357 and unrelated groups [576], [221], [1099]. After witness activation, 940 joined the witness; 161 and 879 remained missing. The outcome was partialMembership, with no unexpected IDs and no blocked groups. StageGuard refused further mutation when an unrelated group no longer appeared in the actionable strip. Finder 1099 still matched the observed AX identity, but its stage continuity was unproven. A visible or absent thumbnail is not a complete independent stage inventory.

**Fixture caveat:** because UTM thumbnail dragging and modifier shortcuts were unreliable, the tester reconstructed the source group using StageGuard’s own AX recovery. The recorded baseline is useful; the trial is not an independently prepared reproduction. Window IDs are session-specific. The prior coder agreed with this limitation.

A separate cec37a7 trial received ordinary keyboard input within the protected interval and stopped with inputOrCancellation and noMutation=true. It used two source windows, so it is evidence for that cancellation case only.

## Next investigation

1. Static review completed for SG-DIAG-01: diagnostic tick exits before recovery; log termination is requested but not awaited, and lifecycle/generation and transient-snapshot limitations remain. See the [prior-art and engineering record](STAGE-MANAGER-PRIOR-ART.md) for follow-ups.
2. Completed policy tests, signed native build and launch permission verification in UTM at the pinned revision.
3. Luna: initial read-only switch and post-relaunch Quit reported; recover exact original diagnostic log interval, confirm child PID/PPID, and complete one fresh Pause cleanup check. No saturated fixture or recovery gesture yet.
4. Prior-art review recorded. After SG-DIAG-01 evidence, address probe lifecycle and transient/settled sampling; investigate ordered AX IDs, preview metadata and bounded unrepresented-window inventory as read-only leads. Then run a controlled overflow trial before changing recovery safeguards.
5. Continue the broader acceptance matrix: accessible and covered strip, mode comparisons, interruption by pointer/scroll/key where delivered, membership, geometry, visibility, stacking and focus. Do not infer drag success from submitted events.

UTM has intermittently failed to deliver thumbnail drags and modifier combinations. Validate delivery rather than interpreting automation failure as StageGuard failure. The detailed prior handoff and VM logs are historical evidence; obtain exact logs from the test bench where available.

## Prior-art review

Completed initial focused review on 2026-11-30: [Native Stage Manager prior art and engineering implications](STAGE-MANAGER-PRIOR-ART.md). The record includes pinned upstream revisions, platform evidence, limitations, attribution and an ordered work plan. No complete independent native overflow-group inventory was established. StageKeeper's historical preview-mapping heuristics are leads for measurement only; its current own-stage engine is not native Stage Manager evidence. The diagnostic candidate and existing recovery guards are unchanged.

Before proposing another Stage Manager probe or changing recovery safeguards, take a focused pass through public reverse engineering notes and existing open-source implementations. Look for ways to identify stages and their members, including groups outside the visible strip, and for evidence about grouping actions, transition timing, and WindowManagement logs. Compare each finding with what StageGuard already measures.

Start with the references already collected on the recovery branch and follow their source links. [StageKeeper](https://github.com/ninthspace/stagekeeper) and the [mac-computer-use Stage Manager notes](https://github.com/TheGuyWithoutH/mac-computer-use/blob/main/NOTES.md) are starting points. Use [Apple’s Stage Manager guide](https://support.apple.com/guide/mac-help/organize-your-mac-desktop-with-stage-manager-mchl534ba392/mac) for the documented user-facing behavior.

Record the source and revision, any reported macOS version, what the source actually observes, and what still needs a VM check. Pay particular attention to whether a signal identifies a window, a desktop Space, or a Stage Manager group. Share a short summary with links and explain which findings change the next experiment. The previous coder looked for relevant sources, and the testing agent has yet to independently review those findings. Keep recovery safeguards in force while the underlying evidence is uncertain.
