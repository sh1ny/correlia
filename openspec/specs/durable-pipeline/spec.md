# durable-pipeline Specification

## Purpose

Keep accepted raw work and its processing evidence durable across concurrent workers, failures and restarts, and atomically publish canonical events to independent output queues.

## Requirements

### Requirement: Schema readiness on fresh and upgraded databases

Every process role SHALL apply Correlia-owned forward-only schema steps after Serverpod migrations and before ingest or background work becomes ready. Steps SHALL execute once under a database lock and record their version atomically. Fresh and upgraded databases SHALL expose the same application schema. Schema failure SHALL prevent application work without changing unrelated databases.

#### Scenario: Fresh and populated schema paths
- **WHEN** an empty embedded database and a populated database at the preceding schema version start, including two concurrent starters
- **THEN** both reach the same latest schema, each step is recorded once and the populated database retains its existing rows

#### Scenario: Failed schema step
- **WHEN** an injected step fails before its version record commits
- **THEN** that step's changes roll back, ingest and background processing do not become ready and a sanitized startup error names the step

### Requirement: Durable first claim configuration pin

A raw row SHALL durably pin the active immutable configuration version before its first processing attempt. Crashes and automatic retries SHALL reuse that version. Concurrent workers SHALL claim eligible rows without processing-order guarantees and never commit the same raw row's effects twice. Configuration changes SHALL affect unpinned rows, not rewrite old pins.

#### Scenario: Pin survives crash and activation
- **WHEN** a row is pinned to version A, its worker dies before processing commits and version B activates
- **THEN** another worker processes it using A and persists A in its events and failure/delivery provenance

#### Scenario: Concurrent claiming
- **WHEN** two independent workers claim the same pending set
- **THEN** each successfully processed row has one committed effect set, unrelated rows can progress and no ordering by fingerprint or arrival is promised

### Requirement: Atomic raw processing outcome

Processing SHALL atomically commit observation keys, events, alert changes, incident state and membership, activity, threshold work, output intents and raw done, or, for an Icinga2 sync row that stored no event, the row's deletion with its sync counts. Validation/batch-bound errors SHALL commit only failed raw and sanitized evidence. Other errors follow "Processing errors retry within a budget". Counters SHALL reflect committed outcomes.

#### Scenario: DUR-1 outbox failure rolls back event work
- **WHEN** inserting an output intent hits a transient database failure after event insertion and the alert state change, repeatedly beyond five transient retries
- **THEN** no event, observation key, alert state change, activity entry, output intent or done outcome commits, the internal-error budget remains unchanged with the pin intact, and a later successful retry commits one effect set, including exactly one alert state change and its activity entry

#### Scenario: Invalid member after valid member
- **WHEN** one alert in a multi-alert delivery is invalid after an earlier alert normalized successfully
- **THEN** the raw row is failed with raw id, pinned version, error class and field path, and no member's event, observation key, alert state change, activity entry or output intent commits

#### Scenario: Processing budget exhaustion
- **WHEN** a pinned row hits a non-transient internal error on every attempt
- **THEN** after five consumed attempts it is failed with processing_exhausted, its pin and raw bytes remain and no partial effects exist

#### Scenario: Sync row that stored nothing
- **WHEN** an Icinga2 sync row whose items all confirm is processed, and the transaction fails before commit
- **THEN** the row is still pending with its body, its sync counts are unchanged, and a later successful attempt deletes it and adds its counts once

#### Scenario: Old worker survives cutover
- **WHEN** a processor from before the correlation upgrade tries to finish, delete or fail a pending row after the upgrade
- **THEN** the database rejects its transaction, including any alert or evidence writes, and a current worker can still process the row once

#### Scenario: Incident delivery fails after state changes
- **WHEN** a database failure interrupts incident outbox insertion after an earlier alert intent and a crossing
- **THEN** the reservation, event, alert, membership, ledger, crossing work, all intents and success counts roll back together and retry commits them once

#### Scenario: Lease expires before correlation commit
- **WHEN** an expired query worker resumes after a new owner commits a different enrichment result
- **THEN** the earlier result cannot change groups, crossing work, deliveries, retry counts or the raw outcome

### Requirement: Durable observation deduplication and quarantine

Processing SHALL enforce durable event-id uniqueness with original ordering evidence before effects. Duplicates SHALL emit no events/outputs and advance only eligible alerts' `last_observed_at`, never late/future alerts. Beyond-limit source times SHALL be stored as future_dated without keys/outputs/state; late observations SHALL be stored as late without outputs/state, except Icinga2 items. Classification SHALL use accepted lateness/skew/future policy, never clamped identity evidence.

