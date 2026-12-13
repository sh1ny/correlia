# Spec Delta

## ADDED Requirements

### Requirement: Account for incident and alert intents together

A raw row SHALL fit 16 MiB across retained events and requested alert and incident copies, with at most 16,384 deliveries per output. Excess SHALL fail the row with `batch_bound` before overflow policy, never truncate or undo accepted enrichment to fit. A blocking output with active or pending incident routes SHALL have at least 16,384 slots. Publication SHALL check pin metadata without scanning the backlog. Both storage accounts SHALL charge retained incident copies.

#### Scenario: Combined limits
- **WHEN** a row meets either combined limit exactly, then a different row would exceed it by one byte or one intent
- **THEN** the exact fit passes that bound and the excess fails atomically with `batch_bound`, leaving no sibling effect, overflow discard or demand

#### Scenario: One full subscribed batch
- **WHEN** a valid raw row fills one subscribed `output-nats` lane to 16,384 requested deliveries or the shared 16 MiB limit, whichever binds first, with room in the queue
- **THEN** the row commits under the production deadline with exact per-output rows, bytes, live commitments, child counts, cause references, retained charges, ledger versions and crossing work

#### Scenario: Multi-child insert rolls back
- **WHEN** a multi-row insert hits historical, daily and default outbox partitions and the transaction first rolls back, then succeeds
- **THEN** the rollback leaves every counter unchanged and success charges each stored copy, shared commitment and exact cause once in the correct child, including through direct child insertion

#### Scenario: Remove an oversized subscription and replay
- **WHEN** incident copies alone push an otherwise valid row over a combined limit and the operator removes the incident subscription before replaying the failed raw row
- **THEN** the first attempt parks with `batch_bound` and no effects, and replay with the active pin commits every alert, accepted patch, membership, entry and crossing once without the removed copies

#### Scenario: Blocking room and publication race
- **WHEN** publication tries to lower a blocking output below 16,384 slots while an active incident route or a pending pin can reach it, including a concurrent first pin
- **THEN** the smaller budget and reachable route cannot coexist, and removing the last route and draining the last pending pin permits the ordinary alert minimum

#### Scenario: Deferral preserves the entire batch
- **WHEN** a blocking output has space for alert work alone but not the combined demand
- **THEN** the row defers without spending an attempt or committing state, work or intents, records the combined demand and commits once when capacity returns

#### Scenario: Discard isolates a subscriber
- **WHEN** one discard-policy destination can hold the alert intent but not the following incident copies and another can hold all copies
- **THEN** the first keeps the alert and records the incident discards, the second keeps all its copies, and retained charges reflect only stored bytes

### Requirement: Deliver and replay the recorded incident version

Incident deliveries SHALL retain their effect ID, exact bytes and pinned destination and credentials through at-least-once delivery, dead-letter handling and replay. Webhooks SHALL sign the persisted bytes and use the effect UUID as the idempotency key. Retention SHALL protect the cause while its incident intents are pending or dead. Delivery replay SHALL NOT change incident state or create new crossing work.

#### Scenario: Signed webhook replay
- **WHEN** an incident delivery dies, the destination and key change and an operator replays it after the incident has changed again
- **THEN** the original endpoint receives the original bytes with the original signature and effect ID, without another incident version or crossing intent

#### Scenario: Pending pin becomes a live intent
- **WHEN** a publication removes an incident-only destination while a pin becomes a queued delivery
- **THEN** its capacity, definition and secret commitments remain available without a gap and a conflicting secret cannot replace the original

#### Scenario: Retention during delivery
- **WHEN** the cause ages out while its only outstanding delivery is an incident delivery, which later succeeds or expires from dead letters
- **THEN** the cause survives until release, backlog usage falls at release and the retained incident bytes remain charged until reclamation removes them once
