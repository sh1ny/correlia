# code-sign-in Specification

## Purpose
Let invited people prove control of their email and end access when they sign out or their session expires.

## Requirements

### Requirement: Private email admission
Correlia SHALL answer ordinary code requests alike regardless of invitation or delivery. Only invited addresses SHALL receive sign-in mail. Codes SHALL never appear in logs. The public email API SHALL offer only requesting and entering a code, with no registration, password operations or account discovery.

#### Scenario: E1 Same reply, different mail
- **WHEN** an invited person and a stranger request a code, including requests with surrounding spaces and mixed case
- **THEN** the status and response body match, only the invited mailbox receives a six-digit code, and neither server nor delivery logs contain the code

#### Scenario: E2 Delivery fails
- **WHEN** the mail receiver rejects a message or cannot be reached
- **THEN** the ordinary reply still matches an unknown address, the operator sees a delivery failure without the message or code, and no session starts

#### Scenario: E3 No other admission route
- **WHEN** callers ask for account discovery, registration, password login, password reset or a direct provider completion, or enter a code for an uninvited address
- **THEN** none reveals membership, creates an account or grants a session

### Requirement: Code limits
A code SHALL work once for its address for ten minutes with at most five tries. The address has five requests in a rolling hour. A new accepted request replaces its previous code. A completed sign-in clears the address's request count.

#### Scenario: E4 Use a code once
- **WHEN** Sam enters the correct code after two minutes on the fifth try and repeats it
- **THEN** only the first correct entry grants a session

#### Scenario: E5 Exhaust or expire
- **WHEN** Sam enters the correct code after five wrong tries or first enters an unused code ten minutes and one second after issue
- **THEN** both attempts fail without a session

#### Scenario: E6 Request limit
- **WHEN** two callers request codes for one invited address five times in total within an hour and then request a sixth
- **THEN** the sixth sends nothing, the previous codes have been replaced, and the fifth still works
- **AND** after successful sign-in a new request sends mail, and a separate exhausted address becomes eligible again as requests age out

### Requirement: Browser sessions
The browser SHALL use a host-only HttpOnly session cookie for calls. Script SHALL receive no usable session token. The server SHALL end the session on sign-out, after 12 idle hours or after seven days in total. A missing, revoked or expired session SHALL grant no access to protected calls.

#### Scenario: E7 Reload and sign out
- **WHEN** an invited person signs in from the evaluation origin, reloads and then signs out
- **THEN** the cookie has a seven-day maximum age, the browser can read its own person's details after reload, and the former session no longer authorizes that read after sign-out
- **AND** neither the response body nor page script has the session secret

#### Scenario: E8 Idle and absolute expiry
- **WHEN** a person returns after 13 hours without a call or makes hourly calls through seven days and then calls again beyond day seven
- **THEN** both sessions are refused, whereas a call after eleven idle hours within the lifetime succeeds

#### Scenario: E9 Missing proof
- **WHEN** a caller has no session, uses a machine credential as a person, or sends a cookie from a disallowed browser origin
- **THEN** the server returns no person details and permits no people changes

### Requirement: Staged access
Introducing sign-in SHALL leave existing console reads, streams, machine operations, health checks and alert intake under their existing access rules until the enforcement changes. New people and sign-in calls SHALL serve only on a ready local API or all process.

#### Scenario: E10 Existing clients
- **WHEN** an existing local client opens the lists and their live updates without signing in and an authorized machine submits an alert or calls its operator API
- **THEN** the reads and stream succeed and the machine retains its former permissions without becoming a person

#### Scenario: E11 Existing restrictions
- **WHEN** an unauthorized machine requests an operator action or a caller requests a code on an unready or worker-only server
- **THEN** the server refuses the request without changing an incident or sending mail
