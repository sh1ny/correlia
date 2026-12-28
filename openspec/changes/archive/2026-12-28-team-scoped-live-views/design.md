# Design

## Triage

Baseline `69e2d6d9`. S = `correlia_server/lib/src`, Q = `correlia_server/schema`, F = `correlia_flutter/lib/src`. A = `S/feed/feed_reader.dart`, I = `S/console/incident_console_reader.dart`, R = `S/people/team_access.dart`, W = `S/feed/feed_watermark_subsystem.dart`, AF and IF = `F/alert_feed_controller.dart` and `F/incident_feed_controller.dart`.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Endpoint to reader to two controllers (`S/endpoints/alert_console_endpoint.dart:15-26`, `F/../main.dart:304-330`). |
| T2 State | Yes | AF:34-79 holds rows, versions, cursor and delay. IF:142-166 holds panels and pending reads. |
| T3 Concurrency | Yes | W:78-122 polls independently. IF:329-354 serializes jobs. AF:250-294 drains pulls. |
| T4 Boundaries | Yes | `S/models/feed_page.spy.yaml:1-7`, `S/models/console_incident_feed.spy.yaml:1-7`. |
| T5 Volume | Yes | `openspec/architecture.md:141` retains activity indefinitely. |
| T6 Risk | Yes | A:93-142 has no reader check. I:88-100 copies the peer ID. |

TIER: FULL

## Context

The proposal covers signed-in outsiders, people guessing positions and former members with open pages. It cannot recall data already delivered. Trusted admins, database and server access, incorrect source labels, NATS and webhook recipients are outside the threat model. No sharing, reassignment, new screens, team administration, audit trail or incident-page redesign.

### Where main changes the six-part outline

| Evidence | Consequence for 2d |
|---|---|
| R:25-46,112-178; `Q/0027` team migration, lines 3-17 | Use `TeamReader.open` once per database view, not a new `access` service or a per-team query. The installation operator value is `incidentOperator`. Keys are text. No reverse membership or search index needed. |
| A:36-76, `docs/adr/0057-team-scoped-reads.md:41-58` | The alert column and partial index shipped in 2c, not 2e. Reuse the firing join. 2e still writes keys and pins rules. The 2c heavy timing was one query, not a budget for polling. |
| I:48-104,151-189,198-247 | Incident window, four totals, changed projections and parent filtering already work. The raw page and probe still precede filtering. Keep `_view`, change its input. The incident feed carries its cursor inside `window`, not `nextCursor`. |
| A:79-111,140-168; I:52-56; `S/endpoints/incident_console_endpoint.dart:28-45` | Empty and short pages do not yet skip the invisible tail. Keep each endpoint's existing validation, including the incident-only length and equal-watermark checks. No new cursor format. |
| AF:113-132,265-291; IF:255-297,377-399 | Both safety pulls exist. Partial Alerts already reloads every ten seconds. Incidents already takes a snapshot after `more` or a broken stream. Add no third periodic timer. |
| `F/../main.dart:239-248,295-346`, `F/incident_list_page.dart:187-207,266-323` | Both tabs run. The widget owns held rows independently of the reader. A controller-only clear would leave them visible. |
| `openspec/specs/team-access/spec.md:4-10,38-40`, `openspec/architecture.md:208-216` | Four deltas, not three. Remove the global-feed exception and correct the stale team-access purpose at sync. ADR 0057 is occupied. `changes/0.2.0.md:1-9` is the open release, not 0.1.0. |

No supported team creation until 2f (ADR 0055). No assumption that test grants exist in production. Keep the current admission, origin, readiness, idle session, process and access-denial rules (`docs/console-feed.md:3-19,51-65`).

## Decisions

### D1: Decide eligibility before either probe

- **Choice:** Apply the existing SQL decision to entries, projections, lookahead and held probes in one repeatable-read view per call. Keep `v1.<txid>.<id>` and a global data-free signal.
- **Rejected:** Filtering a raw page leaks the existence of excluded entries through `more` and can starve a quiet team's visible entries. Separate subscriptions would still need current authorization on every read.
- **Reversal cost:** high.
- **Important:** yes, API and disclosure boundary.
- **Chosen by:** user, approved Live lists and One access check, 2026-12-25.

