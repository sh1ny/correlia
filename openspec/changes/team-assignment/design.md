# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Publication supplies pinned rules to two writers. Reads already consume both keys. |
| T2 State | Yes | Snapshots, incident assignments and mutable alert keys survive restart. |
| T3 Concurrency | Yes | Publication can race a claim. Discovery can race the locked fold. |
| T4 Boundaries | Yes | JSON, YAML, database protocols and old snapshots. |
| T5 Volume | Yes | One key per alert or incident, no expiry for ordinary resolved alerts. |
| T6 Risk | Yes | A false label can hide an alert or disclose it to the wrong team. |

TIER: FULL

## Context

See `proposal.md` for scope. Paths below use `S` for `correlia_server/lib/src`, `Q` for `correlia_server/schema` and `T` for `correlia_server/test`. Compare the approved six-part plan with main `23e55ef6`:

| Difference or constraint | Consequence here |
|---|---|
| `Q/0027_team_access.sql:3-16` already stores the incident foreign key. It has neither the proposed `(team_id,id)` index nor the proposed reverse membership and name search indexes. | No table work. Openings use an existing key and reads already join by incident ID. No new query filters incidents by team. Leave administration search to 2f. |
| `Q/0028_team_reads.sql:1-7` already provides nullable alert text without a foreign key and the partial firing index. `openspec/specs/team-access/spec.md:39-58` still forbids a winning write in TR4. | Change a fifth spec, not the read predicate. Preserve both objects during repair. No backfill. |
| `S/people/team_access.dart:21-36,162-187`, `S/simulator/stored_event_lookup.dart:62-74,112-127` and ADRs 0055, 0057 and 0058 already cover both feeds, roles, simulation and placement history. | Keep one check. No extra handling for former members. Keep the owner's later decisions on hidden merges, note markers, roles and partial lists. The old held-back warning is gone. |
| `S/ingest/source_config.dart:3-9`, `S/ingest/bootstrap.dart:261-282,335-352,832-849` support formats 2 and 3 for correlation, and 1 without it. | Do not bump the file format, change the shipped unassigned example or convert old snapshots. |
| `Q/0024_incident_pipeline.sql:3-23,77-112`, `Q/0026_incident_console_history.sql:39-48`, `S/pipeline/pipeline.dart:502-511` | Main has two fences, publisher 6 and processor 2. Changing only publication would allow an old processor to commit a missing or obsolete key. The first alert insert is inside a SQL function. |
| `S/state/alert_state_service.dart:159-198,249-322`, `S/pipeline/pipeline.dart:1039-1046,1171-1209,1284-1310` | State order and forecast precede enrichment. A new row may never get an UPDATE. Carry the accepted label into both existing writes. |
| `changes/0.2.0.md:1-7`, `openspec/architecture.md:400-403` | 0.1.0 is final. Append to 0.2.0, reserve 0059 for apply. Keep the accepted heavy read exception in ADR 0057 and the full load exercise in 2f. |

The threat is a signed-in outsider, including one guessing IDs or continuing after removal. A person with server or configuration access, an admin, a dishonest source and an output recipient are outside that protection. Assignment does not authenticate a claim made by a source.

## Decisions

### D1: Validate an exact rule key at publication

- **Choice:** Add optional `team` beside `id` in a `matcher` version 1 rule. Look up the key in the installation publishing the file. Preserve omission.
- **Rejected:** Creating missing teams or matching names would make a typo a grant. Checking at every firing adds work and lets publication succeed with a broken reference.
- **Reversal cost:** high
- **Important:** yes, configuration and access contract.
- **Chosen by:** user, the approved assignment and upgrade plan.

The same rule in the two supported file syntaxes, inside the existing ingest document:

```json
{"correlation":{"language":"matcher","version":1,"rules":[{"id":"host","team":"payments","when":{"field":"observer.source_kind","op":"equals","value":"icinga2"},"group_by":{"kind":"same_host"},"threshold":{"count":3}}]}}
```

```yaml
correlation:
  language: matcher
  version: 1
  rules:
    - id: host
      team: payments
      when: {field: observer.source_kind, op: equals, value: icinga2}
      group_by: {kind: same_host}
      threshold: {count: 3}
```

