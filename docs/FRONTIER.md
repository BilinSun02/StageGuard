# Development frontier: additive recovery

Snapshot: 2026-11-30. This is a work-in-progress record, not a normative specification. Verify branch state and test environment before action.

The experimental recovery candidates below are on `fix/no-shift-recovery`. This document can be read from `main`. Use the exact candidate revision for a trial.

See the [provisional agent arrangement](PROVISIONAL-AGENT-ARRANGEMENT.md) for the proposed assignments for this round.

## Current problem

The initial recovery approach used an accessibility action to move windows into the destination stage. An experimental Shift-click fallback was also used when the action did not group windows. When a recovered window covers the Stage Manager strip, a later thumbnail can be inaccessible. A bounded strip-reveal and retry was explored. The user requested a modifier-free alternative after modifier delivery and release were difficult to test, and for users who dislike Shift. A no-Shift drag is experimental; no end-to-end native success is established by the evidence summarized here.

## Candidates and status

- SG-DIAG-01 candidate: a712746643c43f9b2054766eb247dbaad8d54eb7 on fix/no-shift-recovery, verified 2026-11-30; three documentation-only commits after 999193ae229b66581c06d4b9fbe1e20166e0c6aa. Test the pinned revision, not a moving branch. Source review found no recovery path from the new read-only diagnostic. Policy tests, signed native build, installation, initial read-only native switch and fresh Pause/Quit checks reported; see SG-DIAG-01 below. Independent membership evidence remains unproven.
- cec37a735c04376bc5ab9767e63ffd93e901f6cc was built and tested on the UTM macOS 26.6.2 guest. Its automated suite and native build passed; launch reported Accessibility, event-posting and input-listening permissions. Observe was launch default.
- The previous coder reported that 999193a adds opt-in read-only stage evidence, including desktop Space, ordering, an accessibility survey and WindowManagement log observation. It reported focused Swift checks, but not full test.sh, native build or runtime. Inspect the implementation and verify it on macOS before relying on it.
- Earlier f3b755a testing observed three-window AX recovery with fewer unrelated stages. This is not proof that a modifier-free drag succeeded.

## SG-DIAG-01: initial native read-only diagnostic — smoke complete

Luna reports (2026-11-30, UTM guest macOS 26.6.2 build 25G83) successful policy tests, native build, original signing identity restored with user-domain Code Signing-only trust, stable-path installation, and all three permission diagnostics true. Pinned candidate a712746643c43f9b2054766eb247dbaad8d54eb7. One ordinary native stage switch was observed in read-only mode, then Pause selected. A later host UTM 5.0.9 crash followed a scroll while guest Console displayed the log; reported Virtualization HID stack and timing favor a host input-path failure, but indirect StageGuard contribution is not excluded. Guest rebooted. No deliberate crash reproduction.

SG-DIAG-01n recovered the original interval: 22:51:35Z baseline space 1, visible=[], groups [[1565],[221,1558],[161],[1630]]; 22:52:02Z transition tracked [161,221,940,1357,1558,1565,1630]. AX survey visited=7, failures=0, truncated=false; app/group/list/button schema and attribute names (including AXWindowsIDs), but attribute value types not reported. SkyLight sampled 7/7, reported spaces:[1], order=orderedIn, SLSCopySpacesForWindows selector 7, SLSWindowIsOrderedIn; same active Space and matching brackets. Continuity remained unproven. UnifiedLog startup reported started; no marker records observed in interval (privateDataRequested=false). No recovery actions reported. Original Pause 22:52:21Z. The empty baseline means this is a smoke test of observation, not a controlled proof of independently prepared singleton membership, nor proof of settled-state sampling.

Post-relaunch SG-DIAG-01m baseline 23:19:44Z visible [109,160], groups [[59],[75],[65],[115]], SkyLight 6/6, activeSpace 1 before/after, bracketMatches=true, AX visited=7/truncated=false/failures=0, continuity unproven. Luna reports the StageGuard and log-stream PIDs 914 and 989 absent after Quit; InputWitness PID 485 remained. Fresh SG-DIAG-01n Pause check directly verified child PID 1070, PPID 1057 (StageGuard), armed 23:27:35Z, Pause 23:28:15Z; after 2.5s StageGuard 1057 remained and child 1070 was absent. No new stage switch or scroll. Initial smoke complete; marker delivery and independent group inventory are not established. Final old candidate state paused.

## SG-DIAG-02: focused log lifecycle candidate

