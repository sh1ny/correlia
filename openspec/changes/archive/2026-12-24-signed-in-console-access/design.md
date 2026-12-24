# Design

## Triage

Paths below use S = `correlia_server/lib/src`, F = `correlia_flutter/lib`, T = `correlia_server/test`. Package citations are relative to the named pinned package's `lib` directory.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Browser, API and module: F/main.dart:64,149-164, S/people/sign_in_module.dart:77-99 |
| T2 State | Yes | Checking, signed in, signed out and uncertain: F/src/console_session.dart:76-109 |
| T3 Concurrency | Yes | Resume and asynchronous poll both send: S/feed/feed_watermark_subsystem.dart:65-72,96-102,136-141 |
| T4 Boundaries | Yes | Generated protocol: S/generated/protocol.yaml:1-41, plus module and storage below |
| T5 Volume | Yes | Per subscriber, per user's sessions: S/feed/feed_watermark_subsystem.dart:32,59 and D3 |
| T6 Risk | Yes | Removal invalidates current authority: S/people/people.dart:82-101 |

TIER: FULL

## Context

Baseline `1d9e9130`. See [scope](proposal.md), [complete table](specs/call-access/spec.md), [proof and build inventory](coverage.md). No uncategorized method. `alertConsole` and `incidentConsole` check locality, as do the other three readers (S/endpoints/alert_console_endpoint.dart:10-33, incident_console_endpoint.dart:15-25,35,59,81, icinga2_stream_endpoint.dart:17-22, mapping_preview_endpoint.dart:20-25, rule_simulator_endpoint.dart:36-41). The operator calls already use current authority (S/pipeline/operator_runtime.dart:55-68). Extend those checks, not the listener or database schema.

## Decisions

### D1: The table is closed

- **Choice:** Apply AC1-4 to actual dispatch on startup and rebuild. Keep only the named methods. Require login on protected endpoints and read today's person for every admission. Keep the four public entry methods subject to their own rules. A new data view needs an explicit entry, even for admins.
- **Rejected:** Trusting generated exposure, an endpoint-wide grant or a test alone. A new sibling could serve before anyone noticed. URL filters miss alternate dispatch.
- **Reversal cost:** high, binds future clients and server releases.
- **Important:** yes, access contract.
- **Chosen by:** user (approved table and PR 4 brief).

### D2: Extend two existing checks

- **Choice:** Extend the hook installed at `correlia_server/lib/server.dart:145-151` (rename `restrictSignInModule` for its wider job). Rebuild root and module connector maps from exact module, endpoint, method and kind tuples. Retain the original callbacks and their parameter metadata, except for the existing sign-out wrapper (S/people/sign_in_module.dart:77-99). No prefix match, inherited IDP operation, extra module or storage connector survives. Filter after registration, before requests. Retain necessary empty module containers. Never edit generated dispatch.
- **Rejected:** Wrapping every handler with a parallel role system. Endpoints already own admission and typed errors. Serverpod's `requireLogin` cannot decide current person roles or hide unlisted public methods.
- **Reversal cost:** low, internal hook and helper only.
- **Important:** no, implements D1.
- **Chosen by:** agent.

Serverpod 4.1 `serverpod/src/server/server.dart:136-148,412-423,510-529` initializes endpoints then runs hooks, routes storage requests through dispatch and accepts both path and `method` forms. Storage adds a root connector (`serverpod/src/cloud_storage/public_endpoint.dart:241-252`). Check the assembled maps before filtering against an independent fixture: 29 unary and one stream in the application, four auth-core calls, zero IDP, three storage. Then assert exactly 30 unary and one stream after filtering and rebuild. Test an unlisted callback that would visibly succeed, not just malformed bodies. Test HTTP path, body/query method, direct storage verbs and actual WebSocket method open. The upgrade, static Flutter files and health replies are not protected data. Keep `/hooks` and `/hooks/**` on their source handlers (S/ingest/ingress.dart:127-128).

On the five readers set `requireLogin`. Before input interpretation, capacity admission, reads or stream registration, use `SignInRuntime.check` and `People.require` (S/people/sign_in_runtime.dart:17-27, people.dart:12-33). Any active role suffices for viewer. Extract the current operator admission through its exhaustive `PersonRole` switch from `OperatorRuntime.admit` into one shared helper returning the person. The three operator readers use it with the console denial, the prior twelve keep their domain denials, runtime lookup and actor. Leave admin transaction checks and `me.get` intact. Preserve peer, Host, Origin, process and startup policy (S/console/console_access_policy.dart:9-17, S/runtime/registry.dart:42,66). Startup readiness, not intake pressure, gates access. After locality passes, distinguish only the not-ready branch of `SignInRuntime.check` with a fixed `ConsoleAccessDeniedException.message` of `server_starting`. Keep the wire type and all other denials unchanged. Already admitted unary work may finish (ADR 0047:23-24).

