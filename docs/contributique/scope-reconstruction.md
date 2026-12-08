# StageGuard scope reconstruction — pre-catalog checkpoint

2026-12-07. Derived before reading Contributique's dimension catalog or rule-scopes index. Evidence: README.md, SPECIFICATIONS.md, DEVELOPING.md, AGENTS.md, docs/DEVELOPMENT-PRINCIPLES.md, docs/FRONTIER.md, the ongoing VM input comparison and authentication incidents. This is a project-context reconstruction, not a new product specification.

## Native description
StageGuard is an experimental native Swift macOS menu-bar utility trying to preserve the working window group across Stage Manager activations. It observes OS metadata and may perform AX actions or synthetic input. It is a local desktop product, not a hosted service; undocumented OS behavior and OS version differences are major sources of uncertainty. The main source and experimental branches have different maturity; neither the project's proposed requirements nor accepted API return values demonstrate actual native grouping.

Work is owner-directed hobby/prototype engineering, with a human making product and environment decisions, a coding/coordinating agent doing repository work and a tester agent doing VM-native work via Computer Use. Multiple contributors can act independently but depend on one another's evidence. Public repository publication is distinct from deployment; the current prototype is not qualified for a production release. Native verification requires real macOS; Linux policy checks can provide narrower evidence. Tests use a disposable UTM guest for fast reversible learning; physical host access is a different higher-consequence boundary, not a fallback for guest authentication. A wrong window mutation or synthetic input may disrupt user work; production use is not consequence-free. Product behavior, guest-only permissions and host protection are separate. Prior reports show incorrect executable provenance, unreliable input, partial metadata, and mistaken escalation from ordinary guest authentication. Repeated lessons must reach the appropriate agent before the relevant decision; the owner is a scarce interaction boundary. Do not assume the control surface accurately delivers text, gestures or modifiers.

## Independent candidate factors
- Product maturity: experimental prototype, proposed requirements, uncertain native mechanism; release/host use separately gated.
- Deployment shape: native local single-user desktop utility, not service/cluster; runtime can mutate external application/window state.
- Platform/validation dependency: version-sensitive private/public macOS APIs, split portable policy tests and native guest visual/runtime evidence.
- Consequence/containment: reversible disposable-guest experiments; host, credentials, real user windows and production deployment have different consequences and boundaries.
- Contributor structure: human owner with active decisions, collaborating coding/coordinating and UI-testing agents; agent context and access differ, cross-agent handoff matters.
- Input/control fidelity: mediated VM input is empirically unreliable; OSK assists, guest/host routing and normal authentication require explicit identity checks.
- Publication/work organization: public repository, branch-isolated experiments, exact revision/artifact provenance; user requested adoption on a branch.
- Development policy: fail fast toward useful native operation, capture actual failures, avoid speculative safeguards in isolated experimental app code; preserve OS permission and host boundaries.
- Data exposure: local logs of window IDs and outcomes; do not collect unrelated user contents or host secrets. Public evidence should not publish private credentials or raw user content.

## Transfer assessment
The framework's hobby-project evidence boundary is a reasonable fit for isolated prototype iterations. It does not establish adequacy for host permission changes, real user desktop mutations, release, or independent runtime verification. Preserve StageGuard's existing stricter local environment and evidence controls; do not turn generic self-review into proof of native behavior. No new host access or production authority follows from adoption.
