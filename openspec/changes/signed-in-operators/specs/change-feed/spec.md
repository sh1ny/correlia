## MODIFIED Requirements

### Requirement: Operator activity carries attribution without note text

Operator incident entries SHALL identify the authenticated actor, effect, incident ID, version and time without an alert event or raw delivery. Merge, split and link entries SHALL name the related incident. A `note_added` entry SHALL refer to its note by incident and version, and SHALL NOT store or return its text. Public feed reads SHALL NOT read private note records.

#### Scenario: Operator moves and notes carry metadata only
- **WHEN** an authorized operator adds a note, links two incidents and moves membership by merge or split
- **THEN** the committed ledger records each affected incident's version, change kind, authenticated person ID and timestamp and identifies the related incidents, without an alert cause or note text

#### Scenario: A rollback leaves no feed marker for private data
- **WHEN** a note or move rolls back after the activity insertion and an independent writer commits an alert change
- **THEN** the subsequent feed has no entry from the failed call and returns the alert change when the watermark passes it

### Requirement: Read incidents through the local console boundary

Incident console reads SHALL use the existing development and test console access policy before validating incident inputs or reading data. Replies SHALL contain only console display fields and the metadata needed to page and follow changes. They SHALL NOT contain note text, raw or canonical payloads, rule bodies, fingerprints, credentials, or database diagnostics.

#### Scenario: CF1 local reads are separate from operator access
- **WHEN** a loopback client with an allowed Host and Origin uses an API or all process in development or test without signing in
- **THEN** it can read the incident console and cannot use that read access for an operator mutation or a private note read

#### Scenario: CF2 denied requests do not inspect incidents
- **WHEN** a request has a non-loopback peer, a refused Host or Origin, an absent request context, a disallowed run mode or the worker role
- **THEN** each new read refuses access before inspecting identifiers or reading the database, and returns no incident data; a forwarded address does not change the result

#### Scenario: CF3 sensitive fields stay inside their boundaries
- **WHEN** an incident has shared values, an operator note, associated raw and canonical events, and output subscribers
- **THEN** the authorized console receives the approved display values but no private or raw content, the values and notes do not appear in transport output, logs or errors, and the change does not add or modify any delivery intent
