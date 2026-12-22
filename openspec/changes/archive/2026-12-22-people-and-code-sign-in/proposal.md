# Proposal

## Why

M4 needs a way to identify people before the console and existing calls can require sign-in. This first PR covers invite-only admission (SEC-6), starts the role checks for SEC-4 and keeps the evaluation bundle usable. The owner judges the outage exercise at milestone close, when teams and incident actions are available together.

## What Changes

- Let the installer claim the first admin once, using the server token and a code sent to the chosen address. Only a current admin can invite, change a role or remove someone. The last active admin stays an admin.
- Give invited people email codes, expiring sessions, their own email and current role, and sign-out. Use the same public reply for invited and unknown addresses. Never log codes.
- Supply the two auth secrets on fresh installs and upgrades. Keep mail local in the isolated evaluation bundle. Prove the migration on a populated database.
- Leave current console pages, RPCs, live views and their access checks intact. Sign-in screens come next. Migrating operators and the demo, then protecting the remaining calls and streams, completes the split of M4 change 1.

## Capabilities

### New Capabilities

- `people`: first admin, invitations, identity and current roles.
- `code-sign-in`: email delivery, code limits, sessions and sign-out.

### Modified Capabilities

- `evaluation-packaging`: prepare private sign-in inputs and upgrade an existing install without changing network access.

## Impact

Serverpod 4.1.0 auth packages, generated server and client protocol, a managed PostgreSQL migration, server startup, SMTP, local and demo passwords, and the evaluation helper and tests. Existing installations must prepare the new secrets before starting the new binary. No Flutter screens or changes to alert intake. No code from PR 132.

Estimate: 18 tasks in six groups, two new capabilities and one changed. About 1,550 hand-written lines plus 2,200 test lines, 460 kB generated including migration and lockfile, 40 kB planning and 690 kB total diff. Allow 205,000 tokens for pre-ship review. Stop and report at 1.5 times an estimate or before crossing a size limit.

## Decision Making

DECISION_MAKING: important
- **Source:** setting. The owner supplied the scope and approved the design and build on 2026-12-22, with one change: the last admin cannot leave (design D5).

### S1: Stage the transition

- **Choice:** Protect new people calls now. Keep existing access until the enforcement step. Ship the screens separately.
- **Rejected:** One `accounts-and-sign-in` PR would couple the migration to every caller and the console.
- **Reversal cost:** medium
- **Important:** yes, changes what users see.
- **Chosen by:** user

### S2: Invite-only sign-in for the local pilot

- **Choice:** Correlia owns people, roles, first-admin admission and mail. Serverpod owns codes, sessions and cookies. Defend against uninvited network callers, excess privileges, removed users, SQL injection and caller-selected disk writes.
- **Rejected:** Passwords, open or domain sign-up, custom pools, SQL builders, secret watchers, installation IDs, remembered sign-out retries and a process per message. Server, database, config and secret access, a second install at the same address, live secret replacement and extreme load are outside the pilot. Audit belongs to M4b, restore to its own change, load and remote access to M10.
- **Reversal cost:** high
- **Important:** yes, binds the identity boundary and user experience.
- **Chosen by:** user
