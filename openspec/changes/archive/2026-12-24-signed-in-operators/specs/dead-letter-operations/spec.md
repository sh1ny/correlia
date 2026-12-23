## REMOVED Requirements

### Requirement: Dedicated operator authorization
**Reason**: A shared queue credential cannot identify the person replaying work or enforce their current role.
**Migration**: Sign in by email as an operator or admin and use the module session for queue calls. Remove the queue credential file setting and setup override.

## ADDED Requirements

### Requirement: Authorize queue calls by current person

The typed `deadLetter` calls `list`, `status`, `replay` and `replayBatch` SHALL require a valid session and an active operator or admin on a ready local API or all process. The server SHALL read the current person and role before queue work and attribute successful replays to that person's stable ID. Neither client claims nor machine tokens grant this access. Responses and diagnostics SHALL NOT expose credentials, raw bodies, delivery payloads, destinations or signing references.

#### Scenario: Q1 People inspect and replay failures
- **WHEN** a signed-in operator or admin inspects pressure, lists failures and replays one occurrence and a filtered batch with diagnostic logging on
- **THEN** the calls return sanitized results, and committed replay counts name the person, not a machine, supplied name or email, without changing historical machine entries
- **AND** neither replies nor logs reveal credentials, payloads, destinations or signing references

#### Scenario: Q2 A selection grants no access
- **WHEN** an operator obtains a continuation, becomes a viewer and uses the same session for each queue call, including continuing a listing and a replay
- **THEN** every call is refused before queue lookup, with no operational data, replay, changed attempt allowance or successful activity
- **AND** the same refusals apply without a session, after removal, with only source or old machine credentials, or on an unready, worker-only or nonlocal server

#### Scenario: Q3 Unattended demo
- **WHEN** the private enrichment demo runs without terminal input
- **THEN** it uses a real signed-in person to report pressure, list and replay both kinds of failure and demonstrate recovery, without displaying the setup token, codes, session or payloads
- **AND** if sign-in fails, the demo reports failure without attempting a machine fallback or reporting recovery

## MODIFIED Requirements

### Requirement: Bounded dead-letter listing

An authorized caller SHALL be able to page pipeline failures and delivery dead letters, with filters for the source or output, error class and failure-time range. Pages SHALL have a bounded size and a deterministic continuation. Clients SHALL pass a continuation unchanged to the same operation and filter. Listed metadata SHALL include the failure identity, age and sanitized error class; raw failures SHALL include the pinned snapshot and the safe field path when present.

#### Scenario: DUR-4 a failed output is visible to an operator
- **WHEN** an output runs past its automatic retry budget and an authorized operator lists that output's delivery dead letters
- **THEN** it finds the dead intent with an error class and can identify the exact failure occurrence without receiving the stored delivery bytes

#### Scenario: Equal failure times and invalid filters
- **WHEN** several failures with the same timestamp span pages, and a separate request supplies an invalid filter or a continuation for a different filter
- **THEN** the unchanged set is listed once in a deterministic order, and the invalid request returns a bounded error with no failure data

#### Scenario: Filter remains pageable among unrelated failures
- **WHEN** matching failures are sparse among many failures with a different scope or error class
- **THEN** successive pages return matching occurrences in order without traversing the unrelated backlog

#### Scenario: Listing captures committed occurrences
- **WHEN** an operator starts a listing while a lower-ID failure is still uncommitted and a higher-ID failure is already visible
- **THEN** the first page captures the bounds only after competing directory writers finish. With an unchanged continuation, later pages cannot include failures that commit after capture, even if their wall-clock timestamps are earlier than the bound. Capture waits within the request deadline and returns no page on timeout.

### Requirement: Bounded replay selection and audit

An authorized caller SHALL replay one named occurrence or one bounded batch by explicit filter. Replay SHALL recheck status and expiry and take a shared pending slot and storage allowance for each raw row it requeues. It SHALL report queued, refused and continuation results. The count queued and verified actor SHALL commit with the successful changes.

#### Scenario: Bulk replay by filter
- **WHEN** an operator replays a filter matching more than one batch of pipeline failures or dead deliveries
- **THEN** only matching occurrences are considered in each batch, the reply identifies how many were queued and refused, and the operator can use the continuation without repeating prior occurrences

#### Scenario: Replay uses the captured failure set
- **WHEN** an operator starts bulk replay while another transaction has not yet committed its failure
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

### Requirement: Immutable delivery replay

Delivery replay SHALL requeue the same intent with its original bytes, event and delivery IDs, pinned destination and signing commitment. It SHALL give it a fresh retry allowance without resetting attempt numbering or deleting attempt history. It SHALL NOT rerun the pipeline or change alert or incident state.

#### Scenario: DUR-4 delivery replay succeeds after recovery
- **WHEN** the original destination recovers and an authorized operator replays its unexpired dead delivery
- **THEN** the relay sends byte-identical data with the original event and delivery identity and obtains an acknowledgement, even if the active output definition changed in the meantime

#### Scenario: Unavailable key or output lane
- **WHEN** replay would need an unavailable original webhook signing key or exceed the live-output limit
- **THEN** the intent remains dead, no retry allowance is spent, and the response gives a bounded refusal reason

#### Scenario: New retry allowance survives completion and recovery
- **WHEN** a delivery exhausted at attempt 20 is replayed and then sees a retryable result and an interrupted lease
- **THEN** both use the fresh allowance and backoff schedule, attempt numbering continues at 21 and increases, and exhaustion cannot occur until the new allowance is consumed
