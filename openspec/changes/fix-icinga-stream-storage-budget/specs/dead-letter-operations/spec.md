## MODIFIED Requirements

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
