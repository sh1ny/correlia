# People and code sign-in

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Add identity and SMTP to the API process. |
| T2 State | Yes | People, first-admin claim and module tables. |
| T3 Concurrency | Yes | A claim can race another claim. Sign-in can race removal. |
| T4 Boundaries | Yes | New RPCs, migration, cookie and install inputs. |
| T5 Volume | Yes | Attempts and expired sessions accumulate. |
| T6 Risk | Yes | Admission, roles and private mail. |

TIER: FULL

## Context

Scope and estimates are in proposal.md. The owner approved this design and the build on 2026-12-22 and answered its open questions. The answers are recorded under Owner answers below.

- The API currently supplies a null authentication handler (`correlia_server/lib/server.dart:116-124`). All roles serve generated RPCs (`openspec/architecture.md:84-89`). The adapter starts Serverpod before Correlia schema steps (`correlia_server/lib/src/runtime/serverpod_adapter.dart:49-60`), so check `StartupState.isReady` (`correlia_server/lib/src/runtime/startup_state.dart:8-16`), not just an open socket.
- `correlia_server/lib/src/generated/protocol.yaml:1-29` lists 22 methods. `correlia_server/lib/src/endpoints/alert_console_endpoint.dart:10-34` checks local access for the reads and wake-ups. `correlia_server/lib/src/pipeline/operator_runtime.dart:134-179` guards separate machine calls. Do not remove those checks in this PR.
- `tool/evaluation/development.yaml:1-19` fixes HTTP ports and the allowed origin. `tool/evaluation/bundle/compose.yaml:33-39` and `tool/evaluation/bundle/compose.yaml:94-99` isolate the app with Postgres. `tool/evaluation/helper/credentials.go:36-41`, `tool/evaluation/helper/credentials.go:120-147` and `tool/evaluation/helper/credentials.go:274-312` define and validate private YAML, lock setup and validate existing inputs instead of filling new fields. `tool/evaluation/helper/main.go:173-191` stages that file. `tool/lib/src/setup.dart:43-74` keeps an existing local file. The demo supplies its own (`correlia_server/tool/demo/private_server.dart:265-267`).
- The 2026-12-22 throwaway check on `ecd9edd` demonstrated hashing in the Linux image, a fresh migration, a narrow endpoint and cookie calls and streams in Chromium, Firefox and WebKit. It did not demonstrate the limits, a populated upgrade or real delivery. Treat these external observations as inputs to verify, not shipped tests. Package observations below are assumptions until checked against pinned 4.1.0 at build time.

## Decisions

### D1: Use the module for proof and sessions

- **Choice:** Pin `serverpod_auth_idp_server` and `serverpod_auth_idp_client` at 4.1.0. Initialize `EmailIdpConfigFromPasswords` and `ServerSideSessionsConfigFromPasswords` before serving. Use only Correlia endpoints for code entry, never extend `EmailOtpIdpBaseEndpoint`. No JWT, registration endpoint or password. Set the six controls in A1. Use the module cookie with `secure: false` only on local HTTP. The evaluation origin is exactly `http://127.0.0.1:18082`, API `http://127.0.0.1:18080`. Keep the native development origin paired with its own API host and the demo's private origins. No wildcard or extra evaluation origin.
- **Rejected:** A custom code store or token protocol would duplicate verification and revocation. A provider endpoint would offer methods outside the brief.
- **Reversal cost:** high, stored sessions and client contract.
- **Important:** yes, binds future changes and changes sign-in.
- **Chosen by:** user (ownership, endpoint restriction, limits and HTTP condition). Server-side sessions are the tested module path.

### D2: Separate admission and authority from sign-in method

- **Choice:** Correlia owns the invitation and role. Use one stable person per module auth user. Resolve a method to that user, then load the active person by unique auth user ID for every protected call. Ignore all role claims in the session. A second provider may link to the same user later. Do not match an external identity by email or implement that provider now.
- **Rejected:** Roles on email accounts or session scopes would duplicate grants and keep stale authority.
- **Reversal cost:** high, stored identity.
- **Important:** yes, binds future providers and current-role checks.
- **Chosen by:** user (method-independent people and live role lookup).

