# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Clients, session module, two endpoints and the database (Context) |
| T2 State | Yes | New actor values in retained activity, notes, ownership and receipts (D2) |
| T3 Concurrency | Yes | A role change can commit between calls. A second request can race the first receipt (D1, D2) |
| T4 Boundaries | Yes | Native authentication and installation inputs change (D3) |
| T5 Volume | Yes | Queue pages and history (Resource Bounds) |
| T6 Risk | Yes | Private notes and permission to change retained work (I2, Q2) |

TIER: FULL

## Context

See `proposal.md` for scope and size. Paths starting in `lib/`, `schema/`, `test/` or `tool/demo/` below are relative to `correlia_server/`.

- `lib/src/generated/protocol.yaml:8-12,23-31` lists `deadLetter.list`, `replay`, `replayBatch`, `status` and `incidentOperator.acknowledge`, `unacknowledge`, `close`, `merge`, `split`, `link`, `addNote`, `listNotes`. Those are the only two consumers of the checks at `lib/src/pipeline/operator_runtime.dart:168-199`: `lib/src/endpoints/dead_letter_endpoint.dart:49-55` and `lib/src/endpoints/incident_operator_endpoint.dart:126-138,144-155,232-245`. No new RPC.
- `lib/server.dart:143-151` initializes sign-in. `lib/src/endpoints/me_endpoint.dart:8-22` combines required login, no session logging, local access and the current person. `lib/src/people/sign_in_runtime.dart:16-28` and `lib/src/console/console_access_policy.dart:9-21` check readiness, development/test, api/all, peer, Host and Origin. `lib/src/people/people.dart:12-24` resolves `session.authenticated.authUserId` to one active row. `lib/src/models/person.spy.yaml:6-13` distinguishes the person's own UUID, unique module ID, address, role and active flag.
- The deployment conflict is real: `openspec/architecture.md:167-172` still describes separate credentials. `openspec/roadmap.md:212-222` and `docs/plan/milestones.md:249-250,288-289,416-417` defer retirement to M4b. Correct those forward references during apply. Leave the historical decision record alone. API keys still wait for M4b.

## Decisions

### D1: Check admission once for each operator call

- **Choice:** Require login at both endpoints. For every decoded call, including reads, continuations and retries, run the local check, read the active person, then allow `PersonRole.incidentOperator` and `admin` and deny `viewer` (`lib/src/models/person_role.spy.yaml:3-9`). Use the authenticated person only. The read decides admission. A change committed before the next call applies to that call. Work already admitted can finish.
- **Rejected:** Session scopes or a remembered result would let someone keep operating after demotion. No person lock around the work: the requirement is the next call, not cancelling a call in progress.
- **Reversal cost:** high, affects every caller.
- **Important:** yes, binds the access boundary.
- **Chosen by:** user

### D2: Separate person attribution from every old machine ID

- **Choice:** Use the stable person ID in a disjoint namespace wherever an action names its actor. Leave old records and receipt keys alone. Use the existing operator activity kind for people.
- **Rejected:** Reassigning old actions to accounts would invent authors. An email or bare UUID is unsafe: addresses identify mailboxes and a UUID starting with a letter can be a valid old machine name (`lib/src/pipeline/operator_runtime.dart:27`).
- **Reversal cost:** high, retained history and retry identity.
- **Important:** yes, binds stored identity.
- **Chosen by:** user

Implementation proposed for approval: format the reference once as `person:<canonical lowercase PersonRow.id UUID>`. The colon is outside the old alphabet. The text columns and `(actor_ref,request_id)` key take it without a schema change (`schema/0002_activity.sql:9-10`, `schema/0025_incident_operator.sql:23-40`). Pass that value through the actor argument, not through the request hash. `lib/src/incident/incident_operator_repository.dart:119-125,148-169` keys the receipt and saves the result. `lib/src/incident/incident_writer.dart:455,496,566-571,644-652` binds the owner, closer, author and operator activity. Merge sets the closer too (`lib/src/incident/incident_operator_writer.dart:262-269`). Change the literal `machine` to `operator` for new replay activity only (`lib/src/pipeline/queue_operations.dart:478-495`). No new lookup to display old references. Keep private data out of output copies and public feeds. Only existing owner and author fields show the reference.

