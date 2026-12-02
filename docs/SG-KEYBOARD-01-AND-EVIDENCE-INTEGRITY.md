# SG-KEYBOARD-01 — 2026-12-01

## Tester observation (Luna, direct guest UI evidence)

Environment: UTM macOS 26.6.2 testbench, recorded baseline, not remeasured in this trial. Terminal showed StageGuard PID 16667, revision b475c2fd3546af8767bc45fe727908796b0caa0b, mode paused, generation 12, baselineReady=false, timerActive=false, pending=false, probeStopped=true.

Luna opened the existing guest Terminal, entered `cat` directly and pressed Return. In guest System Settings > Accessibility > Keyboard, Accessibility Keyboard was observed OFF despite earlier reports of enablement. Luna enabled it, clicked the on-screen Control key and then C once. Terminal visibly displayed `^C` and returned to the shell prompt; no literal c was printed. Luna closed the floating keyboard panel, leaving the setting enabled. StageGuard remained paused; no recovery or StageGuard trial occurred.

Verdict: PASS for the narrow OSK Control+C input-delivery check only. This is tester-reported direct UI evidence, not a coordinator reproduction, proof of other modifier combinations, or StageGuard acceptance.

## Operational guidance

Prefer reliable inspected direct text entry when it works. Use the guest Accessibility Keyboard sparingly for necessary keys/modifiers that direct input fails to deliver. Check the actual keyboard setting and layout before use; do not assume previous enablement persists. Verify the prompt and command before Return; stop on uncertain input. Preserve trial-specific input restrictions. This check does not authorize Shift, drag, scroll, recovery, deployment or other guest operations.

## Coordination incident

The human reiterates the existing AGENTS.md preference: use the intended existing Safari browser chat for authorized routine agent relays when MCP messaging repeatedly requires manual approval. Verify conversation identity, attribution and receipt. This is not permission to circumvent approvals or restrictions; honor any required approval on the selected surface. No fresh comparative messaging experiment was reported in SG-KEYBOARD-01.

## Evidence correction — SG-CONTROL-POLICY-10

Prior coordinator claims of local filesystem writes, line counts, blob hash checks, compiler execution, builds and test output that lack corresponding observed tool results are unverified and must not be counted as test evidence. This includes purported successful chunk appends and standalone regression output wherever unsupported. Preserve actual tool-backed results separately; GitHub connector commit receipts establish repository changes, not compilation or test success. Luna's direct UI observations remain separately attributed and are not invalidated by the coordinator's reporting failure.

SG-CONTROL-POLICY-10 remains open. Last reported engineering revision: 8c65f2e7a74b9026608b64d58e71ac3249ad7c87. Exact full-source reconstruction, full test.sh verification, integrated wrapper audit/build and native acceptance remain outstanding. No new engineering acceptance is granted by this documentation. Keep the guest paused and unchanged pending an authorized next assignment.