#### Scenario: ORD-5b rebatching and expired transport window
- **WHEN** equal observations arrive in different bodies concurrently or after transport dedup expiry
- **THEN** only one ordinary event/output effect set commits per observation id and duplicate_observation counts increase without rewriting first-seen/source-time evidence

#### Scenario: ORD-5c retry of firing after a recovery
- **WHEN** a firing observation is applied, a recovery with the same source time and a later observed time resolves the alert, and the firing observation is delivered again after the transport dedup window expired
- **THEN** the retry is a duplicate_observation, the alert stays resolved with its version unchanged, and only `last_observed_at` advances to the retry's observed time

#### Scenario: ORD-5d retry after the observation key expired
- **WHEN** a firing observation with source time 1 hour in the future is applied, a recovery resolves the alert, and the firing observation is delivered again after its observation key expired
- **THEN** the retry is classified late, the alert stays resolved, and neither its version nor its `last_observed_at` changes

#### Scenario: ORD-5f generic retry without a native id
- **WHEN** an Alertmanager observation, which has no native observation id and is identified by its reported times, fires with source time 1 hour ahead, a recovery resolves the alert, and the firing observation is delivered again after the transport dedup window
- **THEN** the retry has the same event id, is a duplicate_observation that advances only `last_observed_at`, and the alert stays resolved

#### Scenario: Duplicate of a late observation
- **WHEN** a late observation is delivered again within its observation key's retention
- **THEN** it is a duplicate_observation and no alert's `last_observed_at`, status or version changes

#### Scenario: Future quarantine does not poison dedup
- **WHEN** source time is three days ahead of observed time, then the same observation is redelivered once it falls within the future limit
- **THEN** the first delivery is visible as future_dated with no key/output/state, and the later eligible delivery can create its first observation key, its alert state effect and ordinary output intents

#### Scenario: Late observation evidence
- **WHEN** effective source time is older than the lateness horizon, for an observation other than an Icinga2 stream or sync item
- **THEN** processing retains late evidence and creates no output intent and no alert state; it is not counted as a current observation

### Requirement: Late and future-dated stream items are counted, not stored

An item of an Icinga2 stream or sync row that is late or future-dated SHALL be counted on its row's outcome and
SHALL NOT be stored: it creates no event, observation key or output intent.

#### Scenario: Late or future stream item
- **WHEN** a sync row holds one reconcile observation older than the lateness horizon and a stream row holds one item beyond the future limit
- **THEN** the rows' outcomes count one `late` and one `future_dated`, and no event, observation key or output intent is stored for either

### Requirement: Role scoped bounded lifecycle

Only api/all SHALL mount ingest routes; only worker/all SHALL process inbox and outbox work. Startup SHALL gate requests on schema/config readiness. Shutdown SHALL stop acquiring work, finish or roll back bounded database operations and stop output calls before closing sessions/database pools. A killed worker SHALL leave accepted work recoverable by a replacement process.

#### Scenario: Split roles and restart
- **WHEN** api accepts deliveries while worker is stopped, then worker starts or restarts after being killed during processing
- **THEN** raw work survives and reaches canonical event/output outcomes without api running a pipeline loop or worker exposing an ingest route

#### Scenario: Shutdown during processing
- **WHEN** shutdown begins while a pipeline transaction or output request is in flight
- **THEN** acquisition stops, the bounded operation completes or cancels without a partial commit, all owned sessions close and uncompleted work remains retryable

### Requirement: Rows decode by their source's kind

The pipeline SHALL decode a raw row with the decoder of its pinned source's kind and, for an `icinga2` source in
mode `event_streams`, of the row's stored format. A `generic` row SHALL use its pinned snapshot's mapping on every
automatic retry. Only explicit operator replay of a failed row can change its pin.
A kind or format with no decoder SHALL fail the row with a bounded error, never fall back to another decoder.

#### Scenario: Two kinds in one batch
- **WHEN** pending rows from an `alertmanager` source and an `icinga2` source are processed
- **THEN** each row is decoded by its own kind's decoder and commits its events

#### Scenario: Existing rows after the upgrade
- **WHEN** a database with pending Alertmanager raw rows from before this change is upgraded and the worker starts
- **THEN** those rows are decoded as Alertmanager and processed as before

#### Scenario: Row pinned to a format version 1 snapshot
- **WHEN** a pending row is pinned to a historical format version 1 snapshot whose source has no `kind`
- **THEN** it is decoded as Alertmanager, and the pin is unchanged

