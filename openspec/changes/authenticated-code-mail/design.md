# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Startup, the sign-in callback and the sender lead to an external server. See Context. |
| T2 State | No | The same request transaction owns the code. No new store or delivery state machine. |
| T3 Concurrency | Yes | The remote send can finish after the caller stops waiting. |
| T4 Boundaries | Yes | The password file and SMTP cross the process boundary. |
| T5 Volume | Yes | Stalled TLS handshakes can accumulate. |
| T6 Risk | Yes | The connection carries a password and a sign-in code. |

TIER: FULL

## Context

See [the proposal](proposal.md) for scope. Paths below `lib/` and `test/` are relative to `correlia_server/`.

- `lib/server.dart:145-150` gives workers no sender. Other roles read the environment. `lib/src/people/sign_in_mail.dart:67-81,86-105` selects loopback and sends one text message. `tool/evaluation/bundle/compose.yaml:108-109` supplies the two local settings.
- `lib/src/people/sign_in_mail.dart:47-48,106-116,135-166,174-187` sets the limits and aborts a plain socket. That wrapper also refuses STARTTLS, as `docs/sign-in.md:14` promises. It cannot own a socket after an upgrade.
- `lib/src/people/sign_in_module.dart:23-30,38-46` sets the code lifetime, checks admission, awaits delivery, logs a category and rethrows. `lib/src/people/sign_in_runtime.dart:33-44` skips duplicate reports. Both requests pass their transaction to the module in `lib/src/people/code_sign_in.dart:18-30` and `lib/src/people/first_admin.dart:63-93`.
- Both exchanges check the current request with Serverpod, using one time for verification and completion. See `lib/src/people/code_sign_in.dart:48-59,87-99` and `lib/src/people/first_admin.dart:106-119`. The expiry cases in `test/db/code_limits_test.dart:61-73` and `test/db/first_admin_test.dart:102-107` use the code after ten minutes and one second.
- Protect against a network peer stripping STARTTLS or presenting the wrong certificate, a server accepting anonymous mail, and private values appearing in diagnostics. Trust the installer, the machine and the intended server with the data each needs. A compromised host, a malicious trusted administrator and keeping a stalled mail server healthy are outside this change.

## Decisions

### D1: Select the connection at startup

- **Choice:** Use the five `CORRELIA_SMTP_` settings in E12 to E15. Only absence of all three new keys selects local mode. Presence includes an empty value. Use `HOST` as a bare host name or address, not a URL. Require a port in 1 to 65535, one sender mailbox and a nonblank username. Reject line breaks and NUL in these fields. Preserve the local sender in E12. Port 465 alone selects implicit TLS. All other remote ports require STARTTLS, including 2525. Tell operators that implicit TLS on other ports is unsupported.
- **Rejected:** A security switch would add a sixth setting and allow contradictory instructions. The port rule covers both standard modes.
- **Reversal cost:** medium
- **Important:** yes, the keys and port rule bind future installs.
- **Chosen by:** agent, the coordinator. Present this choice to the owner before build approval.

### D2: Load the password with the other private inputs

- **Choice:** Await `SmtpSignInMail.fromEnvironment` on the non-worker branch only. Use `readBootstrapFile` with `private: true` and E14's byte cap. It checks the opened file, including its type, mode, owner and size. See `lib/src/ingest/bootstrap.dart:795-811` and `lib/src/ingest/private_bootstrap_file.dart:59-74,87-110`. Decode UTF-8, remove at most one final LF or CRLF, preserve spaces and reject an empty result or remaining CR, LF or NUL. Clear the byte buffer in `finally`. On invalid input log the setting name once, never the path, value or exception, and return `NoSignInMail`.
- **Rejected:** A raw password variable exposes the secret in the environment. Rereading on each request adds file access inside the transaction. Restart to rotate instead.
- **Reversal cost:** medium
- **Important:** yes, operators supply the file and must restart after changing it.
- **Chosen by:** agent, the coordinator, for the format and failure policy. The approved scope requires a private file.

