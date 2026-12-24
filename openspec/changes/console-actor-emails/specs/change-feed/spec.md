# Spec Delta

## ADDED Requirements

### Requirement: Resolve people only for signed-in incident views

Only admitted viewers, operators and admins SHALL receive actor facts in incident snapshots and feeds. Resolve stored actors together in the incidents' database view, never from a client claim. For displayed people, `owner`, `closedBy` and `splitBy` SHALL hold current emails alone. Each paired flag (`ownerRemoved`, `closedByRemoved`, `splitByRemoved`) SHALL report removal independently and default to false if omitted. Do not expose a directory or add actors to summaries.

#### Scenario: AE1 Other people acted
- **WHEN** a signed-in reader requests the list after different people acknowledged, closed, merged and split incidents
- **THEN** each displayed actor has the matching address and a false flag while active, including when owner and closer differ
- **AND** addresses and flags agree across the snapshot, feed window and current updates for the same data, while entries contain neither
- **AND** an ended split child retains the original `splitBy` reference and false flag even if the same person appears elsewhere

#### Scenario: AE2 The person leaves and an address returns
- **WHEN** an admin removes an actor and invites a different new address
- **THEN** the next current read keeps the original address unchanged and sets only that person's displayed flags to true
- **AND** inviting the original address again clears those flags on the next read without an incident write

#### Scenario: AE3 Old and unmatched references
- **WHEN** a page includes an old machine name identical to a person's bare UUID, an unmatched person ID, a malformed person reference and an absent actor
- **THEN** the machine and unmatched or malformed references remain unchanged, the absent actor stays null, all those flags are false and other people still resolve

#### Scenario: AE4 The window is full
- **WHEN** a page contains 500 listed incidents and an update for an incident outside that window
- **THEN** the server resolves all their actor labels with at most one additional people query, including repeated actors and the departing incident, without changing order, totals or cursor behavior

#### Scenario: AE5 The reader has no access
- **WHEN** a caller without a valid session or a removed reader requests either list operation against data with known actors
- **THEN** the server refuses the call without returning addresses or removal facts, including in the error

### Requirement: Keep actor emails out of stored and exported data

Resolving an actor SHALL NOT change stored events, incidents, notes, receipts, activity or output. Actor emails and removal facts SHALL NOT enter logs, metrics, errors, exports, subscriber messages or demo recordings through these reads.

#### Scenario: AE6 Authorship survives a read
- **WHEN** a person acts with a false actor claim and a reader then opens the incident and reads changes
- **THEN** the label belongs to the authenticated actor, records still identify them by stable ID, and the reads leave stored history and output unchanged without adding the address

#### Scenario: AE7 A read fails
- **WHEN** a successful read of an attributed incident is followed by a failed request
- **THEN** the success supplies the address and removal flag but the failure and recorded diagnostics contain neither