#### Scenario: Schema step 4 under lock contention
- **WHEN** a historical fixture at schema step 3 starts against a lock on `events` held by another transaction
- **THEN** step 4 fails within its lock timeout, no step-4 version is recorded, the process exits non-zero with failure class `lock_timeout`, and after the lock is released the next start applies the step

#### Scenario: Schema runner waits behind another starter
- **WHEN** another session holds the schema advisory lock while the schema runner starts against a historical fixture at step 3
- **THEN** the start fails within the lock timeout with failure class `lock_timeout` and no step recorded; after the lock is released, the next start applies the schema steps

#### Scenario: Missing kind in a version 2 snapshot
- **WHEN** a pending row is pinned to a version 2 snapshot whose source has no `kind`
- **THEN** the row fails with `unsupported_kind` and no decoder runs

#### Scenario: Offline upgrade with pending work
- **WHEN** a historical fixture at step 3 has pending Alertmanager rows and starts the worker with the schema step 4 upgrade available
- **THEN** schema step 4 is applied and the pending rows are processed by the upgraded workers

#### Scenario: Body of another kind
- **WHEN** an Alertmanager webhook body is pinned to an `icinga2` source
- **THEN** the row fails with an Icinga2 decoding error and no event commits

#### Scenario: Stream row of a stream source
- **WHEN** a row with format `correlia.icinga2.stream.v1` is pinned to an `icinga2` source in mode `event_streams`
- **THEN** it is decoded by the stream decoder, never the webhook decoder

#### Scenario: Unknown stream format
- **WHEN** a row of a stream source carries a format this build does not know
- **THEN** the row fails with `unsupported_format` and no decoder runs

#### Scenario: Generic mapping changes before the first claim
- **WHEN** a `generic` row is admitted while mapping revision A is active and revision B activates before the row is first claimed
- **THEN** the row is pinned to the snapshot holding B and decoded with B

#### Scenario: Generic mapping changes after the first claim
- **WHEN** a `generic` row is pinned to the snapshot holding mapping revision A, its first attempt fails transiently, and revision B activates before the retry
- **THEN** the retry decodes with A, and the pin is unchanged

#### Scenario: Generic row pinned to a snapshot without its mapping
- **WHEN** a `generic` row's pinned snapshot holds no mapping of the name its source declares
- **THEN** the row fails with `unsupported_mapping` and no decoder runs

### Requirement: Clamped source time is recorded

When an observation's effective source time is clamped to observed time plus the skew allowance, a stored
event SHALL record the effective time used, the raw outcome SHALL count the clamped observations, and the
event's own `source_time` SHALL stay as reported. The recorded value has microsecond precision and serves
queries; exact ordering SHALL use the canonical evidence. Expiry, windows and reminders SHALL use observed time.

#### Scenario: ORD-4 future source time beyond the skew limit
- **WHEN** an Icinga2 firing observation with source time 3 hours after its observed time (inside the 24 hour future limit) is processed
- **THEN** it is accepted and applied, its stored event records an effective time of observed time plus 5 minutes, the raw outcome counts one clamped observation, and the published event's `source_time` is the reported time

#### Scenario: Events stored before the upgrade
- **WHEN** a database holding an Alertmanager event whose source time was 3 hours after its observed time is upgraded with this change's schema step
- **THEN** the step rewrites no event rows, and that event's effective time read through the step's expression is its observed time plus 5 minutes

#### Scenario: Sub-microsecond evidence
- **WHEN** two observations of one alert have source times t + 800 ns and t + 900 ns, before or after the upgrade
- **THEN** both effective times read through the step's expression are t truncated to the microsecond, and the fence still orders them by their nanosecond times

#### Scenario: Source time within the skew allowance
- **WHEN** an observation's source time is 2 minutes after its observed time
- **THEN** no clamp is recorded and the effective time equals the source time

#### Scenario: Clamped silent reconcile
- **WHEN** an Icinga2 sync object whose source time is clamped confirms its alert silently
- **THEN** no event is stored, the raw outcome counts one clamped observation, and the fence holds the effective time

### Requirement: Processing errors retry within a budget

Serialization, deadlock, lock timeout, shared lock memory pressure, changed lock set, changed selection inputs and connection failures SHALL retry the entire pinned raw row with jittered backoff, without splitting or spending the internal-error budget. Other internal errors SHALL fail after five attempts as processing_exhausted, retaining pin/raw without partial effects.

