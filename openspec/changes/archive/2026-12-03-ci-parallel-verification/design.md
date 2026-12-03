# Parallel Linux CI design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Seven jobs supply independent results to one required check. The current workflow runs all checks in one job (`.github/workflows/ci.yml:31-78`). |
| T2 State | No | Job outputs and test receipts last only for one workflow run. No project data changes. |
| T3 Concurrency | Yes | Jobs start independently. Workflow concurrency already cancels superseded PR runs but isolates pushes to `main` (`.github/workflows/ci.yml:22-26`). |
| T4 Boundaries | Yes | The GitHub required check name is a merge contract (`.github/workflows/ci.yml:6-9`). The gate consumes GitHub job results and test runner evidence. |
| T5 Volume | Yes | Report length grows with the number of cases. Stream records instead of collecting them in memory. |
| T6 Risk | Yes | A false green could allow merging a head that did not run its required checks. |

TIER: FULL

## Context

The existing Linux job installs the pinned mise toolchain, prepares Flutter and runs `mise run check`. It then checks user-namespace prerequisites, runs `mise run test:all`, and runs the real Chrome demo (`.github/workflows/ci.yml:33-78`). `test:all` runs the server command with `--all` and then runs the full Icinga2 sender suite (`mise.toml:87-93`). In all mode, the server command omits the fast preset and excludes only `load` (`tool/lib/src/test_command.dart:52-61`). The local fast preset also excludes `integration` (`correlia_server/dart_test.yaml:14-16`), so using it in place of the unselected portion of `--all` could narrow coverage. The existing Chrome test builds the Flutter bundle and connects an actual Chrome process to the demo server (`correlia_server/tool/demo/test/browser_enrichment_demo_test.dart:25-48,54-76,248-260`).

Manual branch gate: the pinned Specwright 0.39.1 binary reported interface 3. Orca had already created the clean `chore/ci-parallel-verification` worktree from freshly fetched `origin/main` at `baf2e2098f47c4e88731d5fc2b4a477b697344ac`. No active or archived change used this name. Planning and code share this checkout. The authorized workaround kept the branch at that tip before scaffolding.

## Decisions

### D1: Explicit required jobs

- **Choice:** Run `check`, `fast`, `db`, `e2e`, `plugin`, `icinga2-sender`, and `chrome` jobs concurrently on independent GitHub-hosted Ubuntu runners. Give `Linux verification` all seven dependencies and run it with `always()`. Require every named dependency to report success and a successful verification step. No branch protection change.
- **Rejected:** A single matrix result for the test tiers. The gate would not see each required tier's result independently. Keeping the existing serial workflow also keeps Chrome behind every tier.
- **Reversal cost:** Medium.
- **Important:** yes, binds the required merge check and what it proves.
- **Chosen by:** user. Owner on item 296: "Approve seven jobs".

### D2: Receipts for successful checks

- **Choice:** Export the actual `mise run check` step outcome from the check job. For each of the other six jobs, write Dart's JSON test report to its runner's temporary directory. A required verification step checks for a successful, visible, non-skipped `testDone` event, then exports its own outcome. The seven job results and these outcomes must both be `success`. List all missing or unsuccessful prerequisites in the gate error. Reuse shared step definitions with YAML aliases, with no new action dependency.
  Keep both verifiers inline in `.github/workflows/ci.yml`. The six test jobs share a `jq` step that reads the report in the runner's temp directory. `tool/test/ci_workflow_test.dart` executes that exact step against a missing file, an empty file, hidden-only, skipped-only and failure-only reports, and a report with a visible pass. Only the last report passes. The gate reads each dependency's result and `verified` output from named environment variables and compares them in Bash. The Dart test runs the exact gate script with all-success inputs, and with one failed, cancelled, skipped or missing result or an empty verification output. It requires a nonzero exit naming the affected job for each failure case.
  The contract test asserts that the all-success gate exits 0, the gate's `needs` equals every other job ID in the workflow, and its `if` is `always()`. A missing `jq` fails the receipt step with an explicit prerequisite error. Reuse whole step mappings with aliases, never YAML merge keys.
- **Rejected:** Trust job status alone. A skipped test step can otherwise leave a successful job. Rejecting every individual skipped test would change test policy; the gate instead rejects an empty or entirely skipped test run.
- **Reversal cost:** Low.
- **Important:** no. This is the CI-only evidence format for D1, not a public interface.
- **Chosen by:** agent.

### D3: Partition the current test selection

- **Choice:** Run the `db`, `e2e`, and `plugin` tag selectors through `mise run test`, which retains setup and tier-specific binary builds. Run the other non-load server tests directly through the pinned Dart executable after `mise run setup`, excluding those three tags and `load` instead of using the narrower local fast preset. Run the sender suite without its fast preset or any filter. Keep the existing Chrome command and working directory. Retain the namespace check on the plugin runner.
  In `correlia_server`, after `mise run setup`, run `mise exec -- dart test -x "db || e2e || plugin || load" --file-reporter "json:$RUNNER_TEMP/ci-tests.json"`. Run `mise run doctor` in each of the six test jobs after preparing Flutter. `mise run check` already runs doctor on the check job. Keep the existing AppArmor user-namespace setting on the Chrome runner as well, so moving Chrome to a new runner does not change its sandbox prerequisites. The uidmap checks stay on the plugin runner.
