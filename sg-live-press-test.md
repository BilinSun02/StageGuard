# Live group AXAddToStage / AXPress — trial 17

Source: sg-live-press.sh at 1f47f7680120a0ad33134d1bee2ee095d13648e5.

## Native build and authorization status

17F tester report: downloaded pinned source, executed the default build, compiled and ad-hoc signed /Users/personal/Downloads/sg-live-press/livepress.app; Terminal printed Built. The targeted OSK-assisted UTM procedure resolved the prior download/build blocker. The helper was not launched.

17G tester report: human answered "Yes, enable it" for the exact new Accessibility grant (local.stageguard.experiment.livepress). Adding the app in guest System Settings triggered a local Privacy & Security account authentication dialog. The tester did not enter a credential; actual grant is not established. The initial coordinator conclusion that human authentication was necessary was incorrect: the human has reiterated that the designated guest account password is empty. Normal guest authentication consists of leaving the password field empty and submitting Return/Enter, subject to binding tool/platform requirements. No failed blank submission has been reported. See main AGENTS.md, Tester builds and authorization, for the mandatory recall procedure. Do not substitute another app or interface to evade authentication. No runtime result yet.

## Interpretation of the existing binary

The run command activates Notes, waits five seconds, and opens the helper without foregrounding it. The helper requires AX trust and Notes foreground, selects an exposed homogeneous group whose owner is in the permitted list and whose initial actions include both AXAddToStage and AXPress, and records exact IDs and bounds.

| Observed result | Supported conclusion |
| --- | --- |
| Accessibility unavailable / Notes not foreground / no permitted group / ambiguous group | No eligible action taken; not evidence against AXPress. |
| AXAddToStage nonzero | Add rejected; this trial did not test press. |
| AXAddToStage zero, exact group disappears or other press precondition fails | Add accepted; press was not attempted. Do not call this an AXPress failure. |
| AXPress attempted and nonzero | Press rejected in this observed context. |
| AXPress zero, source bounds increase / focus changes | Evidence of action acceptance and possible window materialization, not persistent membership. |
| Source and Notes visibly coexist after final Notes activation | Immediate coexistence observed; persistent grouping still unverified. |
| Same source and Notes coexist after switching to an unrelated permitted app and back to Notes | Candidate evidence of persistent native grouping; capture screenshots and exact IDs when possible. |

The result file is /tmp/sg-live-press/result. Preserve its full content for each trial before any rerun. A final Notes-only view, or a CG onScreen flag without visual coexistence, is not M2 success. If a trial succeeds in immediate coexistence, request a separate bounded persistence check; do not repeat the mutation automatically. No new executable or permission grant is introduced by this record.
