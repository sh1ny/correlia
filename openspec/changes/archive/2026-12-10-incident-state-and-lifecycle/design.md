# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | Yes | New `lib/src/incident/` module: a pure lifecycle decider, an incident writer and a group-lock helper, used later by the pipeline (change 3) and the operator API (change 4). |
| T2 State (persistent state, caches, 3+ state machine) | Yes | Four new tables and a lifecycle with three statuses plus admission and threshold latches. |
| T3 Concurrency (background work, workers/isolates, async, retries) | Yes | Concurrent writers on one group (COR-1, COR-2) serialize on group advisory locks. |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | Yes | Schema step 0023; a new `reopen_seconds` rule field; new activity entity kind and change kinds. |
| T5 Volume (grows without a fixed bound) | Yes | Incidents and memberships accumulate over time; a hot group can hold thousands of members. |
| T6 Risk (security, money, data loss, unrecoverable user data) | Yes | Incident history and acknowledgement owners cannot be rebuilt from expired events. |

TIER: FULL

## Context

- Alert rows are Serverpod-managed and unique per tenant and fingerprint (`correlia_server/lib/src/models/alert.spy.yaml:1-27`). The alert writer locks each alert row `FOR UPDATE` in fingerprint order and appends one activity row per visible change with actor `pipeline`, the causing event and the raw delivery (`correlia_server/lib/src/state/alert_state_service.dart:85-152`, `:277-300`).
- The activity ledger is SQL-owned, with `txid xid8` and a `bigserial` id, generic `entity_kind`/`entity_id`/`entity_version`/`change_kind`, and actor columns `actor_kind`, `actor_ref`, `cause_event_id`, `cause_raw_id` (`correlia_server/schema/0002_activity.sql:1-13`).
- The tombstone sweep deletes only `silent_tombstone` alerts that have no activity row (`correlia_server/lib/src/state/tombstone_sweep.dart:126-133`); `silent_tombstone` is cleared on any visible change (`correlia_server/lib/src/state/alert_state_service.dart:253-258`). An alert that ever fired visibly therefore keeps its row, so membership can reference `alerts.id`.
- Schema steps are ordered SQL files (`correlia_server/lib/src/schema/schema_steps.dart:79-126`), each applied once at startup by the runner (`:148-209`); the latest is step 22 (`:41`). Architecture lists every SQL-owned table and forbids managed tables referencing them by foreign key (`openspec/architecture.md:160-205`).
- Group keys are a SHA-256 hex digest over a canonical tuple plus separate display parts (`correlia_server/lib/src/correlation/group_key.dart:122-138`); a distinct-host contribution key is a digest in its own hash domain (`:141-166`).
- Threshold contribution and the crossing predicate (`correlia_server/lib/src/correlation/correlation_policy.dart:38-64`) and the cap decision with the active-member exemption (`:77-90`) are pure functions over a supplied rule version.
- A correlation rule accepts `id`, `priority`, `when`, `group_by`, `threshold` and `max_open_seconds` (`correlia_server/lib/src/correlation/correlation_document.dart:124-131`); the canonical form writes the cap only when set (`:179-188`).
- Durable observation deduplication inserts each event ID's key before any state effect; a duplicate has no contribution effect (`docs/adr/0024-identities-and-upstream-evidence.md:28`), and on the persisted-key conflict path only a duplicate of ready evidence whose original key is ready reaches the alert writer to refresh it, so late evidence never refreshes an alert there (`correlia_server/lib/src/pipeline/pipeline.dart:905-920`); a duplicate within the same batch reaches it only during reconcile (`:870-882`). Neither duplicate path contributes to an incident (C7). A newer repeat with no visible change advances the fence without a new alert version or activity (`openspec/specs/alert-state/spec.md:101-103`); alert outcomes include `applied`, `confirmed` and `repaired` (`correlia_server/lib/src/state/transition.dart:152-163`).
- The pipeline sets `statement_timeout` to the row's remaining deadline capped at 5 s, and `lock_timeout` to 5 s (`correlia_server/lib/src/pipeline/pipeline.dart:305-310` caps the value; `:445-457` sets both), and its `_limits` helper (`:445-448`) re-sets both limits and checks the row deadline. The pipeline calls `_limits` before its own statements (for example `:570-577`) and hands it to the alert writer as `beforeQuery` (`:936-943`), which calls it before its queries (`correlia_server/lib/src/state/alert_state_service.dart:113`, `:142`). The alert writer's statements pass a 5 s client timeout (for example `:137`, `:151`). The incident writer must take the same `beforeQuery` hook (C8).
- Event severity order on the wire is critical, error, warning, info, unknown (`correlia_server/lib/src/event/canonical_event.dart:27`).
- ADR 0037 counts observations "from opening until it resolves or closes" and leaves reopening to this change (`docs/adr/0037-correlation-rules-and-admission-caps.md:22-26`).
- ADR 0037 keeps ADR 0017's lock protocol and requires a persisted admission marker with a partial unique index over open, admitting incidents (`docs/adr/0037-correlation-rules-and-admission-caps.md:18-20`) and asks this change to bound retained counting state (`:28`).

