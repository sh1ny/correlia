# Spread live console reads

## Why

When many consoles learn of the same change, they ask for Incidents together. One API admits two reads. The others keep their old rows and try again. Issue #190 addresses the delay before incident search. It advances the M4 local list and feed load check in `openspec/roadmap.md:28-62`. The owner judges the outage at milestone close, when incident actions are available.

## What Changes

- Wait zero to 1,000 ms after an incident wake-up. Combine later signals without moving the deadline. Retry busy reads after a fresh draw alone. The owner will decide whether Alerts also waits (D2).
- Keep first reads, explicit choices, recovery and access checks independent of the wake wait. No new screen state or text.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `operator-console`: when each list follows a signal and when a pending read must give way.

## Impact

One PR for the two Flutter feed controllers, their tests and one line in `changes/0.2.0.md`. No server, protocol, limit, queue, storage, dependency or setting changes. No search, grouping, other issue, release or VERSION change. Defend against coincident signals and obsolete callbacks in ordinary tabs, not hostile traffic. The coordinator's first design review found no blockers. The plan and build still need separate approval.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Order

- **Choice:** Plan #190 before search. On 31 December the owner said "Yes, before search".
- **Rejected:** Measure only after adding search. Ordinary lists already compete.
- **Reversal cost:** low
- **Important:** yes, affects when readers see live changes.
- **Chosen by:** user, order only.

### S2: Maximum wait

- **Choice:** 1,000 ms. Item 782, 2026-12-31: "Correlia: how long may a console wait, at most, before it reads after a change? -> Up to one second (recommended)"
- **Rejected:** 500 ms gave more refusals in the first comparison. Two seconds would delay quiet updates longer.
- **Reversal cost:** low
- **Important:** yes, affects when updates appear.
- **Chosen by:** user, maximum only.
