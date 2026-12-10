# 0039. Incident storage and lifecycle

- Status: accepted (2026-12-08)
- Date: 2026-12-08
- Supersedes: [0017](0017-alert-and-incident-state-model.md)'s `threshold_contributions` and
  `incident_transitions` tables, and its `FOR UPDATE` mode for incident rows. Extends
  [0037](0037-correlation-rules-and-admission-caps.md)'s observation counting with reopening.
- Chosen by: user (change `incident-state-and-lifecycle`, owner decisions of 2026-12-08), except the lock
  key encoding and the link rules, which are the agent's (Important: no).

## Context

ADR 0017 sets the state model and the lock hierarchy, and ADR 0037 the group address, the opening rule
policy and the admission cap. Neither says how incidents are stored, how a crossing is recorded without a
row per observation, when a resolved incident reopens, or how the incident writer divides the lock protocol
with the pipeline that calls it. Change `incident-state-and-lifecycle` builds the storage and the writer.
The pipeline (change 3) and the operator API (change 4) call it later.

## Decision

### Storage

Schema step 0023 creates four SQL-owned tables, so all four keep one schema owner. `incidents` and
`incident_alerts` need partial unique indexes with a `WHERE` clause, which Serverpod models cannot
declare; `incident_hosts` and `incident_links` use ordinary primary keys.

- `incidents`: the group address `(tenant, rule_id, group_digest)`, the group lock key, display parts,
  status (`open`, `resolved`, `closed`), the admission marker, opening and resolve times, counters, the
  crossing latch, current and peak severity, owner and version. It also holds the opening rule version's
  policy: threshold unit, count, host selector, cap and reopen window. A partial unique index allows one
  `open`, admitting incident per group address.
  PostgreSQL text and `jsonb` cannot hold NUL, so the stored namespace and display parts show a NUL
  as `%00` (owner, 2026-12-09). The group digest and lock key hash the full value, so `a<NUL>b` and
  `a%00b` remain different groups. Host contributions are digests and need no escaping. The stored host
  selector uses the rule snapshot's reversible matcher encoding and is decoded on read, so a selector
  with a NUL stays distinct from one holding a literal `%00`.
- `incident_alerts`: one row per (incident, alert) with first and last join times, leave time, an active
  flag, the member's severity and host key, a `join_seq` renewed on every join and rejoin, and a
  `left_after_close` flag. A partial unique index allows one active membership per (alert, rule).
- `incident_hosts`: reference counts per (incident, host key), deleted at zero.
- `incident_links`: one row per (predecessor, successor) with a reason.

Step 0023 also raises the database publisher floor to 5, the first version that reads and writes
`reopen_seconds`.

### Counting (C1)

The threshold count and the crossing are counters and a latch on the incident row. There are no rows per
observation or per transition. `incident_hosts` reference counts move `distinct_hosts` only on 0↔1
changes. A crossing writes one `threshold_crossed` activity entry, once, and the latch never resets. Change
3 keys the notification intent on (incident, `threshold_crossed`).

Observations count only while the incident is `open`. The count stops at resolve and close and continues
from its value after a reopen. This extends ADR 0037's "from opening until it resolves or closes". Only an
`open` incident can cross.

### Lifecycle

An incident resolves automatically when its last active member clears, and closes only by an operator.
`closed` is final. A resolved incident reopens for a matching firing alert observed before its resolve time
plus the opening rule's reopen window (default 300 s, 0 off), with no lower bound, and only while its
admission marker is set. The selection order for a firing alert with no active membership under a rule is:
rejoin the open incident of the alert's latest membership under the rule; join the admitting incident if
the cap admits it; reopen the group's latest incident within its window; open a new incident. The cap
limits new members only: a former member of the admitting incident, or of the resolved incident inside its
window, rejoins or reopens it past the cap, even when its latest membership is elsewhere. A new member the
cap refuses ends that incident's admission and opens a cap-linked successor.

### Links (C9)

The incident writer alone writes the reasons `cap`, `closed` and `resolved`. When a new incident opens in a
group that already has one, it links to the group's latest earlier incident. When a member that was still
firing at a manual close clears and fires again, the incident it lands in gets a `closed` link from the
closed incident. A pair of incidents is linked at most once. Manual links (change 4) use their own reason
and never replace an automatic one.

### Locks

