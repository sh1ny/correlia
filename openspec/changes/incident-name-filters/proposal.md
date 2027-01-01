# Filter incidents by a name

## Why

Storage may have no row in the first 500. Grouping rearranges that window and text search can match the wrong field. M4 change 3E (`openspec/roadmap.md:36-55,96-111`) lets a reader find the exact incidents before the cut, including ended ones.

## What Changes

- Offer Team, Owner, Rule and Source by name. Propose a viewer lookup with literal prefixes and pages of 50. Keep team administration private.
- Intersect exact choices with the applied incident query. Keep both live lists subject to the same rights changes. Share criteria rather than resolved labels.
- Retain the first 500, omission counts, open grouping, drafts, keyboard and phone behavior. Require the owner's drawings and approval before implementation.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `incident-list-query`: exact matches, links and menu pages.
- `call-access`: admit one viewer method under the existing policy.
- `team-access`: restrict candidates and selected labels before any disclosure.
- `change-feed`: prove support and project current selections in each window.
- `operator-console`: operate the four menus, explain results and recover safely.

## Impact

Extend the existing Serverpod query, endpoint, reader and generated clients, Flutter controls, controller, router and tests. No migration, dependency or new service. The new call shares the incident budget. A shared person UUID is a new disclosure requiring approval. Update the guides and `changes/0.2.0.md` during the build only. The coordinator commissions the independent Opus 5.6 review, at most two rounds. No review verdict, plan approval or build permission yet.

## Decision Making

DECISION_MAKING: important

- **Source:** `openspec/specwright.yaml`. Recommendations below remain open until the owner answers on item 757.

### S1: Keep four exact choices in one change

- **Choice:** Recommend all four with My teams, Me and Not acknowledged. Each works on its own. Search cannot restrict its field and grouping cannot reach omitted rows. Team and Source are not text fields. Owner means a person, not a legacy machine string.
- **Rejected:** Drop Rule and Owner, or ship Team and Owner first and repeat the controls and verification for Rule and Source. Recount and split options are in design.md.
- **Reversal cost:** medium once links circulate.
- **Important:** yes, scope and split.
- **Chosen by:** pending owner decision. This is the planner's recommendation.

### S2: Keep established behavior and exclusions

- **Choice:** Keep immediate choices, visible address through sign-in and sign-out, Clear retaining order and grouping, typed time entry, the first 500 with omissions and Enter toggling a row. Exclude F, Alerts changes, incident page, fairness, issues 154, 191, 194, 197, 200 and 201, the two unrelated #207 notes and the release. Add no reserved controls or arguments.
- **Rejected:** Empty controls and speculative infrastructure offer no working action. The security step before 1.0 owns per-person allocation.
- **Reversal cost:** low.
- **Important:** yes, scope.
- **Chosen by:** user, planning brief and item 757 through D2. Those approvals do not cover E.
