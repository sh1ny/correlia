# Spec Delta

## ADDED Requirements

### Requirement: Resolve people only for signed-in incident views

Only admitted viewers, operators and admins SHALL receive actor facts in incident snapshots and feeds. Resolve stored actors together in the incidents' database view, never from a client claim. For displayed people, `owner`, `closedBy` and `splitBy` SHALL hold current emails alone. Each paired flag (`ownerRemoved`, `closedByRemoved`, `splitByRemoved`) SHALL report removal independently and default to false if omitted. Do not expose a directory or add actors to summaries.

#### Scenario: AE1 Another operator acts
- **WHEN** an operator acknowledges an incident and a viewer reads a snapshot and a feed page
- **THEN** the operator's email appears in the snapshot, feed window and current update, while the entry contains no actor

#### Scenario: AE2 The person leaves and an address returns
- **WHEN** different people acknowledge, close, merge and split, then one loses access and another joins with a different address
- **THEN** the snapshot, feed window and current updates agree on each displayed actor, even when owner and closer differ
- **AND** the next read keeps the original addresses and sets only the removed person's displayed flags to true
- **AND** restoring the original account clears those flags without an incident write
- **AND** an ended split child retains the original `splitBy` reference and false flag

#### Scenario: AE3 Old and unmatched references
- **WHEN** a page includes an old machine name identical to a person's bare UUID, an unmatched person ID, a malformed person reference and an absent actor
- **THEN** the machine and unmatched or malformed references remain unchanged, the absent actor stays null, all those flags are false and other people still resolve
- **AND** only the complete stored text `person:` followed by the person's lowercase, hyphenated ID resolves, so the same reference with uppercase letters or extra spaces remains unchanged

#### Scenario: AE4 The window is full
- **WHEN** a page contains 500 listed incidents and an update for an incident outside that window
- **THEN** the reply names the actors of every listed incident and of the departing incident, without changing order, totals or cursor behavior

#### Scenario: AE5 The reader has no access
- **WHEN** a caller without a valid session or a removed reader requests either list operation against data with known actors
- **THEN** the server refuses the call without returning addresses or removal facts, including in the error

### Requirement: Keep actor emails out of stored and exported data

Resolving an actor SHALL NOT change stored events, incidents, notes, receipts, activity or output. Actor emails and removal facts SHALL NOT enter logs, metrics, errors, exports, subscriber messages or demo recordings through these reads.

#### Scenario: AE6 Authorship survives a read
- **WHEN** a viewer reads an acknowledgement that identifies the operator by email
- **THEN** the incident still stores the operator's person ID, not the address

#### Scenario: AE7 A successful read stays out of logs
- **WHEN** a successful read returns an actor's address and the server stops
- **THEN** neither the captured output nor the server's log tables contain that address
