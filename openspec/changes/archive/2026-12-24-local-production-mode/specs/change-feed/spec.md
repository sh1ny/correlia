# Spec Delta
## MODIFIED Requirements
### Requirement: Read incidents through the local console boundary
Incident console reads SHALL follow the installation rules in `call-access` and require a current viewer before validating incident inputs or reading data. Replies SHALL contain only console display fields and the metadata needed to page and follow changes. They SHALL NOT contain note text, raw or canonical payloads, rule bodies, fingerprints, credentials, or database diagnostics.
#### Scenario: CF1 local reads are separate from operator access
- **WHEN** a signed-in viewer uses an admitted local `api` or `all` process, including production
- **THEN** it can read the incident console and cannot use that read access for an operator mutation or a private note read
#### Scenario: CF2 denied requests do not inspect incidents
- **WHEN** the installation policy refuses a request or the caller lacks a current viewer session
- **THEN** each new read refuses access before inspecting identifiers or reading incident data, and returns no incident data; a forwarded address does not change the result
#### Scenario: CF3 sensitive fields stay inside their boundaries
- **WHEN** an incident has shared values, an operator note, associated raw and canonical events, and output subscribers
- **THEN** the authorized console receives the approved display values but no private or raw content, the values and notes do not appear in transport output, logs or errors, and the change does not add or modify any delivery intent
