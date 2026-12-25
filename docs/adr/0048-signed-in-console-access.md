# 0048. Only listed calls exist, and the local console needs sign-in

- Status: accepted (2026-12-24)
- Supersedes: anonymous local reading of the console in [ADR 0044](0044-local-container-evaluation.md), [ADR 0046](0046-people-roles-and-code-sign-in.md) and [ADR 0047](0047-signed-in-operators.md), listed below. The rest of all three stays in force.
- Extends: [ADR 0046](0046-people-roles-and-code-sign-in.md) and [ADR 0047](0047-signed-in-operators.md).
- Superseded in part by: [ADR 0049](0049-local-production-listeners.md) and [ADR 0052](0052-restricted-https-access.md), for the limit to local callers.
- Chosen by: user (change `signed-in-console-access`: S1, S2, D1 and D4). D2, D3 and D5 are agent choices.

## Context

People and roles arrived in ADR 0046, and operator calls started to need them in ADR 0047. The two
lists, their live updates, Icinga status, the mapping preview and the rule simulator stayed open to
everyone who could use the computer. Serverpod also serves every call that generated code or a module
registers. A new method would answer from its first release, whether or not anyone had decided who may
use it.

## Decision

### One list of calls (D1, C1)

Correlia keeps one list of the calls and live views that exist. The server removes everything else from
Serverpod's dispatch before it serves the first request, and again after a development reload. An
unlisted call is refused to everyone, an admin included. This covers new methods beside listed ones, the
other calls of the sign-in module, identity providers and Serverpod's file storage.

Each listed call has a minimum role:

| Minimum | Calls |
|---|---|
| Nobody signed in | Ask for a code, sign in with it. Ask for and claim the first admin, with the installer token |
| Viewer | Own identity, sign out this device, both lists, their detail reads and the wake-up stream |
| Operator | Incident actions and notes, dead letters, Icinga status, mapping preview, rule simulator |
| Admin | Invite a person, change a role, remove a person |

A higher role can do what a lower one can. The person and role come from PostgreSQL on every call, as ADR
0046 decided, and the check runs before the call looks at its input. To add a call, choose its minimum
role and add it to the list.

### Live views end with the access (D3, C2)

Serverpod closes a stream when it learns that the session was revoked. That message can be missed, and
nothing announces that a session expired. While a stream is open, the server therefore checks its exact
session and person every 30 seconds. If a check fails or does not finish, the stream ends at most 60
seconds after the start of the last check that passed. An unfinished check holds back wake-ups.

The check does not count as using the session. The lists still fetch data while they are open, and
those calls do count. A tab left open can therefore stay signed in until the seven-day limit.

### The console asks who is signed in first (D4)

The console opens a list, and its live updates, only after the server has confirmed the person. When the
session ends, both lists clear and sign-in appears.

### Local access needs sign-in too (C3)

The console and its calls still answer only on the computer that runs the server, in run mode
`development` or `test`. Sign-in does not widen that, and being on that computer does not replace sign-in.
There is no exemption for a tool, the demo or a test.

Packaging decides later about production mode, public names and HTTPS. Whoever makes that change keeps
the whole list of calls.

## What this replaces

- In 0044: the statement that any person or process on the Docker host can read the unauthenticated
  console. The private network, the loopback listeners, the volumes and the upgrade rules stay.
- In 0046: the statement that console reads and live views keep their earlier rules.
- In 0047: the statement that the local lists stay open without sign-in.

Health checks stay public. Alert sources keep their own credentials (ADR 0029), and a session delivers no
alerts. Old machine names in the records stay as ADR 0047 has them.

## Consequences

- An installation needs working sign-in mail before anyone can read the lists. Check the mail before an
  upgrade.
- Scripts that read without signing in stop working.
- Each open stream costs one timer and two small queries every 30 seconds. One of them reads all
  sessions of that person, and the module's table has no index for it. On a development PC it took 0.8 ms
  with 40 stored sessions and 5 ms with 10,000, of which 250 were that person's. That suits a pilot with
  a few sessions per person. Look at it again before wider access.
- An open tab does not notice by itself that its person was removed while it is disconnected. The server
  stops sending, and the tab clears when it asks again.

Reversal cost: high. Every client, tool and test signs in.
