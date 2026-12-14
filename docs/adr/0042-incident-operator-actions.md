# 0042. Commit an incident operator action as one transaction

- Status: accepted (2026-12-14)
- Supersedes: the single-incident operator limit in [0039](0039-incident-storage-and-lifecycle.md) and [0040](0040-incident-batch-commit.md). Fulfils the operator deadline handoff in 0039.
- Extends: [0035](0035-durable-queue-operations.md) and [0038](0038-shared-retained-storage-budget.md).
- Chosen by: user (change `incident-operator-api`, decisions of 2026-12-14). The implementation choices are recorded in the change design.

## Context

An operator must be able to move alerts without losing memberships that automatic correlation is still writing. Subscribers need to see the incidents that a manual close, merge or split changes. A client may lose its reply after the action commits.

## Decision

Run one awaited operator action per transaction. An action can lock one incident or an explicit pair. Merge and split also lock the moved alerts, but do not change the alert ordering fence. Discover the exact group keys, acquire distinct buckets in the order in ADR 0040, and lock the affected alerts in fingerprint order. After the alert locks, recheck all active memberships of those alerts against the planned exact keys. A bucket collision gives no permission to touch an uncovered key. Roll back and rediscover if a key is missing. Lock existing incident rows last in ascending ID order using `FOR NO KEY UPDATE`. Never extend the plan after acquisition.

Merge two open incidents of one rule, including those with different keys. Move active members, keep their history and close the emptied source. The target keeps its opening policy, owner, admission marker and observation count. Split one of several firing members into a new linked, unowned incident that does not admit, replace the ordinary group predecessor or reopen automatically. Keep other rules' memberships and the original source's notes. For a changed host selector, use the moved alert's latest applied retained observation. Missing evidence contributes no host until another firing report; no event or raw payload receives extended retention. Manual close otherwise keeps its D6 behavior. A split opening and a manual threshold crossing use the action time. A link does not move members and does not replace an existing link.

Set one deadline for the operator call, including retries, SQL and commit admission. The transaction must roll back on expiry before commit. PostgreSQL statement and idle-in-transaction timeouts back up the client deadline; no step gets a fresh budget. The client can retry a request with an ambiguous commit outcome. Store the result under the verified actor and request UUID in the action transaction. A successful repeat returns the saved result even after later state changes. A refused attempt reserves no key.

Use a separate, opt-in machine credential file until M4 adds authenticated users and scoped automation. A credential for dead-letter operations does not authorize incident calls and vice versa. Acknowledging takes ownership for the verified machine; unacknowledging clears it. Preserve historical machine attribution when M4 replaces these credentials. Store append-only note text outside the general ledger. Only the protected note read returns it. M10 must decide retention for notes and committed request receipts along with incidents and activity.

An accepted close queues one closed snapshot, and a merge or split queues both incident snapshots and any separate first crossing. Use the existing subscriber list, payload bounds and destination pin, with one active registry version per action. Store the activity as the operator origin; do not insert a synthetic event. If any required copy cannot fit, refuse the action without discards or partial changes, even for a discard-policy destination. There is no deferred operator queue. An already closed incident, ownership changes, standalone links and notes send no messages. Delivery remains asynchronous and at least once. First-crossing work retains either the pipeline event UUID or the operator activity ID.

## Consequences

Stop all writers, relays and maintenance before schema step 0025. Older processes cannot settle deliveries without a canonical cause. Mixed-version operation and downgrade are unsupported. Replay keeps the recorded bytes and destination without changing the incident. Large or contended operations can be refused under the deadline; no partial action is visible to an API client or feed reader.
