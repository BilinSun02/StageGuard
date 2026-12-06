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

1. First inspect whether the existing `stageguard local development` certificate **and matching private key** are available on the authorized host.
2. If they are available and usable, prefer reusing that identity for continuity.
3. If not, use a dedicated self-signed local identity named `StageGuard Development`.
4. Do not use ad-hoc signing as the normal repeatable candidate identity.
5. No Developer ID, notarization or public-distribution setup is needed for the stated private-development purpose.

The accepted repository build script already supports an explicitly supplied identity through `STAGEGUARD_SIGN_IDENTITY`; selecting the identity does not require a source-code change.

This is a provisional engineering choice, not a claim that a certificate or private key has been found or created. The previously installed guest candidate was reported as signed by `stageguard local development`, certificate leaf `3c517723307f1994bfdd33dc5391bd47e4cb6b9c`. The matching private key's availability on the host remains unknown. Reusing the identity may improve code-identity continuity, but it does not guarantee that macOS Accessibility trust will transfer. The exact candidate's signature, designated requirement, executable hash, embedded revision and source hash must still be verified.

## Scope and state

At the time of this record:

- The accepted source revision remains `2ecee6ad22137967fdd0f19b8c7becccb6875968`.
- No host keychain inspection, certificate creation, candidate signing or rebuild has been performed as part of this decision.
- No guest access, deployment, application launch or permission change has occurred.
- PID 10778 and PID 9273 remain untouched.
- The rollback bundle remains untouched.
- The feature branch remains unmerged.

The next bounded work item, when Luna is brought back, is host-only inspection of available development signing identities and the corresponding private key, followed by the approved local-development signing/build verification scope. No UTM or guest action is implied.

## Process correction

When the user delegates a routine, reversible engineering choice and provides the relevant constraints, the coordinator should decide tentatively, explain the selected default and fallback, and continue within the authorized scope. The coordinator should not ask the human to choose between ordinary implementation options merely because more than one technically valid option exists.

Escalate only when a decision genuinely requires human authority, changes a material externality or security posture beyond the delegated scope, is irreversible/destructive, incurs material cost or exposure, conflicts with a binding requirement, or requires an actual human approval. Keep the decision itself distinct from operational authorization: choosing a signing strategy does not automatically authorize unrelated host modifications, guest access, permission changes, deployment, launch or runtime trials.
