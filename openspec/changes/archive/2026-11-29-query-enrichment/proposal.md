# Proposal

## Why

M2 change 7 lets operators add Prometheus or Thanos context to events without holding a processing transaction open while a query runs. It extends the existing RUL-1 simulator parity, RUL-7 isolated matcher failures and SEC-3 secret coverage; the owner judges the day-long real-source run at milestone close, after the remaining M2 changes land.

## What Changes

- Add a PromQL `query` matcher action and operator-defined `matcher.query_targets`. Pin the targets with the matcher rules and keep bearer bytes in the existing secret store.
- Give each query and each raw attempt fixed budgets. Evaluate rules for query-bearing snapshots outside the processing transaction. Keep the existing atomic commit for observation keys, events, alert state, failure evidence and deliveries.
- Use the same query action and budgets in the read-only simulator. Report query failures without exposing credentials, query text or upstream diagnostics.
- Require the offline drain and stop from ADR 0033 before upgrade. Fence older configuration publishers at the database after cutover.
- Leave the M2 demo, range queries, other query providers, and a separate enricher stage out of this change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matcher-rules`: query actions, target validation and atomic publication, bounded execution and isolated failures.
- `rule-simulator`: query actions and their trace with the same evaluator and no durable side effects.
- `durable-pipeline`: a fenced evaluation lease for a raw row pinned to a query-bearing snapshot, without changing its commit or retry guarantees.
- `secret-store`: keyed query bearer commitments, historical reuse protection, and the publisher cutover fence.

## Impact

Ingest provisioning, immutable snapshots, secret resolution, matcher evaluation, the simulator RPC and CLI trace, the SQL-owned raw inbox, and the operator upgrade instructions. The canonical event wire format stays unchanged.

The normal branch gate stopped because Orca had already created `feat/query-enrichment`. The authorized manual gate confirmed a clean Git worktree, the planning root in the same worktree, no active or archived change with this name, and `HEAD`, `main` and the freshly fetched `origin/main` all at `d3c7c845957936c6ada2299a8a1102d06560d25d` before scaffolding. The installed pinned `sw` reported version `0.39.1`, interface `3`; no reinstall was needed.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Keep query enrichment in change 7

- **Choice:** Implement the basic Prometheus/Thanos query matcher and its simulator and pipeline support here. Keep `enrichment-demo` in change 9. Carry forward the decisions and findings in change 6's `Handed to query-enrichment` section.
- **Rejected:** Put the query back into the simulator change, or combine it with the demo. The owner split both to review and deliver them separately.
- **Reversal cost:** medium
- **Important:** yes (scope and dependency boundary for later M2 changes)
- **Chosen by:** user
