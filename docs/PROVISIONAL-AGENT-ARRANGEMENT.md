# Provisional StageGuard agent arrangement

**Status:** Proposed as of 2026-11-30. Recheck the available agents, access and budget before assigning work. The project-wide roles and handoff protocol are defined in [AGENTS.md](../AGENTS.md).

| Agent | Available capabilities | Proposed assignment |
| --- | --- | --- |
| Luna — desktop tester | Computer Use, multimodal, limited budget | Native macOS builds/tests, signing/deployment, controlled GUI trials, live diagnostics and runtime evidence; relay messages when desktop access is required. |
| Coordinator/coder — browser chat (called Sol in historical relays) | Reasoning, multimodal, direct programmatic GitHub access, no Computer Use | Own repository inspection, source review, implementation, regression-test design, research, experimental design, evidence interpretation and coordination. |

Luna opens the intended chat and starts the exchange with the immediate question, relevant evidence, and exact candidate when applicable. Sol writes the instructions and leads the discussion. Luna reads and relays Sol's decisions with attribution wherever they need to go and adds its own observations under its own name. Since Sol covers both coding and coordination in this proposal, it can carry context between those responsibilities in its work record.

Sol gives Luna a focused trial, the evidence to collect, and a clear stop condition. Luna performs the authorized work and returns the observed result or a specific blocker. If Luna sees a conflict with the evidence, the user's constraints, or what the desktop can do, it raises the issue with Sol and pauses the disputed action while they resolve it.

**Capability routing clarification (2026-12-01):** Routine source inspection, diffs, code review and general research belong to the coordinator/coder, not Luna navigating GitHub through Computer Use. Luna's desktop access should be used where it adds value unavailable to the coder: native build/runtime evidence and authorized message relay. Independent source review by Luna is exceptional and must have a concrete justification, not serve as a filler assignment. If a native trial is blocked on coder analysis, relay the blocker and read the coordinator's reply; do not manufacture a desktop browsing task. The coordinator should perform its own repository work and provide the next concrete native assignment when supported.

**Continuation rule (human, 2026-12-01):** Sol must explicitly distinguish ending an experiment or restricting guest interaction from ending Luna's overall coordination assignment. Luna can interpret isolated stop wording literally and exit the agentic loop prematurely. Every handoff should specify the exact stop scope, ongoing constraints, and a concrete next authorized action or blocker. After reporting a bounded result, Luna reads the coordinator's reply and continues the next authorized assignment; no further guest testing means no guest interaction, not no further project work. Do not bypass actual approval or capability limits. See the explicit continuation and stop scope protocol in AGENTS.md.

If an agent's access or budget changes, revisit the assignments and use the general handoff protocol to transfer current work and outstanding messages.