Pass `OperatorRuntime.readerOf(session)` into the alert feed as into the snapshot (`S/endpoints/alert_console_endpoint.dart:15-26`). Use the existing transaction and named parameters. In Incidents await `scope` before paging. Use the same `ReadScope` in `_view`. Never inject a permissive default for tests. An inactive person at open gets `People.notSignedIn` (R:109-127). The first database snapshot fixes the whole reply. A concurrent change applies to the next read, not half this one.

| Ledger record | `alertConsole.feed` | `incidentConsole.feed` |
|---|---|---|
| Alert | Existing current alert passing `readsAlert`, firing or resolved. Keep time, kind, ID and version. Fetch current rows by distinct IDs from the returned page only, in the same transaction. | Never. |
| Incident | Existing readable parent, including uncrossed groups. Keep the generic summary. Under D7, `note_added` also needs operator rights on this incident. No actor, peer field or note contents in `FeedEntry` (`S/models/feed_entry.spy.yaml:1-8`). | Existing default-tenant crossed readable parent and `correlia_console_visible` only (`Q/0026_incident_console_history.sql:5-16`). Includes changes before crossing if the parent has now crossed. No notes or unclassified kinds. Current updates include off-window parents. |
| Explicit `linked` | Require a readable peer too. Otherwise omit the event, not just its ID. | Same. Preserve a readable peer ID even outside the window. Several hidden links still give just one `linked elsewhere` flag on a relation read. |
| Merge, split, related crossing | Keep the local readable effect, never add the other ID. | Project `related_incident_id` only through a matching readable peer. Missing or hidden gives null. Keep local kind, time and version. Apply the same rule to every related kind, not just moves. |
| Other entity kinds | `scope.readsNotices` only, including future operational kinds. Preserve the existing matcher join for admitted rows. | Never, even for admins. |

Do not change stored activity or read `incident_notes`. An eligible note marker gives time and version, never text or author. Others may still infer a note from a version step without a last-change update. Only an authorized operator or admin can use the note API. Aggregate versions and the last visible time on a readable incident can still change after a hidden link. Existing local history, actors, neutral closure, active-rule presence and complete members of a readable incident stay as in ADRs 0043, 0050 and 0057. Do not copy masked IDs into a replacement field, hint, diagnostic or log.

For both queries use the exact same eligibility fragment for `(txid,id) > cursor AND txid < xmin ORDER BY txid,id LIMIT clamped+1` and `EXISTS` at `txid >= xmin`. Never count the extra row in projections. Set `more` only for an extra eligible row. A full page, including exactly the limit with `more=false`, returns its last eligible pair. Otherwise return `(xmin,0)`, even for zero rows. IDs start above zero (`Q/0002_activity.sql:1-14`). A blocker committing at xmin remains eligible next time. Keep snapshot cursors at `(xmin,0)`. Keep existing malformed, overflow and future-cursor errors. Never treat a client-supplied position as proof of prior access.

`heldBack` covers committed eligible entries even if current data already reflects them. A hidden-only range cannot set either flag. Each window always includes current scoped counts, even when no eligible entry exists. The open and resolved below-threshold counts never include closed uncrossed groups. `omittedCount` remains a snapshot fact, not a feed delta (A:63-75,150-167).

A client can compare positions, infer intervening sequence allocations or transaction traffic and time a release. Gaps include unrelated work and rollbacks. W:94-124,201-241 sends at most a coalesced empty signal, not one signal per hidden record. It can prompt another pull but gives no subject, exact hidden count or authority. A guessed ID still faces the same read or action decision. Server diagnostics about the global watermark stay global.

### D2: Probe one alert per candidate

- **Choice:** In the Alerts entity-kind branch use a scalar boolean subquery keyed by unique alert ID. Inside it join `ReadScope.registered` and a lateral `scope.teamIncidents` over `(SELECT * FROM incident_alerts WHERE alert_id=x.id) ia`. Use `scope.readsAlert` for the result. Missing rows yield null, not a public fallback. For incident entries use a matching parent and optional peer with `scope.reads` on each. Share the link restriction between both feeds.
- **Rejected:** An outer `EXISTS` for alerts produced a hash over all alerts. The snapshot aggregate is right for exact totals, not a 200-entry page. See [measurements](measurement.md).
- **Reversal cost:** low. No schema change.
- **Important:** no, equivalent SQL shapes measured locally.
- **Chosen by:** agent.

