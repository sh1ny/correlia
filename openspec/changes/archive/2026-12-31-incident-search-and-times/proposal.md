# Find an incident by text or opening time

## Why

A reader who remembers a host, a departed alert or the start of an outage cannot reliably find it in 500 rows. Part D of M4 change 3 advances ID-5, the scoped read and load checks and the desktop and phone list flow in `openspec/roadmap.md:28-62`. The owner judges the outage at milestone close, when views and actions also work.

## What Changes

- Search readable incidents by literal text. Say when a past alert explains the match. Warn before submission that links and history contain the search.
- Filter by the opening instant, with an inclusive start and exclusive end. Focus invalid local entries and broken time links. Return typed HTTP 400 codes to API callers. The console treats a server rejection as Error.
- Share the applied choices with status, severity and order. Preserve access checks, live updates and the reader's place while changes wait.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `incident-list-query`: extend the address and matching rules.
- `change-feed`: validate the two existing viewer calls and return match reasons from the same read. Reject unsupported answers.
- `operator-console`: replace the bar on incident text search, extend threshold rules, and cover entry, errors and live changes at every width.

## Impact

Change the existing incident query and snapshot models, generated clients, reader, controller, router, controls, list, English messages and tests. No new call, permission, dependency, persistent data or migration. `team-access` IQ9/IQ10 and `call-access` still govern both calls. Update the console and sign-in guides and `changes/0.2.0.md` during the build. No release.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship search and opening times independently

- **Choice:** Plan search, opening range, and field errors with the matching server support. Keep the first 500 and exact omissions.
- **Rejected:** Local filtering misses readable matches. A server-only change leaves people unable to use them.
- **Reversal cost:** medium.
- **Important:** yes, visible scope and public contract.
- **Chosen by:** user, owner split decision on 2026-12-31. On 2026-12-31 the owner chose "Approve plan and build" on item 757.

### S2: Stop at these working choices

- **Choice:** Leave out name filters, saved views and counts, Alerts history, incident page, issues 154, 191, 194, 197, 200 and 201, and release work. Issue 190 shipped separately in PR #204. Keep its schedule. No reserved arguments, empty destinations or future controls.
- **Rejected:** A partly working menu or link can promise a restriction the server never applies.
- **Reversal cost:** low.
- **Important:** yes, visible scope.
- **Chosen by:** user, planning brief and M4 order.
