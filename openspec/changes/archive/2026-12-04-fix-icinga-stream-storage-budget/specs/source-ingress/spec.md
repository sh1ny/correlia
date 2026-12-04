## MODIFIED Requirements

### Requirement: Shared inbox and storage pressure

New webhook and pull writes SHALL honor shared inbox age and count bounds, default 30 seconds and 50,000 rows. The storage watermark, default 85% of the configured database budget, SHALL bound retained and reserved bytes. Admission SHALL check sampled database size against projected writes. Webhooks SHALL return 429 for inbox pressure and 503 for disk or blocking-output pressure, with whole-second `Retry-After`. Pull admission SHALL pause. A refusal SHALL NOT commit raw rows or dedup reservations.

#### Scenario: DUR-9 inbox limits and recovery
- **WHEN** workers stop and the inbox hits the age or count limit, then workers return and reduce it below that limit
- **THEN** new webhooks receive 429 with `Retry-After` while at capacity and 202 after recovery, pull admission pauses and resumes, and every earlier accepted row remains processable

#### Scenario: Concurrent admission at the last slot
- **WHEN** authenticated requests on separate API instances and a pull batch compete for the final available inbox row
- **THEN** transactions can commit only work that fits, and the rejected requests or batches leave no dedup reservations

#### Scenario: Pending work ages while admission waits for capacity
- **WHEN** the oldest pending row crosses the age limit while a new reservation waits for the counter lock
- **THEN** admission uses the time after acquiring that lock and refuses new work even if the count has room

#### Scenario: Sync admission contends with sync completion
- **WHEN** a pull transaction admits work for a sync run while another worker completes or fails an earlier row of the same sync run
- **THEN** both resolve without relying on a lock timeout, the run accounts for each row once, and pending capacity reflects only committed rows

#### Scenario: Database pressure degrades readiness
- **WHEN** a configured database crosses the disk watermark and later falls below it
- **THEN** new webhooks receive 503 with `Retry-After` and API readiness reports 503 while pressure holds, liveness stays healthy, and admission and readiness recover after the sampled condition clears if no other storage pressure holds

#### Scenario: Payload ceiling degrades readiness
- **WHEN** retained and reserved bytes reach the watermark and later fall below it, while the projected physical sample stays below the watermark
- **THEN** API readiness returns 503 while the ceiling is full and recovers when the pressure clears, while liveness stays healthy
- **AND** if only a particular candidate is too large for the available headroom, admission can refuse that candidate without making readiness depend on its size

#### Scenario: Refused work keeps a refreshed disk sample
- **WHEN** new webhook or pull work finds a stale sample and measures a database over its configured watermark
- **THEN** the new measurement is available to other replicas and the refusal commits neither raw work nor a receipt

#### Scenario: Remaining storage fits only one reservation
- **GIVEN** separate webhook and pull transactions contend for a shared budget that can fit either reservation but not both
- **WHEN** they attempt admission against the same sample
- **THEN** at most one commits new work and the other reports storage pressure without reserving a receipt or leaving a charge

#### Scenario: Recent sample has no room for projected writes
- **GIVEN** the retained-payload ceiling has room and sampled database size is still below the watermark
- **WHEN** outstanding and newly requested writes, including payloads added since that sample, would take the projection past the watermark
- **THEN** admission reports storage pressure and commits no new work; a fresh sample does not forget reservations for writes still outstanding

#### Scenario: Storage pressure from the next batch
- **WHEN** admitting an Icinga 2 batch would exceed the storage envelope even though current usage and lag are below their respective limits
- **THEN** pull admission pauses with an observable storage-pressure reason; after enough room is available, a retry of the uncommitted batch can be admitted