#### Scenario: Deadlock retried
- **WHEN** a row's processing transaction hits a deadlock twice and then commits
- **THEN** its effects commit once and its internal-error budget is unchanged

#### Scenario: Serialization retries outlast five attempts
- **WHEN** a processing transaction repeatedly fails with serialization conflicts beyond five retries then commits
- **THEN** fenced retry records increment the serialization metric, the original pin and internal budget survive and all siblings commit once

#### Scenario: Shared memory pressure
- **WHEN** two attempts encounter PostgreSQL `53200` and use different injected jitter values
- **THEN** their retry times differ within the bounded backoff window, neither spends an attempt and processing resumes on the same pins after pressure clears

#### Scenario: A successful wait consumes the deadline
- **WHEN** a worker waits at least one second for a contended bucket, obtains it and reaches the row deadline during writes
- **THEN** it rolls back all effects and retries with jitter on the same pin without charging an attempt or extending the transaction

#### Scenario: A brief wait does not excuse excess work
- **WHEN** a row waits less than one second in total for locks on every attempt and each attempt reaches the row deadline during its own work
- **THEN** each attempt is charged and the fifth parks the row as `processing_exhausted`

#### Scenario: Persistent incident work exceeds the processing deadline
- **WHEN** one firing or recovery repeatedly runs out of processing time on membership fanout with less than one second of measured lock waits
- **THEN** the fifth charged failure parks the entire row as `processing_exhausted` with no partial changes and operator replay remains possible

### Requirement: Observation keys are reserved before alert locks

Eligible state observations, including reconcile observations, SHALL reserve keys in event-ID order
before any state locks. The batch SHALL lock groups before alerts and alerts in fingerprint order.
A reconcile reservation SHALL either key a stored event or be deleted in that same transaction,
including when the observation confirms, creates a silent tombstone, or is stale.

#### Scenario: Stream and sync copies of one result at once
- **WHEN** a stream row and a sync row carrying the same result of one service are processed concurrently on independent connections, the sync copy repairing the alert
- **THEN** both commit without a deadlock or lock timeout, exactly one event is stored and routed, and the copy that reserved the key second is a `duplicate_observation`

#### Scenario: Silent reconcile leaves no key
- **WHEN** a sync object confirms its alert
- **THEN** after commit no observation key exists for its event id

#### Scenario: Stale sync item before an eligible stream copy
- **WHEN** a sync copy received at 10:00 with start 10:30 is clamped to 10:05 and is stale against a 10:06 fence, and the stream copy of the same result received at 10:02, clamped to 10:07, is processed next
- **THEN** after the sync row commits no key exists for the result, and the stream copy applies with its event, state change and output intents committed

#### Scenario: Duplicate reaches only the freshness path
- **WHEN** an eligible duplicate of a ready observation arrives while another transaction holds its group lock
- **THEN** it takes no advisory group lock, advances freshness under the alert lock and writes no incident contribution, entry, work item or delivery

### Requirement: Consumer admission into the raw inbox

A pull consumer SHALL insert raw rows only through fenced admission, checking lease generation, configuration
revision and source mode in the insert transaction. Source lookup, identity namespace and routing SHALL use the
first-claim snapshot, as for webhook rows; the same claim, retry and failure rules apply. Stream and sync state
policy SHALL use the admission snapshot in `icinga2_raw_origin`. Use stored format and each item's own receipt time.

#### Scenario: Stream row processed
- **WHEN** a consumer admits a row of 100 valid `StateChange` items
- **THEN** the pipeline pins it at first claim, decodes it as an Icinga2 stream row and commits its effects in one transaction

#### Scenario: Items received at different times
- **WHEN** a row holds two items received 800 ms apart
- **THEN** each observation's observed time is its own item's receipt time

#### Scenario: Stream row under a snapshot without the source
- **WHEN** a stream row is admitted, and a revision removing its source is active at first claim
- **THEN** the row fails with `source_not_configured` and no decoder runs

### Requirement: Reconcile observations are stored only when they change state

The pipeline SHALL store and route an event for a reconcile observation only when it creates a firing alert or
changes an alert. A confirming, stale, late, future-dated or tombstone-creating reconcile observation SHALL
write no event, observation key or output intent, and SHALL be counted on the raw row's outcome.

#### Scenario: Hourly sync of a steady installation
- **WHEN** a sync of 10,000 objects whose alerts already match is processed
- **THEN** no event, observation key or output intent is written, and the sync's counts hold 10,000 confirmations or tombstones

