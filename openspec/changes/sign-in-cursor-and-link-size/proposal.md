# Proposal

## Why

Both sign-in pages can lose the next keystroke after an error. Enlarging text makes some incident references grow twice. This is an off-roadmap fix within M4, Console v1 and access control.

## What Changes

- Keep typing in the rejected field on `/sign-in` and `/first-admin`, including repeated local mistakes and refused six-digit codes.
- Scale incident links and the source ID in the opening grouping explanation once. The owner will decide the compact link size and whether to accept shorter targets with the design. **No build yet.**

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `operator-console`: make usable focus after rejection explicit and specify how inline references follow their sentence.

## Impact

Only the two Flutter views, one existing browser script and one widget test file. No change to checks, requests, stored data, error wording, dependencies, settings or Flutter. No redesign, pinned-row change or unrelated cleanup.

Estimate: 5 tasks in 2 groups, 0 new capabilities, 1 changed spec. About 30 product lines, 175 test lines (115 browser, 60 widget), 0 generated and 250 planning lines. Allow 25,000 review tokens for the diff, plan, rules and context, plus pictures.

## Decision Making

DECISION_MAKING: important

- **Source:** setting. The coordinator will put both recommendations in design.md to the owner with design approval.

### S1: Repair both forms and every instance of the same scaling fault

- **Choice:** Include locally rejected tokens, addresses and codes, server-refused codes and inline grouping IDs as well as links.
- **Rejected:** Fixing only first-admin email and Related leaves measured failures with the same causes.
- **Reversal cost:** low. Client only.
- **Important:** yes, operators see the difference.
- **Chosen by:** user, planning brief and clarification on 2026-12-25. This sets scope, not approval to build.
