# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | yes | Webhook and Icinga2 admission, pipeline effects, output notices, maintenance and readiness share the byte account. |
| T2 State | yes | The database stores retained bytes, completion allowances and sample generations. |
| T3 Concurrency | yes | Writers, replays, sample refresh and partition maintenance can overlap across replicas. |
| T4 Boundaries | yes | The accounting schema needs a stopped-writer upgrade. The storage setting gains a strict payload interpretation. |
| T5 Volume | yes | Drained histories can grow until retention even as pending depth stays low. |
| T6 Risk | yes | Refusing too late overruns the envelope; freeing a reservation early can strand accepted work. |

TIER: FULL

## Context

- Webhook admission and Icinga2 stream and sync admission call `correlia_reserve_raw` after their transport and lease fences. They preserve the shared sample on a pressure refusal and do not keep a new receipt (`correlia_server/lib/src/ingest/admission.dart:175-229`, `correlia_server/lib/src/ingest/icinga2/stream/admission.dart:190-247`). The SQL function checks pending count, age and blocking outputs. The database sample can be up to a second old and carries no growth debit (`correlia_server/schema/0018_pipeline_partitions.sql:721-785`).
- The three payload columns are `bytea` (`correlia_server/schema/0001_ingest.sql:1-41`). The pipeline inserts actual CloudEvent bytes. It can replace a staged quarantine event's payload during enrichment. Its per-row cap includes the event, baseline deliveries and the additional matcher budget (`correlia_server/lib/src/pipeline/pipeline.dart:39-42,977-993,1041-1074,1090-1138`). The producer's 8 MiB sizing estimate is not this final cap (`correlia_server/lib/src/ingest/icinga2/stream/batcher.dart:9-10,38-48`).
- A Correlia overflow notice can insert an event and output intents without raw admission (`correlia_server/lib/src/output/overflow_notices.dart:101-150`). The older partition function drops a child after checking its eligibility and does not fire row-delete triggers (`correlia_server/schema/0018_pipeline_partitions.sql:1197-1243`).
- Pending age, sample freshness, terminal outbox time, failure time and protected status also use SQL wall time (`correlia_server/schema/0018_pipeline_partitions.sql:728-732,758-760,980-1007`, `correlia_server/lib/src/pipeline/pipeline.dart:1356-1365`, `correlia_server/lib/src/pipeline/queue_operations.dart:762-774`). The current offline step gets a separate client timeout and writes its version in the same transaction (`correlia_server/lib/src/schema/schema_steps.dart:169-196`).
- The current clock paths include the reader's injected receipt clock, the pull receipt's direct SQL time, the pipeline clock, the relay's SQL lease and completion clocks and the maintenance SQL cutoffs (`correlia_server/lib/src/ingest/icinga2/stream/stream_reader.dart:40-76`, `correlia_server/lib/src/ingest/icinga2/stream/admission.dart:208-214`, `correlia_server/lib/src/pipeline/pipeline.dart:324-360`, `correlia_server/lib/src/output/output_relay.dart:523-538,629-635`, `correlia_server/lib/src/pipeline/maintenance.dart:224-264`). Those paths need to agree in the acceptance fixture.
- Branch gate: Orca created the dedicated change branch directly at refreshed `origin/main`, `dcb3905489e8afa2ef85d78f386853d67032cef2`. The manual check verified a clean branch, the same repo-local OpenSpec root and no branch or archive with this name before scaffolding. Pinned Specwright 0.39.1 reported interface 3.

## Decisions

### D1: Seed the account with all writers stopped

- Choice: Count retained raw, event and outbox bytes in place. Seed an allowance for each pending raw row before writers restart. Keep original IDs, states, receipts, timestamps and expiry. A populated installation above its configured watermark pauses new work but continues processing and retention.
- Rejected: Concurrent backfill with dual writers and an accounting cutover fence. It extends the unprotected period and creates an extra transition that can miss writes.
- Reversal cost: high.
- Important: yes, maintenance window and stored-data upgrade.
- Chosen by: user. The owner selected option A in decision 2 and amended the failed-row part in decision 3.

