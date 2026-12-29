# Move the two live lists into the console frame

## Why

The top bar fits two lists, not the setup and operations pages to come. M4 change 3a moves both lists together before adding query controls. This is a draft. The coordinator arranges independent design review. The owner has not approved the split, the differences from the drawings or a build.

## What Changes

- Show Watch, Set up and Run on the left, or in the phone menu. Keep the two current lists, with their counts, selected page, connection state and reading position. Move the current account and Sign out to the bottom.
- Fit the incident columns to the drawn widths. Let Enter open the existing details and Space toggle them. Keep all member pages and related links. Show no incident action or link to a missing page.
- Use both system themes, accessible navigation and Flutter's English localization tools. Compare every changed screen with the approved drawings before a walk or PR.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `operator-console`: navigation, keyboard opening, row folding, accessibility and English messages for the new frame.

## Impact

Flutter web, its widget and browser checks, the workspace lockfile, console guide and 0.2.0 notes. No endpoint, session, storage, machine-client, server, schema or release change. Keep the existing authorization boundary for signed-out people, former members, people with different roles and anyone using Back or late replies to recover old rows. A navigation label grants no access.

Estimate 14 tasks in four groups, one existing spec, 1,360 code and 1,960 test lines, 410 generated and 530 planning lines. Allow 267 kB and 109k review tokens. Revisit the split if the change grows by half or exceeds 20 tasks, eight groups, 4,000 hand-written lines, 1 MB or 250k tokens.

## Decision Making

DECISION_MAKING: important
- **Source:** setting, `openspec/specwright.yaml`.

### S1: Ship both lists in one frame

- **Choice:** M4 change 3 moves both shipped lists, uses three navigation groups and sets up English only. The proposed first merge stops there plus keyboard opening and responsive rows. Later parts own source names, queries, addresses, pickers and views.
- **Rejected:** Two different shells during migration would give the same person two navigation systems. Combining all nine parts exceeds the review limits.
- **Reversal cost:** medium.
- **Important:** yes, affects the split and what people see.
- **Chosen by:** pending owner decision on the split. The roadmap fixes the combined scope only.

### S2: Respect later pages

- **Choice:** Leave the incident page and actions to change 4, rule work to 5 and 6, sessions management, alert history and administration to M4b. Keep issues 154, 190, 191, 194 and 197 and the release outside this change.
- **Rejected:** Pulling later calls or actions into navigation would extend access and duplicate those changes.
- **Reversal cost:** high.
- **Important:** yes, sets scope.
- **Chosen by:** user, planning brief and roadmap M4 and M4b.
