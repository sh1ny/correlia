# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | Yes | Two test jobs feed the job that decides the merge check (`.github/workflows/ci.yml:208-211`). |
| T2 State (persistent state, caches, 3+ state machine) | No | Results last for one workflow run. |
| T3 Concurrency (background work, workers/isolates, async, retries) | Yes | The two halves run in parallel and end in any order. |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | Yes | `Linux verification` is the required check (`.github/workflows/ci.yml:6-8`). |
| T5 Volume (grows without a fixed bound) | No | The matrix has two fixed entries. |
| T6 Risk (security, money, data loss, unrecoverable user data) | Yes | A gate that ignores one half would let a pull request merge without its tests. |

TIER: FULL

## Context

**What we defend against.** A green `Linux verification` when some end-to-end test did not run or did not pass. Fork pull requests run this workflow, so the read-only token, the pinned actions and the absence of secrets stay as they are (`.github/workflows/ci.yml:4-8`, `.github/workflows/ci.yml:17-18`).

**The job today.** One `e2e` job with a 90-minute limit runs the tier and then requires a passing test in the JSON report (`.github/workflows/ci.yml:80-90`, `.github/workflows/ci.yml:106-118`). The gate reads that job's result and its `verified` output, and fails on anything other than `success` (`.github/workflows/ci.yml:224-225`, `.github/workflows/ci.yml:243-253`). `mise run test` passes extra arguments through to `dart test` and adds only `-x load` when a tag is selected (`tool/lib/src/test_command.dart:52-61`).

**How the runner divides tests.** The lock file pins `test` 1.31.1 and `test_core` 0.6.18 (`pubspec.lock:1234-1257`). The runner divides inside each file, after the tag filter: it numbers the selected tests in order and gives each half one unbroken range. The source is the `Runner._shardSuite` method in the published `test_core` 0.6.18 package, read on 2026-12-23.

A file with `n` selected tests gives tests `0` to `round(n/2)-1` to half 0 and the rest to half 1. Dart rounds one half up, so a single-test file goes to half 0. Both halves work out the cut point in the same way, so no test falls between them or into both. Every file is still loaded in both halves. A file's `setUpAll` runs in a half only when that half has one of its tests.

**Size on main.** The tier has 261 tests in 45 files. Half 0 gets 145 tests from all 45 files. Half 1 gets 116 tests from 32 files. The count comes from the end-to-end job log of `f5e8129a`, the pull request head merged as `8f0ce1e5`. The two commits have the same files.

**Expected time.** The timestamps in ten job logs give each test's duration. Replaying those durations over the runner's two parallel slots reproduces each whole job to within one minute, so the same replay is used for the halves.

| Run (commit, attempt) | Whole job, minutes | Half 0 | Half 1 |
|---|---|---|---|
| `30a23493`, 2 (fastest) | 55 | 32 | 27 |
| `c038a732`, 2 | 72 | 43 | 35 |
| `81348864`, 1 (main) | 74 | 44 | 35 |
| `f5e8129a`, 1 | 81 | 47 | 38 |
| `f60657c1`, 1 (pull request 150) | 88 | 51 | 42 |
| `c038a732`, 1 (stopped at 90 with 256 of 261 done) | over 90 | over 53 | over 44 |

The replay counts a file's load time and `setUpAll` in its first test, so half 1 is somewhat low. Charging half 1 the whole first test of every file as well gives an upper bound of 40 to 65 minutes. Both halves stay well under 90 at today's size.

The tier will grow. The retired `feat/accounts-and-sign-in` branch had 454 end-to-end tests and took 141 minutes under a raised limit (commit `48a21652`). The same replay gives halves of 78 and 67 minutes for it. If the sign-in changes that replace it bring back that many tests, half 0 could come near 90 again on a slow runner.

**Tests that share a file.** Half 1 starts most files in the middle, so no test may need an earlier one in its file. A search of all 45 files for variables shared between tests found no such case. They are constants, or `setUp`, `setUpAll` or `tearDown` resets them. Tests in the other files build their own fixture in the test body. Four files share something through `setUpAll`:

