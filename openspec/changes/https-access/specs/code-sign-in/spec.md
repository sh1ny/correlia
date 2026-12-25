# Code sign-in

## ADDED Requirements

### Requirement: Four active sign-in calls
Each API-serving process SHALL admit at most four unfinished calls in total across ordinary code request, ordinary sign-in, first-admin code request and first-admin claim. This includes all supported dispatch forms and work whose caller has left. A full process SHALL refuse further sign-in work without waiting, checking membership, using a database connection, consuming proof or queuing a retry. Setup and exchanges SHALL still wait for their result when admitted.

#### Scenario: H10 Intake during a rush
- **WHEN** twelve different invited addresses request codes and the first four deliveries remain held
- **THEN** all twelve ordinary calls get the same normal answer, only four deliveries start, and a valid alert is accepted and recorded before any delivery is released
- **AND** releasing the four finishes just those four, and a fresh request from another invitee can obtain a working code

#### Scenario: H11 One limit across calls
- **WHEN** four mixed calls hold the places and new calls arrive by path, query and body, including with a valid session supplied
- **THEN** an ordinary request gets the same empty success but no mail, setup reports a generic failure rather than a bad token, and both exchanges give their usual refusal
- **AND** none starts database or mail work, grants a session, consumes an attempt or invalidates a code, and after release a retry with valid proof succeeds

#### Scenario: H12 Finish before reuse
- **WHEN** a caller disconnects during work or a send, transaction or session fails
- **THEN** no place is reused while its work is still running, and after cleanup exactly the freed capacity is available again, without a second failure reply or disclosure in logs

### Requirement: Acknowledge ordinary requests before lookup
After request and access checks the ordinary code request SHALL return the same empty success before membership lookup, code work or mail. Only admitted work proceeds, using current membership and existing code limits. The reply guarantees neither delivery nor recovery after a crash. A new request is the way to try again.

#### Scenario: H13 No membership wait
- **WHEN** an invited address, an unknown address and an invalid address request codes while the next stage is held before lookup
- **THEN** all three replies finish with matching status and body before release, with no lookup or mail yet
- **AND** after release only the active invitee gets a code, usable once after commit, even though the original request has ended

#### Scenario: H14 Membership changes or work is lost
- **WHEN** an invitee is removed after the answer but before lookup, or the process exits before an acknowledged request begins its transaction
- **THEN** no code or session results from that request and no pending request replays on restart
- **AND** an active invitee can ask again and sign in with the new code

## MODIFIED Requirements

### Requirement: Health and alert intake stay separate

The API root health response and `/livez`, `/readyz` and `/startupz` SHALL retain their public health semantics on local listeners. Alert intake SHALL require its existing source bearer or HMAC. The server SHALL ignore both retired operator file settings. People and sign-in calls require a ready API or all process, whether local or through the production HTTPS site.

#### Scenario: E10 Existing clients
- **WHEN** a caller without a session checks health, submits an alert with the correct source credential and tries to read both lists and follow live updates
- **THEN** health and intake respond as before but neither a source nor a retired operator credential allows protected calls or the stream
- **AND** a person session alone cannot submit an alert

#### Scenario: E11 Existing restrictions
- **WHEN** the server starts with obsolete operator settings pointing at unreadable or malformed files, or a caller requests a code on an unready or worker-only server
- **THEN** the obsolete settings neither prevent startup nor grant access, no file contents appear in diagnostics and the unready or worker process sends no code