#### Scenario: Sync with one repair
- **WHEN** a sync row holds 99 confirming objects and one that resolves a firing alert
- **THEN** exactly one event is stored and routed to the source's outputs

### Requirement: Raw row outcomes count stream results

The raw outcome of a stream or sync row SHALL count, beside the existing counters, `confirmed`, `repaired`,
`tombstoned` and `soft_info`. Each item SHALL be counted in exactly one counter. `diverged` is a count of the
sync, not of a row, and overlaps the row counters.

#### Scenario: Mixed sync row
- **WHEN** a sync row holds confirming, repairing, tombstoning and stale objects
- **THEN** its outcome JSON holds each count, and the counts sum to the row's item count

#### Scenario: Webhook rows unchanged
- **WHEN** a webhook row is processed
- **THEN** its outcome JSON holds the new counters at zero or omits them, and every existing counter is unchanged

### Requirement: Stale stream observations are stored, not routed

A stale observation from an Icinga2 stream row SHALL be stored with the `stale` outcome and SHALL
never be routed. This keeps outputs from seeing a stale problem the alert did not take. Stale
observations of webhook rows SHALL still be stored and routed.

#### Scenario: Older stream problem after a tombstone
- **WHEN** a sync OK leaves a silent tombstone, and a stream CRITICAL with an older start is then processed
- **THEN** the CRITICAL's event is stored as `stale`, and the committed outbox holds no intent for it

#### Scenario: Stale webhook observation
- **WHEN** a stale observation of an Icinga2 webhook row is processed
- **THEN** it is stored and routed exactly as before this change

### Requirement: Generic decode failures name paths, never values

A failed `generic` row SHALL record a bounded code and no events. Its path is a canonical field, absent, or an
RFC 6901 pointer retaining only tokens the pinned mapping names at that prefix and traversed array indexes,
with other tokens `*`. Cut pointers at a segment boundary within 256 bytes; store `/*` if no segment fits,
or the empty pointer for a root failure. Failure records, logs and metrics SHALL NOT include keys or values
taken from the sender's body.

#### Scenario: Invalid JSON body
- **WHEN** a `generic` row's body is not valid JSON
- **THEN** the row fails with `invalid_json`, the error holds no part of the body, and no event commits

#### Scenario: Canonical failure while decoding
- **WHEN** a generic alert maps but its event fails construction with `event_too_large`
- **THEN** the row fails with `event_too_large` and the stored path is `event`, never a sender pointer

#### Scenario: Budget failure while committing
- **WHEN** a generic row's events and fan-out exceed the per-row budget
- **THEN** the row fails with `batch_bound` and no stored path

#### Scenario: Numeric object key
- **WHEN** a mapping reads `/check/name` and a failing alert carries an object key `0042` under `/check`
- **THEN** the stored path names `/check/*`, because `0042` is an object key, not an array index

#### Scenario: Failure in the second of three alerts
- **WHEN** the second alert of a three-alert delivery has a severity value its table does not list and no default
- **THEN** the whole row fails with an error naming `/items/1` and the severity pointer, without the value, and none of the three events commits

#### Scenario: First segment longer than the path bound
- **WHEN** a mapping reads a field under a 300-byte key and that field has the wrong type
- **THEN** the stored path is `/*`, distinct from the empty pointer stored for a body that is not an object

#### Scenario: Multibyte segment at the path bound
- **WHEN** a failing path's next mapping-named segment holds multibyte or `~1`-escaped characters that would cross 256 bytes
- **THEN** the stored path ends before that segment, and no character or escape is split

### Requirement: The earliest same-ID member of a batch is the candidate

The existing same-ID check SHALL admit, for each event ID in a raw batch, the first item in input order that reaches it. Each stream item SHALL still be classified and counted by its own receipt time before that check, and later same-ID items SHALL count as duplicates as today.

#### Scenario: First input member is the candidate
- **WHEN** a raw batch of more than 32 members, large enough that the previous unstable sort reorders equal IDs, holds two deliverable alerts with the same event ID that differ only in an annotation
- **THEN** the stored and delivered event carries the annotation of the first of the two in input order

#### Scenario: Reversed input order
- **WHEN** the same batch arrives with the two alerts in reverse order, in a database that has not seen their observation key
- **THEN** the stored and delivered event carries the annotation of the alert that is now first

#### Scenario: Stream copies straddle the future limit
- **WHEN** an Icinga2 stream batch holds two copies of one check result, the first received past the future limit and the second within it
- **THEN** the first is counted as future-dated, and the second is stored and delivered