### D3: End the server subscription, not just the page

- **Choice:** Use Serverpod revocation first. While the feed has a subscriber, check the exact session and active person on that subscriber's existing lifetime. Use one cancellable deadline per subscriber, independent of watermark SQL, for the checks below. No separate service.
- **Rejected:** Relying on the notification alone, or checking only after successful polls. Neither covers a missed event, idle expiry or blocked poll. Running the authentication handler again would update last use.
- **Reversal cost:** low, private subscription implementation.
- **Important:** no, implements the owner's next-call and one-minute limits.
- **Chosen by:** agent.

`serverpod/src/server/websocket_request_handlers/helpers/method_stream_manager.dart:38-80` listens for revocation for login-required endpoints. `serverpod_auth_core_server/src/common/integrations/adapters/server_side_sessions_token_manager.dart:81-102,123-143` publishes the deleted session IDs. This is the fast path, not proof of delivery across the subscribe/remove race or another API process. No additional notification channel. The existing poll schedules its next run after completion (S/feed/feed_watermark_subsystem.dart:96-116). Keep its one shared watermark query cycle and pending bit. Never wait for one person's lookup in that cycle.

Use `AuthServices.getTokenManager<ServerSideSessionsTokenManager>().serverSideSessions.listSessions` with `authUserId` and `expired: false`, matching **this** authenticated `serverSideSessionId` plus `People.require` on the method session. Use the same nonrenewing check at open to cover deletion during authentication. The module supplies both expiry comparisons, without `authenticationHandler`'s touch (`serverpod_auth_core_server/src/common/business/auth_services.dart:181-183`, adapter above:17-28, `src/session/business/server_side_sessions.dart:113-119,256-297,316-337`). No user-wide “has some session” check or arbitrary limit. No repeated token verification, stored role or new expiry arithmetic.

Start elapsed time **before** the opening check. Admit no wake until success. Every 30 seconds from check start, hold sends, including resume, and recheck even on quiet or failed polls. Collapse an owed wake to one bit. Arm the same timer for the hard stop at 60 seconds from the last successful check's **start**. A denied, failed or still incomplete check at cutoff ends the subscription. Bound the initial wait too. Check elapsed time on delivery and completion, not just when a timer runs. On success schedule from the new check's start, never its completion. If already due, withhold and check immediately. Drop late completions after close. Cancellation, revocation and shutdown release timer and subscriber once, including while paused or checking. Dispose the method subscription without awaiting a hung lookup; observe its eventual error. No overlapping checks. No new SQL after cancellation.

Proof: if removal commits just after the last good lookup started, the next check either sees the change or the prior deadline stops the stream. Even a stale success cannot move its deadline beyond a minute after removal. If the event loop stops, it sends nothing and checks elapsed time before resuming. Bytes already sent cannot be recalled. The limit concerns server updates, not erasing a disconnected screen remotely.

### D4: Confirm the cookie before opening a list

