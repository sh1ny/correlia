# Output delivery delta

## MODIFIED Requirements

### Requirement: Per-output storage budget and default policy

Each output SHALL have one count and payload-byte budget for queued, delivering and dead intents combined, default 500,000 intents and 1 GiB. Workers SHALL enforce the budget across instances. Under the default `discard_new` policy, a pipeline intent that does not fit SHALL be counted and ledgered without storing its payload or delaying other outputs. A close, merge or split that does not fit SHALL be refused instead. Older retained work SHALL NOT be discarded to fit new work.

#### Scenario: DUR-11 discard policy isolates a failing output
- **WHEN** one output reaches its combined budget while another continues acknowledging deliveries
- **THEN** the failing output's new over-budget intents add to its durable discard count, its existing bytes and intents are unchanged, and the healthy output and ingress continue

#### Scenario: Count or bytes bind across workers
- **WHEN** two workers route work concurrently that would jointly exceed either an output's count or byte cap
- **THEN** committed work stays within both caps and the committed discard count includes only the intent or intents that do not fit

#### Scenario: Completion and expired-lease recovery race
- **WHEN** relay completion and lease recovery contend on an output intent in both lock acquisition orders
- **THEN** only the winning claim changes the attempt and status, a stale completion changes neither, and capacity is released only if the winning transition makes the intent no longer count

#### Scenario: Lower limit does not purge existing work
- **WHEN** an operator activates a lower budget than the current usage of a retained output
- **THEN** the output stores no new over-budget work, existing intents remain recoverable, and the reported usage reflects the real backlog until delivery or expiry frees capacity

### Requirement: Deliver and replay the recorded incident version

Incident deliveries SHALL retain their effect ID, exact bytes and pinned destination and credentials through at-least-once delivery, dead-letter handling and replay. Webhooks SHALL sign the persisted bytes and use the effect UUID as the idempotency key. Retention SHALL protect a pipeline intent's cause while it is pending or dead. An operator intent SHALL reference its ledger entry without retaining a canonical event. Replay SHALL NOT mutate incidents or create crossing work.

#### Scenario: Signed webhook replay
- **WHEN** an incident delivery dies, the destination and key change and an operator replays it after the incident has changed again
- **THEN** the original endpoint receives the original bytes with the original signature and effect ID, without another incident version or crossing intent

#### Scenario: Pending pin becomes a live intent
- **WHEN** a publication removes an incident-only destination while a pin becomes a queued delivery
- **THEN** its capacity, definition and secret commitments remain available without a gap and a conflicting secret cannot replace the original

#### Scenario: Retention during delivery
- **WHEN** the cause ages out while its only outstanding delivery is an incident delivery, which later succeeds or expires from dead letters
- **THEN** the cause survives until release, backlog usage falls at release and the retained incident bytes remain charged until reclamation removes them once

#### Scenario: Operator delivery is replayed without an event cause
- **WHEN** a signed operator incident message goes dead, its destination and key change and it is replayed, and a second operator message expires while dead
- **THEN** the replay keeps its original bytes, destination, effect UUID, key and ledger origin; expiry and later reclamation release the correct queue and retained charges without needing an event row or changing any incident

## ADDED Requirements

### Requirement: Queue all operator incident deliveries or refuse the action

A close, merge or split SHALL atomically queue every required incident copy under one active registry version and the existing output and retained-storage limits. If any copy cannot fit, the API SHALL refuse the action with a retryable result, even for a discard-policy destination. It SHALL NOT record a discard, save partial copies, create a deferred action or wait for delivery.

#### Scenario: One output is full and the rest fit
- **WHEN** either a blocking or discard-policy destination has room for only one side of a move, or the shared retained-storage limit is hit
- **THEN** no output gets a copy, no incident, ledger, work item or receipt changes, and the same request can succeed once capacity returns, including when reclamation freed storage and no other caller has measured it since

#### Scenario: Exact fit with concurrent publication
- **WHEN** each destination can hold exactly the requested copies and publication races an operator move
- **THEN** the move commits under the old registry before the new registry activates, or under the new registry after it activates, never a mixture; charges equal the persisted bytes and copies and the committed copies retain their pins through delivery
- **AND** each lane the move fills exactly has one open saturation episode with no discard counted

#### Scenario: A full queue or storage refuses a manual close
- **WHEN** one incident subscriber has no room for the `closed` snapshot under either overflow policy, or shared retained storage cannot fit the close's copies
- **THEN** the API reports `output_capacity` or `storage_capacity`, respectively, and no incident, membership, ledger entry, receipt, discard count or delivery intent changes
- **AND** the same close request succeeds once capacity returns if the incident version is still current, with one intent per subscriber