Scope and owner decisions: `proposal.md` (S1-S6). The owner settled D9, D10, D12 and D13 on 2026-12-08 (batch 3) after design review round 2, D4's entry folding and D9's scope (batch 4) after round 3, S2's host-less exception and D9's succession link (batch 5) after round 4, the publisher floor (D1) and the changed-key rejoin (D14) (batch 6) after round 5, and the overlap of D9 with the former-member exemption (batch 7) after round 8. After round 9 the owner settled D9's removal-and-return edge and D4's final-clear entry, and approved the design (approval batch, 2026-12-08).

## Decisions

### D1: Correlia-owned incident tables from a schema step

- **Choice:** Schema step 0023 creates `incidents`, `incident_alerts`, `incident_hosts` and `incident_links` and lists them in architecture as SQL-owned. `incidents` holds the group address, lock key, display parts, status, `admission_open`, observed opening and resolve times as seconds and nanos, counters, latches, severity, owner and version, plus the opening rule version's snapshot ID and policy columns (threshold unit, count, host selector, cap, reopen window). A partial unique index covers `(tenant, rule_id, group_digest) WHERE status='open' AND admission_open`. `incident_alerts` has primary key `(incident_id, alert_id)`, a foreign key to `alerts(id)`, the rule ID, a `join_seq` taken from a sequence on every join and rejoin, a `left_after_close` flag, a partial unique index on `(alert_id, rule_id) WHERE active` and an index on `(alert_id, rule_id, join_seq DESC)` for the alert's latest membership (D14). `incident_links` has primary key `(predecessor_id, successor_id)` and a reason. Step 0023 also raises the database publisher floor to 5: it replaces `correlia_require_publisher_version()` (installed at 4 by `correlia_server/schema/0020_correlation_publisher.sql:3-10`) to refuse a lower `correlia.publisher_version`, and `configurationPublisherVersion` (`correlia_server/lib/src/ingest/config_repository.dart:13-14`, set per transaction at `:173`) becomes 5. The active-snapshot expectation (`:194-224`) does not cover this: a matching expectation skips the content comparison, so after a binary rollback a version-4 publisher could publish an older file that omits `reopen_seconds` and silently turn a configured `0` into `300`. (The version-4 parser rejects a file that contains the field, `correlia_server/lib/src/correlation/correlation_document.dart:124-131`, `:442-452`; the risk is the older file.)
- **Rejected:** Keep the publisher floor at 4 (owner's earlier choice, replaced in batch 6 Q1 A after design review round 5 found the rollback gap); Serverpod models plus a step that adds only the partial indexes, because model indexes cannot carry a WHERE clause and the table would have two schema owners; storing only a snapshot ID and re-parsing the rule per evaluation, because it couples every join to snapshot retention and parser versions.
- **Reversal cost:** high
- **Important:** yes: stored data format, binds changes 3 to 5
- **Chosen by:** user (owner, 2026-12-08, batch 2 Q1 A; publisher floor 5 batch 6 Q1 A)

### D2: Counters and a crossing latch, no contribution or transition tables

- **Choice:** The incident row carries `active_members`, five per-severity active counts, `distinct_hosts`, `observation_count`, `crossed_at` and `crossed_version`. `incident_hosts` holds one row per (incident, host key) with a reference count, deleted at zero; `distinct_hosts` changes only on 0↔1 moves. `incident_alerts` stores the member's severity and host key so a leave can decrement the right counters. The observation counter counts once because of the writer precondition in D5: ADR 0024's durable observation key is inserted before state effects, so a re-delivered event is a duplicate and never reaches the writer, and a rolled-back transaction leaves no count behind. The counter grows only while the incident is open (D10). Current severity is the highest severity with a nonzero count. The crossing is recorded by the latch and one `threshold_crossed` activity entry; change 3 keys the notification intent on (incident, `threshold_crossed`). ADR 0039 drops ADR 0017's `threshold_contributions` and `incident_transitions`.
- **Rejected:** A row per contribution and per transition as ADR 0017 listed, because the observation unit then grows one row per firing observation for the life of the incident, and recomputing counts scans history under the group lock.
- **Reversal cost:** high
- **Important:** yes: stored data format and supersedes part of ADR 0017
- **Chosen by:** user (owner, 2026-12-08, batch 2 Q2 A)

### D3: Group and incident locks and the membership re-check here; alert-row locks in change 3

- **Choice:** The lock set is per transaction, not per alert change. `IncidentWriter.lockGroups` takes `pg_advisory_xact_lock(lock_key)` once for every group the transaction will touch, in ascending order; `IncidentWriter.prepare` then finds the existing incident rows every alert change of the batch can touch and locks their union once, `FOR NO KEY UPDATE` in ascending ID order. `prepare` is a lock plan only: each change, applied in its required order, re-reads its view under the locks, so it sees incidents and memberships that earlier changes of the same batch created; incidents created in the transaction are its own rows. A lookup under the locks that needs a group outside the set reports `lock_set_stale`, a retryable error: the caller rolls back and retries with the group set discovered again. `group_not_locked` stays for a direct call on an incident of an unlocked group, a programming error. Calls refuse any change to an incident whose group is not in that set (`group_not_locked`), never taking a group lock late. `FOR NO KEY UPDATE` never changes an incident's ID, so it does not conflict with the `FOR KEY SHARE` lock that a foreign-key check from `incident_links` takes on the predecessor; ADR 0039 replaces ADR 0017's `FOR UPDATE` for incident rows with this mode. `incident_links` has immediate foreign keys to both incidents. The caller collects the set first: the candidate groups of every alert change plus the groups of each alert's active memberships and of its latest membership under each candidate rule (a rejoin can target an open incident of an older key), read through `IncidentWriter.groupsFor`, whose `GroupDiscovery` input carries an optional alert ID so a first-seen alert, which has no row before the alert lock, can be discovered (owner, 2026-12-09, pre-ship round 9). `prepare` already repeats the active and latest membership lookups with the stored alert IDs (ADR 0017 step 2, COR-9). Change 3, which owns the pipeline's alert locks, takes the alert-row locks, calls `prepare` after them, and rolls back and retries on `lock_set_stale`; it does not implement the lookups again.
- **Rejected:** Take the alert-row locks here too, because without the pipeline there is no alert lock holder to test them against and COR-9 would be half-proved.
- **Reversal cost:** medium
- **Important:** yes: sets the boundary with change 3
- **Chosen by:** user (owner, 2026-12-08, batch 2 Q3 A)

### D4: One activity entry per effect; operator rules

- **Choice:** Each effect raises the incident version by one and writes one entry, with the change kinds listed in the spec. Sub-effects fold into the main entry: an incident opens with one `opened` entry that includes its first member; a reopen is one `reopened` entry that includes the returning alert; the clear of the last active member of an `open` incident is one `resolved` entry, with no `member_left` (owner, 2026-12-08, approval Q2 A); a join or leave that changes current severity writes only `member_joined`, `member_rejoined` or `member_left`; `severity_changed` is only for an active member whose own severity changes; a predecessor link is part of the entry that opens the incident or brings the alert in. `threshold_crossed` and `admission_ended` are always entries of their own (owner, 2026-12-08, batch 4 Q1 A). Pipeline effects carry the causing event and raw delivery; operator effects carry `actor_kind='operator'` and a non-empty reference. Acknowledging a closed incident fails with `incident_closed`; closing a closed one reports `already_closed`; a resolved incident can be closed. Current severity is none with no active member.
- **Rejected:** One entry per writer call listing all its effects, because the feed then needs a structured payload and per-effect versions disappear.
- **Reversal cost:** medium
- **Important:** yes: feed contract users and the console see
- **Chosen by:** user (owner, 2026-12-08, batch 2 Q4 A; entry folding batch 4 Q1 A; final clear approval Q2 A)

### D5: A pure decider and a SQL writer

- **Choice:** `decidePlacement` is the pure decider. For one candidate rule where a firing alert has no active membership, it takes a `CandidateView` read under the transaction's locks (the alert's latest membership under the rule with that incident's status, the group's admitting incident, the group's latest earlier incident, and whether the alert is a former member of each candidate destination, probed by primary key `(incident_id, alert_id)`) and the observed time, and returns one sealed `Placement`: rejoin the latest membership's open incident, join the admitting incident, reopen the latest incident, or open a new one. A former member of a destination is exempt from its cap, and its row is reactivated with the first join time kept. Pure helpers decide the reopen window (`withinReopenWindow`), the crossing (`crossesNow`) and the incident severity. `IncidentWriter` does the rest. It takes one typed alert change (`fired`, `cleared`); `fired` carries the event ID, observed time, severity and the canonical event of an alert outcome `applied` or `repaired`, plus the candidate groups that rule evaluation produced. The writer updates every active membership of the alert, found by alert whatever the current rules say (a removed or no longer matching rule included), applies clears, and calls the decider only for candidate rules where the alert has no active membership. Those groups must already be in the transaction's lock set (D3); the writer re-reads each view under the locks; change 3 never passes duplicates, stale, late or future-dated observations or `confirmed` outcomes. Once the decider has chosen the destination, the writer evaluates that incident's stored host selector against the canonical event through `CorrelationThreshold.contribution`, so a join under an older rule version and a successor under a newer one each use their own selector. A `fired` for an active member that changes only the observation counter or its host contribution is an unversioned internal update with no activity entry (D13); a severity change is a visible effect. The writer executes each placement with raw SQL in the caller's transaction, like `AlertStateService`. Operator actions (`acknowledge`, `unacknowledge`, `close`) are writer methods taking an expected version and an operator actor. An operator transaction acts on one incident and applies no alert change; anything else fails with `operator_scope` (owner, 2026-12-09, pre-ship round 8). The placement order, reopen window, crossing and severity are tested in memory; membership updates, clears, host selection, locking, uniqueness and SQL effects are proved by the database tests.
- **Rejected:** Decide inside SQL statements, because every branch would then need a database test and the lifecycle could not be tested as pure Dart (AGENTS.md, Testing).
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D6: Group lock keys

- **Choice:** `lock_key` is the first eight bytes, as a signed 64-bit integer, of SHA-256 over the canonical tuple (`correlia.group-lock.v1`, tenant, rule ID, group digest), stored on the incident and used with the single-`bigint` advisory lock. A collision only serializes two groups.
- **Rejected:** The two-`int4` advisory form. Splitting the same 64-bit prefix into two halves gives the same key space; the single-`bigint` form is simpler to store and compare and keeps every Correlia advisory lock in the one-key namespace that the existing fixed keys use.
- **Reversal cost:** medium (stored keys)
- **Important:** no
- **Chosen by:** agent

### D7: Automatic predecessor links

- **Choice:** When a new incident opens and the group already has an incident, it links to the group's latest earlier incident with reason `cap` (that incident ended admission by cap), `closed` or `resolved` (resolved past its window, or with the window off). A re-fire after a manual close adds a `closed` link from the closed incident to whatever incident the alert lands in, unless that pair is already linked (D9). A pair of incidents is linked at most once. Change 4 adds manual links to the same table with its own reason; automatic reasons stay reserved for the writer (C9).
- **Rejected:** Link only cap successors, because the D6 re-fire and the reopen-or-link policy both promise a link to the old incident.
- **Reversal cost:** medium
- **Important:** no
- **Chosen by:** agent

### D8: `reopen_seconds` is omitted at its default

- **Choice:** Parse `reopen_seconds` as an integer from 0 to 2147483647, default 300. The canonical form writes it only when it is not 300. Existing snapshots, which have no such field, keep their bytes and IDs; the default applies when they are read.
- **Rejected:** Materialize 300 like the other defaults, because every existing configuration with rules would get a new snapshot ID on restart and need a new expectation, breaking the approved exact-restart requirement.
- **Reversal cost:** medium
- **Important:** no: forced by the existing canonicalization requirement; the key and default are S4
- **Chosen by:** agent

### D9: A closed incident's member re-fires as a new alert of its group

- **Choice:** After a manual close, a member that was still firing at the close and clears afterwards, when it fires again, is a new alert for its current group and follows the normal order: join the admitting incident, reopen a resolved one in its window, or open a new one. The incident it lands in gets a `closed` link from the closed incident if that pair is not linked yet, also when a rule edit changed the alert's group key. A member that had already cleared before the close gets no extra `closed` link: it is an ordinary new alert (owner, batch 4 Q2 A), though an incident it opens still gets the group's ordinary D7 succession link, which may point at the closed incident (owner, batch 5 Q2 A). A leave from an incident that is already `closed` sets `left_after_close` on the membership, an O(1) write, so the writer tells the two cases apart without comparing times. If the alert has a membership row in its destination, the former-member cap exemption still applies there: it rejoins an open, admitting incident it once belonged to even past the cap, and that incident gets the `closed` link (owner, 2026-12-08, batch 7 Q1 A). The writer finds the closed incident through the alert's latest membership (D14) and links only when that membership has `left_after_close`. If the rule does not select the alert when it fires (for example the rule was removed), nothing is written; the link stays owed and is added at the alert's next applied firing that the rule selects, because the latest membership under the rule is unchanged (owner, 2026-12-08, approval Q1 A). The closed incident's group is in the transaction's lock set, because discovery includes the group of the alert's latest membership; the writer never changes that incident, only inserts a link referencing it.
- **Rejected:** Always a separate incident linked to the closed one, which would need a second admitting incident while a successor admits; never reopening a resolved successor.
- **Reversal cost:** medium
- **Important:** yes: lifecycle behaviour users see, refines S6
- **Chosen by:** user (owner, 2026-12-08, batch 3 Q1 A; scope batch 4 Q2 A and batch 5 Q2 A; overlap with the former-member exemption batch 7 Q1 A; removal and return approval Q1 A)

### D10: Observations count while the incident is open, and continue after a reopen

- **Choice:** The observation counter grows only while the incident is `open`; it stops at resolve and close and continues from its value after a reopen. Only an `open` incident can cross, so a closed incident never produces a crossing. ADR 0039 extends ADR 0037's "from opening until it resolves or closes" with this reopen rule.
- **Rejected:** Restart the count at each reopen.
- **Reversal cost:** low
- **Important:** yes: extends an ADR 0037 rule and changes when a threshold crosses
- **Chosen by:** user (owner, 2026-12-08, batch 3 Q2 A)

### D11: Host contributions follow the member's latest applied observation

- **Choice:** Each `fired` for an active member re-evaluates the incident's host selector against its canonical event. When the key differs from the stored one, the writer moves the reference count from the old host (or none) to the new one (or none) and records the new key on the membership. The spec states this as a requirement.
- **Rejected:** Fix the host at join, because a member that moves hosts would leave the distinct-host count stale for the incident's life.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D12: The reopen window bounds only how late after the resolve a firing can reopen

- **Choice:** A matching firing alert observed before the resolve's observed time plus the window reopens the incident, including one observed before the resolve and processed after it. A window of 0 is off and never reopens, whatever the observed time.
- **Rejected:** Reopen only for observations at or after the resolve time, so an earlier one opens a linked incident.
- **Reversal cost:** low
- **Important:** yes: visible lifecycle behaviour
- **Chosen by:** user (owner, 2026-12-08, batch 3 Q3 A); "0 never reopens" follows S4's "0 turns it off"

### D13: A host-only change is an internal update

- **Choice:** A member's host contribution change raises no version and writes no activity entry. If the change makes the incident cross, the crossing alone is recorded as `threshold_crossed`.
- **Rejected:** A new change kind `member_updated` with a version step for every host change.
- **Reversal cost:** medium
- **Important:** yes: feed contract (owner D4)
- **Chosen by:** user (owner, 2026-12-08, batch 3 Q4 A)

### D14: A returning alert's own incident is its latest membership under the rule

- **Choice:** "Its incident" in S5 is the incident of the alert's latest membership under the rule, found through the index `(alert_id, rule_id, join_seq DESC)` with `LIMIT 1`. The alert rejoins it when it is `open`, even when a rule edit changed the alert's group key since (owner, 2026-12-08, batch 6 Q2 A), and a `closed` one gets the D9 link when the membership has `left_after_close`. The writer never probes the group's other open incidents.
- **Rejected:** Probe every open incident of the group for a former membership, which costs one probe per open predecessor and grows quadratically while a short cap builds a chain of open predecessors.
- **Reversal cost:** low
- **Important:** yes: the changed-key case refines owner decision S5
- **Chosen by:** user (owner, 2026-12-08, batch 6 Q2 A for the changed-key case; the latest-membership lookup itself is the agent's, Important: no)

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Change boundary | Storage, lifecycle and writer, tested directly | Wire the pipeline too | Medium | yes | user |
| S2 | Threshold crossing | Stored from the first alert, shown once crossed | Show at once; no incident until crossing | High | yes | user |
| S3 | Re-crossing | One-time latch | Record each re-crossing | Medium | yes | user |
| S4 | Reopen window | Per rule, default 300 s, 0 off | No window; members only; off by default | High | yes | user |
| S5 | Returning member | Rejoins its open incident past the cap | Counts as new | Medium | yes | user |
| S6 | D6, D30, D8 | Close keeps members; edits keep members; ack is ownership | Reopen closed; move members | High | yes | user |
| D1 | Storage | SQL-owned tables from schema step 0023; publisher floor 5 | Managed models; re-parse snapshot; floor 4 | High | yes | user |
| D2 | Counts | Counters and a latch | Contribution and transition rows | High | yes | user |
| D3 | Locks | Group and incident locks and the membership re-check now | Alert-row locks now | Medium | yes | user |
| D4 | Ledger | One entry per effect, sub-effects folded into the main entry | One entry per call; one entry per sub-effect | Medium | yes | user |
| D5 | Structure | Pure decider plus SQL writer | Decide in SQL | Low | no | agent |
| D6 | Lock key | 64-bit SHA-256 prefix | Two-int4 key | Medium | no | agent |
| D7 | Links | Link each new incident to the group's latest | Link cap successors only | Medium | no | agent |
| D8 | Window canonical | Omit at default | Materialize default | Medium | no | agent |
| D9 | Re-fire after close | Member firing at close: new alert of its group; landing incident linked `closed` | Separate incident; never reopen | Medium | yes | user |
| D10 | Observation lifetime | Count while open, continue after reopen | Restart at reopen | Low | yes | user |
| D11 | Host changes | Follow the latest applied observation | Fix at join | Low | no | agent |
| D12 | Reopen window | Bounds only the time after the resolve | Lower bound at the resolve | Low | yes | user |
| D13 | Host-only change | Internal, no version or entry | `member_updated` kind | Medium | yes | user |
| D14 | Returning alert | Latest membership under the rule, rejoined while open whatever the key | Probe every open incident; new key wins | Low | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** The threshold count and crossing are counters and a latch on the incident row; no per-observation or per-transition rows exist. Change 3 keys notification intents on (incident, `threshold_crossed`). Kind: invariant. Destination: ADR 0039.
- **C2:** The writer holds group locks and incident locks only. Change 3 must run each batch transaction in this order: discover the whole batch's group set through `groupsFor` (candidate groups, active-membership groups and the groups of each alert's latest membership under each candidate rule); lock it once through `lockGroups`; lock the alert rows; then call `prepare`, which repeats both the active and the latest membership lookups (COR-9) before it locks the incident rows, roll back and retry when it reports `lock_set_stale`, and apply the changes in order. It never takes a group lock after `lockGroups`. It must test two multi-alert batches touching the same groups in opposite orders, and a batch whose alert's latest membership moves to another group between discovery and the alert-row lock. Kind: deliberate gap. Destination: ADR 0039.
- **C3:** An alert has at most one active membership per rule; every active membership belongs to a firing alert, so the tombstone sweep's activity guard keeps member alert rows. A change to the sweep must keep any alert referenced by `incident_alerts`. Kind: invariant. Destination: doc comment: `correlia_server/lib/src/state/tombstone_sweep.dart` `TombstoneSweep`.
- **C4:** Incidents, memberships and links have no retention yet; M10 must bound them with the activity ledger's retention decision. Kind: deliberate gap. Destination: ADR 0039.
- **C5:** "Shown and notified only once crossed" is a rule for consumers: change 5's list and M6 notifications filter on the crossing latch; below-threshold incidents remain stored. Kind: invariant. Destination: spec: specs/incident-lifecycle/spec.md → Requirement: Threshold crossing is a one-time latch.
- **C6:** `reopen_seconds` is omitted from canonical content at 300; snapshots without it read as 300. Kind: invariant. Destination: doc comment: `correlia_server/lib/src/correlation/correlation_document.dart` `CorrelationDocument.parse`.
- **C7:** The writer's input precondition: change 3 passes only alert outcomes `applied` or `repaired`, each event ID at most once per committed transaction, after ADR 0024's observation key insert. COR-1's single notification work item is change 3's: it inserts the intent keyed on (incident, `threshold_crossed`) in the crossing's transaction. Kind: invariant. Destination: ADR 0039.
- **C8:** The writer sets no transaction deadline of its own. Change 3 must carry the pipeline's row deadline across the incident writer: statement and lock timeouts plus the deadline check before each statement, through the same `beforeQuery` hook the alert writer takes (`pipeline.dart:445-448`, `:936-943`). Change 4 must give each operator transaction an end-to-end deadline that rolls it back when exceeded, not only statement and lock timeouts, so an operator call cannot hold the feed watermark back. Kind: deliberate gap. Destination: ADR 0039.
- **C9:** Link reasons `cap`, `closed` and `resolved` are written only by the incident writer: one automatic link to the group's latest earlier incident when an incident opens, plus the D9 `closed` link. Manual links (change 4) use their own reason and never replace an automatic one. A pair of incidents is linked at most once. Kind: invariant. Destination: ADR 0039.
- **C10:** The incident writer is called at most once at a time per alert: change 3's alert-row lock serializes calls for one alert. Kind: invariant. Destination: ADR 0039.
- **C12:** One recovery or firing update touches every active membership of the alert, across rule IDs that may no longer exist; the 32-rule parser limit (`correlation_document.dart:116`) bounds one snapshot, not the memberships an alert collects across publications. Change 3 must bound or measure that fan-out under the row deadline, define what happens when one alert change exceeds the deadline on every retry, and test an alert that stays firing across several publications that replace rule IDs. Kind: deliberate gap. Destination: ADR 0039.
- **C13:** Per alert, the incident writer receives applied changes in the alert writer's order: by fingerprint, then by ordering key, duplicates last (`correlia_server/lib/src/state/alert_state_service.dart:85-93`, applied at `:187-204`), never in raw input order. Change 3 must test a raw row listing a newer clear before an older fire. Kind: invariant. Destination: ADR 0039.
- **C14:** An open latest membership under the rule takes precedence over any admitting incident of the alert's current key (D14). Kind: invariant. Destination: spec: specs/incident-lifecycle/spec.md → Requirement: A cleared member that fires again rejoins its open incident.
- **C15:** The group lock key derived for a candidate group and the `lock_key` stored on its incidents must agree for every group address: the first eight bytes of SHA-256 over (`correlia.group-lock.v1`, tenant, rule ID, group digest), as one signed `bigint`, in the same one-key advisory namespace as the existing fixed keys (`correlia_server/schema/0020_correlation_publisher.sql:1`, applied once by `correlia_server/lib/src/schema/schema_steps.dart:148-209`). A change to the encoding needs a coordinated migration of stored keys. Kind: invariant. Destination: ADR 0039.
- **C11:** A member's host contribution follows its latest applied observation, evaluated with the incident's stored host selector (D11). Kind: invariant. Destination: spec: specs/incident-lifecycle/spec.md → Requirement: A member's host contribution follows its latest observation.

## Diagrams (FULL)

### T1: Components

```mermaid
flowchart LR
  P[Pipeline, change 3] --> W[IncidentWriter]
  O[Operator API, change 4] --> W
  W --> L[Group locks]
  W --> D[IncidentDecider]
  D --> R[Rule policy: cap, threshold, reopen]
  W --> T[(incidents, incident_alerts, incident_hosts, incident_links)]
  W --> A[(activity)]
```

### T2: Incident lifecycle

```mermaid
stateDiagram-v2
  [*] --> Open: first member
  Open --> Open: join, rejoin, leave with members left, severity, crossing, admission ended
  Open --> Resolved: last active member clears
  Resolved --> Open: matching alert within reopen window, admission still open
  Open --> Closed: manual close
  Resolved --> Closed: manual close
  Closed --> Closed: members leave or change severity
```

### T3: Join under a group lock

```mermaid
sequenceDiagram
  participant C as Caller
  participant W as IncidentWriter
  participant PG as Postgres
  C->>W: groupsFor(batch), then lockGroups(all groups)
  W->>PG: pg_advisory_xact_lock(group lock keys ascending, once per transaction)
  C->>PG: lock the alert rows (change 3)
  C->>W: prepare(batch), once
  W->>PG: repeat the active and latest membership lookups; lock_set_stale if one needs a group outside the set
  W->>PG: lock the union of existing incident rows FOR NO KEY UPDATE by ascending id
  C->>W: apply(AlertFired(alert, event, candidate groups)), in batch order
  W->>W: decide destination, then evaluate its host selector (pure)
  W->>PG: insert or update incident, membership, hosts, links
  W->>PG: insert one activity row per effect
  W-->>C: per-effect counts
```

### T4: Tables

```mermaid
erDiagram
  incidents ||--o{ incident_alerts : members
  incidents ||--o{ incident_hosts : hosts
  incidents ||--o{ incident_links : predecessor
  alerts ||--o{ incident_alerts : alert
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Incident row (status, admission, latches, severity, owner, version) | `IncidentWriter` | Indefinite (C4) | Never rebuilt; each visible change versioned | `incidents` |
| Internal counters (observation count, host reference counts, `distinct_hosts`) | `IncidentWriter` | With its incident | Updated without a version step unless they cause a crossing (D13) | `incidents`, `incident_hosts` |
| Membership | `IncidentWriter` | With its incident | Reactivated on rejoin, `join_seq` renewed | `incident_alerts` |
| Host reference counts | `IncidentWriter` | While a host has an active member | Deleted at zero | `incident_hosts` |
| Predecessor links | `IncidentWriter` (change 4 adds manual links) | With its incidents | Never | `incident_links` |
| Opening rule policy | Set once at open | With its incident | Never | Policy columns on `incidents` |
| Incident activity | `IncidentWriter` | Ledger retention | Append-only | `activity` |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Group lock wait | Lock timeout (pipeline: 5 s `lock_timeout` inside the row deadline; operator calls: change 4 sets its own, C8) | Transaction rolls back; caller retries the batch (change 3 policy) | Yes, nothing committed | Caller error; change 3 counts retries |
| Partial unique index | A second admitting incident would be written (protocol bug) | Statement fails, transaction rolls back | Yes | Caller error with `unique_violation`; a db test proves the backstop |
| Writer call without group lock | `group_not_locked` | None; programming error | n/a | Caller exception; unit and db tests |
| Operator stale version or closed incident | `stale_version`, `incident_closed`, `already_closed`, `actor_required` | Operator reloads | Yes | Operator (change 4 maps to responses) |
| Process dies mid-transaction | Uncommitted effects vanish with the transaction | Retry from caller | Yes | Caller's retry; no partial state |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Group view loaded per rule | Six index probes, each returning at most one row: two primary-key probes `(incident_id, alert_id)` for the alert's row in the admitting and the latest earlier incident, and four `LIMIT 1` probes: the alert's active membership (partial unique `(alert_id, rule_id) WHERE active`), its latest membership (`(alert_id, rule_id, join_seq DESC)`), the admitting incident (partial unique index) and the latest earlier incident (`(tenant, rule_id, group_digest, id DESC)`). No walk of membership history or of the group's open incidents (D14) | Constant per rule view | Pipeline row deadline and 5 s lock timeout (Context, C8) | Constant per rule view, independent of history and of open predecessors |
| Work per alert change | One rule view per candidate rule, plus one update per active membership of the alert, whatever rules still exist | Active memberships can accumulate across publications that replace rule IDs (C12) | Row deadline (C8) | Linear in the alert's active memberships; change 3 bounds it (C12) |
| Counter updates per join or leave | O(1) rows: incident, membership, at most one host row | n/a | 5 s | Hot group serializes on its lock (COR-6, change 3) |
| Open predecessors in a capped group | Each holds at least one active member, so ≤ active alerts of the group; never probed per change | n/a | n/a | Storage only; open predecessors add no per-change cost, though a whole alert change stays linear in its active memberships (C12) |
| Memberships | One row per (incident, alert) | n/a | n/a | Retention in M10 (C4) |
| Activity per change | Per rule: at most three entries (e.g. `admission_ended` on the predecessor, `opened` and `threshold_crossed` on the successor). Per alert change: that times the candidate rules plus one or two per active membership | Active memberships of one alert: one per rule ID, and rule IDs replaced across publications can accumulate them while the alert fires (C12) | Row deadline (C8) | Linear in the alert's active memberships |

## Flow & State Gaps (FULL)

- **Concurrent joins (COR-1):** both writers lock the group; the second sees the first's committed incident and joins it.
- **Join races close (COR-2):** the close holds the group lock; a join after it sees no admitting incident and opens a successor linked `closed`; a join before it is attached and stays.
- **Out-of-order observations:** cap and window compare observed times only; admission ended stays ended. A firing observed before the resolve but processed after it is within the window and reopens (D12).
- **Edited selector:** a `fired` observation joins an older incident with that incident's host selector, or opens a successor with the new version's selector; the decider evaluates the selector after choosing the destination (D5).
- **Re-fire after close with a changed key:** the alert lands in its new group, and the landing incident gets a `closed` link from the closed incident (D9).
- **Stale, late and duplicate observations** never reach the writer: change 3 passes only applied alert changes (alert fence, ADR 0017).
- **Rule removed or no longer matching:** recoveries and firing updates find active memberships by alert, not by rule evaluation, so severity, host and count updates still reach the incident (D5).
- **Restart mid-operation:** one transaction; nothing partial survives.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Partial unique index on admitting incidents | Yes | Backstop for the one-admitting-incident invariant; stored-format choice | none |
| Partial unique index on active membership per alert and rule | Yes | A lost leave would double-count silently | none |
| `group_not_locked` check in the writer | Yes | A missing lock is a race nobody sees in single-writer tests | none |
| Serialization retry loop | No | Change 3 owns batch retries | n/a |
| Per-observation contribution rows | No | Owner D2 | A need to list which observations counted |
| Membership re-check under the locks (COR-9) | Yes | A membership that moved after discovery would be written outside the lock set; `prepare` repeats both lookups | none |
| Alert-row locks | No | Change 3 (D3) | n/a |
| Retention of incidents | No | Activity is indefinite too; M10 | Storage growth in the owner's replay |

## Risks / Trade-offs

- [Counters drift from membership after a bug] → a db test compares counters against a recount after every mixed scenario, and the partial unique index stops double active memberships.
- [Below-threshold incidents are invisible until consumers filter] → C5 places the filter in change 5 and M6; the latch is stored now.
- [The lock key hash collides with a fixed advisory key] → the probability is 2^-64 per pair; collisions only serialize.

## Caller assumptions

`IncidentWriter` trusts its in-process callers (owner, 2026-12-09): they call `lockGroups`, then `prepare`, then `apply` in that order, and they do not change a batch or a candidate list after passing it. The writer refuses the misuses that are cheap to detect (`group_not_locked`, `wrong_transaction`, `not_prepared`, `operator_scope`), but it does not defend further against misuse by Correlia's own code.

## ADRs

- **In force, constraining this change:** ADR 0016, 0017 (lock order, ledger), 0019/0024 (identity), 0037 (admission caps, keys).
- **To record during apply:** ADR 0039 "Incident storage and lifecycle": SQL-owned tables, counters and the crossing latch (superseding ADR 0017's `threshold_contributions` and `incident_transitions`), the reopen window and its bounds (D12), observation counting after a reopen, which extends ADR 0037's counting rule (D10), automatic links and their reasons (C9), the lock split with change 3, the writer input precondition, per-alert serialization, the transaction-wide lock set, the deadline gaps, the membership fan-out, the per-alert change order and the lock-key encoding (C1, C2, C4, C7, C8, C10, C12, C13, C15). Update the architecture index and the database exception list.
