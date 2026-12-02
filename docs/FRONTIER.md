# Development frontier: additive recovery

Snapshot: 2026-11-30. This is a work-in-progress record, not a normative specification. Verify branch state and test environment before action.

The experimental recovery candidates below are on `fix/no-shift-recovery`. This document can be read from `main`. Use the exact candidate revision for a trial.

See the [provisional agent arrangement](PROVISIONAL-AGENT-ARRANGEMENT.md) for the proposed assignments for this round.

## Current checkpoint — 2026-12-02, dev/recovery-session-policy

The newer evidence below supersedes the November 30 statement that no native modifier-free success has been established. See [detailed trial history](SG-CONTROL-APPROVAL-PROVIDER.md).

- UTM macOS 26.6.2 arm64, isolated autonomous testbench revision e2366053c93069cd468a33a59cb2936e0100098a, PID9273 paused generation20 on tester report. Test-only approval is not production biometric acceptance.
- 15e: independently visible guest keyboard input reached the observer inside the eight-second witness interval and vetoed before posting recovery input. Pointer-veto trial remains inconclusive.
- 15f: modifier-free one-shot drag transferred Terminal136 to Activity Monitor64, with complete expected membership, exact Terminal geometry and destination focus. Occlusion not fully evaluated.
- 15g: recovery-created source pair64/136, destination Settings31. Correct pair selected, 14 submitted events, one submitted up; only136 joined and was repaired,64 stayed in strip. Unrelated exposed groups175/124/125 unchanged at intermediate checkpoint. Normal terminal path requires equal post-restoration snapshot, but independent hidden group continuity remains unproven.
- 15h: both successful and partial trials observed an extra tagged mouse-up, not an exact adjacent duplicate. Not sufficient to explain partial transfer. No gesture/release changes warranted on this evidence.
- 15j: exact source c8f6764e3799ef37eb2034ad058adc44e734b2cd, all ten pinned blobs verified, 380 PASS/0 FAIL/0 SKIP and native ad-hoc scratch build/signature verified. Adds observational partial-drag exposed-scope logging, not residual recovery. New build not installed/launched. Final reported testbench revision has transcription discrepancy; exact helper checks before/after and next status reconciliation should settle it.

Next development gate: establish a separately verifiable continuous observer/authorization boundary across a drag and subsequent restoration before considering any residual mutation. Existing AX-only continuation is not transferable by assumption. Preserve one-shot diagnostic and terminal partial behavior. Do not redeploy merely to gather already available historical evidence. Independent fixture setup, native final scope diagnostics, pointer-veto receipt and production authorization remain outstanding.

## Historical problem statement

The initial recovery approach used an accessibility action to move windows into the destination stage. An experimental Shift-click fallback was also used when the action did not group windows. When a recovered window covers the Stage Manager strip, a later thumbnail can be inaccessible. A bounded strip-reveal and retry was explored. The user requested a modifier-free alternative after modifier delivery and release were difficult to test, and for users who dislike Shift. A no-Shift drag is experimental; no end-to-end native success is established by the evidence summarized here.

## Candidates and status

- Branch fix/no-shift-recovery was observed at 999193ae229b66581c06d4b9fbe1e20166e0c6aa on 2026-11-30. Inspect the ref and changes again before work.
- cec37a735c04376bc5ab9767e63ffd93e901f6cc was built and tested on the UTM macOS 26.6.2 guest. Its automated suite and native build passed; launch reported Accessibility, event-posting and input-listening permissions. Observe was launch default.
- The previous coder reported that 999193a adds opt-in read-only stage evidence, including desktop Space, ordering, an accessibility survey and WindowManagement log observation. It reported focused Swift checks, but not full test.sh, native build or runtime. Inspect the implementation and verify it on macOS before relying on it.
- Earlier f3b755a testing observed three-window AX recovery with fewer unrelated stages. This is not proof that a modifier-free drag succeeded.

## Latest saturated observation: R21

On cec37a7, baseline visible source IDs were [161,879,940], with witness 1357 and unrelated groups [576], [221], [1099]. After witness activation, 940 joined the witness; 161 and 879 remained missing. The outcome was partialMembership, with no unexpected IDs and no blocked groups. StageGuard refused further mutation when an unrelated group no longer appeared in the actionable strip. Finder 1099 still matched the observed AX identity, but its stage continuity was unproven. A visible or absent thumbnail is not a complete independent stage inventory.

**Fixture caveat:** because UTM thumbnail dragging and modifier shortcuts were unreliable, the tester reconstructed the source group using StageGuard’s own AX recovery. The recorded baseline is useful; the trial is not an independently prepared reproduction. Window IDs are session-specific. The prior coder agreed with this limitation.

A separate cec37a7 trial received ordinary keyboard input within the protected interval and stopped with inputOrCancellation and noMutation=true. It used two source windows, so it is evidence for that cancellation case only.

## Next investigation

1. Review the actual 999193a diff and claims, especially that the diagnostic cannot authorize or perform recovery and cleans up its logging subprocess. Keep desktop Space, window identity and Stage Manager group continuity separate.
2. Run full policy tests and a native build of an exact revision in UTM; verify Observe default and permissions. Report any failures and unrun checks.
3. Prepare and verify a fixture independently if possible, recording provenance. Collect baseline and transition diagnostics, including logging availability or redaction, then pause and verify subprocess cleanup.
4. Have the coordinator or coder do the [prior-art review](#prior-art-review) early, alongside candidate review. Use its findings to refine the next experiment and share any resulting test changes with the tester.
5. Continue the broader acceptance matrix: accessible and covered strip, mode comparisons, interruption by pointer/scroll/key where delivered, membership, geometry, visibility, stacking and focus. Do not infer drag success from submitted events.

UTM has intermittently failed to deliver thumbnail drags and modifier combinations. Validate delivery rather than interpreting automation failure as StageGuard failure. The detailed prior handoff and VM logs are historical evidence; obtain exact logs from the test bench where available.

## Prior-art review

Before proposing another Stage Manager probe or changing recovery safeguards, take a focused pass through public reverse engineering notes and existing open-source implementations. Look for ways to identify stages and their members, including groups outside the visible strip, and for evidence about grouping actions, transition timing, and WindowManagement logs. Compare each finding with what StageGuard already measures.

Start with the references already collected on the recovery branch and follow their source links. [StageKeeper](https://github.com/ninthspace/stagekeeper) and the [mac-computer-use Stage Manager notes](https://github.com/TheGuyWithoutH/mac-computer-use/blob/main/NOTES.md) are starting points. Use [Apple’s Stage Manager guide](https://support.apple.com/guide/mac-help/organize-your-mac-desktop-with-stage-manager-mchl534ba392/mac) for the documented user-facing behavior.

Record the source and revision, any reported macOS version, what the source actually observes, and what still needs a VM check. Pay particular attention to whether a signal identifies a window, a desktop Space, or a Stage Manager group. Share a short summary with links and explain which findings change the next experiment. The previous coder looked for relevant sources, and the testing agent has yet to independently review those findings. Keep recovery safeguards in force while the underlying evidence is uncertain.
