# StageGuard candidate Contributique adoption

The `adopt/contributique` branch retains the candidate integration; `main` remains independent until the owner chooses integration. The owner performs native testing directly. Current [contributor entry](../../CONTRIBUTING.md), [scope profile](scope.json), [local standing bindings](standing-rules.md), [trigger bindings](checklist-registry.md), [terminology](terminology.md) and [undertaking checklist](../../scratch/undertaking-checklist.md) remain the maintained adaptation.

Shared mixed human/coding-agent and early-prototype classifications remain valid. Only the local contributor-arrangement chunk changes. The [earlier adoption record](https://github.com/BilinSun02/StageGuard/blob/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5/docs/contributique/adoption.md) and [scope reconstruction](https://github.com/BilinSun02/StageGuard/blob/6bf3e78d9534bceb7baf34abc874e87e9ba8d3b5/docs/contributique/scope-reconstruction.md) are historical evidence.

## Validation

With authorized checkouts of current Contributique and this StageGuard branch, run from Contributique:

```sh
python3 scripts/query-scope.py --profile /path/to/StageGuard/docs/contributique/scope.json --strict
python3 scripts/check-project-integration.py --project-root /path/to/StageGuard
```

Full reference validation remains outstanding; do not claim validated integration or merge solely from connector-side checks. No optional KB is installed. Preserve unique experimental branches and evidence; do not merge or retire branches without the owner's decision.
