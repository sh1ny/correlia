# Design

## Triage

Baseline `065f0e7b`. S = `correlia_server/lib/src`, Q = `correlia_server/schema`, T = `correlia_server/test`, F = `correlia_flutter/lib/src`. I = `S/console/incident_console_reader.dart`, M = `S/console/incident_member_reader.dart`, B = `S/console/incident_read_budget.dart`, A = `S/feed/feed_reader.dart`, L = `S/simulator/stored_event_lookup.dart`, R = `S/simulator/rule_simulator.dart`.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Endpoint, database reader, panel and widget (`S/endpoints/incident_console_endpoint.dart:42-78`, `F/incident_feed_controller.dart:570-578`, `F/incident_widgets.dart:1459-1495`). |
| T2 State | Yes | The alert model has no labels (`S/models/alert.spy.yaml:1-25`). The panel retains relations (`F/incident_feed_controller.dart:30-43`). |
| T3 Concurrency | Yes | Separate read transactions, continuations and refresh (`B:36-67`, `M:209-244`, `F/incident_feed_controller.dart:713-760`). |
| T4 Boundaries | Yes | Both member replies carry nullable relation lists (`S/models/console_incident_members.spy.yaml:1-9`, `S/models/console_incident_member_refresh.spy.yaml:1-4`). |
| T5 Volume | Yes | Total over all firing alerts and retained placements (`A:42-51`, `Q/0023_incidents.sql:68-89`). |
| T6 Risk | Yes | Exact counts, related IDs, actors and event evidence (`I:119-133,156-161,192-201`, `L:76-116`). |

TIER: FULL

## Context

S1 and S2 in the proposal protect against signed-in outsiders guessing keys, counting or following links, and former members reusing sessions, cursors and loaded IDs. Trust admins and people with database, configuration, server or secret access. Incorrect source labels and recipients of NATS or webhooks are outside the boundary. Do not promise constant time or revoke information already delivered.

### Differences from the outline based on `2bfc26de`

| Main | Consequence |
|---|---|
| `openspec/specs/call-access/spec.md:9-45`, `S/console/console_access_policy.dart:15-35`, `changes/0.1.0.md:5-16` | HTTPS, admin-only failed work, source release and systemd have landed. Keep production and local checks, both install paths and the 29 unary calls and one stream. No new method or registry row. ADRs through 0056 are taken. |
| `Q/0027_team_access.sql:3-17`, `S/people/team_access.dart:15-35,46-66`, `S/models/person_role.spy.yaml:3-10` | Team storage and the incident reference already exist. Reuse `TeamAccess.allows(.read, ...)`, not a new policy API or the action-only decision. Installation `incidentOperator` is not team `operator`. The two planned search indexes are absent. Leave them to 2f. The incident index is still open pending measurement. |
| `openspec/specs/team-access/spec.md:3-11`, `docs/adr/0055-team-access-and-actions.md:48-68` | The fifth existing spec explicitly excludes reads. Correct it as well as the four planned deltas. One error order already applies with or without teams. Do not change actions or private notes. |
| `S/models/alert.spy.yaml:5-25`, `S/state/alert_state_service.dart:308-322`, `Q/0024_incident_pipeline.sql:78-97` | There is no durable label map to read. Bring the planned nullable column forward, not assignment. The initial insert can be the only write. Both paths need attention in 2e. |
| `I:45-105,107-132`, `M:269-306`, `openspec/specs/operator-console/spec.md:161-166` | History here means snapshot status, explicit links and member departures. There is no separate history call. `relatedIncidentId` on a change is feed data for 2d. Uncrossed is not the same as unauthorized. |
| `L:76-104`, `Q/0018_pipeline_partitions.sql:51-54` | A notice has no raw key. The approved admin-only notice rule changes one answer even with no teams. Document it before 0.1.0. |

## Decisions

### D1: Keep the access decision in the read transaction

- **Choice:** Keep the existing admission and read transactions. Supply the authenticated identity and the pod's `TeamAccess` to each protected reader. Use its read condition on incident aliases and on a registered key projected as `team_id`. The helper owns every grant, including the admin-only notice condition. No client rights.
- **Rejected:** A separate grants query outside the transaction can disagree with the rows. Endpoint roles alone cannot express per-peer access. Fetching everything and filtering Dart objects would leak counts and consume page slots.
- **Reversal cost:** low for the query wiring.
- **Important:** no, implements S1 without changing admission.
- **Chosen by:** agent