### D3: Use one library send

- **Choice:** Keep the existing message and callback. Use the pinned `mailer` in `correlia_server/pubspec.yaml:20`. For remote mail pass the original host string, port, both credentials, `ssl` from D1, `allowInsecure: false` and `ignoreBadCertificate: false` to `SmtpServer`. Let the library negotiate LOGIN or PLAIN on the verified connection. Keep `_Connection` and `_PlainSocket` local only. Do not route library protocol logs to server output.
- **Rejected:** Checking credentials on a separate connection would not prove login on the sending connection. Deleting the local hook would permit the STARTTLS exchange the catcher currently refuses.
- **Reversal cost:** low
- **Important:** no, this uses the existing dependency and preserves the local behavior.
- **Chosen by:** agent

### D4: Stop waiting without cancelling remote mail

- **Choice:** Pass the existing five-second limit to `send` for TCP connection and SMTP replies. Apply `Future.timeout` with the E19 limit to the whole remote send. Do not return the source future on timeout. Report `the mail server did not answer in time` as in `lib/src/people/sign_in_mail.dart:117-122`. Map handshake, connection, login and other delivery failures to fixed categories at the sender boundary. Never include a library error or SMTP reply. Do not attach a second completion handler that logs or changes request state.
- **Rejected:** `mailer` has no public abort handle for an active `send`. An isolate per message would add lifecycle management solely to stop late mail. A late result cannot commit a failed request.
- **Reversal cost:** low
- **Important:** yes, a person may receive an unusable code and a stalled TLS handshake can keep one socket open per attempt until the connection dies.
- **Chosen by:** agent, the coordinator, not the owner. Recommend accepting that trade-off instead of adding cancellation machinery.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Mail | Direct TLS and local catcher | Relay or custom SMTP | medium | yes | user |
| S2 | Scope | Outgoing mail only | Combine with deployment and access | medium | yes | user |
| D1 | Settings | Five keys, implicit TLS only on 465 | Security switch | medium | yes | agent, coordinator |
| D2 | Password | One private line at startup | Raw variable or per-send read | medium | yes | agent, coordinator |
| D3 | Send | One authenticated connection | Separate login check | low | no | agent |
| D4 | Timeout | Stop waiting, allow late completion | Isolate per send | low | yes | agent, coordinator |

## Assumptions