- `enrichment_demo_e2e_test.dart` shares a source checkout (`correlia_server/test/e2e/enrichment_demo_e2e_test.dart:12-15`). Its first test adds a console asset there, and each later scenario builds its own console into its own run directory (`correlia_server/tool/demo/enrichment_demo.dart:228-247`).
- `icinga2_sender_e2e_test.dart` shares one server. Its third test, the only one in half 1, uses the signing key that the first test never revokes and compares counts with a value it reads itself (`correlia_server/test/e2e/icinga2_sender_e2e_test.dart:318-355`).
- `icinga2_stream_tls_e2e_test.dart` shares a compiled probe, and `roles_e2e_test.dart` a fixture page. Tests only read them (`correlia_server/test/e2e/icinga2_stream_tls_e2e_test.dart:347-365`, `correlia_server/test/e2e/roles_e2e_test.dart:22-29`).

If the search missed a case, that test fails in half 1 and the gate turns red.

**What GitHub documents.** All jobs of a matrix share one set of outputs. When two set the same name, the last one wins, but an empty value is not set and does not override. The `matrix`, `job` and `steps` contexts are available in job outputs, and `job.status` is `success`, `failure` or `cancelled`. `fail-fast` defaults to `true` and cancels the other matrix jobs when one fails. The docs do not say how `needs.<job>.result` combines a matrix, so the gate must not rely on it alone. They also do not say when outputs are evaluated. The runner's source does: `JobRunner` runs all steps and their post steps first, `StepsRunner` updates `job.status` after each failed one, and only then does `FinalizeJob` evaluate the outputs. Sources, read 2026-12-23: [workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax) and [contexts](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts), and the default branch of [actions/runner](https://github.com/actions/runner/tree/main/src/Runner.Worker).

## Decisions

### D1: Use the runner's sharding in a matrix of two

- **Choice:** Give the `e2e` job `strategy.matrix.shard: [0, 1]` and add `--total-shards 2 --shard-index ${{ matrix.shard }}` to its test command. Name the jobs `End-to-end tests (shard 0)` and `End-to-end tests (shard 1)`. Every other step and the 90-minute limit stay.
- **Rejected:** Two hand-kept lists of files, one per job. They would balance about as well, but a new test file missing from both lists would silently never run.
- **Reversal cost:** low
- **Important:** no. The coordinator's brief names this mechanism for S1.
- **Chosen by:** agent

### D2: One output per half

- **Choice:** The `e2e` job declares two outputs instead of the shared `verified`:
  - `verified-0: ${{ matrix.shard == 0 && job.status == 'success' && steps.verify.outcome || '' }}`
  - `verified-1: ${{ matrix.shard == 1 && job.status == 'success' && steps.verify.outcome || '' }}`

  Each half writes only its own name, because the other expression is empty. The gate reads both as `E2E_0_VERIFIED` and `E2E_1_VERIFIED` and calls the existing `require_job` once per half, as `e2e-0` and `e2e-1`, each with `needs.e2e.result`.
- **Rejected:** Keep one `verified` output and trust `needs.e2e.result`. One half's `success` can replace the other's value, and GitHub does not document the combined result.
- **Reversal cost:** low
- **Important:** no. The check's name and meaning stay the same.
- **Chosen by:** agent

A half's output is `success` only if its own job is still successful after all its steps and its passing-test step succeeded. That step runs only when the test command before it succeeded. In every other case the output is empty or a value other than `success`.

| What happens to one half | Its output | Gate |
|---|---|---|
| A test fails, or the job hits its limit | empty | fails |
| Cancelled, or skipped as a whole | empty | fails |
| No test selected | The runner throws `NoTestsFoundException` and exits with an error, so the output is empty | fails |
| Only hidden or skipped tests | empty, because the passing-test step fails the job | fails |
| Removed from the matrix | empty | fails |
| Passes its tests, then a later cleanup step fails | empty, because the job status is `failure` | fails |

No row depends on how GitHub combines the results of a matrix. The gate still requires `needs.e2e.result` to be `success` as well.

### D3: Let the other half finish

- **Choice:** Set `fail-fast: false`.
- **Rejected:** GitHub's default, which cancels the other half. The gate fails either way, and the author would have to fix the first failure before seeing the second half's results.
- **Reversal cost:** low
- **Important:** no. It affects only how much a red run reports.
- **Chosen by:** agent

### D4: Prove the split once

