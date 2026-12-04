# dead-letter-operations Specification

## Purpose
Let an authorized machine inspect and replay retained pipeline failures and delivery dead letters without reading their payloads or changing delivery identity. Expose pressure and maintenance state to operators and the M2 demo.

## Requirements

### Requirement: Dedicated operator authorization

Listing, replay and status SHALL be typed Serverpod RPCs in the `api` and `all` roles. They SHALL be off by default and require a dedicated machine credential. The server SHALL derive the actor from the verified credential. Responses and diagnostics SHALL NOT expose credential material, raw bodies, delivery payloads, destinations or signing references.

#### Scenario: Configured machine can operate
- **WHEN** a machine presents a configured 256-bit bearer token and lists or replays failures on a ready API or all process with diagnostic logging enabled
- **THEN** only sanitized metadata is returned, successful replay is attributed to the configured machine ID, and no credential, payload, destination or signing reference appears in responses or logs

#### Scenario: Missing or wrong scope
- **WHEN** operator access is off, the caller presents a missing, invalid or ingest token, or the request reaches a worker-only process
- **THEN** the RPC denies access without reading protected rows or changing queue state, and credential bytes do not appear in logs or the response

#### Scenario: Invalid credential file is not echoed
- **WHEN** an API process starts with a malformed configured credential file
- **THEN** it fails before serving operator requests and reports a bounded failure without echoing the file contents

### Requirement: Bounded dead-letter listing

An authorized caller SHALL be able to page pipeline failures and delivery dead letters, with filters for the source or output, error class and failure-time range. Pages SHALL have a bounded size and a deterministic continuation. Clients SHALL pass a continuation unchanged to the same operation and filter. Listed metadata SHALL include the failure identity, age and sanitized error class; raw failures SHALL include the pinned snapshot and the safe field path when present.

#### Scenario: DUR-4 a failed output is visible to an operator
- **WHEN** an output runs past its automatic retry budget and an authorized machine lists that output's delivery dead letters
- **THEN** it finds the dead intent with an error class and can identify the exact failure occurrence without receiving the stored delivery bytes

#### Scenario: Equal failure times and invalid filters
- **WHEN** several failures with the same timestamp span pages, and a separate request supplies an invalid filter or a continuation for a different filter
- **THEN** the unchanged set is listed once in a deterministic order, and the invalid request returns a bounded error with no failure data

#### Scenario: Filter remains pageable among unrelated failures
- **WHEN** matching failures are sparse among many failures with a different scope or error class
- **THEN** successive pages return matching occurrences in order without traversing the unrelated backlog

#### Scenario: Listing captures committed occurrences
- **WHEN** a machine starts a listing while a lower-ID failure is still uncommitted and a higher-ID failure is already visible
- **THEN** the first page captures the bounds only after competing directory writers finish. With an unchanged continuation, later pages cannot include failures that commit after capture, even if their wall-clock timestamps are earlier than the bound. Capture waits within the request deadline and returns no page on timeout.

### Requirement: Bounded replay selection and audit

An authorized caller SHALL replay one named occurrence or one bounded batch by explicit filter. Replay SHALL recheck status and expiry and take a shared pending slot and storage allowance for each raw row it requeues. It SHALL report queued, refused and continuation results. The count queued and verified actor SHALL commit with the successful changes.

#### Scenario: Bulk replay by filter
- **WHEN** a machine replays a filter matching more than one batch of pipeline failures or dead deliveries
- **THEN** only matching occurrences are considered in each batch, the reply identifies how many were queued and refused, and the machine can use the continuation without repeating prior occurrences

#### Scenario: Replay uses the captured failure set
- **WHEN** a machine starts bulk replay while another transaction has not yet committed its failure
- **THEN** the first page captures only committed failures and releases the directory lock before replaying work. With an unchanged continuation, later pages exclude failures committed after capture. Replay still checks that each occurrence is active and unexpired. If capture cannot finish within the request deadline, it requeues nothing.

#### Scenario: Malformed replay continuation
- **WHEN** an authorized operator sends an invalid continuation encoding, tuple shape or inconsistent time or occurrence bounds
- **THEN** the request returns `invalid_continuation` without selecting or requeueing work or recording a successful replay

#### Scenario: Replay exhausts its request deadline
- **WHEN** a replay page spends its five-second database budget across statements
- **THEN** no work in the page is requeued or audited as successful, and the caller can retry the same page

#### Scenario: Replay races replay or expiry
- **WHEN** two requests target the same failed occurrence, or replay and expiry race for it
- **THEN** at most one request can requeue that occurrence, expiry cannot discard a requeued row, and an occurrence already expired or changed is not replayed or audited as a success

#### Scenario: Replay uses a concurrently published retention window
- **WHEN** a replay locks a failed row and a publication shortens its retention before replay takes the active configuration lock
- **THEN** replay checks the new window and leaves the expired occurrence unchanged without auditing it as queued

#### Scenario: Replay competes for the last pending slot
- **WHEN** a raw replay and a new admission race for the last pending slot
- **THEN** only one uses the slot, the count stays at the cap, and a replay refused for capacity retains the original failure without recording a successful replay