### Requirement: Partitioned storage survives offline upgrade

Correlia SHALL partition raw inbox and events by UTC receipt date, and outbox by UTC creation date. Fresh installs and offline upgrades SHALL preserve sender data and accept valid writes through the default child if daily attachment fails. Repair SHALL preserve accepted work there without moving protected rows to make attachment pass. Upgrade SHALL NOT require draining unfinished or failed work. Only worker and all roles SHALL run periodic maintenance.

#### Scenario: Offline execution has its own deadline without changing lock waits
- **WHEN** an operator starts the offline upgrade with `CORRELIA_PARTITION_CUTOVER_TIMEOUT_SECONDS` unset or set to a positive integer
- **THEN** only the partition SQL uses that client deadline, defaulting to 3,600 seconds; the 30-second lock timeout and atomic script and version record are unchanged

#### Scenario: Populated upgrade and fresh installation
- **WHEN** a database populated at the immediate predecessor of the partition cutover upgrades offline and an empty database starts on the same version
- **THEN** both have the same partitioned parents, the populated database retains its original bytes, identity tuples, pins and outcomes, and workers can process pre-upgrade work and new work

#### Scenario: Legacy delivery windows start at cutover
- **WHEN** an offline upgrade finds pre-cutover dead or delivered intents, including attempts recorded in a non-UTC PostgreSQL session
- **THEN** their configured replay or delivered retention window starts at the cutover transaction's timestamp, not at the legacy attempt time. The default windows are 14 days for dead intents and 7 days for delivered intents. The upgrade leaves attempt history unchanged. Later terminal transitions use their own recorded times.

#### Scenario: Parent-targeted writes retain index and cutoff behavior
- **WHEN** the upgraded database receives an insert across historical and daily raw children with one receipt below the admission cutoff
- **THEN** the parent rejects the entire insert; its expected indexes cover both children, and the effective-time helper reads the new event parent row type

#### Scenario: Overflow event lands inside the attached historical range
- **WHEN** an upgraded installation records a real overflow notice with a timestamp still inside the attached historical event range
- **THEN** the historical child retains the valid system event, the healthy output receives it, the payload's reference, digest and size match the notice evidence, and existing sender raw keys and bytes are unchanged

#### Scenario: Partition work interrupted
- **WHEN** the partition cutover fails before commit on a populated immediate-predecessor database, or a later partition maintenance batch fails before commit
- **THEN** it leaves no partial relocation or deletion, a failed cutover records no partition-step version, and a subsequent run can retry the failed work

#### Scenario: Default validation failure pauses only daily preparation
- **WHEN** a future day is empty in populated default but its bounded attachment attempt fails, and another candidate day already contains default rows
- **THEN** daily preparation reports the failure and records a retry, valid writes still reach default, the occupied day is skipped without moving its rows, and a later successful attempt attaches the empty range without changing accepted work

#### Scenario: Attachment retry crosses midnight
- **WHEN** preparation fails for an empty UTC day and retries only after that day begins
- **THEN** the day stays eligible for a bounded attachment while it is still empty

#### Scenario: A delayed attachment failure cannot replace success
- **WHEN** one worker rolls back a failed attachment and pauses before recording the retry, and another worker attaches the same day before the first resumes
- **THEN** the day stays covered and the delayed failure adds no degradation, retry or stale last-batch outcome

#### Scenario: Worker stops during maintenance
- **WHEN** shutdown starts while a maintenance batch is open
- **THEN** the active batch finishes or rolls back before its session closes, and no second batch is claimed

### Requirement: Retention preserves unfinished pipeline work

Retention SHALL keep pending and processing raw rows, raw rows with active pipeline failures, and events referenced by live or dead deliveries. It SHALL reclaim only eligible rows older than their configured retention window. The raw and event defaults are 30 and 90 days. It SHALL drop an old time partition only if all its rows and related records can be reclaimed safely; otherwise it SHALL delete eligible rows in bounded transactions.

#### Scenario: DUR-10 a long worker outage
- **WHEN** workers have been down longer than raw retention and an old partition contains pending and failed rows alongside completed rows
- **THEN** maintenance reclaims only eligible completed rows, pending work still processes on restart, and failed work remains replayable until its own failure expiry

#### Scenario: Old event with an unfinished delivery
- **WHEN** an old event partition contains events with delivered and dead or delivering intents
- **THEN** the events with unfinished intents survive, and eligible events with no such references are reclaimed

#### Scenario: Old fully eligible partition
- **WHEN** a partition ends before the retention cutoff and no protected rows or dependent work remain
- **THEN** maintenance drops it without rewriting surviving data in other partitions

