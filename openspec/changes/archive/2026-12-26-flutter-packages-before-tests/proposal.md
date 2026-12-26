# Prepare Flutter's packages before any test runs

## Why

The first `flutter pub` command on a fresh Flutter SDK deletes packages from the shared package cache and puts them back. In CI that first command runs inside a test, while another test compiles from the same cache. The compile then fails with missing package files. This is the very likely cause of the `Check gate` failures on `main` on 2026-12-25 and 2026-12-26, and it fits an end-to-end failure on 2026-12-22. A red run then says nothing about the change being tested.

This is maintenance. It advances no roadmap exit criterion and needs no owner-run check.

## What Changes

- The shared "Prepare the Flutter SDK" step in `.github/workflows/ci.yml` also runs `mise exec -- flutter pub get --enforce-lockfile`, after `flutter --version`. Flutter then does its one-time replacement before any test starts. `evaluation-build.yml` and `evaluation-verify.yml` already run the same two commands.
- `tool/test/ci_workflow_test.dart` expects both commands in that step, and still checks that the step comes before the checks and tests.

We defend against one thing: a red run caused by Flutter's one-time package replacement overlapping a test.

Not in this change: the missing lockfile of the temporary proto package, the port 443 failures, how tests run in parallel, and developer-machine setup. The change adds no retry, longer wait, skip, lock or private cache.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. `workspace-tooling` already requires CI to prepare the pinned tools before the tests, and no requirement changes. `.openspec.yaml` sets `skip_specs: true`.

## Impact

`.github/workflows/ci.yml` and `tool/test/ci_workflow_test.dart`, about 10 changed lines with a comment. All seven test jobs share the step, and the end-to-end job runs twice, so eight runners each run one more command. The server, the console, the plugins and local tasks do not change.

The open `feat/signed-source-releases` branch edits both files in other places. A trial merge with it on 2026-12-26 (commits `6f0f87dc` and `60de00e3`) had no conflict, so either change can merge first.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Fix the CI setup step only

- **Choice:** Add the package command to the shared CI step and update its test. The coordinator's brief names this fix and its limits.
- **Rejected:** Also change developer-machine setup or the temporary proto package. Neither causes the red CI runs.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent
