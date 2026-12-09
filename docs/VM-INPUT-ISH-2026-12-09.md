# VMTestBench command-line interface — iSH adoption

Owner decision, 2026-12-09. This is an environment/workflow record, not a product specification or a security certification. [Current operative route](../AGENTS.md#vmtestbench-screen-sharing-trial--shelved); [current engineering assignment](../scratch/coordination-next.md#first-real-ssh-assignment). Supersedes UTM-only CLI routing, not the earlier decision shelving Screen Sharing.

## Motivation and setup

Recurring Computer Use keyboard corruption through the UTM guest (punctuation, URL, modifiers and shortcuts) obstructed real engineering despite targeted OSK recovery; the latest pinned archive never downloaded. The owner installed iSH (iPad app running on Apple Silicon macOS), enabled its local network access after a TCP connection prompted, and configured dedicated guest SSH key authentication with an explicit IdentityFile configuration. The existing alias is `VMTestBench`. Key login was demonstrated by the owner and Terra. No credential material, guest address or unrelated host details belong in this record. The owner did not authorize native host shell access. The cooperative-use concern is accidental consequential host execution or file modification, not deliberate sandbox escape.

## Terra independent evaluation (reported observations)

| Check | Observation and limit |
| --- | --- |
| Guest identification | `ssh VMTestBench` connected without password prompt; Darwin, VMTestBench.local, /Users/personal, ARM VMAPPLE kernel. Consistent with designated guest, not independent cryptographic identity proof. |
| Normal disconnect | `exit` returned to Linux 4.20.69-ish, i686, Alpine 3.14.3, root working directory, not a native host shell. Local prompt can look host-like. |
| Filesystem | `mount` showed devpts, proc and iSH app-group-backed root; no separate external directory listed. No private host file inspection; not proof of every possible host access path. |
| Menus | No direct native shell/file browsing command observed in inspected controls; Services and some options not exercised; no settings changed. Documented external mounting capability not tested. |
| Input | Long printf with punctuation/pipe, three-line loop, editing/history and initial SSH reconnection worked in representative local and remote samples. Minor local editing-output ambiguity; accessibility text fragmented; screenshots readable. Not a sustained-work guarantee. |
| Recovery | After macOS menu/settings interaction terminal input ceased visibly updating. Last verified state local Alpine prompt, disconnected; final reconnect not confirmed. No temporary test files. |

Terra assessed suitable with restrictions and recommended focus recovery investigation. The owner independently experienced the same inability to type and recovered by quitting and reopening iSH. Terra could not reproduce the issue on a later attempt. The owner judged this intermittent, unusual menu-triggered failure non-blocking and approved proceeding without more infrastructure testing. Exact producer within iSH is unknown; not a Computer Use-specific failure on the reported evidence.

## Decision and working boundary

- Prefer verified iSH SSH for ordinary guest CLI work. UTM remains the GUI surface and native oracle. Screen Sharing remains shelved. Local Alpine commands are not native macOS execution or guest evidence. Do not use unrelated host applications, host files/credentials, new external mounts or other SSH targets.
- Verify Darwin and VMTestBench.local, plus working directory before guest execution and after reconnection/uncertainty. Use existing configuration; do not inspect secrets. No permission expansion or approval bypass. No inference that SSH process context equals graphical login context.
- Avoid unnecessary host menu-bar interactions. On loss of visible input/output, stop and reconcile uncertain execution; owner confirmed reopening iSH restored input. Reconnect and reverify before resuming; do not blindly replay. No new approval checkpoints or qualification trials solely for the intermittent issue.
- The previously blocked exact portable test is the first useful integration check. No claim yet that Luna has used iSH or that the original UTM input defect is fixed. Native SG18 remains suspended separately.

## Owner clarification — generic GUI text input

The owner clarified that iSH is also a text-delivery aid for graphical work, not just a terminal interface. Enter difficult literal text through iSH/SSH, save it as a temporary plain-text file in the same VM, open the file inside the UTM guest, and use guest-local copy/paste into the intended GUI destination. This avoids unreliable virtual keyboard delivery of long text, punctuation, paths and URLs; only ordinary navigation and copy/paste controls need to work in UTM. See the [operative procedure](../AGENTS.md#vmtestbench-screen-sharing-trial--shelved). The file and clipboard operations stay within the guest; no host folder sharing or clipboard bridge is needed. Verify the resulting text before submission and clean up the temporary file. This is an owner-authorized option, not a reported Terra or Luna end-to-end success; assess delivery during the first relevant real task. No change to the current portable-suite assignment, native permission prerequisites or handoff messages.
