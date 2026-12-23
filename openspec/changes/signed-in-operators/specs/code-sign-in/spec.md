## MODIFIED Requirements

### Requirement: Staged access

Only the two operator APIs SHALL move from machine credentials to person sessions at this stage. Other local reads, live updates, health checks and alert intake SHALL retain their existing access rules. People and sign-in calls SHALL serve only on a ready local API or all process. The server SHALL ignore both retired operator file settings and SHALL NOT use them to grant access.

#### Scenario: E10 Existing clients
- **WHEN** a local client without a session opens both lists and follows live updates, checks health and submits an alert with the correct source credential
- **THEN** the reads, stream, health checks and intake succeed without identifying a person, but neither a source credential nor a retired operator credential allows operator calls
- **AND** a person session alone cannot submit an alert

#### Scenario: E11 Existing restrictions
- **WHEN** the server starts with obsolete operator settings pointing at unreadable or malformed files, or a caller requests a code on an unready or worker-only server
- **THEN** the obsolete settings neither prevent startup nor grant access, no file contents appear in diagnostics and the unready or worker process sends no code
