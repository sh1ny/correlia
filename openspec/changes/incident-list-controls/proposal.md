# Find an incident by status and severity

## Why

A reader looking for the latest open error can miss it entirely if 500 other incidents come first. Part C of M4 change 3 advances the filtered list, team access, load and desktop and phone checks in `openspec/roadmap.md:28-62`. The owner judges the simulated outage at milestone close because it needs the later incident actions and views.

## What Changes

- Select status, minimum severity and the order of open incidents on a line above the list. Below 680 effective list pixels use Filters. Share the address or revisit a choice through history.
- Ask the server for the first 500 matches and exact totals. Keep the navigation count independent of filters. Hide both below-threshold lines while filtering.
- Keep live updates and expansions. Explain a departure without assuming that 500 other rows displaced it. Never show an unfiltered answer under a filtered address.

## Capabilities

### New Capabilities

- `incident-list-query`: the choices, matching, sort order and address grammar.

### Modified Capabilities

- `change-feed`: accept one optional query on each incident list call and return match totals separately from the four existing totals.
- `team-access`: restrict every match, rank and omission to the caller's readable set.
- `operator-console`: operate the controls, follow history, keep the incident address through sign-in and sign-out, and read current, held, empty and invalid results.

## Impact

Update the incident reader, generated Serverpod models and clients, Flutter router, controller, list, English messages and their tests. Keep the same viewer calls under `call-access`, member API, ledger, cursor, permissions and database. No migration or dependency. Document the wire change, rollout and privacy in the console guide and `changes/0.2.0.md` during implementation. Do not release.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship working choices together

- **Choice:** Include status, severity, open order, addresses and phone controls with SQL matching and exact omissions. Keep the approved A and B behavior elsewhere.
- **Rejected:** Browser filtering would lose matches beyond 500. Moving sort to D is unnecessary at the current estimate.
- **Reversal cost:** medium.
- **Important:** yes, visible scope and public contract.
- **Chosen by:** user, planning brief and the six-part split on item 757. This is a draft for separate approval, not approval of C.

### S2: Leave later work out

- **Choice:** No text, dates, extra grouping, name pickers, saved views, Alerts history, incident page, release work or unrelated fixes. Exclude issues 154, 190, 191, 194, 197, 200 and 201.
- **Rejected:** Future menus and unused parameters invite choices the server cannot honor.
- **Reversal cost:** low.
- **Important:** yes, visible scope.
- **Chosen by:** user, planning brief and roadmap M4. "Leave them out until they work" applies to missing destinations.
