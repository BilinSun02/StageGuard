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


## 17H–17J — resumed native trials (2026-12-08, tester reports)

- 17H: in the verified guest, Luna submitted the known empty account password field using Return once; the app chooser opened, the exact livepress.app was selected, and the grant appeared ON. Subsequent helper AX trust checks passed. No repeated human intervention reported. Fresh run after confirming no previous result: exposed groups Maps, TextEdit, System Settings, Screen Continuity; visited=7 candidates=0; no eligible group, no AX mutation. Notes foreground. OSK restored OFF.
- 17I: preserved 17H result as /tmp/sg-live-press/result-17h (455 bytes; lowercase suffix chosen after input translation); verified original path vacant. Opened Calculator and observed its ordinary window, then ran helper once. Selected Calculator ID 91, visited=7 candidates=1. Before add: Notes foreground, ID 91 bounds H=102 W=31 X=16 Y=151, onScreen=1. AXAddToStage returned 0; Calculator foreground, ID 91 bounds H=408 W=230 X=62 Y=30, onScreen=1. Subsequent scan listed Maps, two TextEdit IDs, System Settings, Screen Continuity, candidates=0; AXPress not attempted because exact exposed group absent. Notes restoration accepted=true; Notes foreground and Calculator bounds unchanged, onScreen=1. Reported screenshot showed Calculator partially behind Notes.
- 17J: separate persistence observation, no AX mutation. Dictionary activated from guest Terminal, normal foreground window observed. Notes activated via Dock, without independent Calculator activation. Two settled screenshots reported Notes foreground and no Calculator visibly alongside it. No helper rerun, repositioning or manual grouping.

Disposition: immediate materialization/coexistence observed, persistent recovery not demonstrated. AXPress remains untested; do not conflate this with rejection. Intermediate Dictionary foreground was observed; no direct independent stage-ID oracle or fresh Calculator ID capture during the persistence test, so the cause of final absence is not established. The evidence is a tester report, not independently inspected screenshots/full logs. M2 remains open.

Collaboration: 17H dispatch included the mechanically retrieved authentication capsule and Luna reports the expected ordinary authentication succeeded. This is an encouraging observation of the revised context-delivery mechanism, not proof of durable improvement or a controlled causal comparison. 17I–17J continued without redundant human escalation. The standing per-action reminder remains unchanged. Keep longer-term evaluation open on adopt/contributique.

## Next experiment — SG-CALCULATOR-SHIFT-18

Try the previously successful recovery family (HID Shift-click) with the Calculator source that 17I established could be discovered through the live AX inventory. Derive sg-calculator-shift.sh from sg-weather-reveal.sh at bda78ff2517b71a799fd16c838606bcd04b0b4e8; keep a fresh exact Calculator-only singleton match, center hit-test, Notes foreground and input-idle checks, bounded left-edge reveal if necessary, and explicit modifier release. The run mode activates Calculator then Notes and opens the helper in background. Do not assume ID 91 persists. One trial, no AXAddToStage and no AXPress. Exact new app authorization may be needed; use normal guest permission procedures and obey all binding requirements. Preserve livepress results. Verify visual coexistence; only if observed, separately assign persistence observation, ideally with visible source disappearance in the intermediate stage and reappearance on return. No production code changes. Native build, input delivery and grouping remain untested for the new helper.
