# Proposal

## Why

`stop_cancels_a_live_reclamation_pass` failed in [Linux verification](https://github.com/sh1ny/correlia/actions/runs/46323727821/job/141537664521) with an HTTP request-body error from the fake Icinga 2 server. The test covers cancellation of a PostgreSQL sweep, but it starts an unrelated TLS client and lets the sweep's own deadline race the test. This is standalone maintenance for item 182, outside the milestones.

## What Changes

- Run the reclamation stop test without stream targets. Hold the real sweep at its pre-commit hook and prove that `stop()` releases the PostgreSQL cutoff row before the test lets the hook return.
- Let the existing test-only pre-commit hook own sweep timing. Keep the runtime deadline and SQL timeouts for unhooked sweeps.
- Inspect neighboring stream tests for the same race. Do not change those tests, extend production timeouts, or add retries.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The production contract does not change.

## Impact

The reclamation stop test and its existing sweep test hook change. No public API, configuration, database schema, or dependency changes.

## Decision Making

DECISION_MAKING: important
Source: setting

### S1. Limit the change to the reclamation stop test and its existing hook

- Choice: Fix this test outside the milestones. Report similar patterns without changing other tests.
- Rejected: Change shared HTTP error handling or fix neighboring tests in the same PR. Neither is needed to isolate the sweep test.
- Reversal cost: low.
- Important: no.
- Chosen by: user.
