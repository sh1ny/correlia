# Verify plugin host death by receipt

## Why

The M1 plugin spike's orphan-exit test can fail on a slow runner despite seeing the exact watched child exit and its synced stdin-EOF marker. The five-second assertion breaks test rules 1 and 4: assert outcomes rather than elapsed time, and use real time only to stop a hung test. This change keeps the M1 plugin lifetime evidence reliable without reopening the milestone or adding an owner-run acceptance check.

## What Changes

- Make the watched-child proof depend on the exact pidfd exit and the stdin-EOF marker before teardown. Keep the parent, process identity, unrelated decoy, and transport checks.
- Give the proof one generous hang guard. Keep elapsed time as diagnostic evidence only and leave normal shutdown grace unchanged.
- Replace the elapsed-time clause in the experimental child-lifetime requirement with the event-based proof. Do not change runtime code or the archived spike evidence.
- Correct the current host-death description in `docs/event-contract-tooling.md`. Keep the archived spike evidence and normal shutdown description unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `external-plugin-host`: require evidence of exit caused by stdin EOF after host SIGKILL, without prescribing a product elapsed-time deadline.

## Impact

Plugin-tier lifecycle tests, the plugin gate's host-death report, the experimental host specification, and the current guide to the spike. No production code, protocol, dependencies, or configuration changes.

## Decision Making

DECISION_MAKING: important

Source: setting

| ID | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Watched-child exit requirement | Event-based proof with no product elapsed-time deadline. No production changes; keep normal shutdown grace. Owner on item 296: "Yes, no time limit, test code and spec only". | Define and enforce a product deadline after SIGKILL. | Medium | yes: changes the experimental requirement | user |
| S2 | Current guide | Correct the five-second statement in `docs/event-contract-tooling.md` to match the spec. The coordinator confirmed that item 296's scope allows this correction. | Leave the current guide in conflict with the spec. | Low | yes: changes the published description | user |

## Release Notes

The Linux plugin host-death test now checks the exact child's exit and stdin-EOF marker without imposing a five-second pass condition.

### Fixed

- The host-death proof no longer rejects valid exit evidence because the runner took more than five seconds (#97).
