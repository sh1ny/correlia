# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | No | One existing CI step gets one more command (`.github/workflows/ci.yml:54-56`). |
| T2 State (persistent state, caches, 3+ state machine) | Yes | Flutter replaces entries in the package cache that all tests on a runner share. |
| T3 Concurrency (background work, workers/isolates, async, retries) | Yes | The failure needs two tests running at once (`tool/test/plugin_build_test.dart:72`, `tool/lib/src/proto_command.dart:353-358`). |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | No | The required check's name and inputs stay the same. |
| T5 Volume (grows without a fixed bound) | No | The replacement happens once per runner. |
| T6 Risk (security, money, data loss, unrecoverable user data) | No | The token stays read-only and no secret is used (`.github/workflows/ci.yml:17-18`). |

TIER: FULL

## Context

**The step today.** Every test job uses the shared `&flutter` step, which runs only `mise exec -- flutter --version` (`.github/workflows/ci.yml:52-56`). The contract test looks for a step that runs exactly that text and checks that it comes before `mise run check` or `mise run doctor`, and that the doctor comes before the job's tests (`tool/test/ci_workflow_test.dart:451-460`).

**What Flutter does.** The Flutter 3.47.9 download contains a folder of package archives, `.pub-preload-cache`. The first Flutter command that calls pub loads those archives into the shared cache and then deletes the folder, unless `PUB_CACHE` is set (`_getPubCacheIfAvailable` and `_preloadPubCache` in Flutter's `flutter_tools/lib/src/dart/pub.dart`, read in the installed 3.47.9 SDK). For a package that is already cached, pub deletes its folder and then renames the new copy into place (`lib/src/source/hosted.dart` in dart-lang/pub at `ec276d10`). Between the two, another process finds files missing. `flutter --version` does not trigger this. The investigation confirmed that on a fresh SDK.

**Where it overlaps a test.** One tool test runs `flutter pub get --offline` (`tool/test/plugin_build_test.dart:72`). Another compiles the Dart protobuf generator from the same cache (`tool/lib/src/proto_command.dart:353-358`). In the end-to-end job, the enrichment demo helper runs the same Flutter command (`correlia_server/test/support/demo_checkout.dart:11-16`).

**The same setup elsewhere.** `.github/workflows/evaluation-build.yml:31-32` and `.github/workflows/evaluation-verify.yml:36-37` already run both commands before their other work.

## Decisions

### D1: Run the package command in the shared step

- **Choice:** Make the `&flutter` step run two lines, in this order: `mise exec -- flutter --version`, then `mise exec -- flutter pub get --enforce-lockfile`. Keep the step's name and anchor, so every job that uses it gets the change. The contract test's `_indexOfRun` call expects both lines. Its order checks stay as they are.
- **Rejected:** Set `PUB_CACHE` for CI, which makes Flutter skip the replacement. It relies on a side effect that a later Flutter version may change. Also rejected: run test files one at a time, which slows the tool and end-to-end tests.
- **Reversal cost:** low
- **Important:** no. The coordinator's brief names this mechanism.
- **Chosen by:** agent

### D2: Prove the cause and the fix with a direct check

- **Choice:** Before editing the step, run one temporary workflow on GitHub with the same runner image, mise action, mise version and cache setting as the test jobs. It lists `.pub-preload-cache` at three points: before Flutter runs, after `flutter --version`, and after `flutter pub get --enforce-lockfile`. It also times the last command. The folder must exist at the first two points and be gone at the third. The temporary workflow is removed before the code review.
- **Rejected:** Treat a green CI run as proof. The failure is rare, so a green run is expected with or without the fix.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

A separate workflow file is needed because the second listing falls between the two commands of one step. The contract test pins the text of that step, so a temporary edit there would break it.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | CI setup step and its test | Developer setup, proto package | low | no | agent |
| D1 | Fix | `flutter pub get --enforce-lockfile` in the shared step | `PUB_CACHE`, or one test file at a time | low | no | agent |
| D2 | Proof | One temporary workflow that lists the folder three times | A green CI run | low | no | agent |

## Assumptions

- **A1:** The Flutter copy that CI restores from the mise cache still has `.pub-preload-cache` when a job starts. Not checked because the CI cache cannot be opened from outside a run. Depends on it: D1, and tasks 2.1 and 2.2. Task 1.1 checks it. If the folder is already gone, the cause of the CI failures is in doubt and the build stops.

## Carried constraints

- **C1:** The first Flutter pub command on a runner must run before any test, because it replaces packages in the cache that tests compile from. Kind: invariant. Destination: doc comment: `.github/workflows/ci.yml` the `&flutter` step

## Diagrams (FULL)

T2, a package in the shared cache during the replacement:

```mermaid
stateDiagram-v2
  [*] --> Complete: downloaded
  Complete --> Missing: pub deletes the folder
  Missing --> Complete: pub renames the new copy into place
  Complete --> [*]: preload folder deleted, no more replacements
```

T3, the order after the change:

```mermaid
sequenceDiagram
  participant S as Prepare the Flutter SDK
  participant C as Shared package cache
  participant T as Tests
  S->>C: flutter pub get replaces packages, then deletes the preload folder
  S-->>T: the step ends
  par
    T->>C: one test runs flutter pub get --offline, nothing to replace
  and
    T->>C: another test compiles
  end
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| `.pub-preload-cache` | Flutter's first pub command, now in the setup step | Until that command ends | A new runner restores or downloads it again | The Flutter SDK folder on the runner |
| Shared package cache | Pub. The replacement now happens only in the setup step | One job | A new runner starts again | `~/.pub-cache` on the runner |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| The added command | It exits with an error, for example when pub.dev is unreachable or the lockfile does not match. The step fails and no test starts | Fix the lockfile or re-run the job | Yes, each job starts on a fresh runner | The author, from the failed step |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| The replacement | The archives shipped in one Flutter release, 194 today | None, the list is fixed | The job's 90-minute limit (`.github/workflows/ci.yml:33`) | More tests do not add replacements |

## Flow & State Gaps (FULL)

- **The cache restores no Flutter copy.** mise downloads Flutter again, which also brings the folder. The setup step handles both cases in the same way.
- **A later Flutter version drops or renames the folder.** The added command then only resolves packages. It does no harm.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Retry, lock or private package cache | No | The order of the commands removes the overlap | A missing-file failure after this change |
| Permanent check that the folder is gone | No | One direct check proves it for this Flutter version, and the contract test keeps the command in place | A missing-file failure after a Flutter upgrade |

## Risks / Trade-offs

- [Each test job takes longer to start] → The build measures it (task 3.1). Part of the time moves from later steps, which resolved the packages before.

## ADRs

- **In force, constraining this change:** [0014](../../../docs/adr/0014-linux-first-platform.md), CI runs on Linux.
- **To record during apply:** none
