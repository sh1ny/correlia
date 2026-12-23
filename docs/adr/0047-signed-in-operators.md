# 0047. Operator calls need a signed-in person, and records name that person

- Status: accepted (2026-12-23)
- Supersedes: machine access and machine attribution for operator calls in [ADR 0035](0035-durable-queue-operations.md) and [ADR 0042](0042-incident-operator-actions.md), listed below. The rest of both stays in force.
- Extends: [ADR 0046](0046-people-roles-and-code-sign-in.md).
- Chosen by: user (change `signed-in-operators`: S1, S2, D1, D2 and D3).

## Context

Incident actions and dead-letter operations each had their own file of machine credentials. A shared
machine name does not tell who acted, and it has no role that an admin can change. ADR 0046 gave Correlia
people, roles and email sign-in, but left these two APIs on their old rules.

## Decision

### Read the person on every call (D1)

Every `incidentOperator` and `deadLetter` call needs a valid session of an active operator or admin, on a
ready local server that serves the API. Correlia reads the person and their role from PostgreSQL before it
looks up an incident, a note, a saved result or a failure. This includes reads, continuations and retries.
A viewer is refused.

A role change or removal applies to the next call. A call that Correlia already let in can finish. We
keep no role in the session or in a cache, and we do not lock the person while the work runs.

### Name the person, and never an old machine (D2, C2)

New records name the actor as `person:` followed by the person's ID, a UUID in lowercase. This covers
owners, closers, note authors, activity and saved results. It is not the email address, because an address
names a mailbox and can be given to someone else.

Old machine names consist of lowercase letters, digits, `_` and `-`, so none of them contains a colon. A
bare UUID that starts with a letter could have been a machine name. The prefix keeps the two apart.

Records written by a machine keep their machine name. Correlia does not rewrite them, assign them to a
person or change the key of a saved result. A person who repeats a machine's request ID therefore does not
get the machine's saved result. New replay activity has the actor kind `operator`. Older replay activity
keeps `machine`.

Any future kind of actor, such as an API key, needs its own prefix.

### One way in, also for tools (D3)

A tool signs in the way a person does, with a code from a mailbox it can read, and sends the session
token with its calls. The demo, the M2 lab and the evaluation maintenance script all do this. There is no
special header, setup file or exemption for them.

Correlia no longer reads `CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE` or
`CORRELIA_DEAD_LETTER_CREDENTIALS_FILE`. A leftover setting or file has no effect, even when the file is
damaged or unreadable.

Intake is a separate matter. Alert sources keep their own credentials (ADR 0029). A source credential
opens no operator call, and a session delivers no alerts.

## What this replaces

- In 0035: the credential file with up to eight machines, the machine ID as the actor of a replay, and
  credential rotation by restart. Continuations still carry no authority.
- In 0042: the separate machine credential file and ownership by a machine. The deadline, saved results,
  private notes and subscriber copies stay as they are.

## Consequences

- An installation needs working sign-in mail and at least one operator or admin before the upgrade is
  useful for maintenance. Without mail, nobody new can sign in to replay failed work.
- Unattended access without a mailbox does not exist until API keys arrive in M4b.
- The upgrade is offline, as before. There is no schema change and no period in which both ways work.
- Local incident and event lists stay open without sign-in until a later change closes them.

Reversal cost: high. Stored actors, saved results and every caller depend on it.
