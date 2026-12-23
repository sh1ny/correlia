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

Only the two operator APIs SHALL move from machine credentials to person sessions at this stage. Other local reads, live updates, health checks and alert intake SHALL retain their existing access rules. People and sign-in calls SHALL serve only on a ready local API or all process. The server SHALL ignore both retired operator file settings and SHALL NOT use them to grant access.

#### Scenario: E10 Existing clients
- **WHEN** a local client without a session opens both lists and follows live updates, checks health and submits an alert with the correct source credential
- **THEN** the reads, stream, health checks and intake succeed without identifying a person, but neither a source credential nor a retired operator credential allows operator calls
- **AND** a person session alone cannot submit an alert

#### Scenario: E11 Existing restrictions
- **WHEN** the server starts with obsolete operator settings pointing at unreadable or malformed files, or a caller requests a code on an unready or worker-only server
- **THEN** the obsolete settings neither prevent startup nor grant access, no file contents appear in diagnostics and the unready or worker process sends no code

### Requirement: Private mail settings
Correlia SHALL use only installer settings for sign-in mail. Setting any of `CORRELIA_SMTP_HOST`, `CORRELIA_SMTP_USERNAME` or `CORRELIA_SMTP_PASSWORD_FILE` SHALL require all three plus `CORRELIA_SMTP_PORT` and `CORRELIA_SMTP_SENDER`. Correlia SHALL read the password only from the private file at startup. Invalid settings SHALL disable only mail, never select another destination.

#### Scenario: E12 Local catcher
- **WHEN** only the port and sender are set for the development or demo catcher
- **THEN** a plain catcher on that port at `127.0.0.1` receives the code without a login, including with sender `correlia@localhost`
- **AND** an offer of STARTTLS does not by itself prevent delivery. A TLS upgrade still requires a trusted certificate for `127.0.0.1`.

#### Scenario: E13 Private password
- **WHEN** the server starts with all five settings, plain ASCII credentials and a readable regular password file owned by the process user with mode 0600 or stricter
- **THEN** it uses the one nonempty password line, excluding an optional final line ending, and picks up a replacement only after restart

#### Scenario: E14 Invalid settings
- **WHEN** a required setting is missing or blank, the port or sender is invalid, or the password file is unreadable, a final symlink, not regular, wrongly owned, too permissive, over 4096 bytes including the line ending, empty, multiline or not plain ASCII
- **THEN** the server starts without sending mail even if a catcher is listening, and one startup diagnostic names the faulty setting without its value

### Requirement: Authenticated submission
For remote delivery of ordinary sign-in and first-admin codes, Correlia SHALL connect directly to the configured host. It SHALL use TLS from the start on port 465 and require STARTTLS on every other port. It SHALL verify the certificate chain and configured host name before sending credentials, and require successful authentication before sending the envelope or message. No failure SHALL trigger a plaintext or local retry.

#### Scenario: E15 Submit a code
- **WHEN** the configured server accepts a login over verified TLS on 465 or after STARTTLS on 587 or a custom port
- **THEN** it receives one message from the configured sender for the admitted address with the matching six-digit code, only after login succeeds

#### Scenario: E16 No trusted channel
- **WHEN** the server omits or rejects STARTTLS, fails the handshake, presents an untrusted certificate or presents one for another host
- **THEN** Correlia sends no credentials, envelope or message

#### Scenario: E17 No successful login
- **WHEN** the encrypted server omits supported password authentication or refuses the login
- **THEN** Correlia sends neither an envelope nor a message even if that server would accept anonymous mail

### Requirement: Delivery wait and privacy
Correlia SHALL give each local or remote send one 15-second wait, with no shorter deadline for individual replies. Mail failures SHALL produce only a fixed diagnostic category and preserve the ordinary request reply. Correlia SHALL keep addresses, codes, login details, message text and server replies out of its delivery logs and errors, including after the wait ends.

#### Scenario: E18 Timely delivery
- **WHEN** the mail server accepts the message within the wait and the request commits
- **THEN** the matching code can sign the person in under the existing code limits and no delivery failure appears

#### Scenario: E19 Timeout and late completion
- **WHEN** a local or remote send is still pending at the limit
- **THEN** the request stops waiting, reports the existing timeout category to the operator and rolls back the new code request
- **AND** a later success cannot commit that request or extend a code's life, and a later error causes no unhandled exception or second diagnostic

#### Scenario: E20 Private failure
- **WHEN** a server refuses login or mail and echoes private values in its reply
- **THEN** the ordinary caller gets the same status and body as an unknown address, no session starts, and the operator sees the failure category without the echoed values