#### Scenario: A drained outbox partition needs no heap scan
- **WHEN** bounded cleanup has deleted the last row from a fully eligible outbox partition but its heap still holds dead tuples
- **THEN** maintenance rechecks the catalog and reads the exact transactional count from a fresh snapshot under the partition locks, and drops the partition without scanning its heap

#### Scenario: Concurrent writes cannot make the drain proof stale
- **WHEN** an insert into an eligible outbox child races its drop, or an insert or delete rolls back
- **THEN** any committed row prevents the drop, and rolled-back rows and counts have no effect on the proof

#### Scenario: A busy outbox count does not stall unrelated cleanup
- **WHEN** a writer holds the count for one output in a child that also stores eligible terminal rows for another output
- **THEN** the other output can still write and reclaim rows, and maintenance revisits skipped rows after the writer releases the count

#### Scenario: Reclamation advances past protected pages
- **WHEN** more than one batch of old protected events sorts before an old eligible event
- **THEN** successive bounded maintenance batches advance past the protected rows and remove the eligible event while every protected event remains

#### Scenario: Locked rows do not stall maintenance
- **WHEN** row locks protect an entire candidate page during dead-letter expiry or terminal raw, delivery or transport-key cleanup
- **THEN** the next bounded batch can process later candidates, and a later pass revisits skipped rows

### Requirement: Atomic dead-letter expiry

A pipeline failure or delivery dead letter SHALL have its own retention window, default 14 days from failure. Expiry SHALL remove the active failure, move the raw row or delivery to `discarded` and record the discarded count in the activity ledger in one transaction. Only then can age-based retention reclaim the discarded row.

#### Scenario: DUR-12 expiration makes old work eligible
- **WHEN** an old failed row and an old dead delivery pass the configured failure expiry without replay
- **THEN** both move to `discarded`, no active failure remains for either, the ledger records the committed count, and retention can reclaim their data

#### Scenario: Expiry rollback
- **WHEN** expiry fails after selecting and updating rows but before committing the ledger entry
- **THEN** the raw and delivery rows remain failed and dead, their active failures remain intact, and no discard is reported

#### Scenario: Retention policy changes during expiry
- **WHEN** a publication extends the failure window and races a dead-letter expiry batch
- **THEN** the batch applies one committed policy through the discard and ledger commit; it cannot discard work under a superseded window

### Requirement: Retention preserves retry and ordering evidence

Maintenance SHALL keep transport keys through their deduplication window, and observation keys through the evidence horizon in ADR 0024. Observation keys and Icinga2 silent tombstones SHALL remain while older accepted or replayable work can still use them. For pre-upgrade Icinga2 failures, replayed evidence older than the previously published reclamation boundary SHALL count as late.

#### Scenario: Evidence still needed by old accepted work
- **WHEN** a key or silent tombstone reaches its age cutoff while an older accepted or replayable row can still use it
- **THEN** maintenance keeps the evidence; after the row is no longer processable and the relevant age bounds pass, maintenance can reclaim it

#### Scenario: Replayed pre-upgrade evidence predates reclaimed fences
- **WHEN** an old pre-upgrade Icinga2 failure replays with evidence older than the published reclamation boundary
- **THEN** that item counts as late, creates no firing state or delivery, and the row's original receipt is unchanged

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

The processor SHALL apply patches in retention and rule order, reserving eight of ten seconds for required work if incident changes are possible and two otherwise. The 16 MiB bound SHALL count kept events with accepted patches, alert copies and requested incident copies. It SHALL exclude rejected patches and deduplication, reconcile and quarantine losers. Unretained events SHALL contribute no matcher failures.

#### Scenario: A losing candidate cannot starve a retained event
- **WHEN** a speculative candidate loses its observation-key reservation or quarantine insert after evaluation, and a later retained event has a fitting patch
- **THEN** the first event's candidate effects and matcher failures are absent, and the later event keeps its patch without being charged for the loser

#### Scenario: A rejected large patch leaves room for a smaller one
- **WHEN** a staged patch for a retained event does not fit the remaining fanout budget and a later patch fits without it
- **THEN** the first patch is skipped with `batch_bound`, the later patch applies, and the stored event and its output copies use the same final payload

#### Scenario: A key wait does not discard enrichment
- **WHEN** a row shares an observation key with an uncommitted row, waits past the two-second cutoff for it, and also holds a new firing whose group needs a local or staged patch
- **THEN** the attempt rolls back without charge, and the retry counts the shared observation as a duplicate and joins the new firing to its enriched group