### D2: Release unused capacity on failure and reserve it again on raw replay

- Choice: A terminal processing failure releases the downstream allowance but keeps the raw body and all replay and retention evidence. An operator must reserve completion capacity before requeueing raw work. Report a storage refusal without changing that occurrence, expiry or audit. Delivery replay uses its existing bytes and is unchanged.
- Rejected: Keep an allowance for every replayable failure until expiry. At the current 16 MiB per row, 1,000 failures can hold 15.6 GiB for the dead-letter window, blocking other sources.
- Reversal cost: medium.
- Important: yes, changes when operators can replay raw work.
- Chosen by: user. The owner selected option A in decision 3.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Storage contract | Shared transactional payload ceiling and projected sample | Physical quota | high | yes | user |
| S2 | Acceptance scope | Draining stream across two retention boundaries | Separate pressure and retention tests only | medium | yes | user |
| D1 | Existing data | Stopped-writer in-place seed | Online dual accounting | high | yes | user |
| D2 | Failed raw | Release unused allowance; reserve again on replay | Hold through failure retention | medium | yes | user |

## Assumptions

- A1. Prove that the existing `pipelineFanoutLimit` bounds the final sum of one raw row's event bytes and output copies at the configured maximum, including matcher route additions and a changed quarantine payload. Baseline fan-out, staged enrichment, route and diagnostic deltas are charged in `correlia_server/lib/src/pipeline/pipeline.dart:1049-1074,1090-1138` and `correlia_server/lib/src/pipeline/matcher_evaluation.dart:506-511,643-656,683-693`; the complete cross-path maximum has not been exercised for accounting. D1, D2 and admission depend on this proof. The batcher's estimate is not the bound.

## Carried constraints

- C1. Count all stored copies until physical removal, and keep completion capacity with accepted work. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Retained payload budget covers accepted work
- C2. Keep the physical projection distinct from the strict logical ceiling. Kind: deliberate gap. Destination: spec: specs/source-ingress/spec.md → Requirement: Shared inbox and storage pressure
- C3. Upgrade seeds the account in place with writers stopped. Kind: invariant. Destination: ADR 0037
- C4. Replay reserves completion capacity without duplicating the body charge or altering a refused failure. Kind: invariant. Destination: spec: specs/dead-letter-operations/spec.md → Requirement: Bounded replay selection and audit
- C5. The final per-raw allowance must cover every stored downstream payload, including quarantine enrichment and matcher-added routes. Kind: invariant. Destination: doc comment: correlia_server/lib/src/pipeline/pipeline.dart pipelineFanoutLimit
- C6. The two-boundary regression uses one clock for every exercised Dart and SQL time path, event barriers, a single real hang guard and fixture or shipped inputs. Kind: invariant. Destination: doc comment: correlia_server/test/db/icinga2_stream_storage_budget_test.dart main

## Diagrams (FULL)

T1. Writers and readers of the shared account.

```mermaid
flowchart LR
  Ingress[Webhook and Icinga2] --> Account[PostgreSQL storage account]
  Pipeline[Pipeline and overflow notices] --> Account
  Retention[Retention and partition drops] --> Account
  Account --> Status[Protected status and readiness]
```

T2. An allowance follows its raw row.

```mermaid
stateDiagram-v2
  [*] --> Reserved: admission commits
  Reserved --> Failed: release allowance and keep body
  Failed --> Reserved: explicit replay reserves again
  Reserved --> Released: commit downstream bytes
  Failed --> Released: expiry changes no byte charge
  Released --> [*]: retention removes stored bytes
```

T3. Concurrent writers at the remaining budget.

```mermaid
sequenceDiagram
  participant A as Webhook transaction
  participant S as Shared account
  participant B as Pull transaction
  A->>S: Compare and debit
  B->>S: Wait for final account lock
  A->>S: Commit bytes and receipt
  S-->>B: Recheck committed usage and policy
  B->>B: Roll back candidate on refusal
```

T4. Offline upgrade.