The firing predicate belongs only in the snapshot. All placements count, including departures. Relation to an unassigned incident cannot defeat a qualifying team. Missing or unregistered labels grant access only when no crossed team qualifies (R:155-178). Do not perform a round trip per entity. `probe.sql` expands the predicates to measure them without an application. Production must call the shared builders.

### D3: Replace both lists on an access change

- **Choice:** Compare an opaque hash on every successful list response, before applying anything. Throw away the old view on a difference and take new snapshots. A denial clears both. Transport loss alone keeps stale rows.
- **Rejected:** Continuing from either old cursor misses a newly granted team's earlier work. Freezing a now-hidden incident discloses it indefinitely.
- **Reversal cost:** high.
- **Important:** yes, client contract and visible behavior.
- **Chosen by:** user, approved Live lists.

Add a required non-null `String accessStamp` to `AlertSnapshot`, `FeedPage` and `ConsoleIncidentSnapshot` including the nested `window`, not to each row, panel, request or wake-up. Always emit a nonempty string, including empty results. Deploy all servers together and reload open consoles. An older client can ignore the extra field but cannot invalidate already cached rows reliably. No mixed-version team operation.

No special missing-field branch. The generated client casts required strings directly, so a missing key fails the cast from null (`correlia_client/lib/src/protocol/alert_snapshot.dart:37`, `feed_page.dart:45`, `console_incident_snapshot.dart:52`). Serverpod 4.1.0 `serverpod_client/lib/src/serverpod_client_shared.dart:242-282` parses after transport and rethrows. `F/console_api.dart:14-20,49-55` forwards those futures. The failure is neither a refusal nor offline (`F/console_connection.dart:34-48`), so AF:309-330 and IF:452-475 select Error and the normal retry without accepting the reply.

Build the stamp from active person ID, installation role and `[team_id, role]` pairs ordered by key with `COLLATE "C"`. Include the person so a cookie switch with equal grants cannot inherit rows. Fetch the ordered pairs in the same active-person select for list reads only, using the existing person-first key (`Q/0027` lines 8-12). Encode a JSON array with an empty list for no memberships. Use the first 16 bytes of SHA-256 as lowercase hex via the pinned `crypto` package (`correlia_server/pubspec.yaml:14`). No secrets, names, clock, order of insertion, process salt or registration count. This is a stable comparison value, not confidentiality for guessable grants. Never accept it as input, store it durably or log it. Keep non-list reads free of the aggregation.

### D4: Reuse the session's list lifetime

- **Choice:** Let `_ListsState` own the first accepted stamp. Both controllers ask the same synchronous callback before publishing any response. On mismatch use the session's existing `listEpoch` and `ConsoleStop.replaced` path to destroy the old lists, and refresh the person beside the new lists. Keep one stamp per mounted pair.
- **Rejected:** Two independent stamps could leave the other tab's frozen details on screen. Manually clearing just the row maps misses state in widgets and queued work.
- **Reversal cost:** low.
- **Important:** no, internal lifetime choice.
- **Chosen by:** agent.

First validate the controller generation and stream or job identity. A mismatched reply never supplies even a source suffix, count, delay state or cursor. Add one method to `ConsoleSession` that takes the old list epoch. It returns if that epoch is no longer current. Otherwise it raises the generation and the list epoch and keeps the confirmed person, so the old pair stops through `_replaced` and an empty pair mounts at once. Then it runs the existing `recheck()` once, which refreshes the role in the header and replaces the pair again if another person is signed in. If that answer ends or refuses the session, call the existing `stop`. If there is no answer, keep the new lists. They retry by themselves, and the header keeps the last confirmed role until the next successful check. Do not show the identity check page and do not erase a valid cookie.

Check the new generation before handling a failed recheck too, so a late refusal cannot stop another session. `F/console_session.dart:166-197,238-251,365-368` shows why `check()` is wrong here: a lost answer becomes `UnknownIdentity` with no automatic retry. Notify even with the same person. `F/../main.dart:239-248,332-345` keys both lists on the epoch and stops the previous pair synchronously. A second grant change between the two new snapshots causes one more replacement if their stamps differ.

