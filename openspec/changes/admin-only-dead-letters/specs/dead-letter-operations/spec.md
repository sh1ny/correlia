## MODIFIED Requirements

### Requirement: Bounded dead-letter listing

An admin SHALL be able to page pipeline failures and delivery dead letters, with filters for the source or output, error class and failure-time range. Pages SHALL have a bounded size and a deterministic continuation. Clients SHALL pass a continuation unchanged to the same operation and filter. Listed metadata SHALL include the failure identity, age and sanitized error class; raw failures SHALL include the pinned snapshot and the safe field path when present.

#### Scenario: DUR-4 a failed output is visible to an operator
- **WHEN** an output runs past its automatic retry budget and the person operating the queue signs in as an installation admin and lists that output's delivery dead letters
- **THEN** the admin finds the dead intent with an error class and can identify the exact failure occurrence without receiving the stored delivery bytes. A person with only the operator role is refused.

#### Scenario: Equal failure times and invalid filters
- **WHEN** several failures with the same timestamp span pages, and a separate request supplies an invalid filter or a continuation for a different filter
- **THEN** the unchanged set is listed once in a deterministic order, and the invalid request returns a bounded error with no failure data

#### Scenario: Filter remains pageable among unrelated failures
- **WHEN** matching failures are sparse among many failures with a different scope or error class
- **THEN** successive pages return matching occurrences in order without traversing the unrelated backlog

#### Scenario: Listing captures committed occurrences
- **WHEN** an admin starts a listing while a lower-ID failure is still uncommitted and a higher-ID failure is already visible
- **THEN** the first page captures the bounds only after competing directory writers finish. With an unchanged continuation, later pages cannot include failures that commit after capture, even if their wall-clock timestamps are earlier than the bound. Capture waits within the request deadline and returns no page on timeout.

### Requirement: Bounded replay selection and audit

An admin SHALL replay one named occurrence or one bounded batch by explicit filter. Replay SHALL recheck status and expiry and take a shared pending slot and storage allowance for each raw row it requeues. It SHALL report queued, refused and continuation results. The count queued and verified actor SHALL commit with the successful changes.

#### Scenario: Bulk replay by filter
- **WHEN** an admin replays a filter matching more than one batch of pipeline failures or dead deliveries
- **THEN** only matching occurrences are considered in each batch, the reply identifies how many were queued and refused, and the admin can use the continuation without repeating prior occurrences

#### Scenario: Replay uses the captured failure set
- **WHEN** an admin starts bulk replay while another transaction has not yet committed its failure
- **THEN** the first page captures only committed failures and releases the directory lock before replaying work. With an unchanged continuation, later pages exclude failures committed after capture. Replay still checks that each occurrence is active and unexpired. If capture cannot finish within the request deadline, it requeues nothing.

#### Scenario: Malformed replay continuation
- **WHEN** an admin sends an invalid continuation encoding, tuple shape or inconsistent time or occurrence bounds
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

### Requirement: Protected operational status

The admin-only RPC SHALL report inbox depth and oldest pending age, storage pressure and its sampled, retained and reserved bytes, bounded per-output usage and discard counts, and the last completed maintenance outcome. It SHALL report at most one active sanitized failure per maintenance job, cleared by its next success. Partition retry status remains separate. It SHALL expose blocking reasons without sender data or secrets.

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

### Requirement: Authorize queue calls by current person

The typed `deadLetter` calls `list`, `status`, `replay` and `replayBatch` SHALL require a valid session and an active installation admin on a ready `api` or `all` process allowed by `call-access`. The server SHALL read the current person and role before queue work and attribute successful replays to that person's stable ID. Neither client claims nor machine tokens grant this access. Responses and diagnostics SHALL NOT expose credentials, raw bodies, delivery payloads, destinations or signing references.

In the listing and replay scenarios, the operator performing maintenance is an authorized admin. The installation role named `operator` does not grant that access.

#### Scenario: Q1 People inspect and replay failures
- **WHEN** a signed-in admin inspects pressure, lists failures and replays one occurrence and a filtered batch with diagnostic logging on
- **THEN** the calls return sanitized results, and committed replay counts name the person, not a machine, supplied name or email, without changing historical machine entries
- **AND** neither replies nor logs reveal credentials, payloads, destinations or signing references

#### Scenario: Q2 A selection grants no access
- **WHEN** an admin obtains valid listing and batch replay continuations, becomes an operator or viewer and uses the same session for each queue call, including continuing a listing and a replay
- **THEN** every call is refused before queue lookup, with no operational data, replay, changed attempt allowance or successful activity
- **AND** the same refusals apply without a session, after removal, with only source or old machine credentials, or on an unready or worker-only server or a request outside the installation boundary

#### Scenario: Q4 Operators cannot inspect failures
- **WHEN** an active operator calls each of the four methods, with valid inputs and again with a malformed continuation or unknown occurrence where applicable
- **THEN** each call returns the same `operator_access_denied` refusal as for a viewer, without failure metadata, pressure data, validation details, changed work or replay activity
- **AND** after promotion to admin the same session can inspect and replay eligible work, while demotion blocks the next call

#### Scenario: Q3 Unattended demo
- **WHEN** the private enrichment demo runs without terminal input
- **THEN** it uses a real signed-in admin to report pressure, list and replay both kinds of failure and demonstrate recovery, without displaying the setup token, codes, session or payloads
- **AND** if sign-in fails, the demo reports failure without attempting a machine fallback or reporting recovery
