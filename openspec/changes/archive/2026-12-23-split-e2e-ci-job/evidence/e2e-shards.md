# Every end-to-end test ran once

Measured on 2026-12-23 from the job logs of two CI runs.

## Runs

| Job | Run | Commit | Result |
|---|---|---|---|
| Unsharded `End-to-end tests` | [51259375247](https://github.com/sh1ny/correlia/actions/runs/51259375247/job/158337526381), push to `main` | `8f0ce1e5920dde8e3d354e19113d9ce7b6b8b787` | success |
| `End-to-end tests (shard 0)` | [51341001520](https://github.com/sh1ny/correlia/actions/runs/51341001520/job/158611979322), `workflow_dispatch` | `b54f78faed392f5e5c59397e75b99bc20cf800dc` | success |
| `End-to-end tests (shard 1)` | [51341001520](https://github.com/sh1ny/correlia/actions/runs/51341001520/job/158611979062), `workflow_dispatch` | `b54f78faed392f5e5c59397e75b99bc20cf800dc` | success |

`Linux verification` also succeeded in run 51341001520. Its log shows `E2E_RESULT`, `E2E_0_VERIFIED` and `E2E_1_VERIFIED` as `success`. Shard 0 set only the output `verified-0`, and shard 1 set only `verified-1`.

## Same test sources

`git diff --name-only 8f0ce1e5 b54f78fa` lists only `.github/workflows/ci.yml`, `tool/test/ci_workflow_test.dart` and files in `openspec/changes/split-e2e-ci-job/`.

## Counts

| Job | Result lines | Passed | Skipped | Failed | Repeated names | Files | Runner's summary |
|---|---|---|---|---|---|---|---|
| Unsharded | 261 | 261 | 0 | 0 | 0 | 45 | 261 tests passed |
| Shard 0 | 145 | 145 | 0 | 0 | 0 | 45 | 145 tests passed |
| Shard 1 | 116 | 116 | 0 | 0 | 0 | 32 | 116 tests passed |

145 plus 116 is 261, as `design.md` expected.

## Comparison

For each log, the list holds every `test/<path>_test.dart: <name>` result line, sorted with `LC_ALL=C`, with duplicates kept. No log had a fixture result line to leave out.

- `comm -12 half0.list half1.list` printed nothing, so no test ran in both halves.
- `sort half0.list half1.list | diff - main.list` printed nothing and exited 0, so no test is missing or repeated.

## Time

| Job | Minutes | Replay estimate in `design.md` |
|---|---|---|
| Unsharded | 65 | 55 to 88 |
| Shard 0 | 33 | 32 to 51 |
| Shard 1 | 46 | 27 to 42, upper bound 40 to 65 |

Shard 1 took longer than shard 0 and passed the replay estimate, which `design.md` calls somewhat low for this half. It stayed inside the upper bound. Both halves are under the 75-minute stop line and the 90-minute limit.
