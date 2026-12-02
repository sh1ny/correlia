# Proposal

## Why

The [docs-only PR #99 run](https://github.com/sh1ny/correlia/actions/runs/46918044270) failed two existing E2E tests. The ingress test rejected a child that had logged readiness, and the never-ready test killed a child that had not logged its first line. This maintenance change keeps the Linux verification baseline usable for M3; it does not change an M3 exit criterion.

## What Changes

- Keep checking both `/startupz` and API listener ownership. A descriptor that closes during inspection must not erase evidence from the other descriptors.
- Hold the never-ready child at an existing startup gate. Drive the readiness deadline with a test clock, then witness stdin EOF, release the gate and wait for the real exit.
- Cover both original races deterministically. Keep the existing lost-port policy.
- Build the demo's operator client after the final child is ready. Force the first attempt to lose its port so the test proves the client uses the replacement.
- Separate partition completion-order assertions from production SQL deadlines. Keep separate coverage of the production timeout behavior.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workspace-tooling`: add coverage for disappearing descriptors and for the readiness deadline while a child is held in startup.

## Impact

Child-server test support, E2E tests and partition maintenance tests only. No changes to the server entry point, runtime hooks, configuration or dependencies.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Scope of the timing repair

- **Choice:** Fix the two reported races and list other timing-dependent paths. Owner: "Approve: fix the two, list the rest" (item 263, event `e7153`).
- **Rejected:** Migrate all legacy child-server waits in the same PR. That would expand the change across E2E suites that do not exercise either reported failure.
- **Reversal cost:** Low.
- **Important:** yes, because the choice determines whether this PR changes shared test contracts and their callers.
- **Chosen by:** user.

### S2: Include two more CI failures

- **Choice:** Include the demo's stale-port race and the partition preparation ordering race. Owner: "Add both (stale port and partition)" (item 263, event `e7200`). This widens S1 only for these two tests.
- **Rejected:** Rerun the same tests until they pass or expand this PR into a migration of all listed callers.
- **Reversal cost:** Low.
- **Important:** yes, because the choice expands S1.
- **Chosen by:** user.
