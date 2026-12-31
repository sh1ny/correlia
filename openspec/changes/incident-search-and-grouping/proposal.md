# Find an incident by text or opening time and group the open rows

## Why

A reader who remembers a host, a departed alert or the start of an outage cannot reliably find it in 500 rows. Part D of M4 change 3 advances ID-5, the scoped read and load checks and the desktop and phone list flow in `openspec/roadmap.md:28-62`. The owner judges the outage at milestone close, when views and actions also work.

## What Changes

- Search readable incidents by literal text. Say when a past alert explains the match. Warn before submission that links and history contain the search.
- Filter by the opening instant, with an inclusive start and exclusive end. Return a field error for invalid times and put focus there.
- Group the selected open rows by team, opening rule or owner. Show full counts and explain when entire groups may be missing. Keep ended rows separate.
- Share the applied choices with status, severity and order. Preserve access checks, live updates and the reader's place while changes wait.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `incident-list-query`: extend the address, matching and grouping rules.
- `change-feed`: validate the two existing viewer calls and return match reasons and group facts from the same read. Reject unsupported answers.
- `operator-console`: replace the bar on incident text search, extend threshold rules, and cover entry, errors, grouping and live changes at every width.

## Impact

Change the existing incident query, snapshot and view models, generated clients, reader, controller, router, controls, list, English messages and tests. No new call, permission, dependency, persistent data or migration. `team-access` IQ9/IQ10 and `call-access` still govern both calls. Update the console and sign-in guides and `changes/0.2.0.md` during the build. No release.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Plan one working part D

- **Choice:** Plan search, opening range, field errors and grouping with the matching server support. Keep the first 500 and exact omissions.
- **Rejected:** Local filtering misses readable matches. A server-only change leaves people unable to use them.
- **Reversal cost:** medium.
- **Important:** yes, visible scope and public contract.
- **Chosen by:** user, planning brief and item 757, "Six, with the cuts". This draft does not approve the scope, drawing or build.

### S2: Stop at these working choices

- **Choice:** Leave out name filters, saved views and counts, Alerts history, incident page, issues 154, 190, 191, 194, 197, 200 and 201, and release work. No reserved arguments, empty destinations or future controls.
- **Rejected:** A partly working menu or link can promise a restriction the server never applies.
- **Reversal cost:** low.
- **Important:** yes, visible scope.
- **Chosen by:** user, planning brief and M4 order.
