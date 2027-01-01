# Group open incidents by team, rule or owner

## Why

An operator looking after Storage has to scan past Network to find the next Storage incident. Grouping puts those rows together without changing which 500 incidents the operator can see. This finishes the grouping portion of M4 change 3D (`openspec/roadmap.md:96-110`). The outage exercise still needs the later actions and views.

## What Changes

- Offer Not grouped, By team, By rule and By owner on Incidents. Share the choice in the address. Keep the two lines of controls and the phone disclosure.
- Put the first open incident's group first. Keep the chosen order inside each group. Count all matching opens in each shown group and say when a whole group is missing. Keep ended incidents together in their current order.
- Keep a reader's place while live changes wait. Discard retained data when access changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `incident-list-query`: accept a grouping choice and partition the open part of the selected window.
- `change-feed`: supply scoped counts and team labels on the existing snapshot and feed. Reject incompatible answers.
- `operator-console`: operate the choice, read headings and omissions, and follow changes and recovery.

## Impact

Extend the existing Serverpod query and window, generated clients, Flutter controls, list and tests. The draft contract needs owner approval. Keep the existing read decision, two slots, deadline, ledger, source resolution and ten-second check. No new call, store, dependency or migration. At build time update the console and sharing guides and `changes/0.2.0.md`. Leave VERSION and 0.1.0 alone.

## Decision Making

DECISION_MAKING: important
- **Source:** setting in `openspec/specwright.yaml`. The coordinator runs the independent design review. No D2 plan or build approval yet.

### S1: Group only the open rows that fit

- **Choice:** Add grouping after search and opening times. Keep the first 500 matches across both sections and explain omissions.
- **Rejected:** Filling one group first could displace a more urgent incident. Changing the server rank would change shared queries.
- **Reversal cost:** medium.
- **Important:** yes, visible scope.
- **Chosen by:** user, item 757, "Two: Search and times first, then grouping", "As drawn" and the planning brief.

### S2: Leave later choices out

- **Choice:** No name filters, saved views or badges for them, Alerts changes, incident page, per-person read allocation, issues 154, 191, 194, 197, 200 or 201, or release. No reserved options, empty controls or hooks.
- **Rejected:** Shipping inactive choices would promise work the list cannot do. Fairness belongs in the security step before 1.0.
- **Reversal cost:** low.
- **Important:** yes, visible scope.
- **Chosen by:** user, "Leave them out until they work" and the planning brief.
