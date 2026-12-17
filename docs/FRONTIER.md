# StageGuard development frontier

Status: 2026-12-16. The owner has ended the previous development arrangement and will perform native testing directly. No historical assignment is active. Product code, requirements and experiment branches are unchanged.

## Objective and candidate

The goal is additive activation under native Stage Manager: retain working windows when activating a destination. Distinguish immediate visual materialization from persistent grouping after a separate stage switch. See [specifications](../SPECIFICATIONS.md).

- Main contains an early prototype. Later experimental candidates live on separate branches; do not conflate main with the installed build.
- Last reported installed candidate: [b475c2fd3546af8767bc45fe727908796b0caa0b](https://github.com/BilinSun02/StageGuard/commit/b475c2fd3546af8767bc45fe727908796b0caa0b), VMTestBench macOS 26.6.2 (25G83), PID 25916, paused gen11, baselineReady=false, timerActive=false, pending=false, probeStopped=true. Historical report, not current inspection.
- [Direct Recovery experiment](https://github.com/BilinSun02/StageGuard/tree/aba4dd64732f47d6cfbc9f44b276bef26cc85908/Experiments/DirectRecovery) isolates one modifier-free drag between verified Clock and Chess singletons. Removes production one-display guard and transition arming only for this experiment; exact fixture and own OS permission checks remain. Fresh compile reportedly succeeded; signing was canceled before launch. No native operation or attempt log.

## Retained findings

| Evidence | Meaning and limits |
| --- | --- |
| SG17I / SG17J | AXAddToStage reportedly materialized Calculator ID 91; persistence unestablished. [Original 17I record](https://github.com/BilinSun02/StageGuard/blob/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5/scratch/evidence/sg17/17I.txt). |
| SG-HOLD-SINGLETON-02 | Observe-only Clock-to-Chess hold resolution reported two coherent evaluated samples; no mutation. Guest artifact 18 lines / 4627 bytes; exact external transfer unestablished. |
| SG-HOLD-SINGLETON-03 | Reverse: source accounting restored; destination foreground not pinned in seven evaluated samples; deadline refusal, no mutation. Both foreground reads used the same API. |
| SG-HOLD-DRAG-01C | Guarded diagnostic did not establish exactly one active display. Actual count or API failure unknown. No stimulus. Pause subsequently reported. |
| Diagnostic 07 | Reported 385 portable passes, compile/link success, signing failed with errSecInternalComponent before launch. Cause unestablished. |
| Direct R1 signing | Existing local identity had worked. Key-access dialog remained after one blank Return; Deny selected for cancellation. Failure does not establish defective identity. Later read-only guest inspection reported existing identity entries still present and no exact separate StageGuard Development identity. No replacement created. |
| Earlier recovery trials | Reported singleton AX recovery and partial synthetic-drag transfer; see historical frontier for evidence and limits. General or persistent grouping acceptance not established. |

Reconcile the owner's actual environment and candidate before selecting the next technical test. Reusing the existing signing identity through ordinary owner-controlled authentication is reasonable; a new key is not inherently necessary. If the owner resumes the direct experiment, prepare a short exact build/launch and native trial. No prior permission request or canceled action is automatically resumed.

## Historical evidence

The [immutable pre-transition snapshot](https://github.com/BilinSun02/StageGuard/tree/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5) preserves detailed findings, raw references, prior plans, failed workflow and open historical questions. No historical native finding is newly verified here.

- [Full earlier frontier](https://github.com/BilinSun02/StageGuard/blob/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5/docs/FRONTIER.md)
- [Later native results and signing chronology](https://github.com/BilinSun02/StageGuard/blob/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5/scratch/coordination-next.md)
- [Historical diagnostic limitations](https://github.com/BilinSun02/StageGuard/blob/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5/scratch/coordination-diagnostics.json)
- [Prior art](STAGE-MANAGER-PRIOR-ART.md)
- [Input comparison](VM-INPUT-2026-12-07.md)
