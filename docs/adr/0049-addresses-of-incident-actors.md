# 0049. Everyone who is signed in sees who acted on an incident

- Status: accepted (2026-12-24)
- Supersedes: none.
- Extends: [ADR 0046](0046-people-roles-and-code-sign-in.md), [ADR 0047](0047-signed-in-operators.md) and [ADR 0048](0048-signed-in-console-access.md).
- Chosen by: user (change `console-actor-emails`: S1, S3 and S4). D1 and D2 are agent choices.

## Context

Since ADR 0047 records name a person as `person:<id>`. The console printed that ID, which tells a reader
nothing about who took or closed an incident.

## Decision

### Show the address and whether the person was removed (S1, S3, S4)

Every signed-in viewer, operator and admin gets the current email address of the people an incident
names: who acknowledged it, who closed or merged it and, while it is open, who split it off. If that
person was removed from Correlia, the reply says so and keeps the address.

A caller without a valid session gets neither. Correlia still offers no list of people to viewers and
operators.

### Look the address up on every read (D1, D2, C2)

Records keep the person's ID, never the address. The incident read joins the people in its own query. It
matches the complete stored text, so an old machine name, an unknown ID or a damaged reference stays as
it is. The address and the removal are separate fields, and the console owns the wording.

These fields are for display. Correlia never uses them to decide who may act.

## Consequences

- A viewer who calls the API can collect the address of everyone named by a listed incident, and can ask
  for sign-in codes for those addresses.
- Correlia deletes no addresses. A removed person's address stays readable on old incidents.
- Someone invited again with the same address is the same person, and the removal notice goes away. The
  address does not prove that the same human still reads the mailbox.
- Callers that read `owner`, `closedBy` or `splitBy` as an ID must change.

Reversal cost: high for the disclosure, because nobody can take back an address that was seen. Low for
the fields and the query.