Keep `requireLogin`, `People.admit` or `People.admitOperator` before input validation (`S/endpoints/alert_console_endpoint.dart:11-23`, `S/endpoints/incident_console_endpoint.dart:14-23,42-78`, `S/endpoints/rule_simulator_endpoint.dart:37-50`, `S/people/people.dart:38-55`). Carry the request's authenticated UUID, not a role or email. `B:42-62` opens a different internal session. Do not read its authentication. Resolve the active person again by `person."authUserId"` inside the repeatable-read view, using the bound UUID and the unique key (`S/models/person.spy.yaml:5-13`). No active person means `People.notSignedIn`, not a public fallback. Recheck the installation minimum for stored simulation in that view before the event lookup, preserving its denial. Select id and role once per transaction, bind them as a one-row caller in later SQL or use the same active-person subquery. No new round trip per team, peer, event or alert. Keep the watermark first on snapshots (`I:32-42`, `A:36-42`).

Use the existing pod override (`S/pipeline/operator_runtime.dart:34-39,68-81`) through a shared accessor, not a second registry. Pass a required read context to protected methods, not an optional bypass on unauthenticated sessions. Direct reader fixtures must supply a real active identity (`T/db/change_feed_test.dart:63-75`, `T/db/incident_console_feed_test.dart:26-42`, `T/db/rule_simulator_test.dart:196-210,525-542`). A refusing implementation must dominate even admin, missing labels, empty teams and notices. No role shortcut outside the helper. Extend the existing test double for the notice condition.