- **Choice:** Make the existing session controller the only authority for starting both lists. A refusal clears both, stops reconnects and returns to sign-in. Distinguish an ended session from a lost sign-out reply.
- **Rejected:** Trusting browser metadata until the first read fails, or handling sign-out as one success flag. Those cause the two #151 defects.
- **Reversal cost:** medium, affects navigation and recovery.
- **Important:** yes, visible entry and sign-out behavior.
- **Chosen by:** user (PR 4 brief, both #151 notes). No new layout or wording approval implied.

F/main.dart:64,149-164,229-262 currently starts identity lookup but mounts both controllers except during sign-out. Gate list paths on a successful `me.get`, never stored metadata. Keep `/` and `/alerts` for Alerts and `/incidents` for Incidents on valid reload. Show the existing sign-in form on a signed-out list path. Keep direct forms, Back cancellation and confirmed entry to Incidents. No list, stale header, socket or Offline during lookup. Distinguish unknown identity (reload notice) from local rejection (access heading and explicit retry). Explicit retry rechecks identity before mounting. Keep existing session generations and serialized metadata updates (F/src/console_session.dart:127-160,180-211). Discard old responses including form success after navigation.

Separate 401 from local denial (F/src/console_connection.dart:27-34). Stop both controllers synchronously through their shared access signal, then discard the entire list subtree including panels, filters, source IDs, selections and focus state. Clear identity and stored metadata on session loss. Don't issue another logout. Retain UI27 for local refusals.

Preserve the existing Server restart scenario (`openspec/specs/operator-console/spec.md:64-66`) and UI25. The API can answer before startup completes (S/runtime/role_runtime.dart:123-144). Classify D2's startup reply before local denial, whether it comes from `me.get`, a list or panel read, or a stream. On first entry show the unanswered-check notice, not the access heading. During recovery keep rows and identity, mark the connection interrupted and use the existing bounded backoff. Resume without reader action once confirmed. Do not retry a 401 or local refusal this way. Never display the machine value.

A stream can end with a generic connection error (`serverpod_client/src/client_method_stream_manager.dart:414-418`), not proof of removal. Confirm via `me.get` before reopening after ambiguous close, sharing a pending confirmation across the two controllers. On transport failure keep ordinary backoff and stale-data behavior, not a logout. On identity change discard old state before starting fresh. A late success cannot undo a sibling refusal. Keep normal safety pulls.

`client.auth.signOutDevice()` collapses failures (F/src/console_session.dart:68, `serverpod_auth_core_client/src/session_manager.dart:239-266`). Call the generated `serverpod_auth_core.status.signOutDevice` once in cookie mode instead. Stop sockets and clear manager metadata on every outcome using its existing API (`session_manager.dart:172-193`). Success or server 401 means signed out. A transport error, other refusal or lost reply keeps the existing uncertainty notice. No silent retry. A reload checks the actual cookie.

### D5: Use real sign-in for tools and tests

- **Choice:** Reuse the generated client, private mail and existing demo operator. Keep secrets off arguments, logs and trace output. Let the demo browser use the real form with a separate viewer. See the [caller plan](coverage.md).
- **Rejected:** Test-only access flags, shared permanent tokens or teaching a browser the runner's secret. All defeat AC2.
- **Reversal cost:** low, local caller plumbing.
- **Important:** no, internal reuse within the required sign-in flows. Proposed prompts await wording approval.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Enforcement | One cutover | Exceptions | high | yes | user |
| S2 | Boundary | Local pilot | Expand deployment or UI | medium | yes | user |
| D1 | Access | Exact table | Trust generation | high | yes | user |
| D2 | Enforcement points | Hook and existing checks | Parallel role system | low | no | agent |
| D3 | Live | Revocation and timed check | Notification or poll alone | low | no | agent |
| D4 | Browser | Confirm first | Trust metadata | medium | yes | user |
| D5 | Callers | Real sessions | Bypass | low | no | agent |

## Assumptions

- **A1:** Pilot users have few session rows. No production counts exist for this pilot. D3 uses the module's user-scoped list, not a global scan. Revisit before wider access.

## Carried constraints

- **C1:** Future methods need explicit admission. Kind: invariant. Destination: spec: specs/call-access/spec.md → Requirement: Exact access list
- **C2:** A stream is not activity, and checking one session cannot accept another. Kind: invariant. Destination: doc comment: correlia_server/lib/src/endpoints/alert_console_endpoint.dart AlertConsoleEndpoint.wakeUps
- **C3:** Local access still needs sign-in. Production and public names belong to packaging. Kind: deliberate gap. Destination: ADR 0048

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Browser --> Dispatch
  Tools --> Dispatch
  Dispatch --> Endpoint --> People --> PostgreSQL
  Endpoint --> Sessions --> PostgreSQL
  Endpoint --> Watermark
```

T2. List lifetime

```mermaid
stateDiagram-v2
  [*] --> Checking
  Checking --> Lists: confirmed
  Checking --> Form: absent
  Checking --> Notice: unknown or local denial
  Notice --> Checking: explicit recovery
  Form --> Checking: entry
  Lists --> Form: lost session
  Lists --> Notice: local denial
  Lists --> Lists: server starting, retry
  Lists --> SigningOut: sign out
  SigningOut --> Form: confirmed or warning
```

T3. Missed notification

```mermaid
sequenceDiagram
  participant Feed
  participant DB
  participant Admin
  Feed->>DB: Check person and exact session
  DB-->>Feed: Active
  Admin->>DB: Commit removal
  Feed->>Feed: Hold wakes at renewal
  Feed->>DB: Check again
  alt Absent or error
    DB-->>Feed: No authority
    Feed->>Feed: Close
  else Stalled
    Feed->>Feed: Close at cutoff
  end
```

T4. Input boundaries

```mermaid
flowchart LR
  Cookie --> API[Local RPC and socket]
  Bearer[Person bearer] --> API
  API --> Filter{Listed?}
  Filter -->|No| Refusal
  Filter -->|Yes| Guard[Call rules]
  Source[Source bearer or HMAC] --> Hooks
  Probe --> Health
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authority |
|---|---|---|---|---|
| Admitted connectors | Start hook | Dispatch generation | Refilter on rebuild | AC1 |
| Role and active flag | People | Across restarts | Committed admin write | Person row |
| Session validity | Auth module | Until expiry or revocation | New sign-in | Module row |
| Timer, pending wake and check | Feed subscriber | Stream | Cancel or deadline | Current check, never cached role |
| Browser identity and pending confirmation | ConsoleSession | Page generation | Loss, logout, switch or reload | me.get |
| Rows and panel state | Respective list controller | Confirmed generation | Shared stop and disposal | Protected replies |
| Demo mailbox and session | Demo runner | Private run | Run teardown | Local mailbox and server |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Registry | Missing or unexpected method | Refuse, correct inventory | Rebuild after fix | Caller and CI |
| API or DB | No authority proof | No business result | Read only, not automatic writes | Caller |
| Feed | Failed check or stalled SQL | Close, confirm before resuming | Authorized read only | Browser connection state |
| Browser | Lost sign-out reply | Clear locally, warn | No | Reader |
| Tool or mail | No usable code or session | Nonzero, sanitized error | New manual attempt | Operator |

## Resource Bounds (FULL)

| Work | Bound | At bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Dispatch | AC1 exact set | Omit other calls | Synchronous | Same set |
| Access read | One person per call | Existing DB pool | Existing request policy | More waiting, no new pool |
| Live checks | One timer, lookup and owed bit per subscription | Coalesce, close per D3 | D3, no further check after close | Linear with open streams, not event rate. Existing pool may stall. |
| Session list | All rows of one user, no fixed count | Short-lived list. A limit could omit the right session. | D3 stops sends, not outstanding SQL | Linear in retained rows. Accept for A1, not a large deployment. |
| Browser | Two lists, one pending identity confirmation per generation | Share check, drop late replies | Existing transport timeout | Same per page |
| CLI, demo | One invocation or private run, latest viewer code only | No request loop | Existing tool limits | Same per run, existing demo admission |

## Flow & State Gaps (FULL)

No new persistent format. A failed removal transaction leaves authority unchanged. An early revocation message may disconnect a valid user, who can recheck. Restart drops sockets and rebuilds dispatch before the next request. Reinviting a person does not restore deleted sessions. A role drop to viewer preserves the lists. A server crash after a sign-out commit has the same browser result as any lost reply. See D3 for partial checks and D4 for late replies.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Reconsider when |
|---|---|---|---|
| Exact hook and role checks | Extend | A new public sibling would otherwise run | Framework offers equivalent closed registry |
| Subscriber deadline | Yes | Missed notification or stuck poll leaves access open | Module guarantees bounded nonrenewing expiry across processes |
| Shared identity confirmation | Extend | Generic close cannot identify logout | Distinct reliable close reasons |
| New pool, role cache, sweeper, job, token store, retry queue | No | Stale authority or no pilot need | Separate measured requirement and owner decision |

## Risks / Trade-offs

- No mail means no new login. Verify delivery before upgrading. Keep health independent.
- Keep the accepted pilot limits: address request exhaustion, sign-in contention and timing (#148), very late browser replies, refusal of a replacement cookie for the same address, and delayed visibility from unrelated open writes. No change to #154 timeouts.
- No defense against server, database, config or secret access, a second installation at the same address, hot-swapped secrets or load far beyond two teams. No passwords, open registration, installation ID, secret watcher, custom pool or SQL builder, process per mail, remembered logout, audit, restore feature, load test or remote access.

## ADRs

- **In force, constraining this change:** 0009 as amended by 0046, 0014, 0043, 0044, 0046, 0047.
- **To record during apply:** 0048 supersedes only local anonymous access in 0044 and the transitional read exceptions in 0046:71-72 and 0047:68. Preserve local networking, role source, machine history and source credentials. Update the architecture index and affected text together. Never edit an accepted ADR.
