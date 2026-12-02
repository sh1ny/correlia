# Proposal

## Why

The [docs-only PR #99 run](https://github.com/sh1ny/correlia/actions/runs/46918044270) failed two existing E2E tests. The ingress test rejected a child that had logged readiness, and the never-ready test killed a child that had not logged its first line. This maintenance change keeps the Linux verification baseline usable for M3; it does not change an M3 exit criterion.

## What Changes

- Keep checking both `/startupz` and API listener ownership. A descriptor that closes during inspection must not erase evidence from the other descriptors.
- Hold the never-ready child at an existing startup gate. Drive the readiness deadline with a test clock, then witness stdin EOF, release the gate and wait for the real exit.
- Cover both races deterministically. Keep the existing lost-port policy and record other timing-dependent paths without migrating them in this change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workspace-tooling`: add coverage for disappearing descriptors and for the readiness deadline while a child is held in startup.

## Impact

Child-server test support and its tests only. No changes to the server entry point, runtime hooks, configuration or dependencies.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Scope of the timing repair

- **Choice:** Fix the two reported races and list other timing-dependent paths. Owner: "Approve: fix the two, list the rest" (item 263, event `e7153`).
- **Rejected:** Migrate all legacy child-server waits in the same PR. That would expand the change across E2E suites that do not exercise either reported failure.
- **Reversal cost:** Low.
- **Important:** yes, because the choice determines whether this PR changes shared test contracts and their callers.
- **Chosen by:** user.
