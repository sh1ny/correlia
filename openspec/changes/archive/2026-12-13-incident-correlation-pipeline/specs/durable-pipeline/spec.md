# Spec Delta

## MODIFIED Requirements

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
