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

### Requirement: Health and alert intake stay separate

The API root health response and `/livez`, `/readyz` and `/startupz` SHALL retain their public health semantics on local listeners. Alert intake SHALL require its existing source bearer or HMAC. The server SHALL ignore both retired operator file settings. People and sign-in calls require a ready API or all process, whether local or through the production HTTPS site.

#### Scenario: E10 Existing clients
- **WHEN** a caller without a session checks health, submits an alert with the correct source credential and tries to read both lists and follow live updates
- **THEN** health and intake respond as before but neither a source nor a retired operator credential allows protected calls or the stream
- **AND** a person session alone cannot submit an alert

#### Scenario: E11 Existing restrictions
- **WHEN** the server starts with obsolete operator settings pointing at unreadable or malformed files, or a caller requests a code on an unready or worker-only server
- **THEN** the obsolete settings neither prevent startup nor grant access, no file contents appear in diagnostics and the unready or worker process sends no code

### Requirement: Local production sign-in
Both ordinary code methods SHALL require POST in every mode before checking Origin. Production `api` and `all` processes SHALL run first-admin setup under the `people` rules. Workers SHALL NOT issue installer tokens. In production a present Origin on either method SHALL be one value in Serverpod `allowedOrigins` even without cookie mode. Native POSTs MAY omit Origin. Browser sessions SHALL use host-only HttpOnly cookies with SameSite=Lax and Path=/, with Secure off only for local HTTP.
#### Scenario: LP6 Claim across restarts
- **WHEN** an unclaimed production server restarts and the installer tries the old token, then the new one
- **THEN** the old token sends no mail and cannot claim, the new token and matching mailed code sign in one admin, and only the installer token may appear in the private log
- **AND** after another restart setup stays closed, no token appears and the same admin can sign in by email
#### Scenario: LP7 Reject an untrusted page
- **WHEN** a caller sends a wrong or duplicate Origin to `codeSignIn.requestCode` or `codeSignIn.signIn` in production, with or without the cookie marker
- **THEN** the call fails before code work, sends no mail, creates no session and leaves a valid code usable, even if the first of two values is allowed
- **AND** a request to either method that is not a POST is refused the same way, with or without an Origin
#### Scenario: LP8 Use the configured origin
- **WHEN** the installer replaces the allowed list and a caller requests and exchanges a code
- **THEN** only the replacement origin works for the page, the former origin fails, and a native client without Origin can still sign in
- **AND** a page without cookie mode cannot exchange a code even from the allowed origin
#### Scenario: LP9 Local browser session
- **WHEN** an invited person signs in from `http://127.0.0.1:18082` in cookie mode
- **THEN** the response grants credentialed access to that origin, sets the local cookie without Secure for at most seven days and exposes no usable session token in the body
- **AND** the cookie works for an incident read and live updates, a foreign origin fails on cookie calls and stream opening, and signing out this device invalidates the cookie

### Requirement: Four active sign-in calls
Each API-serving process SHALL admit at most four unfinished calls across ordinary code request, sign-in, first-admin request and claim, including all dispatch forms and work whose caller has left. Serverpod may first look up a supplied session. A full process SHALL refuse further work without queuing it, looking up membership, opening a sign-in transaction or consuming proof. Setup and exchanges SHALL still wait for their result when admitted.

#### Scenario: H10 Intake during a rush
- **WHEN** twelve different invited addresses request codes and the first four deliveries remain held
- **THEN** all twelve ordinary calls get the same normal answer, only four deliveries start, and a valid alert is accepted and recorded before any delivery is released
- **AND** releasing the four finishes just those four, and a fresh request from another invitee can obtain a working code

#### Scenario: H11 One limit across calls
- **WHEN** four mixed calls hold the places and new calls arrive by path, query and body
- **THEN** an ordinary request gets the same empty success but no mail, setup reports a generic failure rather than a bad token, and both exchanges give their usual refusal
- **AND** none starts a sign-in transaction or sends mail, grants a session, consumes an attempt or invalidates a code, and after release a retry with valid proof succeeds

#### Scenario: H12 Finish before reuse
- **WHEN** a caller disconnects during work or a send, transaction or session fails
- **THEN** no place is reused while its work is still running, and after cleanup exactly the freed capacity is available again, without a second failure reply or disclosure in logs

### Requirement: Acknowledge ordinary requests before lookup
After request and access checks the ordinary code request SHALL return the same empty success before membership lookup, code work or mail. Only admitted work proceeds, using current membership and existing code limits. The reply guarantees neither delivery nor recovery after a crash. A new request is the way to try again.

#### Scenario: H13 No membership wait
- **WHEN** an invited address, an unknown address and an invalid address request codes while the next stage is held before lookup
- **THEN** all three replies finish with matching status and body before release, with no lookup or mail yet
- **AND** after release only the active invitee gets a code, usable once after commit, even though the original request has ended

#### Scenario: H14 Membership changes
- **WHEN** an admin removes an invitee after the answer but before lookup
- **THEN** that request produces no code or session