### D3: Keep each operation in the existing server transaction API

- **Choice:** Use generated server-only models, normal Serverpod transactions and the module's transaction arguments. Serialize first claims on the single setup row and code operations and removal on the relevant person row. Code requests, code entry and both first-admin calls take that lock with `LockBehavior.noWait`. On a busy row, end the transaction immediately and give the ordinary acknowledgement or refusal. Removal and role changes wait for the lock. Use generated predicates or fixed SQL with bound values. No caller supplies a path, SQL fragment, SMTP destination server or sender.
- **Rejected:** Process-local flags lose authority on restart. A separate pool or SQL builder adds a second transaction owner.
- **Reversal cost:** low for the internal transaction layout.
- **Important:** no, implementation of the stated boundaries.
- **Chosen by:** agent

### D4: Keep delivery in the request

- **Choice:** Use one awaited SMTP library call through an injected sender. Only a fixed subject and plain body containing the code and its expiry go to one validated mailbox. Disable message and transport dumps. No detached work or use of the request session after return.
- **Rejected:** A queue, child process per message or retry worker would need separate delivery state for a short-lived code.
- **Reversal cost:** low for the sender implementation.
- **Important:** no, implementation of the requested mail callback.
- **Chosen by:** agent

### D5: Refuse to lose the last admin

- **Choice:** The last active admin cannot be removed or lose the admin role, by any call. `invite`, `changeRole` and `remove` first check with a plain read that the actor is a current active admin, and refuse anyone else before taking a lock. One statement then locks every active admin and the target person, in stable ID order. After the locks are granted, the transaction rechecks that the actor is still an active admin. For a removal or a demotion, it also checks that another active admin remains. Both checks read the locked rows. Locking only the actor and the target would not be enough: two admins who each demote themselves would lock different rows, and both would see the other as still an admin. The read before the lock keeps people without authority out of the queue, where each waiting call would hold a database connection.
- **Rejected:** Letting the last admin leave locks everyone out because setup never reopens. A separate lock row or a counter would add state for a check the existing rows can answer.
- **Reversal cost:** low, one check in one service.
- **Important:** yes, changes what an admin can do.
- **Chosen by:** user (2026-12-22) for the rule. The coordinator decided the read before the lock on 2026-12-22, after the design check found that a viewer could fill the connection pool. It is not an owner decision.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Order | Protect new calls first | One combined PR | medium | yes | user |
| S2 | Scope | Invite-only, local pilot | Open admission and custom infrastructure | high | yes | user |
| D1 | Proof | Module OTP, sessions and cookie | Custom auth or inherited email endpoint | high | yes | user |
| D2 | Role | Current person, independent of method | Session or provider grants | high | yes | user |
| D3 | Writes | Serverpod transactions | Local flags or separate database access | low | no | agent |
| D4 | Delivery | Await one SMTP send | Queue or process | low | no | agent |
| D5 | Last admin | Refuse removal or demotion, checked before and under row locks | Letting the last admin leave | low | yes | user |

### Owner answers (2026-12-22)

1. The owner approved the split into four pull requests, the role table and this plan.
2. The owner accepted the module's request limit for the local install. It counts per address, so a stranger who knows an invited address can cancel its code and use up its requests. Correlia builds no limiter of its own.
3. The first admin signs in with the installer token and an emailed code, as planned here.
4. The last active admin cannot be removed or lose the admin role, by any call, including two admins who remove or demote each other at the same moment. See D5.
5. After the pull request review, the owner accepted on 2026-12-22 that sign-in calls for many different addresses at once can fill the connection pool. No limit and no waiting line is built for it now. It must be fixed before other machines can reach Correlia (M10). See Risks / Trade-offs.

## Assumptions

These concern dependencies absent from the base checkout or runtime behavior the throwaway checks did not cover. Stop on contrary evidence. Do not add a workaround or change a limit without the owner.

