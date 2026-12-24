# Spec Delta

## REMOVED Requirements

### Requirement: Staged access
**Reason**: The transition ends when the remaining readers sign in.
**Migration**: Use the call-access table and the exceptions below.

## ADDED Requirements

### Requirement: Health and alert intake stay separate

The API root health response and `/livez`, `/readyz` and `/startupz` SHALL retain their public health semantics. Alert intake SHALL require its existing source bearer or HMAC. The server SHALL ignore both retired operator file settings. People and sign-in calls remain local to a ready API or all process.

#### Scenario: E10 Existing clients
- **WHEN** a caller without a session checks health, submits an alert with the correct source credential and tries to read both lists and follow live updates
- **THEN** health and intake respond as before but neither a source nor a retired operator credential allows protected calls or the stream
- **AND** a person session alone cannot submit an alert

#### Scenario: E11 Existing restrictions
- **WHEN** the server starts with obsolete operator settings pointing at unreadable or malformed files, or a caller requests a code on an unready or worker-only server
- **THEN** the obsolete settings neither prevent startup nor grant access, no file contents appear in diagnostics and the unready or worker process sends no code
