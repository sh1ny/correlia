# Split the end-to-end CI job in two

## Why

Nine of the ten end-to-end job runs measured for this plan took 55 to 88 minutes. GitHub stopped the tenth at the 90-minute limit with 256 of 261 tests done and none failed. A slow runner can now block a correct pull request. This is maintenance. It advances no roadmap exit criterion and needs no owner-run check.

## What Changes

- The `e2e` job becomes a matrix of two halves. Each half runs `mise run test -- --tags e2e` with the test runner's own `--total-shards 2 --shard-index <0|1>`.
- `Linux verification` keeps its name and requires a passing result and separate proof from each half.
- Each half keeps the 90-minute limit, the pinned setup, the read-only token and the passing-test check.
- The contract test for the workflow covers the two halves.

Not in this change: a higher limit, faster tests, any edit to a test under `correlia_server/`, splitting another job, or new caching.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workspace-tooling`: CI runs the end-to-end tier in two jobs that together run every test once, and the required check needs both.

## Impact

`.github/workflows/ci.yml` and `tool/test/ci_workflow_test.dart`. Each CI run uses one more runner. Local tasks, the server, the console and plugins do not change.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Split the end-to-end job in two

- **Choice:** Run the tier as two jobs in a small separate pull request. The owner chose "Split it in two" on 2026-12-23.
- **Rejected:** Raise the 90-minute limit. The owner turned this down.
- **Reversal cost:** low
- **Important:** yes, it changes what the required check waits for.
- **Chosen by:** user