#### Scenario: A cutoff can remove a match
- **WHEN** an eligible firing with correlation rules reaches two seconds during a local or staged patch that supplies a required grouping field
- **THEN** that patch is dropped, the dependent rule selects no group, earlier patches remain and independent matches commit

#### Scenario: Historical membership needs a reserve
- **WHEN** a firing update or clear can affect an existing membership but the pin has no correlation rules
- **THEN** optional work stops at two seconds and the historical membership receives the update or clear

#### Scenario: No incident work is possible
- **WHEN** an informational row or a firing with neither active memberships nor configured correlation rules finishes a valid optional patch after two seconds but before eight seconds
- **THEN** its retained event includes the patch

### Requirement: Retained payload budget covers accepted work

The shared storage budget SHALL count the stored bytes of raw bodies, canonical events and all output copies, plus a bounded reserve for writes still owed to accepted work. Acknowledging delivery SHALL NOT release a retained copy's charge. Committed reclamation SHALL release removed payload bytes. The budget is not a physical disk quota and does not guarantee room for indexes, WAL or unrelated writes.

#### Scenario: An accepted row finishes under pressure
- **GIVEN** a raw row was admitted with room reserved for its downstream writes
- **WHEN** another transaction fills the available envelope or policy lowers the watermark
- **THEN** the row can still finish using its reservation, the resulting payloads replace the reserved allowance atomically, and shared storage pressure does not turn accepted work into failed or discarded work

#### Scenario: Retention reclaims only eligible payloads
- **WHEN** eligible completed raw rows, events or output copies are deleted in a maintenance batch or by dropping an eligible partition
- **THEN** the corresponding stored-byte charge is released once when the deletion commits; retained rows and protected work keep their charges
- **AND** failed maintenance releases nothing

#### Scenario: Delivery acknowledgement leaves a retained copy
- **WHEN** a relay acknowledges an output copy
- **THEN** existing output backlog policy releases its allowance, but the shared budget counts the copy until reclamation commits

#### Scenario: Rollback, restart and retries preserve accounting
- **WHEN** processing rolls back staged effects, a worker restarts, or an exact committed delivery or admission is retried
- **THEN** no payload or allowance is double-counted or lost, and unfinished work retains its reservation

#### Scenario: Discretionary event fan-out does not spend accepted-work capacity
- **WHEN** no shared budget remains for a Correlia-generated overflow notice and its output copies
- **THEN** no notice payload exceeds the ceiling and the overflow episode remains visible through the ledger and status

#### Scenario: Existing data or a lower limit puts the installation over budget
- **WHEN** an upgrade accounts for retained work or publication lowers the watermark below current charges
- **THEN** the service pauses new work that would add to the charge until there is room, while already accepted work remains drainable and retention does not reclaim protected data early

#### Scenario: Upgrade seeds the full retained account
- **GIVEN** writers are stopped and raw, event and outbox children contain a mix of pending, failed and terminal work
- **WHEN** the storage accounting upgrade commits
- **THEN** retained usage equals the sum of all existing payload bytes and outstanding allowances cover pending raw work only
- **AND** the upgrade preserves all IDs, receipts, timestamps, bytes and expiry eligibility; if it fails, it commits neither a partial account nor its schema version

### Requirement: Assignment commits under the processing pin

Step 29 SHALL install assignment writes and require processor 3 for changes to pending raw rows. Alert and incident assignments SHALL commit with the raw outcome or not at all. Retries use the original pin. Explicit raw replay uses the active snapshot at replay commit. Delivery replay SHALL NOT assign anything.

#### Scenario: AS18 Offline cutover
- **WHEN** a populated step-28 database upgrades twice or fails inside step 29, and an old processor tries to finish, fail, defer or delete pending work after success
- **THEN** failure rolls back the step, success preserves old rows and pins, processor 2 gets `outdated pipeline processor` with no partial effects and processor 3 can finish once

#### Scenario: AS19 Retry and replay
- **WHEN** a delivery insert aborts an assigned batch under A, B activates, and work is retried automatically or explicitly replayed as failed raw under B before C activates
- **THEN** nothing leaks on abort, retry uses A, raw replay uses B for enrichment and new openings, and replaying the delivery later changes neither key

#### Scenario: AS21 Query under a pin
- **WHEN** a staged query supplies an accepted team label under A and B activates before commit
- **THEN** the stored key follows the final label from A and the opening uses A even when that label differs from the rule team