`CorrelationDocument.parse` handles both authored and stored content. Add nullable `CorrelationRule.team` and one optional canonical member. Do not write a default or pass it through selector encoding. Require a nonempty, well-formed Unicode string without U+0000. Quote YAML values that would parse as numbers, nulls or booleans. Use the existing document bounds, not a second key grammar. Part 2f owns which keys people can register. No trimming, case folding, Unicode normalization, name matching or interpolation. Do not change the digest of the grouping tuple, the matcher digest or event identity. The public JSON hash includes the revision and the supplied field. An omitted team keeps the old bytes for the same configuration. See `S/correlation/correlation_document.dart:103-150,183-225`, `S/ingest/bootstrap.dart:161-173,274-282,542-545,589-590`.

Both `publish` and `publishConfig` reach `_publish` under the publication lock (`S/ingest/config_repository.dart:84-115,156-194,208-265,288-299`). After the existing guard and revision checks, before inventory, imports or the identical-restart return, collect named keys in canonical **file** order. The evaluated rules are priority-sorted. Use the ordered `snapshotJson.rules` list, not its sorted counterpart. Skip SQL when empty. Otherwise use one `SELECT key FROM team WHERE key=ANY(@keys::text[])` with bound values in the same transaction. Compare the returned set to each original string in Dart. Report the first absent field by zero-based file index, even with repeated keys. No team creation or deletion here. A later registration after this statement requires retrying publication. Existing syntax, snapshot conflict and credential failures retain their order.

An exact restart with the same keys does not move the active pointer. For a change, require `expected_active_snapshot` as today, explicitly null before first activation. Restore earlier content at a higher revision with the current expectation, not by reactivating an old ID. Removing the field requires the same guard. Pins survive. A different installation must publish against its own active ID and registry. The same key there means that installation's team, which may have different members. A snapshot is not a transferable grant.
Keep the lookup on exact restart. The revision check only runs for a changed snapshot with an active predecessor. Skipping restart there while still checking first activation would need another branch or change which error wins. The shared path makes one query for named teams and none for ordinary files.

File-free replicas and pinned readers use stored content, not publication (`S/ingest/ingest_startup.dart:98-124`, `S/pipeline/query_lease.dart:321-329`). Do not check the registry on every read. A full restore must include the registry and memberships. Copying individual database rows is unsupported. A syntactically valid orphaned pin may still match, join or reopen an existing incident without changing its team. A new opening fails its foreign key, never converts the key to null. Treat it as a processing failure, not a public opening. Restore consistent data or fix the configuration and replay failed raw work. An older reader with the closed field list at `S/correlation/correlation_document.dart:136-145,467-470` rejects an assigned rule as `unexpected_field` at the rule, not as omission. Never use an older binary to validate a new file.

### D2: Install both write fences together

- **Choice:** Step `Q/0029_team_assignment.sql` replaces existing functions under the schema and publication locks. Use publisher 7 and processor 3.
- **Rejected:** A publisher-only bump leaves processor 2 able to finish work without recording keys. A new writer registry duplicates the pending-row guard.
- **Reversal cost:** low before release. After release the approved offline upgrade requires a backup to revert.
- **Important:** no, these protocol numbers follow the existing sequence for the approved offline upgrade.
- **Chosen by:** agent

Append the step to `S/schema/schema_steps.dart:132-141` using the transaction at `:185-221`. Take `pg_advisory_xact_lock(1129271884)` after the schema lock. Replace `correlia_require_publisher_version`, `correlia_require_processor` and `correlia_lock_alerts` without changing signatures. Never edit earlier steps. Raise `configurationPublisherVersion` and `_markProcessor` together. Keep the SQLSTATE `55000` messages. The publisher triggers cover new snapshot and secret commitment inserts, not arbitrary reads or a no-op restart (`Q/0005_secret_reuse.sql:33-47`). The processor trigger covers pending-row updates and deletes, including retry and failure, not admission, all operator writes or existing sessions. No new operator receipt protocol. A live old transaction that already passed its checks is not made safe. Old APIs may still read or admit data. Processor 3 also cannot process against the step-28 check for exactly 2. Never run side by side.

Stop admission, drain as the operator guide requires, stop every role and supervisor, take a consistent backup and start one upgraded process through readiness before the others. Reload consoles. Keep unfinished pins if work remains. Restore the backup to revert, not individual tables or an old server against upgraded data. See `docs/ingest-pipeline.md:436-449,462-474,900-906`. A failed schema transaction leaves 28 intact. A later bad file stops that process before readiness but does not undo a committed step. Fix the file and restart the new binary.