- **Choice:** Before the pull request opens, run CI once on the change branch with `workflow_dispatch`. Compare the two job logs with the log of the unsharded end-to-end job of the main run at the branch's base commit. Compare sorted test names with their file path and keep duplicates, so a test that ran twice shows up. Leave out the result lines of test fixtures. Record passed and skipped counts for all three jobs. At today's size they should be 145 plus 116 against 261. First show with `git diff --name-only` that the branch changes nothing except the workflow, its contract test and planning files, so both runs have the same test sources. Record these counts, the run links and the empty difference in the change's evidence and in the pull request.
- **Rejected:** A permanent job that compares the lists on every run. The runner's own cut already guarantees the property for each file, and no requirement needs a second proof on every run.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Slow end-to-end check | Split it in two | Raise the limit | low | yes | user |
| D1 | How to split | Runner sharding in a matrix of two | Hand-kept file lists | low | no | agent |
| D2 | Proof per half | One output per half that needs that half's job status and passing-test step, both required | One shared output plus the combined result | low | no | agent |
| D3 | One half fails | The other half finishes | Cancel it | low | no | agent |
| D4 | Proof of the split | One comparison of CI logs | A permanent comparison job | low | no | agent |

## Assumptions

- **A1:** "Re-run failed jobs" keeps the passed half's output when only the other half is re-run. Not checked because GitHub documents this for jobs and not for a matrix. Depends on it: none. If it is wrong, the output is missing, the gate stays red and all jobs must be re-run.

## Carried constraints

- **C1:** Each half needs its own output name, because the jobs of a matrix share one set of outputs. Kind: invariant. Destination: doc comment: `.github/workflows/ci.yml` `jobs.e2e.outputs`
- **C2:** The runner cuts each test file in the middle, so an end-to-end test must not depend on an earlier test in its file. Kind: invariant. Destination: doc comment: `.github/workflows/ci.yml` `jobs.e2e.strategy`

## Diagrams (FULL)

T1 and T4, what the gate reads:

```mermaid
flowchart LR
  H0[e2e shard 0] -->|verified-0| Gate[Linux verification]
  H1[e2e shard 1] -->|verified-1| Gate
  H0 --> R[needs.e2e.result]
  H1 --> R
  R --> Gate
  Other[Other required jobs] --> Gate
```

T3, one half fails:

```mermaid
sequenceDiagram
  participant H0 as Shard 0
  participant H1 as Shard 1
  participant G as Linux verification
  H0->>H0: a test fails, job status is failure
  H1->>H1: runs to its end
  H0-->>G: verified-0 = empty
  H1-->>G: verified-1 = success
  G->>G: exit 1, names e2e-0
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| `verified-0` | Shard 0 | One workflow run | A re-run of the job | GitHub job outputs |
| `verified-1` | Shard 1 | One workflow run | A re-run of the job | GitHub job outputs |
| JSON report | The test runner in each half | That runner's temporary directory | A new job starts empty | The local file |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| One half | Its output is not `success`, so the gate fails | The author fixes the cause or re-runs the job | Yes, each job starts on a fresh runner | The author, from the job and the gate log |
| The gate | The required check is missing or red | Re-run | Yes | The author, on the pull request |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| End-to-end jobs per run | 2 | None, the list is fixed | 90 minutes each | At 454 tests half 0 would take about 78 minutes on a typical runner. If a half nears 90, the owner decides again. A third shard is the likely next step. |

## Flow & State Gaps (FULL)

- **A new commit arrives.** The existing concurrency group cancels the whole older run (`.github/workflows/ci.yml:22-24`).
- **One half finishes first.** The gate waits for both, because `needs` covers the whole matrix.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Separate output per half | Yes | A shared output could hide a half that did not pass | GitHub documents a strict combined result |
| Own test splitter | No | The runner has one | Halves near 90 minutes |
| Permanent comparison job | No | The runner's cut is exact | A test found missing or run twice |
| Automatic retry | No | It would hide failures | None |

## Risks / Trade-offs

- [Half 0 is longer than half 1] → Accepted. The measured gap is 1 to 10 minutes.
- [A test added later depends on an earlier one in its file] → It fails in half 1, and C2 records the rule.

## ADRs

- **In force, constraining this change:** [0014](../../../docs/adr/0014-linux-first-platform.md), CI runs on Linux.
- **To record during apply:** none