- **A1:** In 4.1.0 the default `otpLoginVerificationCodeGenerator` gives six digits. Set `otpLoginVerificationCodeLifetime` to ten minutes, `otpLoginVerificationCodeAllowedAttempts` to five and `maxOtpLoginAttempts` to five per hour. Set `defaultSessionInactivityTimeout` to 12 hours and `defaultSessionLifetime` to seven days. The provider counts normalized addresses, replaces the prior request on acceptance, resets the count on success and calls the sender even for an unknown account. The module uses `package:clock`, updates last use at most once a minute, checks expiry when authenticating and derives cookie `Max-Age` from the lifetime. Read, not tested. D1, D4 and groups 3 to 5 depend on these.
- **A2:** `startOtpLogin`, `verifyOtpLoginCode`, `finishOtpLogin`, user and email creation and revocation accept the caller's transaction. The attempt counter commits separately. Finishing a verified request looks up the account at completion. Revocation deletes sessions and emits notifications. Test transaction boundaries, including the first-admin sequence, before relying on them in D2 and D3, groups 3 to 5.
- **A3:** A Serverpod start hook can restrict module connectors before serving and after dispatch rebuild. This was not part of the narrow-endpoint check. Verify the real registry, HTTP and WebSocket behavior before group 5. The evaluation helper can stage both new secrets and the app can reach a private local SMTP receiver. The earlier image used injected secrets and logged a test code instead. Verify in groups 2 and 6.

## Carried constraints

- **C1:** Roles belong to people, not login methods or sessions. Kind: invariant. Destination: ADR 0046.
- **C2:** No public account creation or password API. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Private email admission.
- **C3:** An accepted request replaces the last code, and successful sign-in resets the count. Kind: deliberate gap. Destination: spec: specs/code-sign-in/spec.md → Requirement: Code limits.
- **C4:** Only new calls are protected at this stage. Kind: deliberate gap. Destination: spec: specs/code-sign-in/spec.md → Requirement: Staged access.
- **C5:** Keep private mail inside the evaluation network. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Prepare sign-in without opening the installation.
- **C6:** Claiming setup closes it permanently. Kind: invariant. Destination: spec: specs/people/spec.md → Requirement: First admin.
- **C7:** Preserve the local HTTP cookie exception only while the console uses the same loopback site. Keep hashing out of health probes and prove it by signing in. Kind: deliberate gap. Destination: ADR 0046.
- **C8:** Bind every database value and never accept a file path for sign-in. No second pool, SQL builder, secret watcher or mail worker. Kind: rejected alternative. Destination: ADR 0046.
- **C9:** Removal cancels sessions and pending codes, not historical identity. Kind: invariant. Destination: spec: specs/people/spec.md → Requirement: Current membership.
- **C10:** At least one active admin remains once setup is claimed. Kind: invariant. Destination: spec: specs/people/spec.md → Requirement: Last admin.

## Diagrams (FULL)

T1. The API delegates authentication, never authorization.

```mermaid
flowchart LR
  Client --> API[Correlia API]
  API --> People[People and setup]
  API --> Auth[Serverpod auth]
  Auth --> Sender[Mail callback]
  People --> DB[(PostgreSQL)]
  Auth --> DB
  Sender --> SMTP[Local SMTP]
```

T2. Only a successful claim ends setup.

```mermaid
stateDiagram-v2
  [*] --> Unclaimed
  Unclaimed --> Pending: token and address
  Pending --> Pending: replace request
  Pending --> Unclaimed: restart before claim
  Pending --> Claimed: matching token and code commit
  Claimed --> Claimed: restart or people changes
```

T3. Serialize the race with removal. If removal owns the row first, entry is refused.

```mermaid
sequenceDiagram
  participant S as Sign-in
  participant P as Person row
  participant R as Removal
  S->>P: Lock active person
  R->>P: Wait for row
  S->>P: Commit code use and session
  P-->>R: Grant row
  R->>P: Disable person and revoke sessions in one commit
```

T4. Setup secrets never enter the image.

