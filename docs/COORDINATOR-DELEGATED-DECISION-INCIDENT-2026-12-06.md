# Coordinator routine-decision escalation incident — 2026-12-06

**Project:** StageGuard  
**Workstream:** SG-HOLD-NATIVE-09 signing-identity preparation  
**Classification:** Coordination/process incident; no product-code defect identified  
**Status:** Recorded; corrective decision made; signing operations not yet performed

## Context

SG-HOLD-NATIVE-09-R2-FINAL had been accepted. The remaining engineering dependency was selecting a signing identity for a candidate intended for private development and diagnostic work. The user stated that public publication was not expected soon and delegated the choice to the coordinator, explicitly saying to choose whichever approach was more convenient and that the routine choice did not need to be escalated.

## What went wrong

The coordinator initially explained the alternatives—reuse the existing `stageguard local development` certificate/private key or create a new local development identity—and asked the user to decide. That question transferred an ordinary, reversible engineering decision to the human despite the user's stated constraints and delegation.

This was unnecessary escalation. It was not caused by an unresolved product requirement, a mandatory platform approval, or a demonstrated externality. The coordinator should have selected a reasonable provisional default, explained the tradeoff, and proceeded within the authorized scope.

## Corrective engineering decision

Use a persistent, local-only development signing identity:

1. Do not inspect or use the controller/host Mac keychain, and do not export or transfer host private keys or certificates.
2. Inspect only the designated UTM guest's own keychain for an already-present `stageguard local development` identity and matching private key.
3. If that identity is present and usable in the guest, prefer it for continuity.
4. Otherwise, create a dedicated self-signed `StageGuard Development` identity inside the guest keychain, subject to the bounded guest assignment.
5. Do not use ad-hoc signing as the normal repeatable candidate identity.
6. No Developer ID, notarization or public-distribution setup is needed for the stated private-development purpose.

The accepted repository build script already supports an explicitly supplied identity through `STAGEGUARD_SIGN_IDENTITY`; selecting the identity does not require a source-code change.

This is a provisional engineering choice, not a claim that a certificate or private key has been found or created. The previously installed guest candidate was reported as signed by `stageguard local development`, certificate leaf `3c517723307f1994bfdd33dc5391bd47e4cb6b9c`. Whether the matching private key remains available in the guest's own keychain has not been re-established for the current task. Reusing the identity may improve code-identity continuity, but it does not guarantee that macOS Accessibility trust will transfer. The exact candidate's signature, designated requirement, executable hash, embedded revision and source hash must still be verified.

## Scope and state

At the time of this record:

- The accepted source revision remains `2ecee6ad22137967fdd0f19b8c7becccb6875968`.
- No host keychain inspection, access, authentication or modification is authorized or to be performed.
- No guest keychain inspection, certificate creation, candidate signing or rebuild has been performed as part of the original decision.
- No guest access, deployment, application launch or permission change has occurred.
- PID 10778 and PID 9273 remain untouched.
- The rollback bundle remains untouched.
- The feature branch remains unmerged.

The original next-step proposal to inspect the host keychain is superseded by the human's clarification below. The next bounded signing work, when Luna is brought back, is guest-only: inspect the designated UTM guest's keychain for an existing usable development identity; if none is available, prepare a guest-local self-signed identity under the current guest authorization. Verify the exact candidate's signing identity and artifacts before any separately authorized deployment. No host keychain action is permitted.

## Process correction

When the user delegates a routine, reversible engineering choice and provides the relevant constraints, the coordinator should decide tentatively, explain the selected default and fallback, and continue within the authorized scope. The coordinator should not ask the human to choose between ordinary implementation options merely because more than one technically valid option exists.

Escalate only when a decision genuinely requires human authority, changes a material externality or security posture beyond the delegated scope, is irreversible/destructive, incurs material cost or exposure, conflicts with a binding requirement, or requires an actual human approval. Keep the decision itself distinct from operational authorization: choosing a signing strategy does not automatically authorize unrelated host modifications, guest access, permission changes, deployment, launch or runtime trials.

## Human security-boundary clarification — 2026-12-06

The human explicitly rejected host Mac keychain access as too sensitive and directed that keychain work either be avoided or confined to the VM. The coordinator selects the VM-only approach. This supersedes the earlier provisional host-first fallback above.

- The controller/host keychain is strictly off-limits: no inspection, enumeration, unlock, read, write, identity creation, export/import, private-key use, or request for access.
- Do not transfer any host certificate or private key into the VM.
- Use only the designated disposable UTM guest's own keychain. Prefer an existing usable guest-local development identity; otherwise create a dedicated self-signed `StageGuard Development` identity in the guest keychain, within the bounded guest assignment.
- Do not use persistent/Always Allow keychain access, reset the keychain, change ACLs/partition lists, or modify trust settings without separate explicit authorization. Never guess credentials.
- If signing cannot proceed using an identity in the guest keychain without an unapproved operation, report the exact guest-side blocker. Do not fall back to the host.

No keychain operation, certificate creation, signing, deployment, launch or permission change was performed by this clarification. The human's VM-only boundary is now canonical; see the corresponding rule in `AGENTS.md`.