### D3: Assign only on creation

- **Choice:** Persist `c.rule.team` in the opening-only branch of `_incidentRow`. No assignment on update. A split inherits its source.
- **Rejected:** Reading the active rule at crossing or reopening moves history between teams. Adding team to the group address splits a live group on edit.
- **Reversal cost:** high
- **Important:** yes, existing incidents and their members keep their readers.
- **Chosen by:** user, approved opening policy and ADR 0055.

`S/pipeline/incident_processing.dart:54-81,97-109` passes each matching rule and its pin. `S/incident/incident_batch.dart:287-362` selects placement. `S/incident/incident_store.dart:335-342,382-384,416-443,468-484` inserts a typed recordset, then clears the opening candidate. Its update list excludes the team. No policy copy, additional query or second source of ownership.

| Path | Team after commit |
|---|---|
| New group, including below threshold, independent matches, successor after close, expiry or cap | Each new ID gets the opening candidate's key or null. A label never fills a missing rule assignment. Hidden group counts already follow that incident. Only crossing gives its team a claim on the alert. |
| Active repeat, join, rejoin, changed grouping, first crossing, resolve, automatic reopen, manual close | The same ID keeps its old team or null. An edit does not force a new ID. A removed rule cannot move an active member. Earlier pinned work can still open under the old rule. |
| Manual and automatic links | Neither side changes. A link confers no placement or grant. |
| Split and merge | `S/incident/incident_operator_writer.dart:190-199,255-278,355-366,409-415` copies the source on split and retains both teams on merge. The target's own team controls the moved members there. Past crossed placements still count. Notes stay on their parent. |

### D4: Use the final label only when an observation applies

- **Choice:** Replace the alert key even on a winning repeat without an activity entry. Store unknown values. Keep the existing rules for silent observations.
- **Rejected:** Reading the source ignores enrichment. Reading the last delivery lets stale evidence undo a newer decision. Keeping the last non-null label prevents clearing it.
- **Reversal cost:** high
- **Important:** yes, visibility after registration.
- **Chosen by:** user, approved final-label and winning-update rule. Silent outcomes follow the existing alert-state contract.

`S/pipeline/pipeline.dart:967-1027,1084-1105,1171-1209` reserves keys, omits silent sync evidence and applies accepted matcher patches. `_Selection.events` already maps original to final event **before** the empty-document and non-firing returns (`S/pipeline/incident_processing.dart:45-64`). It covers exactly applied and repaired candidates (`S/incident/incident_input.dart:3-18`). Reuse this map by reference, keyed by the original event, for the locked service. Do not recompute enrichment, replace source severity or key by fingerprint alone. For direct state-only calls without a matcher the supplied event is final. Distinguish that mode from a missing entry in a pipeline forecast.

1. In `AlertStateService.locked`, for the initial candidate include the final label in its existing JSON record. A lock-only request has no candidate. A silent new tombstone has no label. Add `team_id` and `input.team_id` to the explicit insert in `correlia_lock_alerts`. Keep `ON CONFLICT DO NOTHING`, ordered locks, retry after tombstone deletion and the single-insert fast path. Do not add a blanket second UPDATE.
2. In `_fold` start with the locked row's key, or null for a created row. Only `applied` and `repaired` replace it, in the existing ordering-key loop. Use the same extraction as for insert. A locked winner can lack a selected event in two cases: the forecast differed, or the batch is over its fanout bound and selection stopped early. The fold leaves the key null and does not throw. The existing `_validatePlan` and `batch_bound` checks run after the fold and before `writer.prepare` or `service.write`. A changed forecast retries under the pin. An oversized batch with unchanged eligibility fails once. Both paths roll back any provisional insert made by `correlia_lock_alerts` (`S/pipeline/pipeline.dart:1126-1160,1284-1309,1381-1388`, `S/pipeline/incident_processing.dart:21-42`). Never substitute the source label. Keep the original map for `selection.changes`.
3. Include the folded value in every dirty record, including freshness-only writes, and set `team_id=x.team_id` in the existing UPDATE. Otherwise a stale update can null the column. Preserve `greatest`, activity and version rules (`S/state/alert_state_service.dart:245-323`). An absent field in a winning event clears the key. It does not keep yesterday's value.

