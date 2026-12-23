# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| workspace-tooling: End-to-end tier in two CI jobs | Both halves pass | `tool/test/ci_workflow_test.dart` | `both e2e halves are required for Linux verification` | green |
| workspace-tooling: End-to-end tier in two CI jobs | One half has no proof | `tool/test/ci_workflow_test.dart` | `both e2e halves are required for Linux verification` | green |
| workspace-tooling: End-to-end tier in two CI jobs | Every test runs once | n/a | Comparison of the two job logs with an unsharded log (task 2.2). No repository test can observe a CI run. | n/a |
| workspace-tooling: End-to-end tier in two CI jobs | One half fails early | `tool/test/ci_workflow_test.dart` | `the e2e tier runs as two shards with separate proof` | green |

## 1. Split the job and require both halves

- [x] 1.1 In `tool/test/ci_workflow_test.dart`, write the two failing tests of the test map and adapt the shared helpers, which expect one `verified` output per job.
  - `the e2e tier runs as two shards with separate proof` checks that the matrix is exactly `[0, 1]`, `fail-fast` is `false`, the limit is 90 minutes, the command carries `--total-shards 2 --shard-index ${{ matrix.shard }}`, each output of D2 requires its own shard, `job.status == 'success'` and the verify step's outcome, and the gate reads each one.
  - `both e2e halves are required for Linux verification` runs the real gate script. All `success` passes. With the `e2e` result kept at `success`, an output of empty, `skipped`, `cancelled` or `failure` for either half in turn fails and names that half. An `e2e` result of `failure`, `cancelled`, `skipped` or empty fails too.
  - Verify: `mise exec -- dart test test/ci_workflow_test.dart` in `tool/` fails in these two tests because the workflow has no matrix yet.
- [x] 1.2 Change the `e2e` job and the gate in `.github/workflows/ci.yml` as D1, D2 and D3 say. Reuse `require_job`. Write C1 as a comment at the job's `outputs` and C2 as a comment at its `strategy`. Verify: the whole `ci_workflow_test.dart` passes, including the read-only token, pinned action and required-job tests. Turn the three red rows green.
- [x] 1.3 Run `mise run check` and confirm it passes. Run the gaming check first. Do not run the end-to-end tier locally.

## 2. Prove the split in CI

- [x] 2.1 After the coordinator agrees to the push, push the change branch and start `ci.yml` on it with `workflow_dispatch`, as `KintsugiBot`. Verify: both `End-to-end tests` jobs and `Linux verification` succeed at the branch head.
- [x] 2.2 [evidence] Prove that every test ran once → evidence/e2e-shards.md
  - Take the unsharded list from the end-to-end job of the main push run at the branch's base commit. For base `8f0ce1e5` that is run 51259375247. Show with `git diff --name-only <base> <head>` that only `.github/workflows/ci.yml`, `tool/test/ci_workflow_test.dart` and planning files differ.
  - From each job log, take every `test/<path>_test.dart: <name>` result line, leave out the result lines of test fixtures, and sort without removing duplicates. Record passed and skipped counts for all three jobs and check them against the runner's own summary line. For base `8f0ce1e5` expect 145 plus 116 against 261.
  - Verify: `comm -12` of the two halves is empty, and `diff` of the merged halves against the unsharded list is empty.
  - Record the run links, both commits, the three counts, the two empty results, and each half's minutes next to the estimate in `design.md`. If a half takes more than 75 minutes, stop and tell the coordinator.

## Workflow follow-up

- **Pre-ship review.** Astra reviews, at most three rounds before the pull request opens. This is lower than the repository's cap of four. Use `--route omp` with model `openai-codex/gpt-6.3-astra`. `openspec/specwright.yaml` does not name that model, so set `review.models.omp` in the working copy for the run and never commit it.
- **Review rules in the prompt.** Specwright 0.39.1 ignores `--prompt-file` for a pre-ship review (sh1ny/specwright#392). Put the rules of the coordinator's `review-scope.md` and this change's scope in a file and pass it through `review.routes.omp.args` as `--append-system-prompt=<file>`, also uncommitted. Before accepting round 1, read the captured OMP session or process arguments and confirm the reviewer received them. If they are missing, the round does not count.
- If a blocker is left after round 3, stop and ask the coordinator.
- **Pull request.** Open it only with the coordinator's agreement. Put the result of task 2.2 in its description.
- **Merge.** `pr.merge` is `agent`, so a Specwright pull request watch merges by itself. Start no watch before the coordinator passes on the owner's merge OK.
- Archive the change on its branch before the merge.