The key change drops the entire list subtree, including local order, scroll anchors, selections, focus nodes, search, source display state, held notices, queued speech, hidden counts and pending Show changes. Drop both open and frozen panels, failed collapsed caches, cohorts and related rows. Complete queued waiters. Invalidate active work rather than awaiting it. Guard success, error, retry, rebase, refresh chunks, stream callbacks, queued announcements and post-frame focus by the existing generation, panel identity or mounted check. Check before `_rememberNamespaces` (IF:383-399) and `_apply` (AF:265-291). A current refusal still stops both lists even for a collapsed panel. A panel `not_found` does not prove a session ended. Leave it to the next ten-second list check (IF:286-298,600-613,774-795). It cannot keep the panel through a stamp change.

### D5: Use the existing ten-second safety pulls

- **Choice:** Both lists check every ten seconds. Refresh a complete Alerts list every third ten-second tick. Keep main's partial refills on the next ten-second pull. See D6 and D8 for the warning and load decisions.
- **Rejected:** A wake-only client misses grants and registrations. A stamp alone misses threshold crossings and label changes. Always taking a snapshot costs more and prevents useful feed delay checks.
- **Reversal cost:** medium.
- **Important:** yes, time and visible state.
- **Chosen by:** user, approved Live lists, with main's partial refill rule.

Count the existing safety callbacks modulo three. On each third tick or whenever partial, set `_snapshotRequired` before the disconnected check (AF:124-132). Keep the existing single flight. A tick during a feed sets `_pullAgain`. The next iteration sees the flag before another page. Only a successful snapshot clears the flag (AF:251-292). A failed feed clears `_pullAgain`, not `_snapshotRequired` (AF:309-330). A failed snapshot also leaves the flag set. Retry on the next safety tick or existing transport retry, without an extra timer. Keep IF's list/detail fairness and yield between member requests when due (IF:329-354,641-674).

No separate deadline or lifecycle listener. Both one-shot callbacks rearm independently of completion (AF:124-132, IF:286-298). After a pause the pending callback can run when scheduling resumes. It counts once, not once per missed interval. No catch-up burst. Three working ticks suffice even from a fresh counter. A read failure does not reset that counter. Keep the existing stalled-read timers (AF:211-222, IF:300-313).

With responsive calls, a changed grant waits at most one ten-second tick plus service time, or two ticks after one failed check. The mismatch removes rows before either snapshot or header refresh finishes. A silent alert loss just after a replacement waits at most three ticks, or four if the due read fails once. That leaves about 20 seconds of the minute for service and scheduling. AF:175-209, IF:255-297,452-475 and `F/console_connection.dart:48-52` retry transport loss with backoff capped at ten seconds and server errors on the safety schedule. A suspended browser, unresponsive server or continuing outage cannot guarantee a wall-clock refresh. Count from recovery in that case. Keep stale data marked during an outage however long it lasts. A stream failure goes through the shared identity check before reopening. Incidents snapshots and refreshes existing panels with unchanged rights. Alerts resumes its cursor unless a replacement is due or rejected. A changed stamp overrides both paths. LiveAccess still checks the exact session every 30 seconds and stops within 60 (W:156-178,222-265).

### D6: Remove the held-back warning on Alerts

- **Choice:** Remove the Alerts warning for successful held-back reads. Keep API `heldBack` and the separate stalled-read warning. A timed snapshot reads current rows despite the blocker. Remove `_heldSince`, `heldDelay`, the warning text and its announcement, not the held-order styling (`AF:53-68,278-290`, `F/../main.dart:399`, `F/alert_list_page.dart:86`, `F/console_foundation.dart:386-393`).
- **Rejected:** Keeping the warning across timed replacements with the same IDs and versions would still tell readers that current data cannot arrive when a snapshot can supply it. Repeats update `lastObservedAt` without a version step (`S/state/transition.dart:270-289`). Show the new time.
- **Reversal cost:** low.
- **Important:** yes, visible warning.
- **Chosen by:** user, 2026-12-27. "Remove the warning on Alerts that recent changes may be missing?" Answer: "Yes, remove it"
### D7: Keep note markers private

- **Choice:** Restrict `note_added` in Alerts to those who can read the note. For that kind only, require `TeamAccess.allows(.act, person: 'c', incident: 'i')` through `ReadScope` in addition to the parent read. Use it for paging and the held probe too (R:25-42,148-153). Do not use the installation role for an assigned incident.
- **Rejected:** Keeping markers visible to every reader of the parent discloses note times and versions. Incidents excludes them either way.
- **Reversal cost:** high. A caller could retain private metadata.
- **Important:** yes, access boundary.
- **Chosen by:** user, 2026-12-27. "Hide from viewers, in the alert API too, that a note was added?" Answer: "Yes, hide it"
### D8: Keep ten-second partial refills

