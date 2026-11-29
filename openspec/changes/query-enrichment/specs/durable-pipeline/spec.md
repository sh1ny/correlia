# Durable pipeline delta

## ADDED Requirements

### Requirement: Fenced matcher evaluation outside processing transactions

A query-bearing snapshot SHALL use a 30-second raw evaluation lease distinct from retry scheduling. Commit the lease before loading the raw body or matcher. Evaluate rules at most once per attempt outside any transaction with a five-second evaluation budget. The processing transaction SHALL only apply staged results and retain its full ten-second budget. A snapshot without query actions SHALL keep the existing processing path.

#### Scenario: No processing locks during a query
- **WHEN** a worker claims a query-bearing row and a query is held open
- **THEN** its lease and original pin are visible, no event or intent for it has committed, and another worker can process a different row without waiting for that query

#### Scenario: Expired lease takeover fences every old outcome
- **WHEN** a query worker stops or is suspended past its lease, another worker claims the row, and the first later tries to commit, fail or defer it
- **THEN** the newer worker uses the same pin and only the current lease can write the outcome, consume an attempt, or change output demand, observation keys, state or deliveries

#### Scenario: A writer waiting for the raw lock cannot cross lease expiry
- **WHEN** an old owner starts a write before its lease expires, waits for the raw lock, and obtains the lock only after expiry without a replacement claim
- **THEN** the owner cannot commit effects, fail the row, consume a retry attempt or defer output demand, and the pinned row remains reclaimable

#### Scenario: Shutdown or commit rollback keeps work retryable
- **WHEN** the worker stops during a query attempt or a commit fails after making staged changes visible within its transaction
- **THEN** unfinished work keeps its durable pin and can be reclaimed; no partial processed outcome, effect, failure count or intent survives rollback

#### Scenario: An evaluation cutoff leaves the commit budget whole
- **WHEN** the shared evaluation cutoff passes during one optional rule
- **THEN** that rule loses its partial patch and is counted if its event is retained; later rules not started are reported separately, previously staged eligible effects and baseline work can commit with the full commit budget, and evaluation cutoff alone consumes no processing retry

#### Scenario: Staged patch application cannot exhaust the write reserve
- **WHEN** validation or serialization of a staged patch crosses the processing transaction's optional cutoff
- **THEN** the in-progress patch is discarded and counted once, later optional work is reported separately, accepted patches and baseline effects commit, and no processing retry is consumed

### Requirement: Only retained staged patches use fanout capacity

The processing transaction SHALL apply staged results in existing retention and rule order and leave its two-second write reserve intact. It SHALL charge the 16 MiB fanout bound only for kept candidates and accepted patches. Rejected patches and candidates lost to observation deduplication, reconciliation or quarantine races SHALL spend no fanout capacity or contribute failures for unretained events.

#### Scenario: A losing candidate cannot starve a retained event
- **WHEN** a speculative candidate loses its observation-key reservation or quarantine insert after evaluation, and a later retained event has a fitting patch
- **THEN** the first event's candidate effects and matcher failures are absent, and the later event keeps its patch without being charged for the loser

#### Scenario: A rejected large patch leaves room for a smaller one
- **WHEN** a staged patch for a retained event does not fit the remaining fanout budget and a later patch fits without it
- **THEN** the first patch is skipped with `batch_bound`, the later patch applies, and the stored event and its output copies use the same final payload
