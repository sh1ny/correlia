# 0059. Rules and labels assign incidents and alerts to teams

- Status: accepted (2026-12-28)
- Extends: [ADR 0055](0055-team-access-and-actions.md) and [ADR 0057](0057-team-scoped-reads.md).
- Chosen by: user (change `team-assignment`: S1, S2, D1, D3 and D4). D2 is an agent choice.

## Context

ADRs 0055, 0057 and 0058 decide who may act, read and receive updates from the team of an incident or the
team key of an alert. Until now nothing stored either of them. This is the fifth of six changes for teams.

## Decision

### Assignment ships before administration (S1)

This version stores teams on new incidents and keys on alerts, but nobody can create a team yet. Every rule
that names one is therefore refused, and every stored key is unknown.

### A rule names a team by its exact key (D1)

A correlation rule can have a `team`. Each publication and each start with a configuration file checks that
the key exists in this installation. Correlia does not create a team for it and does not look at display
names. A typing error stops the publication instead of giving access to the wrong people.

### An incident keeps the team of the rule that opened it (D3)

A new incident gets the team of the rule version its alert was accepted with, or no team, also below the
threshold. The `team` label of the alert never fills in a missing one. Nothing changes the team later: not a
rule edit, a crossing, a reopen, a close, a merge or a link. A split copies the team of its source. A new
incident after a close, an expiry or the age cap gets the team of its own rule version.

### An alert keeps the label of its last winning observation (S2, D4)

Correlia stores the exact `team` label after enrichment. An observation that loses changes nothing, and one
that wins without the label clears the key. The teams of crossed incidents still win over this key, as ADR
0057 says.

### Both writers get a new version (D2)

Schema step 29 requires configuration publisher 7 and raw processor 3. Otherwise an old process could finish
work and leave out the assignment.

## Constraints for later changes

- **C1:** A key in an immutable rule belongs to this installation. A team key must never pass to another team.
  A team must not be deleted while any configuration snapshot names its key, including a snapshot that pending
  work still uses.
- **C2:** There is no backfill, and this version has no supported way to create a team. An old alert can stay
  without a key forever. Once a team is registered, its key applies at the next read to every alert that
  already stores it.

## Consequences

- A false label can hide an alert or show it to the wrong team. Review the sources and enrichment rules before
  you register a key.
- Old incidents keep no team, so everyone who is signed in can always read them.
- The part of C3 in ADR 0058 about assignment is done. The full access exercise is not, so teams still cannot
  be created.
- A new installation must start with rules that name no team. Whoever adds team administration has to let an
  admin create the team first and publish the rule after it.
- Do not lock a row of `team` with `FOR UPDATE`. Opening an incident checks the key with `FOR KEY SHARE`
  and would wait, even for a change of the name only.
- NATS and webhooks still receive all data routed to them. Teams limit the console and its API only.

Reversal cost: high. Stored assignments decide who has read what, and that cannot be recalled.
