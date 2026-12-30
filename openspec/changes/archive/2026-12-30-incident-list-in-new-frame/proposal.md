# Move the two live lists into the console frame

## Why

The top bar fits two lists, not the setup and operations pages to come. The owner chose six changes on 2026-12-29. Part A moves both lists before adding query controls. On 2026-12-29 the owner approved the corrected plan and the build of part A once the three B1 passages pass a word-for-word check. This does not approve a merge. Parts B to F each need their own plan and approval.

## What Changes

- Show Watch on the left or in the phone menu. Open Incidents at `/`. Keep both lists live with their counts, selected page, connection state and reading position. Move the account and Sign out to the bottom.
- Follow version B with Keep. Retain every incident fact on laptops and phones, including firing counts after manual close. Keep Enter and Space toggling full details. Move the Alerts filter above its status line.
- Use both system themes, accessible navigation and Flutter's English localization tools. Compare every changed screen with the approved drawings before a walk or PR.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `operator-console`: navigation, row layout, accessibility and English messages for the new frame.

## Impact

Flutter web, its widget and browser checks, the workspace lockfile, console guide and 0.2.0 notes. No endpoint, session, storage, machine-client, server, schema or release change. Keep the existing authorization boundary for signed-out people, former members, people with different roles and anyone using Back or late replies to recover old rows. A navigation label grants no access.

Estimate 14 tasks in four groups, one existing spec, 1,120 code and 1,480 test lines, 410 generated and 590 planning lines. Allow 263 kB and 108k review tokens. Revisit the split if the change grows by half or exceeds 20 tasks, eight groups, 4,000 hand-written lines, 1 MB or 250k tokens.

## Decision Making

DECISION_MAKING: important
- **Source:** setting, `openspec/specwright.yaml`.

### S1: Ship both lists in one frame

- **Choice:** Ship both lists under Watch and set up English only. Later parts pair each visible control with its server support. The roadmap names all six.
- **Rejected:** Two shells would give the same person two navigation systems. Four of the nine original changes shipped only an API.
- **Reversal cost:** medium.
- **Important:** yes, affects the split and what people see.
- **Chosen by:** user, 2026-12-29, "Six, with the cuts".

### S2: Respect later pages

- **Choice:** Leave the incident page and actions to change 4, rule work to 5 and 6, sessions management, alert history and administration to M4b. Keep issues 154, 190, 191, 194 and 197 and the release outside this change.
- **Rejected:** Pulling later calls or actions into navigation would extend access and duplicate those changes.
- **Reversal cost:** high.
- **Important:** yes, sets scope.
- **Chosen by:** user, planning brief and roadmap M4 and M4b.
