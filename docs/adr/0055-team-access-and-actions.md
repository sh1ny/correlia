# 0055. Incident actions check a role per team

- Status: accepted (2026-12-26)
- Supersedes: the minimum role for `incidentOperator` in [ADR 0047](0047-signed-in-operators.md) and [ADR 0048](0048-signed-in-console-access.md), for incidents that belong to a team. The rest of both stays in force.
- Extends: [ADR 0039](0039-incident-storage-and-lifecycle.md), [ADR 0046](0046-people-roles-and-code-sign-in.md), [ADR 0047](0047-signed-in-operators.md), [ADR 0048](0048-signed-in-console-access.md) and [ADR 0053](0053-admin-only-dead-letters.md).
- Chosen by: user (change `team-access-and-actions`: S1, S2, D1 and D3). D2 and D4 are agent choices.

## Context

A person has one role for the whole installation. Several teams are going to share an installation, and an
operator of one team must not act on the incidents of another. Teams arrive in six changes. This is the
second. It covers the eight `incidentOperator` calls, private notes included. The lists, live updates,
rules and team management follow later.

## Decision

### A role per team (S1)

A person can be a viewer or an operator in a team, once per team. In an incident of that team only this
role counts. The installation role covers incidents without a team and the installation tools. An
installation admin can do everything everywhere and is the only one who manages members. Teams have no
admins of their own.

A merge or link needs operator rights on both incidents. Private notes need them too.

### Teams are stored but cannot be created yet (S2, D1, D2, C2)

Schema step 27 creates `team`, `team_member` and `incidents.team_id`, all empty. A team has a fixed text
key and a display name. The tables stay outside Serverpod's models, as ADR 0039 did for incidents, because
Serverpod cannot use a text key or a pair as the ID of a model.

Until the changes for reads, live updates and assignment have shipped, no supported call, setting or rule
may create a team. Adding one by hand exposes its incidents: everyone who is signed in can still read
them in the lists and the live updates, and an installation operator can still inspect their stored
events. This change does not keep the data of teams apart.

### An incident keeps its team (C1)

An incident gets its team when it opens and keeps it for life. A split gives the new incident the team of
its source. A merge and a link change no team. Notes stay with their incident.

Removing a person deletes their team roles in the same transaction. A new invitation does not bring them
back. A change of the installation role leaves them alone.

### One check and one order of errors (D3, D4, C1)

Correlia checks every incident named in a call once, in one SQL statement, at the start of the call.
Retries and further note pages are checked again. A change of role applies to the next call. A call that
Correlia already let in can finish.

The first of these that applies is the answer:

| Case | Answer |
|---|---|
| The person has no operator rights anywhere | `operator_access_denied`, before any lookup |
| The input is malformed | `invalid_input`, before any lookup |
| A named incident is missing, or the person may not read it | `not_found` |
| The person may read every named incident but not operate all of them | `operator_access_denied` |
| The request was already carried out | The saved result, or `idempotency_conflict` if its inputs changed |
| Storage is full | `storage_capacity` |
| Anything else | The state and version checks that existed before |

A hidden incident and a missing one get the same answer. A refusal never says which side of a pair caused
it and never shows that a saved result exists.

The order is the same with and without teams. The queue calls and the three installation tools keep their
own checks.

## What this replaces

- In 0047 and 0048: an installation operator may act on every incident. This now holds only for incidents
  without a team. A team operator needs no installation role above viewer.
- In 0053: the admission shared by queue and incident calls. Each has its own now. Queue calls still need
  an admin.

Actors in records, the ten-second deadline, saved results and deliveries stay as they are.

## Consequences

- Two answers change on every installation. If an operator names a missing incident, the answer is
  `not_found` where it used to be `storage_capacity` with full storage, or `idempotency_conflict` when the
  request reused a saved key with other inputs.
- Stop every old process before the new version starts. An old process does not check team
  roles. To go back, restore the backup made before the upgrade.
- A repair migration has to keep both tables and the column.
- Moving an incident to another team needs a new decision, because one check per call relies on a team
  that never changes.

Reversal cost: high. Later reads, rules and stored assignments rely on the keys and on this check.
