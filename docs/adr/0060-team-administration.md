# 0060. Installation admins create teams and set who is in them

- Status: accepted (2026-12-28)
- Extends: [ADR 0046](0046-people-roles-and-code-sign-in.md), [ADR 0055](0055-team-access-and-actions.md)
  and [ADR 0059](0059-team-assignment.md).
- Ends: only the temporary ban on creating teams in ADRs 0055, 0057, 0058 and 0059. Their other rules stay.
- Chosen by: user (change `teams-and-team-scope`: S1, S2, D1 and D4). D2, D3 and the technical details of D1
  are agent choices.

## Context

ADRs 0055, 0057, 0058 and 0059 decide what the team of an incident or alert allows. Nobody could create a
team, so nobody could rely on these rules before all of them were in place. This is the last of six changes
for teams.

## Decision

### Five calls for installation admins (S1, D1)

`teams.create`, `teams.rename`, `teams.search`, `teams.listMembers` and `teams.setMember` need an active
installation admin, read on every call before anything else is looked at. A team role never helps. There is
no screen, separate command or directory sync. Screens come with M4b.

A team has a key and a display name. Both are exact text of 1 to 128 characters without controls. The first
creation of a key wins. The last rename and the last role edit win. The admin who creates a team does not
join it.

### A role edit takes the locks of People (D2)

`teams.setMember` locks every active admin and the person it changes, in ID order, as inviting and removing
people do. A role is therefore either deleted with a removal or refused after it. The other four calls check
the admin and run one statement.

### No new index or schema step (D3)

The primary keys of step 27 are enough for searches and member pages. The plan of this change has the
measurements.

### The guide explains a missing alert (S2)

A database query in the ingest guide shows which keys alerts store. There is no call for it.

### A long hidden backlog is only reported (D4)

Reading past 100,000 entries that a person may not see can take longer than an ordinary feed page. The change
measures and reports it on both feeds. It has no speed goal.

## Constraints for later changes

- **C1:** A key never passes to another team, never changes and is never deleted. Registering a key applies
  at the next read to every alert and stored event that already has it.
- **C2:** Every change of team roles takes the locks of People and checks that the person is still active. Do
  not lock a row of `team` with `FOR UPDATE`, because opening an incident would wait for it.
- **C3:** Every new call, live view or view of a resource extends both access tests: the independent table of
  all calls and the run in which every resource is refused. Until M4b there is no record of who changed a team
  or its members.

## Consequences

- Creating a team can hide alerts from everyone but admins until the first member is added. The guide says to
  prepare the people first and to send all calls directly after each other.
- A mistyped key stays registered. If it matches nothing, an empty team does no harm.
- Admins without access to the database need someone who has it to find out why an alert is hidden.
- NATS and webhooks still receive all data routed to them.

Reversal cost: high. Clients use the calls, keys are permanent, and what somebody has read cannot be recalled.
