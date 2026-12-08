# Proposal

## Why

M3 (Correlation and incidents) needs a durable incident model before the pipeline can correlate events (change 3) or operators can act on incidents (change 4). Change 1 computes groups, thresholds and caps without storing anything. This change stores incidents and their members and defines every lifecycle transition. It advances the M3 exit criterion "ID-1, COR-1 through COR-7, and COR-9 pass": ID-1, COR-2, COR-3, COR-4, COR-5 and COR-7 pass here against the incident mutation service. For COR-1 this change proves one incident with both members, one crossing and one `threshold_crossed` entry; the single notification work item is inserted by change 3, which completes COR-1. COR-6 (hot group) and COR-9 (cross-rule races with revalidation) need the pipeline and stay with change 3. The owner's recorded-traffic replay is a `[user]` criterion judged at M3 close, once the pipeline and console exist.

## What Changes

- Incidents with three statuses: open, resolved (all members cleared) and closed (manual, D6). Acknowledgement records an owner and is separate from status (D8).
- Relational membership: one row per incident and alert, active or not, with join and leave times. No JSON membership.
- At most one incident per group admits new members, enforced by a partial unique index. Several incidents of one group may be open at once when a cap ended admission.
- Thresholds: an incident is stored from its first matching alert and marked below threshold. The first time the rule's count reaches its threshold, the incident is marked crossed, once; it stays crossed. Only crossed incidents are meant to be shown and notified (console and notifications come later).
- Cap transition: when the opening rule version's cap ends admission, the incident stops admitting for good and a new matching alert opens a linked successor. Active members stay.
- Reopen-or-link: a per-rule reopen window (new `reopen_seconds`, default 300, 0 turns it off). A matching alert observed before the resolve time plus the window, including one observed before the resolve and processed later, reopens an automatically resolved incident that had not ended admission, unless a rejoin or a newer admitting incident of the group takes it; past the window a new incident opens, linked to the resolved one. A manually closed incident never reopens; a member that clears and fires again after a close is a new alert of its group, and the incident it lands in is linked to the closed one.
- A cleared member that fires again while its incident is open rejoins that incident, even past the cap.
- Current severity (the highest severity among active members) and peak severity (the highest ever), stored separately.
- Every visible incident change writes the activity ledger with its actor. Counting an observation and moving a member's host contribution are internal and write no entry unless they cause a crossing.
- An incident mutation service that takes group locks in the ADR 0017 order and applies these transitions. Change 3 calls it from the pipeline; change 4 exposes the operator actions.

## Capabilities

### New Capabilities

- `incident-lifecycle`: incident statuses and transitions, acknowledgement, membership, admission and succession, thresholds as stored state, severity, and the locking rules of the incident writer.

### Modified Capabilities

- `correlation-rules`: rules gain an optional `reopen_seconds` (default 300, omitted from canonical content at the default so existing snapshots keep their IDs).
- `change-feed`: the activity ledger also records incident changes and operator actions, with the actor.

## Impact

New SQL-owned tables and indexes for incidents, membership, links and host contributions (a schema step that also raises the database publisher floor to 5, so an older binary cannot publish a configuration that drops `reopen_seconds`), the correlation document parser, a new `lib/src/incident/` module beside `lib/src/state/`, and db and unit tests. No RPC endpoints, no pipeline wiring, no outbox intents and no console changes; the read-only console list comes in change 5.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Change boundary

- **Choice:** Store incidents and implement the lifecycle and the incident mutation service, tested directly. Leave pipeline wiring, outbox intents, serialization-retry policy, hot groups and COR-9 to change 3, and RPC endpoints for acknowledgement, close, merge, split, link and notes to change 4.
- **Rejected:** Wire the pipeline here as well. That would pull change 3's batch transaction and retry design into this PR.
- **Reversal cost:** medium
- **Important:** yes: sets the boundary between M3 changes
- **Chosen by:** user (dispatch, 2026-12-08: "Change 3 (pipeline) and change 4 (operator API) come later; do not pull their scope in")

### S2: What a threshold crossing does

- **Choice:** The incident is stored from the first matching alert and marked below threshold. The first crossing is recorded once and marks it crossed. Only crossed incidents are shown and notified; below-threshold ones stay stored and M4 can show them on request. A threshold of 1 crosses at the first alert; for a distinct-host count, a first alert without a host opens the incident below threshold, and it crosses when the first member with a host contributes (owner, 2026-12-08, batch 5 Q1 A).
- **Rejected:** Show at the first alert and treat the crossing as an escalation marker; or open no incident until the crossing, which needs a second pending-membership model.
- **Reversal cost:** high
- **Important:** yes: changes what users see and binds the console and notifications
- **Chosen by:** user (owner, 2026-12-08, Q1 A; host-less exception batch 5 Q1 A)

### S3: Re-crossing

- **Choice:** The crossing is a one-time latch. A later drop below the threshold and a rise again records nothing new.
- **Rejected:** Record each re-crossing as a new crossing that notifications could escalate on.
- **Reversal cost:** medium
- **Important:** yes: changes notification behaviour users see
- **Chosen by:** user (owner, 2026-12-08, Q2 A)

### S4: Reopen window after an automatic resolve

- **Choice:** A per-rule reopen window, default 5 minutes of observed time, 0 turns it off. Any matching alert observed before the resolve time plus the window reopens the resolved incident, including one observed before the resolve and processed later, unless a rejoin or the group's admitting incident takes it first; after it, a new incident opens linked to the resolved one. Manually closed incidents never reopen. The cap still applies to new members.
- **Rejected:** No window; a window only for former members; a window off by default.
- **Reversal cost:** high
- **Important:** yes: new configuration key and visible lifecycle behaviour
- **Chosen by:** user (owner, 2026-12-08, Q3 B; the missing lower bound confirmed in batch 3 Q3 A, design D12)

### S5: A cleared member fires again while its incident is open

- **Choice:** It rejoins the same incident, even after a cap stopped admitting new alerts, and even when a rule edit changed its group key since it cleared (batch 6 Q2 A).
- **Rejected:** Treat it as a new member subject to the cap.
- **Reversal cost:** medium
- **Important:** yes: changes how incidents group alerts
- **Chosen by:** user (owner, 2026-12-08, Q4 A)

### S6: Manual close, rule edits and acknowledgement

- **Choice:** A closed incident's still-firing members stay attached and do not reopen it; when one of them clears and fires again, it is a new alert of its group and the incident it lands in is linked to the closed one, also after a key change; a severity change is not a re-fire (D6). An active member stays in its incident after its rule is edited; only new alerts use the new key (D30). Acknowledgement means ownership only and is kept when an incident reopens (D8).
- **Rejected:** Reopening a closed incident on a re-fire; moving active members to the new key.
- **Reversal cost:** high
- **Important:** yes: lifecycle behaviour users see
- **Chosen by:** user (D6, D8, D30; owner confirmed these readings on 2026-12-08, and refined the re-fire after close in batch 3 Q1 A, design D9)