- **Choice:** Keep ten-second partial refills. Plan for slower catch-up after long hidden gaps and measure both cases in 2f. At 354 ms, 25 partial consoles demand 53.1 database execution seconds per minute, 100 demand 212.4.
- **Rejected:** Slower refills would change the existing promise. This cadence decision is not a general latency waiver.
- **Reversal cost:** medium.
- **Important:** yes, visible refresh interval.
- **Chosen by:** user, 2026-12-27. "How often should a list with more than 500 alerts reload?" Answer: "Every 10 seconds, as now"

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Live reads before assignment | Enable teams now | high | yes | user |
| S2 | Notices | Admin only now | Wait for first team | high | yes | user |
| D1 | Paging | Eligible rows and probes | Raw page first | high | yes | user |
| D2 | SQL | Scalar candidate lookup | Hash all alerts | low | no | agent |
| D3 | Rights | Stamp and fresh lists | Old cursor or frozen panel | high | yes | user |
| D4 | Ownership | Existing session epoch | Independent tab resets | low | no | agent |
| D5 | Timing | Ten-second checks, 30-second reload | Wakes only or always reload | medium | yes | user |
| D6 | Alerts warning | Delayed only for stalls | Compare IDs and versions | low | yes | user |
| D7 | Note markers | Note readers only | Every parent reader | high | yes | user |
| D8 | Partial refill | Every ten seconds | Every 30 seconds | medium | yes | user |

## Assumptions

None. The 25-console example is a demand calculation, not a measured concurrency guarantee. [Measurement](measurement.md) lists SQL exclusions and the empty-backlog miss.

## Carried constraints

- **C1:** Future feed kinds must name their protected parent or require notice access. Never authorize by cursor or stamp. Kind: invariant. Destination: ADR 0058.
- **C2:** A stamp does not detect key registration or changed incident qualification. Keep periodic replacement until an equivalent signal exists. Kind: invariant. Destination: ADR 0058.
- **C3:** Creation stays unavailable until assignment and the full access exercise. Kind: deliberate gap. Destination: ADR 0058.

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Pair[Keyed lists] --> Alerts --> A[Alert endpoint]
  Pair --> Incidents --> I[Incident endpoint]
  A --> R[TeamReader and ReadScope]
  I --> R
  R --> DB[(PostgreSQL)]
  W[Global wake] --> Alerts
  W --> Incidents
```

T2. List lifetime

```mermaid
stateDiagram-v2
  [*] --> Loading
  Loading --> Live: accepted snapshot
  Live --> Stale: transport lost
  Stale --> Live: recovered with same rights
  Live --> Loading: changed stamp
  Stale --> Loading: changed on recovery
  Loading --> Cleared: refusal
  Live --> Cleared: refusal
  Stale --> Cleared: refusal
```

T3. Concurrent replies

```mermaid
sequenceDiagram
  participant P as Old panel
  participant L as Lists
  participant S as Session
  participant A as API
  P->>A: Refresh
  L->>A: Feed
  A-->>L: Different stamp
  L->>S: Invalidate both controllers now
  S->>L: Mount empty pair now
  par Independent reads
    L->>A: Both snapshots
  and Refresh header
    S->>A: Recheck current person
  end
  A-->>P: Late rows ignored
  A-->>L: Fresh rows even if header call failed
