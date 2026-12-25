# 0046. Keep people and roles in Correlia, and leave proof to the sign-in module

- Status: accepted (2026-12-22)
- Supersedes: parts of [ADR 0009](0009-identity-and-access.md), listed below. The rest of 0009 stays in force.
- Superseded in part by: [ADR 0052](0052-restricted-https-access.md), which ends the pool stall and allows restricted HTTPS access.
- Chosen by: user (change `people-and-code-sign-in`: S1, S2, D1, D2 and D5). D3 and D4 are agent choices.

## Decision

The Serverpod sign-in module proves that someone controls an email address and keeps their session.
Correlia decides who may sign in and what they may do.

### Roles belong to people (C1)

A person has one stable ID, one email address, one role (viewer, operator or admin) and an active flag.
The person points at one module user. A role never lives on an email account, on another sign-in method
or in a session. Every protected call resolves the session to its module user, loads the active person
and reads the current role from PostgreSQL. A role change or a removal therefore applies to the next
call. Correlia ignores any role or scope claim in the session.

A later sign-in method, such as OIDC, links to the same module user and gets the same person and role.
Never match an outside identity to a person by email address.

Only an admin's invite creates a person, apart from the first admin. The first admin proves both the
installer token from the server log and a code sent to their address. That claim closes setup for good.
At least one active admin remains after it: removing or demoting the last one is refused, checked on
locked rows.

### What Correlia does not add (C8)

Bind every value a caller sends as a query parameter. Sign-in never accepts a file path, a mail server,
a sender or a piece of SQL from a caller. Use Serverpod's transactions and its one connection pool.

We rejected a second pool, an SQL builder, a watcher for changed secrets and a mail worker or queue. Each
would add state or a process that a code valid for ten minutes does not need. The sign-in request waits
for one mail send. If the send fails, the caller asks for another code.

### Limits of the local install (C7)

The session cookie is `HttpOnly` and `SameSite`, but not `Secure`, because the local install uses plain
HTTP. Keep that exception only while the console and the API share the same loopback site. Turn `Secure`
on before another machine can reach Correlia (M10).

Health checks do not run the module's native password hashing. A server can pass its health check and
still fail to sign anyone in. Prove the image by signing in, not by reading its health.

The module counts code requests per address, and a new request replaces the last code. A stranger who can
reach the server and knows an invited address can cancel its code and use up its requests. The owner
accepted this for the local install on 2026-12-22. Review it in M10 as well.

Sign-in calls for about ten different invited addresses at the same moment can fill the connection pool.
Each call holds one of its ten connections and needs a second one, because the module counts attempts in
its own transaction. The calls then wait for the 15-second timeout, and alert intake waits with them. With
12 addresses at once no mail arrived and an alert was accepted after 14.9 seconds. With 5 addresses the
alert took 24 ms. Anyone who can reach the server and knows the addresses can cause this without signing
in. The owner accepted it for the local install on 2026-12-22. It must be fixed before another machine can
reach Correlia (M10).

## What this replaces in 0009

- An allowed email domain that joins people as viewers. Admission is by invite only.
- A command that prints the first-admin token. The token appears only in the server log, and a restart
  before the claim replaces it.
- Permissions built on Serverpod scopes. The person's current role decides.
- Recording the authenticated actor on every write from the start. The audit log comes in M4b.

Email codes first, the three roles, generic OIDC before 1.0, machine credentials, `raw:read`, redaction
and the single tenant stay as 0009 has them.

## Consequences

- This decision protects only the calls that arrive with it. The existing console reads, live views and
  incident actions keep their current rules (ADRs 0035, 0042 and 0044) until the later sign-in changes
  replace them.
- Every protected call costs one indexed read of the person.
- Removing a person cancels their sessions and pending codes. Their ID stays, so past records still
  point at them. A new invite reactivates the same person with the role it names.

Reversal cost: high. Stored identities and the client's sign-in calls depend on it.
