# Provisional StageGuard agent arrangement

**Status:** Proposed as of 2026-11-30. Recheck the available agents, access and budget before assigning work. The project-wide roles and handoff protocol are defined in [AGENTS.md](../AGENTS.md).

| Agent | Available capabilities | Proposed assignment |
| --- | --- | --- |
| GPT-6 Luna on the desktop | Lower cost, multimodal, Computer Use, limited budget | Run focused StageGuard tests and relay messages when desktop access is required. |
| GPT-6.2 Sol in a browser chat | More capable for reasoning, multimodal, ample budget, no Computer Use | Coordinate the work and act as coder. Define trials, interpret evidence, and prepare candidate changes. |

Luna opens the intended chat and starts the exchange with the immediate question, relevant evidence, and exact candidate when applicable. Sol writes the instructions and leads the discussion. Luna reads and relays Sol's decisions with attribution wherever they need to go and adds its own observations under its own name. Since Sol covers both coding and coordination in this proposal, it can carry context between those responsibilities in its work record.

Sol gives Luna a focused trial, the evidence to collect, and a clear stop condition. Luna performs the authorized work and returns the observed result or a specific blocker. If Luna sees a conflict with the evidence, the user's constraints, or what the desktop can do, it raises the issue with Sol and pauses the disputed action while they resolve it.

**Continuation rule (human, 2026-12-01):** Sol must explicitly distinguish ending an experiment or restricting guest interaction from ending Luna's overall coordination assignment. Luna can interpret isolated stop wording literally and exit the agentic loop prematurely. Every handoff should specify the exact stop scope, ongoing constraints, and a concrete next authorized action or blocker. After reporting a bounded result, Luna reads the coordinator's reply and continues the next authorized assignment; no further guest testing means no guest interaction, not no further project work. Do not bypass actual approval or capability limits. See the explicit continuation and stop scope protocol in AGENTS.md.

If an agent's access or budget changes, revisit the assignments and use the general handoff protocol to transfer current work and outstanding messages.