```

T4. Reply boundary

```mermaid
flowchart TD
  V[One database view] --> G[Current grants and stamp]
  V --> X[Watermark and ledger]
  G --> E[Eligible activity]
  X --> E
  E --> P[Page and lookahead below watermark]
  E --> H[Held probe at or above watermark]
  P --> O[Entries and cursor]
  G --> C[Current projections and counts]
  P --> C
  H --> B[Response]
  C --> B
  O --> B
  G --> B
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Person, grants, assignment and ledger | Existing writers, unchanged | Stored | Read anew per request | PostgreSQL |
| Eligibility, stamp and xmin | Request reader | One transaction | End or failure | Same snapshot |
| Session generation, list epoch | ConsoleSession | Browser session | Replacement, refusal, sign-out | Confirmed identity |
| Comparison stamp | `_ListsState` | One epoch | First accepted list reply establishes it | Server replies |
| Rows, position, tombstones, safety tick and snapshot flag | Alert controller | Mounted pair | Snapshot or epoch change | Last accepted read |
| Window, panels, jobs, refresh and failed panels | Incident controller | Mounted pair | Apply, collapse or epoch change | Accepted list and details |
| Reading order, focus, selection, announcements | List widgets | Mounted subtree | Keyed rebuild | Current widget state |
| Source suffixes | ConsoleSourceIds | Pair | Dispose pair | Accepted sources |
| Wake and authorization timers | LiveAccess per subscription | Stream | Close or expiry | Live session check |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Reader or database | No partial page | Existing error and next read, busy uses short retry | Yes | API caller, console on error |
| Stream or transport | Stale, no authority inferred | Bounded backoff and D5 | Yes | Offline, Reconnecting, Catching up |
| Session or local checks | Clear both, cancel work | Sign in or Try again | Only after confirmation | Reader |
| Client process | Lose cursors and timers | Restore identity and both snapshots | Yes | Reader sees loading |
| Replaced controller | Late success or failure | Ignore, no old retry | No need | No stale announcement |

## Resource Bounds (FULL)

| Queue / buffer / transfer | Bound and behavior at limit | Timeout | At 10x / 100x |
|---|---|---|---|
| Ledger and probe | 1 to 1,000 plus one, UI 200, one held bit. Work to prove absence follows unread history, not page size | Existing DB and client limits. No new Alerts deadline | Long gaps get expensive. Advance empty cursor. See negative probe in measurement |
| Grants | One ordered set per list read, linear in memberships, one 32-character result | Same transaction | 500 or 5,000 memberships cost more aggregation, not more queries |
| Incidents | Two admitted reads per API, then busy. 500 rows plus up to page size updates. Members 50 then 200, refresh 200, combined references 16,384 | Two seconds including admission to DB (`S/console/incident_read_budget.dart:7-70`) | More scans and busy responses. Keep paging and the existing ceiling |
| Alerts | 500 at replacement, temporary growth between pulls, 10,000 tombstones (AF:332-350) | Safety pull, stalled warning, not a new timeout | More partial refills, exact counts still scan. No result cache |
| Console | One active read per controller, one pending list demand each, one shared reconnect check. Detail queue and seen sources grow with user activity over the page lifetime | Backoff 1, 2, 4 then 10 seconds (`F/console_connection.dart:47-52`) | Coalesce wakes, not user paging. Old epoch disposes accumulated state. No new per-team work queue |
| Streams | Two per console, one coalesced wake per subscriber, one poll per active API instance | W:99-113,156-178 | At 250 or 2,500 consoles demand scales linearly. No capacity claim. Test deployment size separately |

## Flow & State Gaps (FULL)

### What changes on screen

Keep the approved screens and words. No new visual state or drawing proposed. The existing team-read states remain binding (`openspec/changes/archive/2026-12-27-team-scoped-reads/design.md:106-115`). Compare affected states at matching widths and data before the owner walk. A different layout or new message goes back for a drawing before approval.

- Both tabs can gain or lose rows, badges and counts. Keep normal ordering, filter-empty, empty, partial, no-rules and below-threshold states. A timed replacement alone preserves the filter and route. No announcement of team names or the reason a row vanished.
- On a rights reset the reader can see Connecting, then fresh lists. The header keeps the last confirmed role until a successful check. Both tabs start with fresh local preferences. A hidden focused panel closes, not freezes. Drop focus with the old subtree, with no attempt to focus the old number. Do not show a new error, hidden-row placeholder, New badge or Show changes batch for the reset. A normal rank loss still freezes.
- Within a stable view a hidden relation stays one line, a hidden merge destination stays Closed without a name and a hidden co-membership stays absent. Use the existing detail refresh for a link whose entry was suppressed. The version and safety refresh still run (IF:287-297,411-437).
- Keep Offline, Reconnecting, Catching up, Delayed, Error, No access and sign-in distinct. Under D6 neither list warns on successful held-back reads. Delayed still marks a stalled list. No operational entry was rendered by AF:278-293. Even without teams a timed replacement can refresh Last observed without a visible activity event.

### Other clients and the 0.2.0 note

Record the following in `changes/0.2.0.md` and explain the client procedure in `docs/console-feed.md`. No VERSION change. Do not edit the final 0.1.0 notes.

