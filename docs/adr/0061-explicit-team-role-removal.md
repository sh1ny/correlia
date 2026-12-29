# 0061. Only `remove` takes a team role away

- Status: accepted (2026-12-29)
- Extends: [ADR 0060](0060-team-administration.md)
- Chosen by: user (change `require-team-member-role`: S1 and D1)

## Context

ADR 0060 added `teams.setMember(key, email, role)` with a nullable `role`, where null took the role away.
Serverpod reads a missing nullable parameter as null, so an admin who typed `rol` instead of `role` removed
the person and got HTTP 200. No release has this call yet, and no client depends on it.

## Decision

`role` is a required string with the exact value `viewer`, `operator` or `remove`. Nothing trims it or changes
its case. Serverpod refuses a request with a missing or null `role`. Correlia refuses every other string with
`invalidRole`. Null gets no transition period.

The admin check runs after Serverpod has read the parameters, so "before anything else is looked at" in
ADR 0060 means before Correlia's own checks. A signed-in person who is not an admin can learn that a required
parameter is missing, but nothing about teams or people.

A separate `teams.removeMember` was rejected. It needs a sixth call for admins and about 110 more changed
lines, and a copied line can still name the wrong person.

## Constraints for later changes

- **C1:** Only an explicit `remove` clears a membership through `teams.setMember`. A missing, null or unknown
  value never does.

## Consequences

- A client that sends null gets HTTP 400 and has to send `remove`.
- `remove` with the wrong valid address still removes that person's role.

Reversal cost: low before 0.2.0, high once clients use the call.