### D3: Use ordinary code sign-in for native clients

- **Choice:** Replace both machine paths at once. A person uses a mailbox and the module session. A headless run needs the same proof. An existing install must prepare mail and a person before relying on maintenance after upgrade.
- **Rejected:** Leaving a special header, setup file or demo exemption would defeat removal. A permanent unattended credential would be a separate feature.
- **Reversal cost:** high, existing installations and tools must change.
- **Important:** yes, changes installation and caller behaviour.
- **Chosen by:** user

### D4: Reuse the two existing endpoint entry paths

- **Choice:** Keep `OperatorRuntime` as the per-pod home for the secret store and incident probes. Give its two callers a shared asynchronous person check using D1 and a single actor formatter. Preserve each API's own denial for an authenticated viewer. Let the module refuse missing or invalid sessions. Keep `logSessions` off and do not echo failed requests. Keep domain error mapping separate from denial.
- **Rejected:** A second authentication middleware, role registry or base endpoint would duplicate `requireLogin` and `People.current`. Login alone cannot test a current application role.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

Await this before domain parsing, lookup, selection, receipt reads or writes at the four entry points in Context. Framework decoding can reject a malformed call earlier. Do not promise the old header error for it. Never take an actor or role from request fields, header claims or scopes. Bind all caller values. No call accepts a disk path. Remove the operator file readers, digest and overlap checks, middleware, both constructor paths and their registry wiring (`lib/src/pipeline/operator_runtime.dart:16-38,128-166,188-199`, `lib/src/runtime/registry.dart:41-45,53-67`). Preserve ingress lookup and the queue's original signing-key check. Update affected generated comments through generation only.

### D5: Reuse local mail and short-lived clients

- **Choice:** Use the run's private SMTP receiver for the demo and the installer's mailbox for maintenance. Use generated clients in Dart. Ship a small executable recipe using the Python 3 standard library on the maintenance host. The lab can use the same local code exchange. No new service or image dependency.
- **Rejected:** Shell commands that print the token or put it in curl arguments expose the session. A daemon to refresh it would own another lifetime. Standard HTTP and JSON plus the existing mail facilities suffice. The only application logic is exchanging Correlia's two messages, selecting the requested operation and closing that session.
- **Reversal cost:** low, replaceable client examples.
- **Important:** no
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Both operator APIs together | Fallback or all reads now | high | yes | user |
| S2 | Pilot | Existing local boundary | Extra infrastructure and remote access | medium | yes | user |
| D1 | Admission | Read person per call | Cached permission | high | yes | user |
| D2 | Actor | Distinct person ID | Rewrite or bare UUID | high | yes | user |
| D3 | Proof | Module session | Machine exemption | high | yes | user |
| D4 | Integration | Shared runtime check | New middleware | low | no | agent |
| D5 | Clients | Existing mail and local recipe | Exposed token or daemon | low | no | agent |

## Assumptions

None.

## Carried constraints

- **C1:** Check current operator authority before every incident result, including a retry. Kind: invariant. Destination: spec: specs/incident-operator-api/spec.md → Requirement: Authorize incident calls by current person
- **C2:** Keep `person:` references disjoint from machine names across writers. Never re-key historical receipts. Kind: invariant. Destination: ADR 0047
- **C3:** Queue replay selections convey no authority. Kind: invariant. Destination: spec: specs/dead-letter-operations/spec.md → Requirement: Authorize queue calls by current person
- **C4:** Retired files grant nothing. Pending plugin work belongs to its matching release. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Maintain queues as a signed-in person
- **C5:** Anonymous local reads continue for now. Intake always needs its own credentials. Kind: deliberate gap. Destination: spec: specs/code-sign-in/spec.md → Requirement: Staged access
- **C6:** Never create an unattended machine fallback in the demo. Kind: rejected alternative. Destination: spec: specs/dead-letter-operations/spec.md → Requirement: Authorize queue calls by current person

