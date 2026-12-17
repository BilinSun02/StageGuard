# Contributor onboarding

Follow [CONTRIBUTING.md](CONTRIBUTING.md) for the candidate Contributique integration. See [adoption and validation](docs/contributique/adoption.md).

Start with [SPECIFICATIONS.md](SPECIFICATIONS.md), the [frontier](docs/FRONTIER.md) and [experimental principles](docs/DEVELOPMENT-PRINCIPLES.md).

## Direct development and testing

The coding assistant handles source analysis, changes and available verification. The owner performs native testing and reports observations directly. Give exact branch/commit, command or action, expected observable result, evidence and cleanup. Keep each iteration focused.

## Source and build

`Sources/Policy.swift` contains policy, `Sources/MacStage.swift` native metadata/actions, `Sources/main.swift` app/engine/menu, and `Tests/main.swift` policy checks. Consult the actual branch.

```sh
./test.sh
./build.sh
```

The native build requires macOS and Xcode command-line tools. This branch builds with ad-hoc signing; newer experiment branches may support a named persistent identity or separate build/launch scripts. Follow the exact candidate. A persistent identity is reusable, but verify its signature, app path and actual permissions rather than assuming continuity.

## Native tests

Use the owner's designated disposable guest. Follow [environment and authorization boundaries](AGENTS.md#test-machine-and-permission-boundaries). UTM desktop input for GUI stimuli and visual observations; guest Terminal or existing authorized SSH for commands where session semantics permit. Graphical login context may matter. No host keychain or host changes are implied. Use normal macOS controls and honor binding requirements.

Record exact OS build, candidate, mode, source/destination identities, actual membership, geometry, focus, action and outcome. Pause or quit after tests as appropriate. Accessibility trust, event posting and input monitoring are distinct.

## Evidence

Classify problems against the requirements: implementation defect, specification gap, changed platform behavior, environmental/operation failure or unknown. Separate command delivery, build/signing, native action acceptance and user-visible results. Preserve evidence and provenance; report unrun checks. Unit tests do not establish native membership or persistence. Keep the frontier current; previous assignments are historical, not prerequisites.