```mermaid
flowchart LR
  Setup --> Private[Private passwords]
  Private --> Stage[Runtime mount]
  Stage --> Auth[Auth module]
  Auth -->|HttpOnly cookie| Browser
  Browser -->|Cookie mode| API
  API -->|Current user ID| People
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Person, unique auth user ID, unique normalized email, role, active flag | People service | Persistent | Change role or deactivate, never for the last active admin. Reinvite by reactivating with an explicit role. | PostgreSQL |
| Fixed-key setup row, token digest, pending address and request ID, consumed state | First-admin service | Persistent | Replace pending proof on a new authorized request. Never reopen consumed state. | PostgreSQL |
| Auth user and passwordless email account | Module admin APIs | Persistent | Provision atomically with the person. No password. | PostgreSQL |
| Challenge, attempts and sessions | Auth module | A1 validity windows | Consume, expire or revoke. People service cancels pending email requests through the module model on removal. | PostgreSQL |
| Session cookie | Module | At most the session lifetime | Sign-out expires it. No browser role authority. | Browser holds proof only |
| Private hash peppers | Installer | Across upgrades | Generate once. No hot replacement. | Private runtime inputs |
| Outgoing code | Sender | One send | Drop after success or failure. | No local copy in Correlia |

### Proposed calls and transaction boundaries

Names and storage layout here are internal choices, not published contracts. Use the existing loopback, Host and Origin checks (`correlia_server/lib/src/console/console_access_policy.dart:7-20`) plus startup readiness for new calls. Use POST bodies, no secret query parameters, `logSessions: false` and typed refusals with no reflected input. Never log codes, mail bodies, session tokens or exceptions containing them. Only the installer token goes to the server log.

1. On local API/all startup after migration, create the singleton if absent. For unclaimed setup generate a fresh random 32-byte token, store only its digest and clear pending proof in the transaction. Print the token after commit. If interrupted before printing, restart to obtain a replacement. A consumed row stays consumed. D5 keeps at least one active admin after that. Use one current token across competing claims, not a process-local flag.
2. `firstAdmin.requestCode(token,email)` checks the digest under the setup row lock, taken with `noWait`, records the normalized address as the token holder's pending invitation, starts a module OTP and binds the returned ID. `firstAdmin.claim(token,email,code)` rechecks the digest, pending address and ID under the same nonwaiting lock. Verify that exact challenge, create the auth user and email account with `password: null`, insert the admin, mark setup consumed and call `finishOtpLogin` with the internal proof, all in one transaction. No `finishOtpRegistration`. No account or grant before verification. Do not expose a successful cookie on rollback. A new request for another address invalidates the old binding.
3. `people.invite(email,role)`, `changeRole(email,role)` and `remove(email)` require login. In the write transaction, refuse an actor who is not a current active admin with a plain read before any lock (D5). Then lock every active admin and the target person in stable ID order with one statement, then check the actor and the last-admin rule on the locked rows (D5). A change that would leave no active admin gets its own typed refusal. A duplicate active invite fails without silently changing roles. Create auth user, email account and person together. `me.get()` requires login and returns the person's stable ID, email and current role only. Never accept a caller-supplied actor. No session list or profile dependency.
4. `codeSignIn.requestCode(email)` normalizes by trimming and lowercasing. Validate one mailbox, excluding control characters and address lists. For an active person, lock the person with `noWait` and call `startOtpLogin`. If the row is busy or the person absent, return the same empty acknowledgement without sending. The callback authorizes only an active person or the token-approved pending address in this transaction. `codeSignIn.signIn(email,code)` locks the active person with `noWait`, giving the ordinary refusal if the row is busy, then resolves the unique current module request for that address and calls verify then finish in the transaction. Match the account to that person's auth user before issuing the session. Never send the completion proof or account-existence flag to the client. A bad, replaced, expired or unknown code has one refusal. The module records wrong attempts even on rollback. Do not lock its challenge row before verification.
5. Removal deactivates the person, deletes any pending OTP request for that address and calls `tokenManager.revokeAllTokens` for that auth user in the same transaction. An old code cannot return on reinvite. A role change updates only the person. Use the module's `status.signOutDevice` for sign-out. Restrict its registered connector to a signed-in active person. Deny `status.isSignedIn`, `status.signOutAllDevices` and `userProfileInfo.get`, as in the approved role table. Use `me.get` for restoration, not the optional profile or automatic status validation. Apply this small module policy at startup and on hot reload. Do not edit generated files by hand. Leave pre-existing storage and app access to step 3.

### Installation and migration

Generate one managed migration for both models and the module. Inspect the SQL for destructive changes and leave SQL-owned tables alone (`openspec/architecture.md:177-187`). Stop old writers before upgrading. Do not add a repair or restore path. Exercise both fresh schema creation and the previous populated release. `tool/evaluation/test/build-previous.sh:7-17` copies today's packaging into the previous checkout, so that fixture alone cannot prove an upgrade of yesterday's inputs. Include a literal pre-auth private-file fixture, with generated test values, alongside the populated upgrade test (`tool/evaluation/test/upgrade_test.dart:201-222`).

Generate `emailSecretHashPepper` and `serverSideSessionKeyHashPepper` privately for fresh development, test, demo and evaluation settings. For existing local YAML, keep the no-overwrite contract and give instructions to supply missing values in the relevant sections or via Serverpod's password environment. In the bundle, extend typed YAML, preflight and staging together. On explicit setup with a complete, validated old file set lacking both keys, atomically add the pair under the existing setup lock. Never regenerate existing values or repair a partial set. Preserve file permissions and every previous input. Startup alone never generates them.

Preserve PK27 (`openspec/specs/evaluation-packaging/spec.md:135-138`). The previous helper rejects the extra keys. Extend the existing upgrade instructions (`tool/evaluation/bundle/README.md:64-66`) to keep a private copy of `.private/` with the matching configuration and old bundle before new setup. If plugin work blocks the upgrade **before migration**, put that copy back with the previous files. In `tool/evaluation/test/upgrade_test.dart:602-629`, exercise setup, refusal, return with the previous release's own helper, completion of that work and successful new setup and startup. Do not use the substituted helper for this check or start an old image on migrated volumes. This is the existing refusal path, not a new restore feature.

Proposed mail setting: an installer-supplied local SMTP port and sender, not request parameters. Point the bundle at a receiver on private loopback. Supply a runnable local catcher recipe using the same network namespace, no published port and private mailbox access by the installer. No DNS, external SMTP or public inbox in this install. Native development can use a local relay. Missing mail must not break existing workloads. Report it to the installer without revealing invitation status. Do not require mail for server health.

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Setup or migration | Missing keys, partial input or failed migration prevents use | Supply valid inputs or correct the migration before starting | Repeat setup preserves valid values | Installer sees field or stage, not secrets |
| First admin | Bad token or incomplete proof | Use current token and request another code | Only one claim commits | Installer sees refusal |
| People | Duplicate invite, last-admin refusal or failed write | Transaction rolls back | Check resulting role before repeating an ambiguous write | Admin gets refusal or transport error |
| Mail | SMTP fails or connection closes | Roll back request, show same acknowledgement, log failure category | Request again within budget. A delivered but rolled-back code cannot sign in. | Operator, recipient |
| Session | Commit succeeds but reply is lost | Sign in again with email. No repeated setup. | New code required | Caller |
| Native hashing | Sign-in fails even when health passes | Correct the image. Prove a real login in the bundle check. | No automatic retry | Operator sees a sanitized failure |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| RPC input | Existing request cap (`tool/evaluation/development.yaml:16`), one address, one role, one fixed-size token or code | Reject malformed fields before sending | Existing request and database settings | Same indexed reads. No people scan. |
| OTP and SMTP | A1 per address, one current request per email, one message per accepted call | Generic reply, no extra send | Set finite library connection and send deadlines, cancel on failure | Module attempts need a second connection from the same pool. Same-person callers must not queue holding connections. Exercise more concurrent requests and entries for one address than pool slots. Assert all finish and intake accepts an alert during contention. Different addresses do exhaust the pool. The owner was asked and accepted it on 2026-12-22 for the local install (Risks / Trade-offs), so nothing bounds it now. Callers without admin rights never wait for the people locks. Known and accepted: one admin who sends nine or more people changes at once while an admin signs in can still fill the pool until a timeout. |
| People and setup | One setup row, one person per invited address | Reject duplicate active addresses | Existing transaction settings | Storage grows with invites. No list API. |
| Auth history | No total row cap. Expiry controls validity, not disk reclamation. | No new sweeper in this change | A1 | Rows accumulate with use. Review retention before wider deployment, not as a pilot load test. |

## Flow & State Gaps (FULL)

A losing claim finds the row busy or already consumed. If delivery succeeds before a failed commit, ask for a new code. Serialize sign-in, removal and reinvitation on the person. Revocation can notify before commit. A rollback may close a view early, but a new call must read committed state. A removal racing subscription is a step 3 concern because this PR leaves existing streams unchanged. No session cache or remembered sign-out. Two admins who remove or demote each other, or both themselves, queue on the same admin rows. The second one rechecks the committed state and is refused, for lost authority after a mutual change or by the last-admin rule after a self-departure, so one active admin always remains. Setup never reopens.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Consequence without it | Evidence to reconsider |
|---|---|---|---|
| Durable claim, row locks and unique keys | Yes | Two admins could claim the same setup, a concurrent login could survive removal or two admins could leave together | Module supplies equivalent admission |
| Narrow endpoints, active-person read and module restrictions | Yes | Uninvited registration or stale authority | Equivalent module policy |
| Local delivery and private setup upgrade | Yes | No code delivery in the isolated install or failure on existing data | Different approved network or install model |
| Sender-specific limiter, queue, custom pool, health probe, cleanup job | No | Known request disruption, storage growth and healthy-but-broken sign-in remain visible risks | Owner decision or applicable library setting |

## Risks / Trade-offs

- The module setting changes the number and window, not the key or code replacement. A stranger who can reach the local service can spend someone's requests and cancel a code. The owner accepted that risk on 2026-12-22 for the local install, with the module's reset on success. Review it before other machines can reach Correlia (M10).
- **Known limit: sign-in calls for different addresses can fill the connection pool.** The owner accepted it on 2026-12-22 for the local install.
  - **Cause:** each code request or sign-in holds one of the pool's ten connections and then needs a second one, because the module counts the attempt in its own transaction. The lock on the person turns away extra calls for one address only. When ten calls for different addresses hold every connection, each waits for a second one until the 15-second timeout, and alert intake waits too.
  - **Who can trigger it:** anyone who can reach the server and knows about ten invited addresses. It needs no session, and it can be repeated. Ten people who ask at the same moment can also cause it by accident.
  - **Measured on `0ef3ef03`, code requests sent at once:** with 5 addresses all finished in 0.2 seconds, 5 mails arrived and an alert was accepted in 24 ms. With 12 addresses they took 15 seconds, no mail arrived and the alert was accepted after 14.9 seconds.
  - **Must be fixed before other machines can reach Correlia (M10).** A larger pool only moves the number.
- Keep existing health behavior even if Argon2 fails. A real login, not a green health check, proves the image works. The module's minute-granularity activity updates can shorten apparent idle time by up to a minute. Test that behavior rather than adding a second clock.
- The console design calls for an emailed code after the setup token. The log-only token path matches that screen. The first-use wizard is not part of these PRs.

## ADRs

- **In force:** 0001, 0002, 0009, 0014, 0035, 0042 and 0044. Keep network isolation, physical upgrade rules and historical actors. M4's single `accounts-and-sign-in` entry (`openspec/roadmap.md:64-70`) becomes four entries, 1a to 1d, edited on this branch. Later references mean completion of 1d, not this PR.
- **To record during apply:** ADR 0046, or next free number, plus architecture index and affected sections. Supersede only ADR 0009's optional domain admission, log **and** command, dependence on scopes for authority and every-write audit timing (`docs/adr/0009-identity-and-access.md:15-33`). Invite only, log token, current people table, audit in M4b. Keep machine intake and future OIDC. `docs/plan/milestones.md:225-232` also lists session administration and audit, outside this brief. Step 3 replaces the machine-only operator rules of 0035 and 0042 and the anonymous console expectation of 0044 and PK3. Preserve existing ledger attribution. Do not change those rules prematurely.

## Open Questions

None. The owner answered them on 2026-12-22 (Owner answers above). This plan uses only the published module settings, with no second limiter.