```mermaid
flowchart LR
  Stop[Stop API and worker writers] --> Seed[Count retained rows and allowances]
  Seed --> Commit[Commit account and schema version]
  Commit --> Start[Restart all roles]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Retained byte totals by child plus aggregate | SQL accounting for committed payload inserts, replacements and deletes; partition removal uses the same accounting | While a child holds payloads | Seed offline; exact reconciliation query for verification or stopped-writer repair | Aggregate plus child-keyed totals in PostgreSQL; payload rows are the source for repair |
| Completion allowance | Raw accounting, keyed by complete raw identity | While a raw row is pending, including automatic retries | Rollback leaves allowance unchanged; seed pre-existing pending work | PostgreSQL raw row state and allowance, plus aggregate reserved bytes |
| Sample, generation and cumulative materialization counter | Shared SQL sample/accounting functions | Counter persists; sample baseline moves per generation | Publish a fresh measurement with the baseline captured before it; keep all later debits | PostgreSQL singleton record |
| Pressure | Shared storage calculation on the current budget and account | Current read or admission decision | Recompute after locking the account for admission; do not cache in the reader | Versioned policy and shared PostgreSQL account |
| Unsettled deltas | SQL payload/accounting triggers and explicit settlement | One transaction | Savepoint rollback undoes staged deltas; a deferred commit guard rejects an unsettled write | Transaction-ID and touched-row keys in the SQL accounting schema; no unsettled rows persist after commit |

## Failure & Visibility (FULL)

| Component | If it fails | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Admission | Refusal or abort leaves no new receipt, raw bytes or allowance | Retry through the existing transport or leased pull path | Committed retries use the receipt without a second charge | Sender or pull supervisor; protected status identifies storage pressure |
| Pipeline and relay | A failed transaction leaves no partial byte conversion; a retained copy is charged even if its delivery is acknowledged | Existing retry, lease recovery and explicit replay rules | Same transaction and state fences as before | Existing failure ledger and delivery reporting |
| Overflow notice | If it cannot fit, no event or output copy is written | Existing episode remains in ledger and status | A committed handling decision is not sent again | Operator status and ledger |
| Maintenance | A failed sweep, drop or expiry leaves charges and protected work unchanged | Existing bounded jobs retry the failed work | Release only committed deletions or expiry transitions | Existing sanitized maintenance failure status |
| Upgrade | If seed fails, schema and version roll back together | Diagnose and repeat offline with all writers stopped | One versioned SQL transaction | Operator gets the migration failure |

## Resource Bounds (FULL)

- Define `T = floor(disk_budget_bytes × disk_watermark_percent / 100)`. No configured disk budget means no new storage refusal. Keep accounting while the limit is disabled so publication can enable it without scanning payloads or omitting already accepted work.
- Exact logical charge is `stored + reserved`. Stored counts `octet_length` of each raw body, event payload and outbox payload, including terminal copies. Each pending raw row charges one `pipelineFanoutLimit` completion allowance, currently 16 MiB, in addition to its body. A first admission or replay must reserve against the full candidate. A no-change sync releases the body and allowance in the processing transaction. Failure releases the allowance alone.
- Each pending row requires 16 MiB plus its body at admission. For equal-sized new rows, headroom divided by that per-row charge bounds the number that can be admitted together. Use the smaller of the remaining logical and projected headroom. A 10 GiB budget at 85% fits at most about 540 pending rows even before existing payloads and physical usage are counted.
- Physical projection is `sampled_database_bytes + (materialized_total - sample_baseline) + reserved + candidate_charge`. `materialized_total` increases by committed new payload bytes and final positive payload replacements; do not subtract deletes or delivery acknowledgements. Converting a reservation to actual writes changes both parts in one commit. A refresh advances the sample baseline, never the outstanding allowance. Use overflow-safe arithmetic near config limits. Treat this as forecasting, not a byte-accurate physical guarantee.
- Collect candidate deltas from affected rows, not a retained-table scan. The final update touches one aggregate and at most the children changed by the bounded transaction. Partition drop uses its child total and preserves existing eligibility checks. Only the offline seed scans retained payload metadata; it scales with the retained inventory at 10x and 100x and takes a longer maintenance window. Give the seed the existing configurable offline cutover client deadline, separate from the schema lock timeout and from other steps. Document that the existing offline cutover setting applies to both stopped-writer steps, including its default.
- The strict ceiling limits payload bytes at 10x and 100x input without growing an admission buffer. Existing bounded request, stream and maintenance batches still apply. Use existing DB transaction limits and prove the final lock order under contention; measure the single account row in M10 load qualification, not as a CI timing assertion.

## Flow & State Gaps (FULL)

- Stage deltas in SQL keyed by the transaction ID. Payload table triggers capture each touched row's original and final byte lengths and child identity. Raw state transitions also capture its allowance delta. Maintain one transaction marker with a deferred commit check: explicit settlement removes the marker and the deltas; an old writer or SQL path that fails to settle cannot commit a metered write. Multiple updates of one staged event collapse to its final stored bytes. Shed no charge on child truncation, drop or rollback unless the same transaction records its removal. Controlled parent truncation settles the reset in SQL. Install the guard with the seed; do not support mixed old/new writers.
- Take existing relation, policy, output capacity, work row and accounting-delta locks before the shared account. When staging has finished, settle under the shared account lock and touch child totals in deterministic order. Take no work or schema lock afterward. Refresh holds neither the account nor work locks while measuring the database; it never obtains a work lock after publishing. Test the final order using barriers for admission, replay, pipeline write, notice, publication, sweep and partition drop.
- Capture a sampling ticket with the current generation and cumulative materialization count before measuring. A nonblocking transaction advisory lock limits concurrent sampling; other writers use the previous projection, or refuse if no first sample exists yet. Measure without the account lock. At settlement, publish only if the parent's generation still matches the ticket, using the captured count as the baseline. This retains debits for all intervening commits even if the sample also saw their allocated pages. A stale but existing sample never resets the debit on contention.
- Check known receipts first and keep the cheap count/age/output precheck. Stage a bounded admission candidate under a savepoint. Capture the sample before candidate payload writes on the same connection. The final compare excludes the writer's uncommitted deltas from existing totals and adds its candidate once. On refusal roll back the savepoint, then publish any refreshed sample using the same ticket and generation check without admitting work. A standalone readiness/status refresh uses the same sampling function. If a candidate refusal has no fresh ticket, it needs no second transaction or retry. A physical measurement can include PostgreSQL allocations from concurrent attempts; that can make the projection conservative, not relax the logical limit.
- A new positive charge can commit at exactly the watermark but not above it. Candidate-free readiness and status report pressure at or above the watermark on either check. Keep liveness unchanged. A candidate-specific refusal has its own signal even when a smaller candidate could fit: carry a storage-specific admission result to the holder's paused stream status (`correlia_server/lib/src/ingest/icinga2/stream/stream_holder.dart:136-138`). Keep the existing `backpressure` end class and gap recording for a sustained pause.
- Pipeline settlement converts the allowance into final committed payloads. Validate that the final positive downstream charge does not exceed the allowance. Roll back inconsistent effects and report the invariant failure instead of silently exceeding capacity. Existing accepted rows do not need new shared headroom. Failure replaces the allowance with zero. Raw replay stages a new allowance, checks both the logical ceiling and the physical projection, and charges no new body bytes. The existing captured page and savepoints still protect replay and audit. If a bounded replay page cannot fit the shared storage envelope, roll back its proposed raw requeues and report storage refusal for them. The operator can retry a named occurrence. Queue age alone still does not block raw replay, and delivery replay changes no shared bytes.
- Deletion decrements child and global counters together. Drop under the existing relation and policy fence, remove that child's count once, and roll it back if the drop fails. Include default and historical children, supported parent truncation, and direct-child bypass protection in the accounting audit. A drop must not forget a concurrent delete. For notices, apply existing destination and capacity checks first, then account for the notice event and selected outbox copies together. If the shared envelope cannot fit it, retain the episode in ledger and status and store no notice payload.
- Test `db` tier against an isolated embedded PostgreSQL database with the real supervisor, reader, admission, processor, relay and maintenance code, a scripted loopback stream and output acknowledgements. Use one manual UTC clock and derive monotonic ticks and scheduled triggers from it. Route exercised SQL time calls through a schema time function that returns database wall time in production. In the isolated test database replace that one function with a read of the fixture's manual clock. Advance the Dart and SQL views at barriers, before letting either observe the next instant. Restore the disposable database through normal fixture teardown; do not use pooled-session settings or host-wide clock patches. The inventory includes `stream/lease.dart`, `stream/status.dart`, `output_relay.dart`, `queue_operations.dart`, `maintenance.dart`, `overflow_notices.dart` and the functions/triggers they call. Also cover `stream/supervisor.dart` (stopwatch at line 169 and revision timer at line 181), `stream/stream_holder.dart` (request timestamp at line 273 and sync interval at lines 424 and 447), and `stream/sync_progress.dart`. Derive every exercised wall-time, monotonic and scheduling seam from the manual clock. Serve the per-connection objects query from fixture objects and settle its sync before each measured phase.
- Before each day-scale advance, settle and acknowledge all earlier work. Stop the supervisor normally and await lease release (`correlia_server/lib/src/ingest/icinga2/stream/stream_holder.dart:191`). Advance the clock, restart the supervisor, and wait for the new leased connection and its initial sync to settle. Derive scripted Icinga timestamps from the manual clock. Send the over-budget candidate just before the second measured boundary. With a lease live, advance at most 10 seconds per step and wait for any scheduled renewal commit. Keep the candidate's total blocked time under the 30-second product deadline, run expiry and bounded deletion, then observe the same candidate accepted. Count acceptance only after commit. Prove partition-drop release separately.
- Use a fixture-controlled database size measurement in the isolated acceptance database to keep the physical projection below the logical limit. Dedicated SQL tests cover nonzero samples, concurrent debits and refresh races. Keep real database-size coverage in `correlia_server/test/e2e/ingress_pressure_e2e_test.dart:352-415`: the budget at line 361 must leave enough above the post-drop sample for at least one candidate's `pipelineFanoutLimit` and body in the recovery assertions at lines 400-410. Wait on commit, pause and ack events with one generous outer hang guard. Use self-contained fixtures or shipped inputs only.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Exact per-child totals plus shared reservation | yes | A drop bypasses row deletion and independent replica prechecks can both otherwise admit the last bytes | None under the current partition and replica contract |
| Sample-generation debit | yes | A recent shared sample by itself forgets committed writes during its cache interval | A physical quota with different, approved failure semantics |
| Transaction-local deltas and commit guard | yes | A trigger that takes the global account on the first write can deadlock with an output writer; application-only accounting can miss a SQL path | An equivalent database-enforced finalization mechanism with the same lock order and bounded writes |
| Auto-tuning or per-replica estimated quota | no | It cannot preserve a shared guarantee and introduces a second budget | None for #75 |
| Pre-normalize every raw write for a smaller reserve | no | Pinning and enrichment happen later; exact reservation would move work into admission | M10 load evidence that the existing legal cap wastes material headroom |
| Reclaim early to admit | no | Violates existing retention and accepted-work protections | Out of scope without an owner-approved contract change |

## Risks / Trade-offs

- Fixed pending allowances can pause intake even when an input would turn out small. Retire unused allowance on success or failure, show reserved bytes, and keep the separate per-source cap. Replay can wait for headroom without changing retained failure evidence.
- After row deletion the payload ceiling can recover before PostgreSQL returns pages. The sample gate may still require routine disk maintenance or a larger budget. Explain both checks in the operator guide; do not promise vacuum or a physical bound.
- A stopped-writer scan takes time proportional to retained data. Plan the window and keep the seed atomic; do not copy retained payloads or reset retention clocks.

## ADRs

- In force: ADR 0016 (budgets and retention), ADR 0030 (leased pull admission), ADR 0035 (shared pressure, output capacity and cutover), and ADR 0036 (query staging and processing pin).
- During apply: ADR 0037 records strict payload accounting, the projected sample, the offline seed and raw replay capacity as refinements of ADRs 0016 and 0035. Update the architecture index in the same task.