| Missing from a non-admin's alert feed, even with no teams | Evidence |
|---|---|
| `pipeline_failure` and `delivery_failure` / `dead_letter_replayed`, including occurrence and queued count | `S/pipeline/queue_operations.dart:482-496` |
| `pipeline_failure` / `replayed_reconcile_no_event`, including count | `S/pipeline/pipeline.dart:1449-1456` |
| `pipeline_queue` / `dead_letter_expired`, expiry count | `Q/0025_incident_operator.sql:237-239` |
| `output_queue` / `output_overflow` and `output_discarded`, episode and discarded count | `Q/0018_pipeline_partitions.sql:825-839` |
| `matcher_failure` / `rule_failed`, including snapshot, rule ID and accumulated failure count | `Q/0014_matcher_failures.sql:19-25`, A:149-162 |
| `plugin` / `plugin_degraded` and `plugin_recovered`, instance and version | `S/plugin/plugin_status_repository.dart:106-125` |

Monitoring integrations need an installation admin to keep receiving these records. Team or installation operator is insufficient. Incidents never supplies them. Under D7, Alerts note markers now require note access even without teams. Explain the version inference and that note contents remain private. Under D6, successful held-back polls no longer show an Alerts warning. Ledger writes, queue access and deliveries do not change. Counters, `more` and `heldBack` describe only eligible work. Even without teams the incident feed no longer pages through unrelated entries. A role change resets both lists even without teams. Empty pages may advance. The two-second Incidents budget can expire repeatedly on a long hidden gap. On `console_read_failed` with an old cursor, take a snapshot to recover current state instead of retrying the same gap indefinitely. Persist returned cursors unchanged. Follow `more`, not gaps. A wake is a hint, not a record. Compare stamps across all four replies. Discard old materialized views on a difference, reload snapshots and periodically refresh Alerts even on equality. This recovers current state, not missed history. Upgrade all API processes and reload clients before enabling any future teams. Do not downgrade to an unscoped reader.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Existing parameterized Serverpod reads and PostgreSQL repeatable read | Reuse | A:39-55 and I:151-166 already support one decision across several statements. A role on a pooled connection or routing setting cannot mask one peer or control lookahead | Framework support for the same joins and projections |
| Aggregate, JSON and SHA-256 | Reuse | A role alone misses membership changes. Standard encoding avoids delimiter ambiguities | A committed equivalent rights revision on every writer |
| Existing Flutter keys and timers | Reuse | Page widgets retain details independently. The pending safety callback still runs after a pause | A demonstrated gap while the browser is running and reads succeed |
| Per-team streams, trigger, revision column, job, index, separate polling call, flag, second policy or grant cache | No | None needed for the observed queries or read boundary. Invalidation would expand to writers | Sustained measured overload or a new freshness requirement |

Checked [Serverpod 4.1.0 database source and API comments](https://pub.dev/api/archives/serverpod_database-4.1.0.tar.gz) for `unsafeQuery`, `transaction` and `QueryParameters`, [PostgreSQL 16 isolation](https://www.postgresql.org/docs/16/transaction-iso.html) for the first-statement snapshot, and [Flutter AppLifecycleListener](https://api.flutter.dev/flutter/widgets/AppLifecycleListener-class.html) for show, resume and disposal. The existing timer suffices without a lifecycle callback. No package adoption or fork. The existing libraries cover transport, timers, encoding and hashing. They cannot choose Correlia's entry eligibility or which local reading state to discard.

## Risks / Trade-offs

- A rights reset loses reading position even on a promotion. Retaining expansions risks disclosing a hidden peer. Prefer a fresh view.
- Access can change and return to the same set between checks. No intermediate state is promised. Every actual server read still checks the current view.
- Negative scans and repeated heavy snapshots can exceed local goals. Use the measured query shape and existing refill schedule. The [cost report](measurement.md) separates the heavy and quiet risks. Check both in 2f.

## ADRs

- **In force, constraining this change:** 0017, 0043, 0046, 0048, 0050, 0052, 0053, 0055 and 0057.
- **To record during apply:** 0058, live feed eligibility and replacement, carrying C1 to C3. Narrow 0017's global feed and held signals and 0048's viewer access, extend 0055 and 0057. Update `openspec/architecture.md:208-216,313,360,389,398` and the ADR index. Leave accepted ADRs unchanged.

Opus 5.6 returned REVISE in round one. The coordinator runs the second and final design review. Owner approval of this plan and permission to build are separate gates.
