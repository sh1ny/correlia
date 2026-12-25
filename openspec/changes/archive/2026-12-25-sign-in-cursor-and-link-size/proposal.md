# Proposal

## Why

Both sign-in pages can lose the next keystroke after an error. Enlarging text makes some incident references grow twice. This is an off-roadmap fix within M4, Console v1 and access control.

## What Changes

- Keep typing in the rejected field on `/sign-in` and `/first-admin`, including repeated local mistakes and refused six-digit codes.
- Scale incident links and the source ID in the opening grouping explanation once. Keep the full ID tooltip enlarged. Compact links follow the rule that UI12 sets for Status and Related.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `operator-console`: make usable focus after rejection explicit and specify how inline references follow their sentence.

## Impact

Two Flutter views, one existing browser script, two widget test files and a sentence in `docs/sign-in.md`. No change to checks, requests, stored data, error wording, dependencies, settings or Flutter. No redesign, pinned-row change or unrelated cleanup.

Estimate: 5 tasks in 2 groups, 0 new capabilities, 1 changed spec. About 25 product lines, 145 test lines (65 browser, 10 focus widget, 70 sizing and tooltip widget), 0 generated and 260 planning lines. Allow 24,000 review tokens for the diff, plan, rules and context, plus pictures.

## Decision Making

DECISION_MAKING: important

- **Source:** setting. The owner answered both questions on 2026-12-25 on item 657. The approval covered the change from 15 to 14 pixels in the narrow To and Moved to lines.
  - "Approve the plan and build it?" -> "Approve and build"
  - "Is it fine that the links get smaller tap areas with enlarged text?" -> "Yes, no padding"

### S1: Repair both forms and every instance of the same scaling fault

- **Choice:** Include locally rejected tokens, addresses and codes, server-refused codes and inline grouping IDs as well as links.
- **Rejected:** Fixing only first-admin email and Related leaves measured failures with the same causes.
- **Reversal cost:** low. Client only.
- **Important:** yes, operators see the difference.
- **Chosen by:** user, planning brief and clarification on 2026-12-25.