- **Rejected:** Replace the former `--all` invocation with the local fast preset plus three tag selectors. That could drop non-load tests tagged only `integration`. The `e2e` and `plugin` jobs each build their own binaries rather than passing mutable build directories between runners.
- **Reversal cost:** Low.
- **Important:** no. The test selection and production behavior remain the same.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Preserve CI coverage and required name | Keep all checks, name, and branch protection | Rename the gate or remove coverage | Medium | yes | user |
| D1 | Required prerequisites | Seven explicit parallel jobs and one required gate | One matrix result or serial job | Medium | yes | user |
| D2 | Evidence that checks ran | Step outcome, plus Dart test event in each test lane | Status alone or forbid every individual skip | Low | no | agent |
| D3 | Existing test set | Three tagged selections and the non-load complement; full sender and Chrome | Narrow local fast preset or shared mutable build output | Low | no | agent |

## Assumptions

None.

## Carried constraints

- **C1:** `Linux verification` must report failure for any missing, failed, cancelled, or skipped prerequisite or missing verification. It stays the only required check at its existing name. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Linux CI verification.
- **C2:** The fast CI job runs the complement of DB, e2e, and plugin, rather than the local fast preset. It explicitly excludes `load`. Kind: invariant. Destination: comment above the fast CI test command in `.github/workflows/ci.yml`.

## Diagrams (FULL)

T1, required dependencies:

```mermaid
flowchart LR
  Check --> Gate[Linux verification]
  Fast --> Gate
  DB --> Gate
  E2E --> Gate
  Plugin --> Gate
  Sender --> Gate
  Chrome --> Gate
```

T3, parallel scheduling and failure handling:

```mermaid
sequenceDiagram
  participant GH as GitHub Actions
  participant Jobs as Seven verification jobs
  participant Gate as Linux verification
  GH->>Jobs: Schedule independently for this commit
  Jobs-->>GH: Record result and verification outcome
  GH->>Gate: Schedule after dependencies, even on failure
  Gate-->>GH: Success only if all seven passed
```

T4, job-to-gate evidence:

```mermaid
flowchart LR
  Dart -->|JSON event report| Verify
  Check -->|check step outcome| Needs
  Verify -->|verification outcome| Needs
  Needs -->|result and outcome| Gate
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Checks and test results | GitHub Actions and each job's runner | One job attempt against one head | A new run or rerun starts with a fresh runner and receipt | GitHub job result plus `verified` step outcome |
| Test event report | Dart test runner in each test job | Runner temp directory until the job exits | Missing/empty file or report with only hidden or skipped cases fails that job | Local JSON events |
| Merge check | Gate job for this workflow run | One workflow run | A new head gets its own run and required check | GitHub `Linux verification` conclusion |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Setup or test | A prerequisite is absent, a test fails, or a job is cancelled | Job fails or is cancelled; the gate rejects that result while the workflow remains active | No automatic retry | Job log and named prerequisite in the gate log |
| Test verification | Test step did not run or no visible test case passed | Missing, skipped, or failed verification blocks the gate | No automatic retry | Job log and gate summary |
| Gate | Expected dependency result or verification output is missing | Gate exits nonzero and prints the affected names | No automatic retry | PR check and gate log |
| Whole workflow | New PR head supersedes old run | GitHub cancels the old run; it cannot satisfy the new head | No retry on stale head | PR checks |

## Resource Bounds (FULL)

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Runner concurrency | Seven independent jobs per run, then one gate | GitHub queues runners if capacity is unavailable | Keep the 90-minute job limit for verification jobs; the gate has no toolchain or test setup | No added job per test |
| Test event receipt | One transient file per test lane | Test reporter or verifier failure fails the job | Same runner timeout | The file grows with emitted events; the check reads it incrementally and stops once a real pass is found |
| Gate inputs | Seven named job results and their small outcome strings | Missing or non-success result fails | Five minutes; the gate runs one local check | Fixed work per run |

## Flow & State Gaps (FULL)

Check and tests have no prerequisites on one another. Only the final gate has `needs`. Jobs use the same head checked out independently; no cache acts as a test receipt. Setup must finish before the test step. The gate evaluates all seven named jobs even when some failed or skipped; a completely cancelled workflow cannot publish a passing result. Superseded PR runs and distinct `main` pushes keep their existing concurrency keys. The plugin runner checks user namespaces before running its tests. The browser check still uses Chrome itself, not a widget test or a static bundle check.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Named dependency and verification checks | Yes | A green partial run can satisfy branch protection if the gate trusts success without proof that a test step ran. | None while `Linux verification` is required. |
| Shared setup via YAML aliases | Yes | Each fresh runner needs the same pinned checkout, mise and Flutter preparation. | An additional workflow that needs the same setup could justify a local shared action. |
| Build artifact fan-out | No | It would couple otherwise independent jobs and add artifact upload and download to this change. | Measure setup/build as the new critical path after the split. |
| Test retries or new elapsed assertions | No | They would hide failures or turn machine load into a correctness condition. | No timing requirement in this change. |

## Risks / Trade-offs

Independent runners repeat tool setup and any tier-specific build. Preserve the existing per-lane job timeout and keep provisioning local to each job. Validate the existing test selection against the small tagged fixture; exercise gate and receipt failures with artificial status inputs before relying on hosted CI. The PR's hosted run must pass all seven jobs, including the real Chrome check.

## ADRs

- **In force, constraining this change:** ADR 0014 for Linux. No branch policy or production architecture changes.
- ADR 0014 calls for the same mise tasks as local development. Like the existing Chrome step (`.github/workflows/ci.yml:76-78`), the fast CI job calls `dart test` through mise. The `tool test` command would otherwise add `-P fast` when no tag is selected (`tool/lib/src/test_command.dart:52-61`) and drop tests tagged only `integration`. The fast CI command explicitly excludes `load`.
- **To record during apply:** None.