[Serverpod 4.1.0](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/skills/serverpod-database/SKILL.md#raw-sql) already provides `unsafeQuery`, `QueryParameters.named` and explicit transactions. Use fixed aliases and bind all data. Its `inSet` takes values, not the grouped SQL needed here. [PostgreSQL 16 repeatable read](https://www.postgresql.org/docs/16/transaction-iso.html#XACT-REPEATABLE-READ) fixes the view at the first query. [Row security](https://www.postgresql.org/docs/16/ddl-rowsecurity.html) normally exempts owners, requires pooled identity handling and cannot by itself collapse concealed links. No new package, policy engine, session setting or custom parser. Use Flutter's existing text and semantics for non-links (`F/incident_widgets.dart:1616-1630`).

### D2: Read the approved label slot now

- **Choice:** Step 28 adds `alerts.team_id text` nullable, without default, foreign key or backfill. Resolve it by exact `team.key` at read time. Add no alternate storage. This moves the DDL only.
- **Rejected:** Looking up the last event by fingerprint conflates stale, future and applied observations and loses labels when events expire. A literal null until 2e would leave the fallback untested against real alert rows. A foreign key forbids unknown keys.
- **Reversal cost:** low before activation. The eventual field and null-on-upgrade policy are already approved.
- **Important:** no, sequencing within the approved storage contract.
- **Chosen by:** agent

Follow the SQL-owned `silent_tombstone` precedent (`Q/0007_icinga2_reconcile.sql:17`). Register `Q/0028_team_reads.sql` after step 27 (`S/schema/schema_steps.dart:135-139,185-222`). Keep the normal 30 s lock timeout and atomic version insert. Stop processes first. Preserve the column in repair migrations. No model snapshot rewrite. A new row stays null, and updates leave a seeded key alone. In 2e alone, write the final enriched `team` value or null on the winning insert and update, including unknown keys. Stale and duplicate input cannot replace it. Pin rule teams at opening, validate keys and raise the publisher minimum there. Old alerts can stay public indefinitely until a winning observation or team crossing. No new alert or event index, job or configuration proposed.

### D3: Use the incident set before the label

- **Choice:** An alert is readable through any qualifying team's membership. Only an empty qualifying set falls back to the registered label. The incident itself grants its members' details independently. Apply the same decision to stored simulation, with an event-only fallback and admin-only notices.
- **Rejected:** Current placements alone expose a cleared or refired alert. An OR with the label or an old unassigned placement defeats the team restriction. Filtering incident members by standalone visibility would contradict the approved public-parent example.
- **Reversal cost:** high, disclosed rows and prior event evidence cannot be recalled.
- **Important:** yes, access contract.
- **Chosen by:** user, 2026-12-25.

For the snapshot, group placements by `alert_id` after `i.crossed_version IS NOT NULL AND i.team_id IS NOT NULL`. Never test `active`, status, latest rule or the list window. `bool_or(TeamAccess.read(i))` over qualifying rows supplies true or false. A left join with no group supplies null. Only then use `TeamAccess.read(k)` where `k` projects `team.key AS team_id` matched to the label. An unregistered key produces a null team on that alias. A false aggregate must not fall through. Use the same SQL builder for the single-key version restricted to that alert ID. `incident_alerts_latest_idx` starts with alert ID (`Q/0023_incidents.sql:68-89`). The probe tests skipping the aggregate for an empty registry, which cannot have assigned incidents because of step 27's foreign key. It never skips the read condition.

Keep `A:42-57`'s firing predicate, display severity, descending firing time with nulls last and ID tie. Apply the condition before `count(*) OVER()`, ordering and LIMIT 500. No duplicate alert for multiple placements. Empty gives zero, otherwise `omittedCount = readable firing total - returned`. History, current versions, gaps in global IDs and the watermark do not grant rights.

### D4: Parent first, then each reference

- **Choice:** Treat inaccessible parents like missing parents. For accessible parents expose their own facts, including current actors, latest visible activity and `canReopen`. Expose one "linked elsewhere" line for any number of inaccessible explicit links. Never expose a hidden peer's identity, direction, time or count.
- **Rejected:** Filtering only the related list leaves merge, split and departure IDs elsewhere. A placeholder per row leaks multiplicity. Masking every unlisted peer breaks established below-threshold navigation.
- **Reversal cost:** high for returned facts.
- **Important:** yes, visible contract.
- **Chosen by:** user, approved plan and 2026-12-26 "One order for everyone".

| Read | Order and output |
|---|---|
| `incidentConsole.snapshot` | Scope tenant counts and both ordered selects in `I:154-184` before their limits. Crossed open first by display severity, newest opening and number, then crossed ended by latest visible change and number. Count uncrossed open and resolved separately, never closed uncrossed. Omitted open and ended equal respective totals less displayed. Scope the detail IDs before actor, member and configuration joins (`I:187-244`). Keep global `hasRules`, real policy, `canReopen` even if a newer group is unreadable, local actor addresses and flags, version and last change. Keep member total, active and actual manual firing-at-close counts for readable parents only. |
| `members` and `refresh` | After admission, reject malformed input independent of data (`M:15-41,56-96,113-163`). Keep busy before database work. Add the condition inside `_incident` with tenant and crossing (`M:194-206`). No row gives `not_found` before bounds against stored version, reorder checks, anchor comparisons, counts, exclusion effects, metadata, peers or refresh, including empty requests. No extra ID existence test. |
| Allowed pages | Keep `M:210-286`'s fixed interval, legacy null placements, stale on in-cohort reorder, invalid anchor otherwise, 50 then 200 plus one probe. Total and firing cover the whole parent. Cohort total precedes exclusions and cursor. Only returned rows receive peer queries. Missing alert details leave the placement intact. A public parent can display the summary, source and URL of an alert absent from Alerts. No new alert lookup route. |
| Allowed refresh | `M:290-310` intersects up to 200 IDs with this parent. Ignore unrelated IDs, no existence result. Return relations only on request, including an empty ID set. A continuation or new interval without relations cannot reset cached link state. |
| Explicit links | In both directions of `I:109-149`, evaluate the peer's team in SQL. Return only allowed rows in existing time/ID order. Compute an independent `EXISTS` for disallowed links, not a count. Keep readable uncrossed references unlinked with the threshold explanation. A hidden crossed peer is not an off-window peer. No extra lookup per row. |
| Other memberships | Restrict `M:320-345` before sort and limit to readable active crossed peers other than this parent, unique per alert and peer. No flag for mere co-membership. Count only readable explicit rows plus returned member-peer pairs. Probe 16,385 links, then remaining allowance plus one pair. Exactly 16,384 succeeds. More gives `console_read_failed` without partial results, even on a links-only request. The flag costs no slot. |

### D5: Carry one bit with the relation list

- **Choice:** Add `linkedElsewhere: bool, default=false` to `ConsoleIncidentMembers` and `ConsoleIncidentMemberRefresh`. Update it only with non-null `related`, including an empty replacement. Reuse nullable identifiers for masked history. No synthetic relation or placeholder ID.
- **Rejected:** A sentinel needs invented fields in `S/models/console_incident_relation.spy.yaml:1-8`. A separate request could see a different grant.
- **Reversal cost:** low, additive reply fields before team activation.
- **Important:** no, representation of D4.
- **Chosen by:** agent

Mask `mergedInto`, `splitFrom`, `mergedMembers` for inaccessible counterparts and `departureIncidentId` for a hidden destination in SQL, before serialization (`I:193-204,340-347`, `M:349-355,396-409`). Join by the actual historical ID, not current placement. Suppress move-specific detail for an inaccessible destination, returning a departed membership without a move kind, destination or move time. Keep real clear times and old unknowns. Calculate `firingAtClose` using the real merge key before masking. It is a count, including zero, for manual closure and null for a merge (`I:204,212-214`). A split normally copies its parent's team (`S/incident/incident_operator_writer.dart:410-416`). Test a hidden origin as a projection case, not a new cross-team split path.

#### Open owner choice: who merged into a hidden incident

**Important: yes.** The owner has not chosen. The approved outline keeps local actors. The proposed exception below requires explicit approval before changing that rule. Apply the chosen branch to TR17 and TR23, ADR 0057 and the later 2d feed projection. No client preference or setting.

- **Recommend omitting the name** as in `states/merge-hidden.html`. "Closed by" sounds like manual closure. Only `incidentExplanation` uses `closedBy` and `closedByRemoved` in the console (`F/incident_words.dart:84-115`). The nameless version needs neither. For this reader and this hidden merge only, project `closedBy=null`, `closedByRemoved=false` in SQL, including the fallback stored reference in `I:198-200`. Keep `closedAt`. Do not send an unused address or removal hint to the browser. This narrows ADR 0050 for this snapshot, not the stored attribution.
- **Alternative:** `states/alternative.html` keeps `closedBy` and its real removal flag. Readers can ask the person what happened. Use the existing actor formatting, including removal wording, and keep the neutral folded status. Never substitute "by hand" for a missing actor.

Both choices preserve the owner and genuine manual closer, even when a successor or split origin is hidden. Keep normal actor resolution on readable links and for admins. `splitBy` has no sentence once the origin disappears (`F/incident_words.dart:136-152`). Show no splitter there. Keep the existing local actor contract for that field, including the retained ended reference, unless the owner changes it. Do not copy it into other text. The actor choice qualifies D4's general rule.

#### Proposed screen reference

`/mnt/f/Dev/study/correlia-team-reads/` is **proposed, binding once the owner approves it with the plan**. The folder has no Git commit. Use the SHA-256 list under "Files" in `notes.md` instead. SHA-256 of `notes.md` itself: `8911c2c1b1f63760d1f76288b29e0961e41f2d47a49cb2e865c37598d65706c6`. Start with `overview.png`, then `index.html`, `states/` and the matching `shots/`. The selected closer variant alone binds. Keep these files outside the repository. Approval covers placement, spacing, sizes, colours, type, icons, wording and both themes. The sample omits rows and an older-incidents count, not requirements to remove them. Enlarged text, changing links and namespace endings need additional checks.

#### Screen inventory checked against main

- Alerts and Incidents reuse loaded, empty, partial, filtered, no-rules and below-threshold states. Badges, omissions and filter counts reflect returned scope, with no count of restricted work (`F/alert_list_page.dart:88-101,248-249`, `F/incident_list_page.dart:675-677,722-724,880-888`). No new loading, offline, busy, stale page, retry or access-denied state. A refused detail request uses the existing failed-read path, not a team-specific error (`F/incident_feed_controller.dart:586-605,744-762`).
- Expansion: no hidden links means no line. Hidden only or mixed means one plain "linked elsewhere", once in semantics too. Readable listed links still open. Readable off-window or frozen numbers remain plain. Readable uncrossed peers keep the threshold wording. A successful replacement adds or clears the bit. Omitted, failed or superseded updates preserve the accepted state. Carry it through first page, rebase, retry and refresh (`F/incident_feed_controller.dart:577,641,679-708,720-731`).
- Put the line last under Related, never in chronological order. Give it ordinary neighbouring text styling without a new icon, tooltip, announcement or focus stop (`F/incident_widgets.dart:1459-1495,1616-1630`). Folded rows need no link bit. Null `mergedInto` and `firingAtClose` on a closed row mean "Closed", not "Closed by hand". On an open row with `admissionEnd='split'` but no `splitFrom`, omit origin, splitter and split time and do not promise automatic joins. Keep ended states first and omit the successor sentence when the age-limit successor is hidden (`F/incident_words.dart:7-14,102-178`).
- The opening claim that the rule grouped these alerts is also false after an unseen incoming merge. With no visible origin, use neutral grouping for `admissionEnd='split'` or a hidden link without a readable incoming merge. Preserve the split-style punctuation and namespace or source ending. Otherwise retain visible split provenance or the existing "except those merged in" wording (`F/incident_widgets.dart:855-880`). The namespace collision check skips only non-null `splitFrom` (`F/incident_list_page.dart:338,781`). A masked origin can therefore get an ordinary distinguishing label. Keep that behaviour.
- Without both departure time and destination, the existing formatter repeats the state on phones and builds an empty text line at 700 through 1,000 logical pixels. Omit the departure content, also for old records and admins. Wider rows keep an empty cell. The state already shows "Left" without an icon. Other readable placements alone populate Also in (`F/incident_widgets.dart:1759-1814,1861-1900,1926-1934,1950-1975,2008-2015`). No new simulator screen. The CLI uses the same RPC (`correlia_server/tool/simulate.dart:48-58`).
- **Limits on disclosure claims:** "Closed" beside "Closed by hand" implies a merge. "Left" without a time implies a move in current records, though older history can be incomplete. Opening, closing and last-change times belong to the readable incident and can coincide with a link, split or merge. No automatic joins without an age limit can suggest a split. Reopen eligibility can imply newer work, and gaps in numbers already arise from thresholds and the window. Release text may promise withheld peer details, not secrecy of these inferences, activity or timing.

### D6: Authorize at the stored key

- **Choice:** Preserve input-only checks, then restrict the indexed candidate set in the read-only transaction before ordering, raw access or evaluation. Keep the parser and matcher unchanged.
- **Rejected:** Filtering after selecting one row hides another eligible disposition and exposes raw availability or evaluation time. Inferring from the submitted draft lets the caller choose access.
- **Reversal cost:** low, the lookup keeps its key and existing failure type.
- **Important:** no, internal order required by D3.
- **Chosen by:** agent

1. Keep input shape, timestamp, disposition, pasted validation, draft sizes, JSON syntax and correlation draft parsing before lookup (`R:72-127`, `S/simulator/simulation_input.dart:16-18`). Those errors depend only on submitted input. Pasted events require no alert check. Active-config-dependent matcher validation stays after authorized lookup (`R:179-224`).
2. Restrict `events` by exact UTC microsecond and UUID, plus explicit disposition if supplied. The key is `(observed_at,event_id,disposition)` (`Q/0018_pipeline_partitions.sql:86-89`). Separate internal `system_activity_id IS NOT NULL` first, admin only, never label fallback. An allowed internal row still lacks sender evidence. For ordinary candidates match `alerts.tenant='default'` and `fingerprint=correlia_event_subject(e.payload)` regardless of firing status (`S/event/canonical_event.dart:680-686,1007-1009`, `S/models/alert.spy.yaml:22-25`). If `a.id` exists, use D3 even for a null key. Otherwise project `data.labels.team` from the stored final CloudEvent, not raw, draft or siblings. No second event query.
3. For that projection only, convert UTF-8 bytes to text, use the `strpos` guard and exact negative-lookbehind, paired-backslash capture and global substitution in `Q/0011_event_subject_text.sql:7-17` before `::jsonb #>> '{data,labels,team}'`. Replace actual `\u0000` escapes with `\u0001`, retaining preceding pairs. Do not change `\\u0000`, use plain replace, rewrite the indexed function or alter stored or decoded bytes. [PostgreSQL JSON types](https://www.postgresql.org/docs/16/datatype-json.html#JSON-KEYS-ELEMENTS) reject NUL even in unrelated fields. Limit projection to key candidates, not an event scan.
4. Return only authorized candidates to `L:87-104` for ready, late, future_dated preference. An explicit choice never substitutes another. None gives exactly `event_not_found` on `eventId`, including normal request-derived rule source. No raw/pin read, decode, sibling facts, selection error, trace, active configuration, external query, optional budget or evaluation on this path. Keep `raw_unavailable` and `ambiguous_member` only for readable evidence (`L:109-183`). A readable batch can require decoding siblings internally, never returning them. Permission reads placement, the preview engine still reads no incident state and predicts no join. Do not create a timing oracle via optional work or retries. Ordinary index hit, payload projection and server load can vary. Compare observable work and outcomes, not elapsed milliseconds.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Release | Five reads now | Enable teams early | high | yes | user |
| S2 | Access | Crossed teams win | Public history wins | high | yes | user |
| D1 | Wiring | Bind identity in read view | Cached grants | low | no | agent |
| D2 | Label | Nullable slot now | Reconstruct from events | low | no | agent |
| D3 | Alert | Any qualifying team else key | Latest placement | high | yes | user |
| D4 | References | One line and identical refusals | Name or count hidden peers | high | yes | user |
| D5 | Protocol | Bit with relations | Placeholder relation | low | no | agent |
| D6 | Lookup | Filter before preference | Check chosen row later | low | no | agent |

## Assumptions

None. The performance question below is open and blocks approval, not an assumed result.

## Carried constraints

- C1: Scope before ranking, counting, peer limits or disposition selection. Membership evidence follows its parent. Kind: invariant. Destination: ADR 0057.
- C2: No team creation while either feed or assignment remains incomplete. Kind: deliberate gap. Destination: ADR 0057.
- C3: Null on old alerts, unknown keys retained, no reconstruction from event retention. Kind: invariant. Destination: ADR 0057.
- C4: Preserve escaped backslash pairs before casting the label projection. Kind: invariant. Destination: doc comment: `correlia_server/lib/src/simulator/stored_event_lookup.dart lookupStoredEvent`.

## Diagrams (FULL)

T1. Dependencies

```mermaid
flowchart LR
  Endpoint --> Reader
  Reader --> TeamAccess
  Reader --> PostgreSQL
  Reader --> Reply --> Panel
```

T2. Label lifetime

```mermaid
stateDiagram-v2
  [*] --> NullKey: step 28 or insert
  NullKey --> Unknown: fixture only in 2c
  Unknown --> Known: matching registry key appears
  Known --> Known: display name changes
```

T3. Membership change

```mermaid
sequenceDiagram
  Reader->>DB: Start repeatable read and take snapshot
  Admin->>DB: Commit removal in another transaction
  Reader->>DB: Read identity, grants and rows in original view
  DB-->>Reader: Original scope
  Reader->>DB: Next request with old cursor
  DB-->>Reader: New scope before anchor checks
```

T4. Reply boundary

```mermaid
flowchart TD
  Parent -->|missing or inaccessible| NotFound
  Parent -->|readable and crossed| Page
  Page -->|relations omitted| Keep[Keep accepted links]
  Page -->|relations requested| Replace[Readable links and one bit]
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Schema and nullable slot | Step runner, later alert writer for values | Durable, no reconstruction | PostgreSQL |
| Person and grants | People service, only fixtures for grants until 2f | Re-read each call, removal clears grants | `person`, `team_member`, `team` |
| Incident and placement facts | Incident writer | Retained across requests, no read mutation | `incidents`, `incident_alerts`, `incident_links`, `activity` |
| Decision, page, chosen event | One read transaction | Ends on completion or rollback, no access cache | Transaction view |
| Link bit and visible relations | Panel controller | Replace together, discard with panel | Accepted reply, never an authorization source |

## Failure & Visibility (FULL)

| Failure | Recovery and retry | Who sees it |
|---|---|---|
| Upgrade fails | Roll back step and version, correct fault and restart stopped installation. Restore pre-upgrade backup for rollback. | Operator gets step failure. |
| Session, role or resource refusal | No protected partial reply. Retry uses new rights. | Caller gets existing admission error or absence. |
| Pool, deadline, overflow or database failure | Release transaction on settlement. Retry a fresh read, never return a prefix. | Existing busy, failed read or RPC failure, panel warning on failed refresh. |
| Raw evidence expires | No reconstruction or mutation. Retrying cannot recreate expired evidence. | Only an authorized operator gets the evidence error. |
| Panel closes during read | Ignore superseded results. Open again for fresh data. | Reader sees no stale insertion. |

## Resource Bounds (FULL)

| Work | Bound and action | At 10x or 100x |
|---|---|---|
| Incident reads | Two slots, two seconds total, no waiting queue or writer lock (`B:7-30,68-86`). 500 details and exact counts. | More scan work may hit the deadline. Keep failure atomic, measure before indexing. |
| Members | 256-character cursor, 10,000 exclusions, 50 or 200 plus one, 200 refresh IDs, 16,384 visible references (`M:5-9,62-65,252-263,320-338`). Same incident budget. | Hidden peers cost SQL work but no transfer slots. Extra visible reference fails, larger cohorts page. |
| Alerts | Exact totals require all firing candidates and qualifying history, potentially unbounded. Limit transfer to 500. No new application timeout (`A:35-58`). | Hashes and window may spill. Inspect buffers and real RPCs before considering another index. No list of team IDs in Dart. |
| Simulation | At most three dispositions, one selected raw decode, 5 s per existing lookup, 64 KiB per draft (`L:61-86,111-128`, `R:16-17`). | Keyed lookup stays bounded by one alert's history, not every alert. No new queue or evaluator. |

## Flow & State Gaps (FULL)

A grant committed before the view applies now, one committed later applies next call. A resumed page gets no grandfathered access. No snapshot survives a process restart. Read failures cannot write incident or delivery state. Retain the current panel's late-result checks, not a new polling loop.

**Before 2d:** `I:46-105` shares `_view` with snapshot. Pass scope explicitly on snapshot and keep the existing feed branch distinct. Do not accidentally scope only feed totals while leaking entries. `A:63-146` can return unrestricted changes, operational entries and current alerts. The incident feed can restore unrestricted windows, counts, actors, update rows and related IDs after a filtered snapshot (`F/incident_feed_controller.dart:365-422`). Paging, `more`, `heldBack`, cursor gaps and wake timing can signal other activity. Open or frozen panels can retain earlier facts. No promise of connected-list revocation here. Scope both feeds and replace stale views in 2d.

Main remains safe because there is no creation path (`openspec/specs/team-access/spec.md:23-32`, `S/correlation/correlation_document.dart:136-145`, `S/incident/incident_store.dart:393-410`, `Q/0027_team_access.sql:1-17`). Labels cannot register teams. Do not seed an installation, downgrade to unscoped servers, or claim team isolation, private live lists or completed SEC-7. The notice error is the exception to unchanged no-team replies.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Why and reconsideration |
|---|---|---|
| Shared SQL and per-read identity | Yes | Otherwise totals and peer IDs leak. Revisit only if the database boundary changes. |
| Nullable slot, link bit | Yes | No durable fallback or way to distinguish no links from hidden links today. Remove only if those requirements change. |
| Event column, cache, job, extra permission call, per-team stream, new lock, retry or flag | No | The stored key and transaction already supply evidence. Revisit for a different retention or immediate cancellation contract. |
| Additional index or empty-registry optimization | Open | Decide from both measured plans, not the earlier simplified timing. |

## Risks / Trade-offs

- Hidden placements cost work. A statement timeout is an infrastructure failure, not a substitute for an access result. Do not make hidden rows consume application limits.
- A public parent can show a restricted alert's membership details. This is the intended distinction, not a way to simulate that event.
- Extra fields in generated replies require regenerating both sides. Preserve older replies by defaulting the bit to false. Upgrade before assigning data.

## ADRs

- **In force, constraining this change:** 0034, 0039, 0043, 0046, 0048, 0049, 0050, 0052, 0053, 0055 and 0056. Keep exact stored history, the current operator and queue boundaries, actor attribution, HTTPS and both install paths.
- **To record during apply:** ADR 0057 `team-scoped-reads`, plus `openspec/architecture.md`. Extend 0055 to these reads. Narrow 0048 and 0050 as to which rows a signed-in reader can see, 0043 as to disclosed peers and 0034 as to stored candidates. Record the owner's closer decision and narrow 0050 for that actor only if the owner chooses omission. Do not edit accepted ADRs.

## Open measurement before approval

The gaming check prevented a run. Both p50 and p95, readable row counts and actual plans are open. Do not substitute the older probe. The snapshot query shape, empty-registry shortcut and proposed `incidents(team_id,id)` index remain open until measured. Compare with and without that index if it affects the plan. Prefer no additional index if PostgreSQL scans the same inputs. If the 250 ms local RPC p95 is at risk, inspect the slow node and test the smallest change before approval. SQL execution excludes network, commit, concurrent writers, serialization and RPC overhead. Repeat real RPC measurements in 2f. No timing assertion in CI.

Run the following psql input in a fresh isolated PostgreSQL 16 Linux database only. Temporary tables use narrow synthetic rows with the snapshot display fields. Record server version and work memory. One warm query per case precedes 30 `EXPLAIN ANALYZE` samples with node timing off. Report continuous percentiles and a separate buffers plan. The caller has 50 of 100,045 memberships, 25 operator grants. The other 19,999 people have five each. There are 1,000 teams, 25,000 incidents with every 101st unassigned and every 11th uncrossed, 100,196 placements including departed rows, 120,000 firing alerts and 100,000 unrelated activity rows. The second pass clears grants, teams and both assignments, not the people or work.

```sql
\set ON_ERROR_STOP 1
SELECT version(); SET jit=off; SHOW work_mem;
CREATE TEMP TABLE person(id uuid primary key, role text, active boolean);
INSERT INTO person SELECT md5(n::text)::uuid,'viewer',true FROM generate_series(1,20000)n;
CREATE TEMP TABLE team(key text primary key);
INSERT INTO team SELECT 't'||n FROM generate_series(0,999)n;
CREATE TEMP TABLE team_member(person_id uuid,team_id text,role text,primary key(person_id,team_id));
INSERT INTO team_member SELECT md5(n::text)::uuid,'t'||((n*17+j)%1000),case when j%2=0 then 'operator' else 'viewer' end FROM generate_series(1,20000)n CROSS JOIN LATERAL generate_series(0,case when n=1 then 49 else 4 end)j;
CREATE TEMP TABLE incidents(id bigint primary key,team_id text,crossed_version bigint);
INSERT INTO incidents SELECT n,case when n%101<>0 then 't'||(n%1000) end,case when n%11<>0 then 1 end FROM generate_series(1,25000)n;
CREATE INDEX ON incidents(team_id,id);
CREATE TEMP TABLE incident_alerts(incident_id bigint,alert_id bigint not null,rule_id text,join_seq bigint, active boolean, primary key(incident_id,alert_id));
INSERT INTO incident_alerts SELECT 1+((n*23::bigint)%25000),1+((n*41::bigint)%90001),'r'||(n%4),n,n%3<>0 FROM generate_series(1,100196)n;
CREATE INDEX ON incident_alerts(alert_id,rule_id,join_seq desc);
CREATE TEMP TABLE activity AS SELECT n AS id,n%25000+1 AS entity_id FROM generate_series(1,100000)n;
CREATE TEMP TABLE alerts AS SELECT n::bigint id,1::bigint version,'firing'::text status, (array['critical','warning','error','unknown','info'])[1+n%5] severity, repeat('x',64) summary,'source'::text source, timestamp '2026-01-01'+n*interval '1s' since, timestamp '2026-01-02' observed, null::text url,case when n%4=0 then null when n%4=1 then 'other' else 't'||(n%1000) end team_id FROM generate_series(1,120000)n;
ANALYZE alerts; ANALYZE incidents; ANALYZE incident_alerts; ANALYZE team; ANALYZE team_member; ANALYZE person;
CREATE TEMP VIEW result AS WITH caller AS MATERIALIZED (SELECT id,role FROM person WHERE id=md5('1')::uuid and active), assigned AS (
 SELECT ia.alert_id,bool_or(c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id)) AS ok
 FROM incident_alerts ia JOIN incidents i ON i.id=ia.incident_id CROSS JOIN caller c
 WHERE EXISTS (SELECT FROM team) AND i.crossed_version IS NOT NULL AND i.team_id IS NOT NULL GROUP BY ia.alert_id)
SELECT a.id,version,status,severity,summary,source,since,observed,url,count(*) over() total FROM alerts a CROSS JOIN caller c
LEFT JOIN assigned s ON s.alert_id=a.id LEFT JOIN (SELECT key AS team_id FROM team) k ON k.team_id=a.team_id
WHERE status='firing' AND coalesce(s.ok,(c.role='admin' OR k.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=k.team_id)))
ORDER BY CASE severity WHEN 'critical' THEN 0 WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3 WHEN 'info' THEN 4 ELSE 3 END,since DESC NULLS LAST,a.id LIMIT 500;
CREATE TEMP TABLE samples(mode text,ms float);
DO $$ DECLARE i int; p json; mode text; BEGIN FOREACH mode IN ARRAY ARRAY['teams','none'] LOOP
IF mode='none' THEN TRUNCATE team,team_member; UPDATE incidents SET team_id=null; UPDATE alerts SET team_id=null; ANALYZE incidents; ANALYZE team; ANALYZE team_member; ANALYZE alerts; END IF;
RAISE NOTICE '% readable %',mode,(SELECT total FROM result LIMIT 1);
FOR i IN 1..30 LOOP EXECUTE 'EXPLAIN (ANALYZE,TIMING OFF,FORMAT JSON) SELECT * FROM result' INTO p; INSERT INTO samples VALUES(mode,(p->0->>'Execution Time')::float); END LOOP;
FOR p IN EXECUTE 'EXPLAIN (ANALYZE,TIMING OFF,BUFFERS,FORMAT JSON) SELECT * FROM result' LOOP RAISE NOTICE '%',p; END LOOP;
END LOOP; END $$;
SELECT mode,percentile_cont(array[0.5,0.95]) within group(order by ms),min(ms),max(ms) FROM samples GROUP BY mode;
```