#### Scenario: Raw replay cannot reserve completion capacity
- **GIVEN** a failed raw row remains unexpired and its original body still counts against storage
- **WHEN** an explicit replay cannot reserve its downstream bytes
- **THEN** the response reports storage pressure, leaves the failure, expiry and audit history unchanged, and queues nothing for that occurrence
- **AND** after capacity returns, replay can reserve space without charging a second copy of the raw body

### Requirement: Current configuration for pipeline replay

Only explicit replay of failed raw work SHALL replace a pin. Replay SHALL clear the failure and requeue under the snapshot active at commit. Automatic retries SHALL keep the pin. Replay SHALL keep bytes, receipt, generation 0, origin and ordering, and require an enabled source with the original admission mode. It SHALL leave sync progress intact and record reconcile outcomes that remove raw without an event in the ledger. Prior errors SHALL NOT change the replay's allowance or schedule.

#### Scenario: DUR-13 a fixed mapping reaches its backlog
- **WHEN** a broken generic mapping fails a row under snapshot A, snapshot B fixes the mapping, a replay commits, and snapshot C activates before a worker claims the row
- **THEN** the same raw row produces generation 0 events under B with its original receipt and normal ordering and output behavior; a subsequent automatic retry keeps B

#### Scenario: Replaying a row from a finished or absent sync run
- **WHEN** a failed Icinga2 reconcile row is replayed after its sync run finished or was pruned
- **THEN** it retains reconcile semantics and leaves the original sync run unchanged or absent; if it stores no event, the worker removes the raw row and the ledger counts each decoded or policy-filtered item once

#### Scenario: Replay source missing or disabled
- **WHEN** the active snapshot has no compatible enabled binding for a failed row and an operator asks to replay it
- **THEN** the API returns `source_unavailable`, the original failure and expiry remain unchanged, and no new attempt is queued

#### Scenario: Restoring the same source makes the original occurrence replayable
- **WHEN** a disabled Icinga2 source is restored with its original UUID and mode before its retained failure expires
- **THEN** the same failure can replay under the restored snapshot while using its original stream or reconcile origin and admission-time policy

#### Scenario: Earlier error cannot spend replay allowance
- **WHEN** a worker pauses after rolling back an error, another attempt fails the same row, and an operator replays it under that same snapshot before the first worker records its error
- **THEN** the older worker cannot change the replayed row's attempt count, retry time or failure occurrence, and its canonical generation remains 0

### Requirement: Immutable delivery replay

Delivery replay SHALL requeue the same intent with its original bytes, event and delivery IDs, pinned destination and signing commitment. It SHALL give it a fresh retry allowance without resetting attempt numbering or deleting attempt history. It SHALL NOT rerun the pipeline or change alert or incident state.

#### Scenario: DUR-4 delivery replay succeeds after recovery
- **WHEN** the original destination recovers and an authorized machine replays its unexpired dead delivery
- **THEN** the relay sends byte-identical data with the original event and delivery identity and obtains an acknowledgement, even if the active output definition changed in the meantime

#### Scenario: Unavailable key or output lane
- **WHEN** replay would need an unavailable original webhook signing key or exceed the live-output limit
- **THEN** the intent remains dead, no retry allowance is spent, and the response gives a bounded refusal reason

#### Scenario: New retry allowance survives completion and recovery
- **WHEN** a delivery exhausted at attempt 20 is replayed and then sees a retryable result and an interrupted lease
- **THEN** both use the fresh allowance and backoff schedule, attempt numbering continues at 21 and increases, and exhaustion cannot occur until the new allowance is consumed

### Requirement: Protected operational status

The operator RPC SHALL report inbox depth and oldest pending age, storage pressure and its sampled, retained and reserved bytes, bounded per-output usage and discard counts, and the last completed maintenance outcome. It SHALL report at most one active sanitized failure per maintenance job, cleared by its next success. Partition retry status remains separate. It SHALL expose blocking reasons without sender data or secrets.

#### Scenario: Pressure and recovery visible to the demo
- **WHEN** inbox or output pressure arises and later clears
- **THEN** authenticated reads show the blocking reason, committed limits and usage, and that the condition cleared without a restart

#### Scenario: Retired lanes cannot hide a blocking output
- **WHEN** historical outputs with retained work would fill the bounded status response
- **THEN** the bounded status response lists blocking outputs before nonblocking outputs

#### Scenario: Maintenance fails after a previous success
- **WHEN** a maintenance batch rolls back after an earlier batch committed
- **THEN** status reports the failure without claiming that the failed batch expired or removed any rows

#### Scenario: A different maintenance job succeeds before the failing job recovers
- **WHEN** a maintenance job fails and other jobs complete before that job succeeds
- **THEN** the last completed outcome tracks those runs, the failed job remains visible once with zero affected rows, and only success of that same job clears it

#### Scenario: An earlier maintenance failure reports after recovery
- **WHEN** a failed batch rolls back, a newer attempt of that same job succeeds, and the earlier failure tries to report
- **THEN** the delayed failure does not replace the newer outcome or reappear as an active failure

#### Scenario: Reporting retained and reserved bytes
- **WHEN** a pending row fails and an unrelated output delivery is acknowledged but not reclaimed
- **THEN** status reports the released completion allowance without subtracting the failed raw body or acknowledged output copy from retained bytes
