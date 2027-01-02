# Keep personal incident views

## Why

A bookmark can reopen an incident query, but a person on a different browser must find or rebuild it. M4 change 3 F1 puts common choices and the person's own saved searches in the incident list.

## What Changes

- Offer All incidents, Waiting for my teams and Acknowledged by me. Reuse today's address, filters, order, grouping, opening times and submitted search.
- Save up to ten named views per account. Confirm removal. A view never grants access. Account removal deletes saved views.
- Put one view button beside Incidents, outside Filters. Ship no numbers on views. Keep today's totals elsewhere. On an older server keep the ordinary list and built-ins without personal views or writes.

## Capabilities

### New Capabilities

- `incident-views`: personal storage, safe addresses, competing edits and migration.

### Modified Capabilities

- `call-access`: allow two viewer writes for the caller alone.
- `change-feed`: include that person's saved choices in incident windows.
- `people`: erase views on removal, including before reinvitation.
- `operator-console`: apply, save and remove views in the existing list.

## Impact

One SQL step, two methods on the existing incident endpoint, one generated record and an optional window field. Update generated clients, call inventory, Flutter controls and guides. No added dependency. Add `changes/0.2.0.md` text during implementation only. The coordinator owns the independent review. The owner approved V1, not the plan or build.

## Decision Making

DECISION_MAKING: important

- **Source:** `openspec/specwright.yaml`, item 757 and the F1 brief.

### S1: Ship private views on their own

- **Choice:** Include three built-ins, private save and removal. Leave the numbers for a separately planned change after this merges. No empty controls or reserved parameters.
- **Rejected:** Combining both projects 4,680 hand-written lines against the 4,000 limit. Bookmarks alone depend on the browser.
- **Reversal cost:** medium.
- **Important:** yes, release scope.
- **Chosen by:** user, item 757, "Two: Views first, then the numbers with their own plan".

### S2: Preserve existing list decisions

- **Choice:** Apply a changed choice immediately. Keep Clear's order and grouping, explicit submission, address through authentication and Enter on a row. Exclude Alerts, incident page, team or shared views, per-person scheduling, issues 154, 191, 194, 197, 200 and 201, unrelated PR 207 and 208 notes and release work.
- **Rejected:** Changing existing queries or reserving controls would alter the approved list.
- **Reversal cost:** low.
- **Important:** yes, scope.
- **Chosen by:** user, planning brief and item 757 through E. Those decisions do not approve F1.

### S3: Keep the three built-ins and ten personal places

- **Choice:** Keep both. Confirm removal first. On older servers keep the built-ins and leave out personal views and writes.
- **Rejected:** Browser bookmarks alone do not follow a Correlia account. Unconfirmed removal can lose a search. Refusing an ordinary list would break IQ8.
- **Reversal cost:** medium.
- **Important:** yes, scope and compatibility.
- **Chosen by:** user, item 757, "Yes, both", "Yes, ask first" and "The normal list: Built-in views work, saving is missing".
