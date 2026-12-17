# StageGuard development instructions

The owner performs native testing directly. Work directly with the owner as the coding assistant. Do not assign work to another agent or maintain an agent relay. The owner controls product decisions, test-machine access and actual native testing.

## Start here

Read [SPECIFICATIONS.md](SPECIFICATIONS.md), [DEVELOPING.md](DEVELOPING.md), [experimental development principles](docs/DEVELOPMENT-PRINCIPLES.md) and the [current frontier](docs/FRONTIER.md). If this branch contains `contributique.json`, follow [CONTRIBUTING.md](CONTRIBUTING.md) and the applicable inherited methodology.

## Development and testing

Read the exact source and requirements. Make the smallest useful change, run available checks and give the owner a concrete test on the exact candidate. Provide commands or actions, expected observations, relevant evidence and cleanup. Do not ask the owner to perform routine coding work or repeatedly approve ordinary engineering choices. Distinguish observed behavior, delivery/build/signing problems, hypotheses and actual requirement failures. Compare viable alternatives, including previously abandoned approaches, before concluding work is blocked. Explain significance relative to the objective and what the owner needs to do, if anything. Never claim access or test results not established.

## Test-machine and permission boundaries

Use the owner's designated disposable macOS guest for native experiments; last reported VMTestBench macOS 26.6.2 build 25G83. Recheck the actual environment. Prefer ordinary human input through UTM for GUI operations and guest Terminal or an already authorized SSH session for CLI work where appropriate. Screen Sharing was shelved; do not revive it without direction. The host, other VMs and unrelated applications are separate targets. No host keychain access or host configuration changes are authorized. Actual tool and OS approvals remain controlling.

The owner expressly permits guest keychain operations in the disposable guest (2026-12-10). Prefer reusing the existing persistent development identity when usable; a dedicated self-signed identity is an option if needed. The owner performs native signing and authentication using normal macOS controls. Do not assume a new identity fixes authentication or preserves app permissions. Never transfer host private keys or publish credentials. Signing, permission readiness, installation and runtime behavior are distinct.

## Evidence and containment

Use disposable windows and reversible experiments. Preserve installed builds and unrelated processes unless the owner chooses replacement. Record source revision, OS build, exact app identity, mode, operation, observable outcome, relevant logs and cleanup. Accessibility trust, event posting and input monitoring are separate. Native stage membership, visible windows, bounds/occlusion, focus and Space identity are distinct. API acceptance or posted input is not proof of persistent grouping. Keep original evidence when useful; distinguish reported evidence from independent checks. Pause or quit after trials as appropriate; neither necessarily undoes grouping.

Portable tests cannot establish native acceptance. Experimental simplification may remove selected application-level guards in isolated candidates, never OS controls or permission boundaries. Keep production changes separate.

## History

Earlier operating instructions are retired. The [pre-transition snapshot](https://github.com/BilinSun02/StageGuard/tree/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5) preserves the prior documentation and evidence; it is not an active instruction source. The [frontier](docs/FRONTIER.md) carries forward technical findings.