| Input | Result |
|---|---|
| New firing or recovery, newer ordinary repeat, resolution, refire, sync creation of a firing alert or repair | Use exactly `finalEvent.labels['team']` after the last accepted patch. A rejected or timed-out patch has no effect. If identity includes a changed source label it can be a different fingerprint. Enrichment itself never rekeys the alert. |
| Duplicate, stale, late, future, info, soft info, sync confirmation or silent tombstone | No new assignment. Preserve the prior key even when freshness or the fence advances. A new tombstone starts null. `S/state/transition.dart:193-267`. A silent confirm can win the fence before a stream copy and keep an older label. Do not promise convergence across silent sync and distinct enrichment histories. |
| Exact lower-case key, unknown, empty, whitespace, markup, mixed case, combining characters, literal `\u0000` text | Store the decoded string as supplied, not a display-safe rendering. A real U+0000 makes the projected key null, just as in stored simulation. Never substitute another registrable value or change the event. |
| Non-string or overlong label | No coercion here. Keep the decoder's existing rejection, mapping or omission policy. The canonical boundary requires strings of at most 1,024 Unicode scalars, rejects malformed Unicode and gives `invalid_type` or `too_long` for the corresponding canonical errors. An invalid optional patch leaves the last accepted event. See `S/event/canonical_event.dart:337-344,1447-1464`, `S/event/validation.dart:56-81`, `CanonicalEventLabelsValueLength` in `S/event_generated/correlia/event/v1/event_bounds.dart`. |

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Release order | Assignment before administration | Enable teams now | high | yes | user |
| S2 | Who reads | Crossed teams, then label | Unassigned override or backfill | high | yes | user |
| D1 | Rule | Exact local key at publication | Names and implicit registration | high | yes | user |
| D2 | Offline cutover | Bump both existing guards | Publisher only | low before release | no | agent |
| D3 | Incident | Opening candidate or split source | Reassignment on edit | high | yes | user |
| D4 | Alert | Winner's final label | Source or last delivery | high | yes | user |

## Assumptions

None. The timings below are measurements of SQL, not promises about the finished application.

## Carried constraints

- **C1:** A key in an immutable rule binds to this installation. Team keys cannot be reassigned to different teams or deleted while referenced by snapshots, including pending pins. Kind: invariant. Destination: ADR 0059.
- **C2:** No backfill or supported team creation here. Old keys can be absent indefinitely. Registration later applies immediately to matching stored labels. Kind: deliberate gap. Destination: ADR 0059.
- **C3:** The initial insert can be the only write. Freshness-only updates must preserve the key. Kind: invariant. Destination: doc comment: `correlia_server/lib/src/state/alert_state_service.dart` `AlertStateService.locked`.

## Diagrams (FULL)

### T1. Components

```mermaid
flowchart LR
  File --> Publisher
  Registry --> Publisher
  Publisher --> Snapshot
  Snapshot --> Processor
  Processor --> AlertWriter
  Processor --> IncidentWriter
  AlertWriter --> Alerts
  IncidentWriter --> Incidents
  Alerts --> TeamAccess
  Incidents --> TeamAccess
  Registry --> TeamAccess
```

### T2. Assignment of one incident

```mermaid
stateDiagram-v2
  [*] --> Open: opening key or split source
  Open --> Open: join or crossing
  Open --> Resolved: last clear
  Resolved --> Open: eligible reopen keeps key
  Open --> Closed: close or merge out
  Closed --> [*]
```

### T3. Ordered commit

```mermaid
sequenceDiagram
  participant P as Processor
  participant D as PostgreSQL
  P->>D: Claim and retain pin
  P->>D: Reserve keys and forecast
  P->>P: Accept patches and select candidates
  P->>D: Lock groups then lock or insert alerts
  alt Forecast differs in eligibility
    P->>D: Roll back attempt and retry under pin
  else Same eligibility but over fanout bound
    P->>D: Roll back provisional writes and record batch_bound
  else Same eligibility within bound
    P->>D: Prepare incidents and write folded keys
    P->>D: Commit incidents, evidence, outputs and raw outcome
  end
```

### T4. Publication boundary

