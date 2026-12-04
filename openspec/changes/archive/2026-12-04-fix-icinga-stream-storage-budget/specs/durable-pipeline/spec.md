## ADDED Requirements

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
