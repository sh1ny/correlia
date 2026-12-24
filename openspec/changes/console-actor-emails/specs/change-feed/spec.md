# Spec Delta

## ADDED Requirements

### Requirement: Resolve people only for signed-in incident views

The incident snapshot and feed SHALL supply current email labels for the people shown as owner, closer, merger or splitter. Only an admitted viewer, operator or admin may receive them. The server SHALL use the stored actor, never the reader or a client claim. It SHALL resolve the page together in the same database view as the incidents. It SHALL NOT publish a directory or add actors to activity summaries.

#### Scenario: AE1 Other people acted
- **WHEN** a signed-in reader requests the list after different people acknowledged, closed, merged and split incidents
- **THEN** each displayed actor has the address of the matching person, including both the owner and the closer when they differ
- **AND** these labels agree across the snapshot, feed window and current updates for the same data, while entries contain no actor or address

#### Scenario: AE2 The person leaves and an address returns
- **WHEN** an admin removes an actor and invites a different new address
- **THEN** the next current read identifies the original actor by their retained email and indicates removal, never transferring the work to the new person
- **AND** after an invitation to the original address the next read shows that address without the removal indication, even without an incident write

#### Scenario: AE3 Old and unmatched references
- **WHEN** a page includes an old machine name identical to a person's bare UUID, an unmatched person ID, a malformed person reference and an absent actor
- **THEN** the machine name and unmatched or malformed references remain unchanged, the absent actor stays absent and other people on the page still resolve

#### Scenario: AE4 The window is full
- **WHEN** a page contains 500 listed incidents and an update for an incident outside that window
- **THEN** the server resolves all their actor labels with at most one additional people query, including repeated actors and the departing incident, without changing order, totals or cursor behavior

#### Scenario: AE5 The reader has no access
- **WHEN** a caller without a valid session or a removed reader requests either list operation against data with known actors
- **THEN** the server refuses the call without returning actor data or an address in the error

### Requirement: Keep actor emails out of stored and exported data

Resolving an actor SHALL NOT change stored events, incidents, notes, receipts, activity or output. Actor emails SHALL NOT enter logs, metrics, errors, exports, subscriber messages or demo recordings through these reads.

#### Scenario: AE6 Authorship survives a read
- **WHEN** a person acts with a false actor claim and a reader then opens the incident and reads changes
- **THEN** the label belongs to the authenticated actor, records still identify them by stable ID, and the reads leave stored history and output unchanged without adding the address

#### Scenario: AE7 A read fails
- **WHEN** a successful read of an attributed incident is followed by a failed request
- **THEN** the success shows the address but the failure and the server's recorded diagnostics contain none of it