## Diagrams (FULL)

T1. The endpoint asks about the person, not the client.

```mermaid
flowchart LR
  Client --> SessionModule --> Endpoint --> People --> Postgres
  Endpoint --> IncidentWriter --> Postgres
  Endpoint --> QueueOperations --> Postgres
```

T2. Receipt identity is the actor and UUID. An old machine entry stays under its own key.

```mermaid
stateDiagram-v2
  [*] --> Absent
  Absent --> Reserved: authorized actor and new key
  Reserved --> Absent: rollback
  Reserved --> Committed: action commits
  Committed --> Committed: authorized identical retry or key conflict
```

T3. The next call cannot fetch an earlier result without authority.

```mermaid
sequenceDiagram
  Operator->>API: Acknowledge
  API->>DB: Read active operator
  API->>DB: Commit action and receipt
  Admin->>DB: Change role to viewer and commit
  Operator->>API: Retry with same session and key
  API->>DB: Read active viewer
  API-->>Operator: Denied before receipt
```

T4. Native sign-in crosses the ordinary email boundary.

```mermaid
flowchart LR
  Tool -->|requestCode| API -->|SMTP| Mailbox
  Mailbox -->|code| Tool -->|signIn| API
  API -->|module session| Tool -->|authenticated RPC| OperatorEndpoint
```

## Caller and upgrade sequence

1. A native client calls `codeSignIn.requestCode(email)`, takes the newest code for that address and calls `codeSignIn.signIn(email, code)`. Send the returned token as the module bearer via the client's auth provider, without a browser Origin. See `lib/src/people/code_sign_in.dart:15-26,39-57` and `test/support/sign_in_process.dart:68-72,87-93`. Keep it in memory. Call `serverpod_auth_core.status.signOutDevice` once when done on a live server (`test/e2e/people_rpc_test.dart:269-274`). No remembered sign-out or automatic replay.
2. For the demo, remove the generated file and provider (`tool/demo/inputs.dart:30-41,53-61`). Bind the existing plain SMTP fixture on an ephemeral loopback port before the first start (`test/support/smtp_receiver.dart:36-55,82-98`). Share its plain receiver under `tool/demo/` if needed. No TLS test material in the demo. Pass only local SMTP port and sender in the private launch environment instead of the credential path (`tool/demo/private_server.dart:313-330`). Use the ready attempt's own diagnostic file, not stdout or a previous attempt: `lib/server.dart:56`, `lib/src/people/first_admin.dart:165-173`, `tool/demo/run_directory.dart:302-311`. Claim the first admin with `firstAdmin.requestCode` and `claim`, invite a private operator, sign that operator in as above, and end the setup session. Read only the expected recipient's new code. Keep one operator session across storage, inbox, resume and replay, reattaching it to each verified client, never to a replacement listener (`tool/demo/enrichment_demo.dart:254-275,517-553`, `tool/demo/private_server.dart:265-274,356-378`). Close the mailbox after sign-in, even on failure. Keep the existing process cleanup and real pressure checks. Never print diagnostic tails for authentication failures.
3. For the evaluation recipe, call only the fixed loopback API. List one delivery page, accept its continuation, or replay one explicitly chosen occurrence after repairing the destination. Use a hidden prompt for the code or read it from a private pipe. An unattended parent supplies the invited email, waits for a fixed request-complete signal, obtains the new message from that mailbox and pipes the code to the same process. In the isolated evaluation test use the private mail service (`tool/evaluation/test/install.dart:133-165`), one request at a time, checking the fresh message for the intended address. No mailbox access means no unattended sign-in. Never take codes or sessions in arguments, environment or files. Print only queue results or a fixed failure. No manual token copying.

   **M2 lab:** Keep `d dead-list` and its raw filter (`docs/verification/m2-real-feeds/drive.py:143-149`). Change the Rerun instructions, not the recorded results (`docs/verification/m2-real-feeds/REPORT.md:49-51,80,107`). Before launching the lab, require a mailbox the runner controls. Export the existing SMTP settings in the server terminal for every start: port and sender for an existing loopback mail server, or those plus host, username and password file for the runner's own server (`lib/src/people/sign_in_mail.dart:96-104,114-138`). No lab mail service. In `docs/verification/m2-real-feeds/server.sh:8-17`, replace the operator file export with `SERVERPOD_ALLOWED_ORIGINS=http://localhost:18082` for the lab console (`correlia_server/config/development.yaml:57-66`, `docs/verification/m2-real-feeds/REPORT.md:65-66`). On a fresh database use the current setup token from the private server log and a mailed code at `http://localhost:18082/first-admin` before the exercise. Confirm the admin sees their identity (`docs/sign-in.md:54-68`). At step 4, sign the same admin in natively with a fresh code as in step 1 above. Use the resulting session to list the malformed row, then sign out. No browser cookie copying, direct database substitute or credential fallback. Remove operator token generation (`docs/verification/m2-real-feeds/prepare.py:54-56`), not `queue-token`, an intake input (`docs/verification/m2-real-feeds/drive.py:64`).
