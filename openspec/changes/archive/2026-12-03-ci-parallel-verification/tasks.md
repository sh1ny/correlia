# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| `workspace-tooling`: Linux CI verification | Passing pull request | `tool/test/ci_workflow_test.dart` | `all seven successful jobs pass Linux verification` | green |
| `workspace-tooling`: Linux CI verification | Failing gate | `tool/test/ci_workflow_test.dart` | `a failed check gate fails Linux verification`, `the seven verification jobs are independent and required` | green |
| `workspace-tooling`: Linux CI verification | Failing test tier | `tool/test/ci_workflow_test.dart` | `a failed test job fails Linux verification` | green |
| `workspace-tooling`: Linux CI verification | Cancelled or skipped prerequisite | `tool/test/ci_workflow_test.dart` | `cancelled, skipped, and missing evidence fail Linux verification`, `test receipts require a real pass` | green |
| `workspace-tooling`: Linux CI verification | Pinned tools only | `tool/test/ci_workflow_test.dart` | `each test job uses the pinned setup and verifies its runner` | green |
| `workspace-tooling`: Linux CI verification | Superseded run | `tool/test/ci_workflow_test.dart` | `pr_runs_share_a_cancelling_group` | green |
| `workspace-tooling`: Linux CI verification | Successive pushes to main | `tool/test/ci_workflow_test.dart` | `main_pushes_get_unique_uncancelled_groups` | green |

## 1. Run Linux checks in parallel

- [x] 1.1 Replace the old serial-workflow assertions. Execute the actual workflow gate and receipt verifier with status and event fixtures. Add a tagged-fixture check that the new server jobs cover the old test selection, including an integration-only case and excluding load. See the red cases in the test map; run the two focused tool test files before editing CI.
- [x] 1.2 Implement D1–D3 in `.github/workflows/ci.yml`. Keep the required job name and explicit non-load complement (C1 and C2), doctor on each runner, real Chrome and the existing user-namespace prerequisites. Verify the tool test files and strict OpenSpec validation locally. The gaming check blocked heavy local work, so run `mise run check` on the PR.

## Workflow follow-up

- Run Claude pre-ship review. The PR closes #95 and names all seven jobs.
- Watch required jobs and both GitHub reviewers. If a job first reports failure, diagnose it without waiting for the rest. Archive on the PR branch after the reviewed code head passes. The owner merges.
