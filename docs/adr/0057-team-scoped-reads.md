# 0057. Lists and details show what a person's teams allow

- Status: accepted (2026-12-26)
- Supersedes: the rule in [ADR 0048](0048-signed-in-console-access.md) that every signed-in person reads all alerts and incidents, for `alertConsole.snapshot`, `incidentConsole.snapshot`, `members` and `refresh`, and the rule in [ADR 0034](0034-rule-simulator-and-event-classification.md) that an operator can simulate any stored event.
- Extends: [ADR 0043](0043-incident-console-history.md), [ADR 0050](0050-addresses-of-incident-actors.md) and [ADR 0055](0055-team-access-and-actions.md).
- Chosen by: user (change `team-scoped-reads`: S1, S2, D3, D4 and D7). D1, D2, D5 and D6 are agent choices.

## Context

ADR 0055 checks a role per team for incident actions only. This is the third of six changes for teams. It
applies the same check to five reads: the alert list, the incident list, the member pages, their refresh and
the simulation of a stored event. Live updates follow in the next change.

## Decision

### The team wins (S2, D3)

An incident without a team is readable by everyone who is signed in. An incident of a team is readable by
its members and by installation admins.

For an alert, Correlia takes every incident it is in or was in that crossed its threshold and has a team.
A member of any of those teams may read the alert, and so may an admin. Nobody else may, even if the alert
was also in an incident without a team. If there is no such incident, the team key stored on the alert
decides in the same way. A missing key, or one that no team has, leaves the alert readable by everyone.

A readable incident always shows all its members, including alerts that the person does not see in the
alert list.

### The rows are chosen before anything is counted (C1)

One database snapshot supplies the person, their roles and the rows. Correlia applies the check in SQL
before it ranks, counts or limits rows or linked incidents, and before it picks a stored event by disposition. A
filter afterwards would let hidden rows change a total or push out a readable row. Whoever may read an
incident may read its membership, so members get no check of their own.

A hidden incident and a missing one get the same answer. The next request uses the roles of that moment.

### Hidden incidents are "linked elsewhere" (D4, D5)

If an incident is linked to incidents the person may not read, the reply holds one flag and the console
shows "linked elsewhere" once. The reply leaves out their numbers, direction, time and count. An incident
that was merged into a hidden one is "Closed". The console also leaves out who closed it. The reply still
holds that person under ADR 0050.

### An alert stores the exact key (C3, D2)

Schema step 28 adds the nullable `alerts.team_id`. It is the exact key, and it has no reference to `team`,
because an alert can carry a key that no team has. Such a key is kept. Old alerts keep null. Correlia does
not rebuild keys from stored events, because retention has already deleted some of them. Nothing writes a
key until assignment ships.

### One index on firing alerts (D7)

Step 28 also creates `alerts_firing_id_idx` on `alerts(id)` for firing alerts. With 2,000 firing alerts the
query took 35 ms at the 95th percentile. With 120,000 firing alerts, 1,000 teams and a million placements it
took about 350 ms, over the target of 250 ms. The owner accepted that case. There is no stored visibility, no
second index and no shortcut for an installation without teams.

### Still no way to create a team (C2)

ADR 0055 forbids creating a team while reads, live updates or assignment do not check access. This change
finishes five reads. The rule stays in force until live updates and assignment have shipped.

## Consequences

- The live alert feed still sends every alert to everyone who is signed in. The incident feed sends the
  incidents, changes and totals that a person may read, but its activity entries can still name a hidden
  incident. This change does not keep the data of teams apart.
- What a person may read can hint at what they may not. "Closed" next to "Closed by hand" suggests a merge.
  A firing member that is missing from the alert list suggests that another team has the alert.
- Only an admin can simulate the notices that Correlia writes itself. An operator gets `event_not_found`
  where the answer was `raw_unavailable`.
- Building the index blocks every read and write of alerts. Stop all processes before the upgrade and let
  one finish first.
- A repair migration has to keep the column and the index.
- Each status change of an alert now also updates the index.

Reversal cost: high for the access rules, because a disclosed row cannot be recalled. Low for the index.