```mermaid
flowchart TD
  Document --> Syntax{Valid rule}
  Syntax -->|No| FieldError
  Syntax -->|Yes| Guard{Snapshot guard passes}
  Guard -->|No| Conflict
  Guard -->|Yes| Lookup{Every named key exists locally}
  Lookup -->|No| FieldError
  Lookup -->|Yes| Publish[Activate or accept identical restart]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Rule team | Publisher | Snapshot lifetime | New revision, never edit a pin | `ingest_config_snapshot.publicJson` |
| Chosen final events | Processor | One attempt | Discard on retry or rollback | `_Selection.events` |
| Incident team | Opening writer, operator writer only for distinct split IDs | Incident lifetime | Never edited or rebuilt | `incidents.team_id` |
| Alert key | Alert state service, including its SQL insert | Until next winner or row reclamation | No reconstruction | `alerts.team_id` |
| Grants | Existing person and membership data | One read view | Recheck on next call | `TeamAccess` over current rows |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Starter | Step or file transaction rolls back separately | Correct cause and restart | Yes | Process supervisor and stderr |
| Publisher | No partial activation, secret import or team creation | Correct field or expectation | Yes, check active ID | File operator |
| Processor | Failed forecast, selection, foreign key or output rolls back the batch | Existing retry classification and pin, then admin replay for failed raw | Yes under existing keys | Worker diagnostics and admin dead letters |
| Reader | Missing rights omit data, not a transport failure | Current authorized snapshot | Yes | Reader sees only allowed data. Admin can investigate. |

### What a person sees

- No new console control, badge, screen, layout, status or drawing. Until 2f, ordinary lists, counts, actions and outputs do not change. No team can be created through settings, calls or labels. A previously invalid rule now gets a precise error.
- For a valid file apart from rule zero, stderr starts `Failed to start ingest-bootstrap: ingest bootstrap config correlation.rules[0].team: unknown_team` or ends in `invalid_team` for malformed text. Exit 1. No key echo. See `S/ingest/bootstrap.dart:26-50`, `S/ingest/ingest_startup.dart:76-82,101-119`, `S/runtime/role_runtime.dart:41-59`, `correlia_server/lib/server.dart:212-215`. A stale expectation still gives `snapshot_mismatch`, a missing required one `required` at `expected_active_snapshot`. D2 describes obsolete-writer errors.
- `S/simulator/rule_simulator.dart:96-116,249-269` parses drafts without publishing. A well-formed unknown key can be simulated. This neither confirms a team exists nor predicts an incident. Keep the preview fields at `S/simulator/rule_simulation.dart:569-596`. An invalid team value in a valid JSON draft gives `error: invalid_team` then `field: correlation.rules[0].team` in `correlia_server/tool/simulate_cli.dart:252-270`. Existing label and origin output stays. A hidden stored event gives `event_not_found`.
- With seeded teams or after 2f, a hidden incident is absent from counts, lists and history. Direct authorized-tool lookup of a hidden parent gives `not_found` as for absence. A readable link to a hidden incident shows one "linked elsewhere". A merge into one shows "Closed" without a name. Private notes and their markers require operate rights. A readable incident still shows all members even if Alerts omits some. An empty result uses the ordinary empty state. There is no explanation naming a hidden team.
- Access changes on the next read. Label replacement, registration and crossing do not change the role stamp. A healthy Alerts list drops or gains rows at its next full snapshot, every 30 seconds or every ten above 500. Either role changing resets both lists. A disconnected page keeps stale rows until recovery. Already returned data cannot be recalled. See `docs/console-feed.md:64-87,124-141`, ADR 0058.

### Who can change visibility

A file publisher can assign a rule to the wrong existing team, remove its assignment for future openings or change enrichment. A source, mapping or query result can supply a false label. A failed patch can leave the source value in force. A person operating both incidents can move members into another crossed team. An admin can replay raw work under corrected rules and later register a previously unknown key or change membership. Registering a key with no members can leave only admins able to see matching alerts. An unknown or cleared key can expose them to everyone signed in. None of these overrides past crossed team placements. NATS and webhooks still receive routed data regardless of console rights.

Release notes explain the offline upgrade and lack of backfill, not why an alert disappeared. After checking resolution and list limits, an admin can ask a database operator to run one read-only query from the guide. Given the tenant and fingerprint, return the alert's stored key, whether it is registered and every incident that crossed threshold, including former placements, with its team, rule and opening snapshot. Keep the alert row even without a match. Compare those teams with the person's memberships and the opening snapshot with today's file. Retained labels and origins help distinguish a source label from a matcher edit. The fence can name a silent confirmation. Evidence can expire and null cannot distinguish old data from a clear. No audit service or disclosure of hidden keys to callers.

### For part 2f

A new installation must start without `team` on its rules. An admin creates the team through the running API before the publisher submits a higher revision naming it. Do not lock team rows with `FOR UPDATE` in 2f. Incident foreign key checks take `FOR KEY SHARE`, which would then wait even though a rename only changes `name`.

Open owner question for 2f, not a condition for 2e: is database access acceptable for diagnosis until the M4b screens, or should 2f show admins the key and deciding incidents? The reviewer recommends the guide and query because admins already see all alerts and incidents and M4b includes the screens. The owner has not decided.

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Configuration and registry lookup | 64 KiB file, 32 rules, 4,096 nodes and depth 20 including canonical form | Reject invalid input. Zero or one bound lookup. | Existing five-second publication statements | More teams use the primary key, not more calls. No registry cache. |
| Event map and write pages | Reuse selected events. One label up to 1,024 scalars, at most 4,096 UTF-8 bytes before JSON escaping. 512 rows or 1 MiB per SQL page. | Split pages by encoded bytes. One large record travels alone. | Existing five-second alert query watchdog within ten-second raw budget | More pages and raw rows, not a wider transaction limit. Queue pressure follows the existing policy. |
| Persisted keys | One per current row, no copied history | Physical database grows with distinct alerts and incidents. Keep resolved evidence. | No TTL for ordinary state | At 1.2M and 12M alerts, eight-byte labels alone add about 9.6 and 96 MB before overhead. Watch the existing database-size sample and pressure response. |

Bounds: `S/ingest/bootstrap.dart:832-847`, `S/correlation/correlation_document.dart:105-130,220-225`, `S/ingest/config_repository.dart:169-187`, `S/state/write_pages.dart:3-44`, `S/state/alert_state_service.dart:119-133,185-200`, `S/pipeline/pipeline.dart:46-55`, `openspec/architecture.md:313-317`. The existing 16 MiB fanout bound covers retained payloads, not an allowance to duplicate them in state.

### Local write comparison

Isolated PostgreSQL 16.13 Linux x64, JIT off, tmpfs, no network listener exposed. Seed size 122 MB including indexes. 1,000 teams, 20,000 people, 100,045 memberships, one reader in 50 teams operating 25, others in five. 25,000 incidents with every 101st unassigned, 100,196 placements, 120,000 firing alerts and 100,000 activity rows. Use main's alert and incident table shapes and write indexes, simplified people and activity, no application processes. Both disposable databases were removed.

Milliseconds p50 / p95 per statement. One warm pass and 30 timed samples per case, alternating or rotating order on disjoint IDs. Single rows and 512-row pages came from separate runs. Use `clock_timestamp()` around PL/pgSQL dynamic execution with prebuilt JSON. Excludes Dart, JSON construction, network, contention, final commit, other batch work and output. Writes accumulate within a run. Negative differences are noise, not a speedup.

| Write | Main single | Assigned single | Main 512 | `team-123` 512 | 1,024 ASCII characters 512 |
|---|---:|---:|---:|---:|---:|
| Alert first insert | 0.149 / 0.254 | 0.168 / 0.237 | 19.26 / 22.90 | 19.05 / 22.49 | 23.14 / 30.03 |
| Alert update | 0.193 / 0.442 | 0.183 / 0.287 | 8.00 / 9.96 | 7.63 / 8.82 | 10.00 / 14.69 |
| Incident opening | 0.231 / 0.677 | 0.268 / 0.393 | 9.30 / 11.35 | 16.38 / 18.48 | Not a rule key tested |

Compare `Q/0024_incident_pipeline.sql:77-112` with just the extra column and value, `S/state/alert_state_service.dart:311-318` with just the extra SET, and the same `_insertIncidents` with or without the key. Each opening uses a distinct digest. `EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF)` showed the same plans on both sides. Insert alerts by function scan, 512 returned. Update by nested loop over `json_populate_recordset` and 512 single-row `alerts_pkey` probes. Insert incidents by recordset scan, 512 rows, 512 calls per foreign-key trigger on both sides. A non-null key must find a team. No placement scan. The function plan does not expose its internal conflict probes.

For a burst of 512 alerts, a short label added no measurable page cost. The long sample added about 3.9 ms median for inserts or 2 ms for updates. Opening 512 assigned incidents added 7.08 ms median, about 14 microseconds each. Updates to existing incidents have no new SQL. These are isolated write costs, not summed RPC percentiles. Multibyte and control-heavy text can require more pages. The local targets of 100 ms for one action, 250 ms for a pair or alert snapshot and 150/300 ms for feeds are not raw-write limits. Nothing here proves those targets under simultaneous load. The accepted heavy read miss remains. In 2f measure contention with readers. If bursts threaten the ten-second raw budget, first reduce sender batch size and repeat the worst case. Do not drop referential checks or add an index to the referencing column for inserts.

## Flow & State Gaps (FULL)

The group lock decides which candidate opens, not publication time. Reuse group, fingerprint and incident order. Roll back changes together on disagreement, crash or output failure. Automatic retry keeps the original pin. Explicit failed raw replay takes the active pin at replay commit. A later publication cannot replace it. Replaying a delivery sends existing bytes only (`openspec/specs/dead-letter-operations/spec.md:70-94`, `docs/adr/0040-incident-batch-commit.md:20-25,66-79`).

An old alert stays public in the absence of a crossed team until an applicable observation writes a registered key or its stored key later registers. A busy fingerprint may get one on its next distinct check. An unchanged redelivery, stale evidence, silent sync or a new fingerprint does not repair it. A quiet firing alert or retained resolution may never get one. A team crossing can restrict it sooner without populating the key. There is no retention-based deadline (`openspec/specs/alert-state/spec.md:107-119,140-151`).

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Existing parsers, transaction and bound lookup | Reuse | `dart:convert`, `yaml` and Serverpod already parse files and bind parameters. A foreign key alone cannot reject an unknown rule before activation. | A different publication interface |
| Existing version guards and SQL recordsets | Extend | A stale writer could silently leave an alert public. Another UPDATE misses the single-insert cost goal. | Replacement of the raw commit protocol |
| Existing membership check and scheduled snapshots | Reuse | Assignment is data, not another grant system. A label-only change need not emit activity. | A tighter refresh requirement |
| Team index, per-alert lookup, backfill, cache, job, flag, additional lock, dependency or call | No | The writes need none. Expired evidence cannot be recovered. | A measured query bottleneck or a new owner requirement |

Checked the installed Serverpod 4.1.0 package and `serverpod_database` API, `Database.unsafeQuery` accepts `transaction` and `QueryParameters`. The [online API](https://pub.dev/documentation/serverpod/4.1.0/serverpod/Database/unsafeQuery.html) redirects to 4.1.2. PostgreSQL 16 documents [recordset conversion](https://www.postgresql.org/docs/16/functions-json.html), [text and NUL](https://www.postgresql.org/docs/16/datatype-character.html) and [executing a write with EXPLAIN](https://www.postgresql.org/docs/16/sql-explain.html). No new parser, library fork or policy engine.

## Risks / Trade-offs

- Keys are durable access inputs even when nobody can register them yet. Warn before registration, review senders and mappings, and check real memberships in 2f. Do not claim SEC-7 here.
- Long labels add storage and page pressure. Repeat the measurement in the last group only if the built SQL differs from the measured SQL. No timing assertions in CI.
- A stale reader can expose data despite both write fences. Use only a stopped upgrade.
- Counted every requirement description, including whole modified blocks before the first scenario. In delta order by capability: correlation-rules 355 and 319, incident-correlation 295, alert-state 318 and 478, durable-pipeline 312, team-access 492 characters. All are within 500.

## ADRs

- **In force, constraining this change:** 0016, 0017, 0034, 0037, 0039, 0040, 0042, 0043, 0055, 0057 and 0058.
- **To record during apply:** 0059, assignment at opening and on winning evidence, extending 0055 and 0057. Update the architecture index in the same task. The coordinator owns the independent FULL review, at most two rounds. No verdict or approval is recorded here.