4. Before upgrading, prepare mail. Pause senders and writers, drain on the old stack using **that release's** instructions, and check its plugin work. Stop all processes. Save matching private files, configuration, bundle and stopped volumes. If the candidate refuses before migration, return to that matching set to finish work. Never start the old image on migrated volumes (`tool/evaluation/bundle/README.md:96-105,120-124`, `tool/evaluation/test/upgrade_test.dart:674-805`). Preserve the historical test's old-side commands only. Remove current queue setup, Compose override, helper creation and staging (`tool/evaluation/bundle/setup:11-18`, `tool/evaluation/build.sh:51-52`, `tool/evaluation/helper/credentials.go:281-338`, `tool/evaluation/helper/main.go:60-61,175-184`).
5. Drop both `CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE` and `CORRELIA_DEAD_LETTER_CREDENTIALS_FILE` from launch settings and stop using `compose.queue-ops.yaml`. Replace shipped files, retain data, sign-in values, storage keys and source secrets. Run normal setup. The new server ignores even unreadable retired paths. It neither stages nor deletes `.private/queue-auth.json` or `.private/queue-authorization.header`. Remove obsolete secrets from the active install after cutover, keeping the backup private. Start with working sign-in mail. The isolated bundle uses its private mailbox, not an external relay (`tool/evaluation/bundle/README.md:86-90`, ADR 0044). Other installs can use configured SMTP (`lib/src/people/sign_in_mail.dart:52-78`). If unclaimed, claim the first admin from the current log and mail, then invite operators. Otherwise reuse active accounts. Prove a signed-in list and a source-authenticated alert. No new migration or mixed-version window.

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Person and role | People service including initial claim | Installation | Change role or mark inactive | Person row |
| Login proof and session | Serverpod module | Until replaced, expired or revoked | New sign-in | Module tables |
| Admission and actor | Endpoint | One invocation | Drop with call | Active row at admission |
| Owners, notes, receipt and incident activity | Incident transaction | Existing retention | Rollback before commit, no re-key | Postgres |
| Replay selection and activity | Queue transaction | Page or committed history | Recheck occurrence, never reuse permission | Postgres |
| Native token and demo mail | Calling process | One run | Close, discard, sign in again | Module validates each use |
| Retired files | Installer | Until removed | No runtime reader | Private backup for old release only |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Auth or person read | No permission or database unavailable | No protected work. Restore service or sign in again | New admission | Caller, sanitized error |
| Incident writer | Lost response or rollback | Same person, UUID and input after checking authority | Yes, existing receipt | Caller sees result or version error |
| Queue writer | Commit uncertain | Inspect active failures and target again | Only the intended occurrence, no blind batch repeat | Maintainer sees count or refusal |
| Mail or native tool | No code, refused session, interrupted run | End without replay, discard token. Failed sign-out may leave session active | Request fresh code, not automatic | Caller sees failure, demo exits unsuccessfully |
| Upgrade | Plugin mismatch or missing private data | Step 4 or restore matching backup | Before migration only for old release | Installer sees preflight or startup failure |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Admission | One current-row query per call, no cache | Fail closed | Module and DB limits, no retry | Proportional indexed reads, existing pool contention |
| Incident | One mutation, note page at most 100 (`lib/src/endpoints/incident_operator_endpoint.dart:132-140`) | Reject or page | Preserve single 10 s work budget (`lib/src/incident/incident_operator_repository.dart:11-26,119-130`) | Same per-call work. Receipts follow existing storage policy |
| Queue | At most 100 entries per page | Continue or reject | Preserve shared 5 s database budget through capture and replay (`lib/src/pipeline/queue_operations.dart:13-14,23-36,191-215,234-235`) | More pages, never collect a backlog |
| Mail and client | One outstanding request, two messages total for the private demo. One page of results per recipe call | Stop on refusal, EOF or failure | Existing 15 s SMTP limit (`lib/src/people/sign_in_mail.dart:85-86`), finite HTTP waits, demo stage deadline, module code and session expiry (`lib/src/people/sign_in_module.dart:17-33`) | No background senders. Existing concurrent sign-in limit remains an M10 concern |