- **A1:** Correlia can use the pinned library for E15 to E17 and Dart's timeout for E19 without leaking late errors. A disposable loopback probe passed both TLS modes, both certificate failures, absent AUTH, a refused login and a late rejection in each mode, plus omitted and refused STARTTLS. The child exited cleanly with empty stderr. The probe did not exercise Correlia's future settings or logging. Repeat those checks in task 2.1 before D3 and D4. See [SmtpServer](https://pub.dev/documentation/mailer/7.3.1/smtp_server/SmtpServer-class.html), [send](https://pub.dev/documentation/mailer/7.3.1/mailer/send.html) and [Future.timeout](https://api.dart.dev/dart-async/Future/timeout.html).

## Carried constraints

- **C1:** Partial remote settings never select the catcher. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Private mail settings
- **C2:** Check TLS and the host before login, then require login before the envelope. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Authenticated submission
- **C3:** A remote timeout ends the wait, not the send or the socket. Kind: deliberate gap. Destination: doc comment: correlia_server/lib/src/people/sign_in_mail.dart SmtpSignInMail.sendCode
- **C4:** Late failures never reach operator logs or the caller a second time. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Delivery wait and privacy

## Diagrams (FULL)

T1. The two requests share one sender.

```mermaid
flowchart LR
  Startup --> Sender
  Request[Code request or first admin] --> Callback --> Sender
  Sender --> Mailer[mailer] --> Server[Configured server or catcher]
```

T3. The wait can end before SMTP does.

```mermaid
sequenceDiagram
  participant R as Request transaction
  participant S as Sender
  participant M as Mail server
  R->>S: Send code
  S->>M: Submit once
  alt Accepted in time
    M-->>S: Accepted
    S-->>R: Return and allow commit
  else Wait expires
    S-->>R: Report timeout and roll back
    M-->>S: Late result has no effect on request
  end
```

T4. Only the authenticated path gets credentials.

```mermaid
flowchart LR
  Settings --> Choice{Any remote key?}
  Choice -->|No| Local[Loopback only]
  Choice -->|Yes| Check[Validate all five settings]
  File[Private file] --> Check
  Check -->|Valid| TLS[Verify TLS and host] --> Login --> Mail
  Check -->|Invalid| Disabled[No mail]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation or rebuild | Authority |
|---|---|---|---|---|
| Settings and password | Installer | Until replacement | Restart reloads them | Environment and private file |
| Loaded sender | Startup | Process | Rebuild at start | Immutable startup values |
| Code and admission | Request transaction | Existing code limits | Commit, rollback, replacement or expiry | PostgreSQL |
| Socket and send | `mailer` for remote mail | One attempt | Completion or disconnection | Live connection |
| Wait result | Sender | One call | First result or timeout wins | Returned future |

## Failure & Visibility (FULL)

| Component | Failure | Recovery and retry | Who finds out |
|---|---|---|---|
| Settings | Invalid input disables mail | Correct it and restart | Operator sees the key name |
| Submission | TLS, login, recipient or connection fails | No automatic retry. Correct the cause and request another code | Operator sees only a category. Ordinary reply stays the same |
| Request | Timeout, failed commit or process exit after submission | A message can arrive without a committed request. Ask for a new code within existing limits | Operator sees timeout or transaction failure. A crash may leave no delivery result |

## Resource Bounds (FULL)

| Resource | Bound and action | At 10x and 100x |
|---|---|---|
| File and password | E14 rejects oversize input. Keep one startup value | No per-request file reads |
| Message | One recipient, one fixed text body with a six-digit code. See `lib/src/people/sign_in_mail.dart:85-93` and `lib/src/people/sign_in_runtime.dart:53-59` | One send per admitted request. No queue or retry |
| Remote work | D4 bounds waiting, not handshake lifetime or total sockets | Ten or a hundred stalled attempts can retain as many sockets. No new cap here. Concurrent requests can already occupy the database pool, as `docs/adr/0046-people-roles-and-code-sign-in.md:50-54` describes |

## Flow & State Gaps (FULL)

Delivery is not atomic with the database. A timeout rolls back the new request, including its replacement of any earlier code. A late message cannot restore that request. Entering stale digits against a newer request can consume one of its five tries. Serverpod checks elapsed time since issue at use, never since receipt. Neither restarting nor replacing a password resends mail.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason and when to reconsider |
|---|---|---|
| Private input checks and strict TLS | Reuse | A partial configuration could otherwise expose credentials or codes. Stop if the library cannot enforce the order. |
| Local socket hook | Keep | E12 still requires refusal. Revisit only if the catcher contract changes. |
| Remote cancellation, queue, retry or worker | No | No guaranteed delivery requirement. Revisit cancellation if retained connections cause operational harm. |
| Sign-in concurrency limit | No | #148 owns it before remote access. This change opens no listener. |

## Risks / Trade-offs

- A late message can mislead someone. Explain the timeout and recommend requesting a fresh code rather than trying old messages.
- A mail server may echo private data. Test failure categories and captured output with distinct fake values, including after timeout.

## ADRs

- **In force:** 0009 and 0046 for admission, redaction and one awaited send, 0014 for Linux tests, 0044 for evaluation isolation.
- **To record during apply:** None. The mail settings belong to `code-sign-in`. No change to who owns identity, sessions or deployment.