Branch fix/stage-evidence-lifecycle, pinned revision 62bfd7e461b891011751dace3608255aa0c18478, based on the native-smoke candidate. Coordinator changed only diagnostic subprocess handling and framing plus focused tests. On baseline invalidation, restart the diagnostic subscription with the current cancellation generation; reject retired child reads, bound records to 256 KiB and discard oversized records through newline, use nonblocking pipe reads, report start/EOF/error/cleanup with PID, poll for exit up to 0.75s after termination request, refuse overlapping live children and defer menu Quit if cleanup is unconfirmed. This is a bounded polling interval, not a guarantee about Foundation calls. No recovery guards or mutation routes changed. Six isolated framing checks passed in a Linux Swift harness containing the same framer and equivalent assertions; full repository test.sh, native build and lifecycle checks for this revision are pending. Next: test ordinary diagnostic start, Reset Baseline (old PID exits and new PID has same StageGuard PPID), Pause, re-entry and Quit. No deliberate crash, stage grouping or input posting. Then address ordered AX IDs, unrepresented inventory and settled sampling in a separate candidate.

## Latest saturated observation: R21

On cec37a7, baseline visible source IDs were [161,879,940], with witness 1357 and unrelated groups [576], [221], [1099]. After witness activation, 940 joined the witness; 161 and 879 remained missing. The outcome was partialMembership, with no unexpected IDs and no blocked groups. StageGuard refused further mutation when an unrelated group no longer appeared in the actionable strip. Finder 1099 still matched the observed AX identity, but its stage continuity was unproven. A visible or absent thumbnail is not a complete independent stage inventory.

**Fixture caveat:** because UTM thumbnail dragging and modifier shortcuts were unreliable, the tester reconstructed the source group using StageGuard’s own AX recovery. The recorded baseline is useful; the trial is not an independently prepared reproduction. Window IDs are session-specific. The prior coder agreed with this limitation.

A separate cec37a7 trial received ordinary keyboard input within the protected interval and stopped with inputOrCancellation and noMutation=true. It used two source windows, so it is evidence for that cancellation case only.

## Next investigation

1. Static review completed for SG-DIAG-01: diagnostic tick exits before recovery; log termination is requested but not awaited, and lifecycle/generation and transient-snapshot limitations remain. See the [prior-art and engineering record](STAGE-MANAGER-PRIOR-ART.md) for follow-ups.
2. Completed policy tests, signed native build and launch permission verification in UTM at the pinned revision.
3. Completed SG-DIAG-01 smoke; test SG-DIAG-02's log lifecycle candidate on the same bench, including Reset Baseline. No saturated fixture or recovery gesture yet.
4. After SG-DIAG-02 lifecycle evidence, address transient/settled sampling, ordered AX IDs, preview metadata and bounded unrepresented-window inventory as read-only leads. Then run a controlled overflow trial before changing recovery safeguards.
5. Continue the broader acceptance matrix: accessible and covered strip, mode comparisons, interruption by pointer/scroll/key where delivered, membership, geometry, visibility, stacking and focus. Do not infer drag success from submitted events.

UTM has intermittently failed to deliver thumbnail drags and modifier combinations. Validate delivery rather than interpreting automation failure as StageGuard failure. The detailed prior handoff and VM logs are historical evidence; obtain exact logs from the test bench where available.

## Prior-art review

Completed initial focused review on 2026-11-30: [Native Stage Manager prior art and engineering implications](STAGE-MANAGER-PRIOR-ART.md). The record includes pinned upstream revisions, platform evidence, limitations, attribution and an ordered work plan. No complete independent native overflow-group inventory was established. StageKeeper's historical preview-mapping heuristics are leads for measurement only; its current own-stage engine is not native Stage Manager evidence. The diagnostic candidate and existing recovery guards are unchanged.

Before proposing another Stage Manager probe or changing recovery safeguards, take a focused pass through public reverse engineering notes and existing open-source implementations. Look for ways to identify stages and their members, including groups outside the visible strip, and for evidence about grouping actions, transition timing, and WindowManagement logs. Compare each finding with what StageGuard already measures.

Start with the references already collected on the recovery branch and follow their source links. [StageKeeper](https://github.com/ninthspace/stagekeeper) and the [mac-computer-use Stage Manager notes](https://github.com/TheGuyWithoutH/mac-computer-use/blob/main/NOTES.md) are starting points. Use [Apple’s Stage Manager guide](https://support.apple.com/guide/mac-help/organize-your-mac-desktop-with-stage-manager-mchl534ba392/mac) for the documented user-facing behavior.

Record the source and revision, any reported macOS version, what the source actually observes, and what still needs a VM check. Pay particular attention to whether a signal identifies a window, a desktop Space, or a Stage Manager group. Share a short summary with links and explain which findings change the next experiment. The previous coder looked for relevant sources, and the testing agent has yet to independently review those findings. Keep recovery safeguards in force while the underlying evidence is uncertain.
