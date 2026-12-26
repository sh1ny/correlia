# 0053. Only admins see and replay failed work

- Status: accepted (2026-12-25)
- Supersedes: the minimum role for `deadLetter` in [ADR 0047](0047-signed-in-operators.md) and [ADR 0048](0048-signed-in-console-access.md). The rest of both stays in force.
- Extends: [ADR 0047](0047-signed-in-operators.md) and [ADR 0048](0048-signed-in-console-access.md).
- Chosen by: user (change `admin-only-dead-letters`: S1). D1 and D2 are agent choices.

## Context

The four `deadLetter` calls cover the whole installation. They show failures of every source and output,
including raw work that Correlia could not decode and so cannot link to an alert or a team. Until now an
operator could read and replay all of it. Teams come next, and an operator of one team must not see or
send the failed work of another.

## Decision

`deadLetter.list`, `status`, `replay` and `replayBatch` need an active installation admin (S1, C1). This
includes the two reads and applies even while no teams exist. An operator gets the same
`operator_access_denied` refusal as a viewer, before Correlia checks the input or looks up a failure.

Correlia still reads the person once at the start of every call, as ADR 0047 decided. The shared admission
now also takes the kind of work, queue or incident, and refuses an operator for queue work (D1). A
continuation or an occurrence number grants nothing. A call that Correlia already let in can finish after
the person loses the role.

Everything else an operator can do stays: incident actions and notes, Icinga status, the mapping preview
and the rule simulator.

The demo signs its runner in as an admin with an emailed code, like any other person (D2). The visitor of
the demo stays a viewer.

## What this replaces

- In 0047: an operator may call `deadLetter`.
- In 0048: dead letters are in the operator row of the list of calls. They move to the admin row.

Accepted replays keep the person or machine they name. The actor kind `operator` in the activity record
means that a person did it. It does not name a role.

## Consequences

- A script that lists or replays failures as an operator stops working. An admin has to run it or change
  the role of its account. Correlia changes no role by itself.
- Stop every old API process before the new version starts. An old process still lets operators in.
- The activity feed still shows signed-in people that a replay happened. A later change has to restrict
  that before anyone can create a team.

Reversal cost: medium. Scripts and later queue screens rely on the role.