## Flow & State Gaps (FULL)

New or resumed RPCs always repeat D1. A retry internal to the admitted transaction keeps its actor and work deadline. If authentication fails during startup, no action runs. On process loss, only committed effects survive. Concurrent callers with the same UUID but different actor references compete on versions, not on the same receipt. A removed person gets no result even if the request committed before removal. Reinviting the same person does not revive an ended session. A stale selection never authorizes or targets a later failure. Never wait for mail in an incident or replay transaction.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Login and shared current-role check | Reuse plus role branch | Viewer could read notes after demotion | Common application policy replaces the branch in a later change |
| Separate actor prefix | Yes | A stored machine key could match a person | Only a reviewed storage contract change |
| Native code exchange | Reuse | Tools must supply real session proof | Approved automation credentials in M4b |
| Credential fallback, role cache, person lock, additional retry, history rewrite | No | Unnecessary for next-call checks and would add authority or mutable state | Different approved admission or migration requirements |

## Risks / Trade-offs

- No working mailbox means no new operator session. Check delivery before retiring the old installation. A health check alone cannot prove sign-in (ADR 0046).
- The local lists remain open. PR4 owns their access and both console follow-ups: distinguish an ended session from a failed sign-out with owner-approved wording, and resolve stale identity before connecting either list so neither briefly shows Offline. No Flutter changes here.
- Recount: 300 server lines, 330 demo and lab, 470 package. Tests: 950 incident and fixtures, 740 queue and access, 330 package, 330 demo and lab. Includes deletions. The old runtime alone occupies `lib/src/pipeline/operator_runtime.dart:15-201`. Keep tests independent of suite order. No work on the five concurrent test fixes.

## ADRs

- **In force:** 0009 as amended by 0046 (people and proof), 0029 (intake), 0035 and 0042 (replace only their machine requirements), 0043 (history) and 0044 (offline evaluation).
- **During apply:** write ADR 0047, or the next unused number, for D1–D3 and C2. Supersede only the two operator credential and attribution clauses. Update the architecture text and index together. Never edit accepted ADRs.