The lock set is per transaction. The caller discovers every group the transaction will touch through
`IncidentWriter.groupsFor`: the candidate groups of each alert, the groups of the alert's active
memberships, and the group of its latest membership under each candidate rule. Its input,
`GroupDiscovery`, carries the tenant, the candidate groups and an optional alert ID, because discovery
runs before the alert rows are locked: a first-seen alert has no row yet, and no memberships to find. `lockGroups` locks them
once, in ascending lock-key order. `prepare` then locks the existing incident rows `FOR NO KEY UPDATE` in
ascending ID order. That mode never conflicts with the `FOR KEY SHARE` lock a foreign-key check from
`incident_links` takes, so a link insert does not wait for a writer that holds the predecessor's row. A
lookup under the locks that needs a group outside the set fails with the retryable `lock_set_stale`. A
change to an incident whose group is not locked fails with `group_not_locked`, a programming error. The
writer remembers the transaction that took its group locks, and a write through any other transaction
fails with `wrong_transaction` before any statement runs. The writer accepts writes only once every group
lock is held: if `lockGroups` fails partway, later writes fail with `group_not_locked`. `prepare` runs once
per transaction and records the changes it planned; `apply` refuses any other change, or any change
before `prepare`, with `not_prepared`, so no row is locked outside the ascending plan. `prepare` plans
from its own copy of the batch, and a firing change keeps its own copy of its candidate groups.

The lock key (C15) is the first eight bytes, as one signed 64-bit integer, of SHA-256 over the canonical
tuple (`correlia.group-lock.v1`, tenant, rule ID, group digest). It is used with the single-`bigint`
`pg_advisory_xact_lock`, in the same one-key namespace as Correlia's fixed advisory keys. The key derived
for a candidate group and the `lock_key` stored on its incidents must agree for every group address. A
change to the encoding needs a coordinated migration of the stored keys.

### What change 3 must do

- **Lock order (C2).** Run each batch transaction in this order:
  1. discover the whole batch's group set through `groupsFor`, with no alert ID for a first-seen alert;
  2. lock it once through `lockGroups`;
  3. lock the alert rows;
  4. call `prepare` once: it repeats the active and latest membership lookups (COR-9) with the stored
     alert IDs before it takes any incident row lock, and fails with `lock_set_stale` when either needs a
     group outside the set; roll the batch back, before any change is applied, and retry;
  5. apply the changes in order.

  Never take a group lock after `lockGroups`. Test two multi-alert batches that touch the same groups in
  opposite orders. Also test a batch whose alert's latest membership moves to another group between
  discovery and the alert-row lock.
- **Writer input (C7).** Pass only alert outcomes `applied` or `repaired`, each event ID at most once per
  committed transaction. Change 3 inserts ADR 0024's durable observation key in the same transaction
  before it calls the incident writer, and calls the writer only for an event whose key insert was new.
  That durable key, not the per-transaction limit, stops a later delivery from counting the same event
  again. Filter outcomes with `reachesIncidentWriter`. Never pass duplicate, stale, late or
  future-dated observations or silent confirms. COR-1's single notification work item belongs to change 3:
  it inserts the intent keyed on (incident, `threshold_crossed`) in the transaction of the crossing.
- **Deadlines (C8).** The writer sets no transaction deadline of its own. Carry the pipeline's row deadline
  across the incident writer through the same `beforeQuery` hook the alert writer takes: statement and lock
  timeouts, and the deadline check before each statement. Change 4 must give each operator transaction an
  end-to-end deadline that rolls it back when exceeded, so an operator call cannot hold the feed watermark
  back.
- **Operator scope.** An operator transaction acts on one incident only and applies no alert change, so
  its single incident row lock cannot break the ascending row order. Change 4 sends each operator action
  in its own transaction; a writer asked for a second incident, or for alert work after an operator
  action (or the reverse), fails with `operator_scope`.
- **One call per alert (C10).** The writer is called at most once at a time per alert. Change 3's
  alert-row lock serializes the calls for one alert.
- **Fan-out (C12).** One recovery or firing update touches every active membership of the alert, across
  rule IDs that may no longer exist. The 32-rule parser limit bounds one snapshot, not the memberships an
  alert collects across publications. Bound or measure that fan-out under the row deadline. Define what
  happens when one alert change exceeds the deadline on every retry. Test an alert that stays firing across
  several publications that replace rule IDs.
- **Change order (C13).** Per alert, the writer receives applied changes in the alert writer's order: by
  fingerprint, then by ordering key, duplicates last, never in raw input order. Test a raw row that lists a
  newer clear before an older fire.

## Retention (C4)

Incidents, memberships and links have no retention yet. M10 must bound them together with the activity
ledger's retention decision.

## Rejected

- A row per contribution and per transition, as ADR 0017 listed: the observation unit would then grow one
  row per firing observation for the life of the incident, and recomputing counts scans history under the
  group lock.
- Restarting the observation count at each reopen.
- A lower bound on the reopen window at the resolve time.
- The two-`int4` advisory form: the same 64-bit prefix in two halves gives the same key space and is harder
  to store and compare.

## Consequences

- The incident writer is the only writer of the four tables. Pipeline and operator code reach them only
  through it.
- A missing group lock fails loudly instead of racing silently.
- The pipeline must follow the lock order above. The design review of change 3 checks it against this ADR.
