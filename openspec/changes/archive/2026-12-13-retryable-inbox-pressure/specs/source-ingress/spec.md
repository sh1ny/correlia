## MODIFIED Requirements

### Requirement: Per source request rate

Each webhook-mode source SHALL have a request-rate budget (`rate_limit.per_second` 1 to 1000, default 20; `rate_limit.burst` 1 to 10000, default 40) enforced per process after successful authentication. An over-budget request SHALL receive `503` for an Alertmanager source or `429` for any other source, with whole-second `Retry-After`. It SHALL count as rejected for the source and leave no raw row or transport receipt.

#### Scenario: Burst within budget
- **WHEN** an authenticated source sends its burst size of requests at once
- **THEN** every request is admitted normally

#### Scenario: Budget exceeded
- **WHEN** authenticated bearer or HMAC requests for an Alertmanager source exhaust its remaining budget
- **THEN** the over-budget request receives `503` with `Retry-After` of at least 1, creates no raw row or transport receipt, and increases the source's rejection count
- **AND** when enough budget is available again, a retry of the refused delivery can commit normally

#### Scenario: Non-Alertmanager budget exceeded
- **WHEN** an authenticated webhook request for a non-Alertmanager source exceeds that source's budget
- **THEN** the request receives `429` with `Retry-After` of at least 1, creates no raw row or transport receipt, and increases the source's rejection count

#### Scenario: Unauthenticated traffic spends no budget
- **WHEN** a stranger sends many requests with invalid credentials to a source, then the source sends a valid request
- **THEN** the stranger's requests receive 401 and the valid request is admitted

#### Scenario: Stream source has no request budget
- **WHEN** an `icinga2` source with `mode: event_streams` is published
- **THEN** it has no request-rate budget, and its ingest is bounded by `max_pending_rows` instead

### Requirement: Shared inbox and storage pressure

Webhook and pull admission SHALL enforce shared inbox age and count limits (default 30 seconds and 50,000 rows). Admission SHALL apply the watermark to retained plus reserved bytes (default 85% of the database budget) and check sampled database size against projected writes. Webhooks SHALL return 503 for inbox, disk or blocking-output pressure, with whole-second `Retry-After`. Pull admission SHALL pause. Refusals SHALL NOT commit raw rows or dedup reservations.

#### Scenario: DUR-9 inbox limits and recovery
- **WHEN** workers stop and the inbox hits the age or count limit, then workers return and reduce it below that limit
- **THEN** new webhooks receive 503 with `Retry-After` while at capacity and 202 after recovery, pull admission pauses and resumes, and every earlier accepted row remains processable

#### Scenario: Inbox and storage refusals stay distinguishable
- **WHEN** shared inbox pressure and storage pressure each refuse a new webhook in separate requests
- **THEN** both receive `503` with `Retry-After`, protected queue status distinguishes current `inbox` from `storage` pressure, and ingress logs identify each refusal and report its per-source, process-local reason count

#### Scenario: An Alertmanager rate refusal is distinguishable
- **WHEN** an Alertmanager request gets `503` because its source budget is exhausted
- **THEN** its ingress log identifies `rate_limit`, and neither the inbox nor the storage refusal counter increases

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

## ADDED Requirements

### Requirement: Alertmanager retry during transient ingress pressure

Correlia SHALL permit a retry of an Alertmanager notification it refused for shared inbox pressure or source-rate pressure to commit under the ordinary admission and deduplication rules once capacity is available.

#### Scenario: Pressure clears during an Alertmanager flush
- **WHEN** a real Alertmanager's firing notification is refused for inbox pressure or its source budget, and it retries within the same flush after capacity returns
- **THEN** the retry receives `202`, Correlia stores one firing observation, and a matching incident-opening rule creates one incident for it

#### Scenario: Pressure outlasts an Alertmanager flush
- **WHEN** the same refusal persists until Alertmanager's notification deadline
- **THEN** Correlia stores no work or receipt for that notification and logs the reason for each refused attempt
