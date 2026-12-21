# 0046. People's accounts, codes and sessions are Correlia's own

- Status: accepted (2026-12-18)
- Supersedes in part: [0009](0009-identity-and-access.md) (how people sign in and where account changes are recorded).
- Extends: [0017](0017-alert-and-incident-state-model.md) (states how the private access log relates to the activity ledger).
- Chosen by: user (change `accounts-and-sign-in`, design D1, D13, D23).

## Context

ADR 0009 chose the Serverpod auth module for people. Correlia needs invitation-only accounts with three ordered
roles, sign-in by a mailed code, a first admin made from a one-time token, and sessions that end on sign-out and
expire. The auth module's account and email flows do not give invitation-only sign-in, Correlia's own session
handle or the lock order these flows need.

## Decision

Correlia keeps its own tables for people, codes, first-admin claims and sessions, and uses Serverpod's
authentication handler and cookie support to read a session. The Serverpod auth module was considered and
rejected for people's accounts. 0009's machine credentials, redaction and admission rules stay.

A person acts as `person:<id>`. Each invitation creates a new identity, so a removed and reinvited address is a
different person with a different history. Machine names have no colon, so the two namespaces cannot collide.
API keys, which M4b change 1 adds, need their own prefix.

The role is read from storage on every call and is never copied into the session. A role change applies to the
person's next call.

Changes to accounts and sessions go to a private access log, not to the activity ledger. This is an exception to
0009. The activity ledger of ADR 0017 keeps every incident and alert state change and every operator action on
them, with the person or machine as actor. Account and session changes are not incident or alert state, so they
are recorded only in the access log, which has no reader in this change.

## Unknown commit outcomes

A write whose commit outcome is unknown (a command, setup or a call) is reported as unknown. The one exception is
an ordinary code request or entry, which gives its ordinary public answer while the design states what it may
have committed. Recovery names only states that can be observed now, says they do not prove the earlier commit,
and never treats readiness as evidence. Recovery never says to run a write again, with two exceptions: a
sign-out sent again bound to the original session handle, and the same operator request (same inputs, same
verified actor, same request ID), subject to current authorization. Every other repeat is a new decision made
after observation. Later commands keep this rule.

## Consequences

- Partial scopes and teams (M4 change 2) build on the person identity and the per-call role. Change 2 adds
  team scopes as query conditions on the scope that the method-access check returns.
- The private access log needs a retention rule; it is decided with the M4b audit log.
