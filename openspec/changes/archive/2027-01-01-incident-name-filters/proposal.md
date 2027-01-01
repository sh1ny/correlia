# Filter incidents by a name

## Why

Storage may have no row in the first 500. Grouping rearranges that window and text search can match the wrong field. M4 change 3E (`openspec/roadmap.md:36-55,96-111`) lets a reader find the exact incidents before the cut, including ended ones.

## What Changes

- Offer Team, Owner, Rule and Source by name. Show the first 50 readable choices as the reader types. Match team keys and source IDs too. Keep team administration private.
- Intersect exact choices with the applied incident query. Keep both live lists subject to the same rights changes. Share criteria rather than resolved labels.
- Retain the first 500, omission counts, open grouping, drafts, keyboard and phone behavior. Use the approved E1 layout and P2 interaction. Include the No team drawing addendum. Wait for plan and build approval.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `incident-list-query`: exact matches, links and menu results.
- `call-access`: admit one viewer method under the existing policy.
- `team-access`: restrict candidates and selected labels before any disclosure.
- `change-feed`: prove support and project current selections in each window.
- `operator-console`: operate the four menus, explain results and recover safely.

## Impact

Extend the existing Serverpod query, endpoint, reader and generated clients, Flutter controls, controller, router and tests. No migration, dependency or new service. The new call shares the incident budget. The owner accepted the person UUID and its creation time in links. Update the guides and `changes/0.2.0.md` during the build only. The coordinator owns the independent review record. Round one returned APPROVE_WITH_CHANGES without blockers. The owner has not approved the plan or build.

## Decision Making

DECISION_MAKING: important

- **Source:** `openspec/specwright.yaml`. Item 757 settles the drawing, typing, No team and sharing a person ID. The plan and build need separate approval.

### S1: Keep four exact choices in one change

- **Choice:** Keep one change with all four, including My teams, No team, Acknowledged by me and Not acknowledged. Each works on its own. Search cannot restrict its field and grouping cannot reach omitted rows. Team and Source are not text fields. Owner means a person, not a legacy machine string.
- **Rejected:** Drop Rule and Owner, or ship Team and Owner first and repeat the controls and verification for Rule and Source. Recount at each group and report the group 3 projection.
- **Reversal cost:** medium once links circulate.
- **Important:** yes, scope and split.
- **Chosen by:** user for the four menus and No team (item 757, "As drawn" and "Add it"). The coordinator directs one pull request, subject to plan approval.

### S2: Keep established behavior and exclusions

- **Choice:** Keep immediate choices, visible address through sign-in and sign-out, Clear retaining order and grouping, typed time entry, the first 500 with omissions and Enter toggling a row. Exclude F, Alerts changes, incident page, fairness, issues 154, 191, 194, 197, 200 and 201, the two unrelated #207 notes and the release. Add no reserved controls or arguments.
- **Rejected:** Empty controls and speculative infrastructure offer no working action. The security step before 1.0 owns per-person allocation.
- **Reversal cost:** low.
- **Important:** yes, scope.
- **Chosen by:** user, planning brief and item 757 through D2. Those approvals do not cover E.
