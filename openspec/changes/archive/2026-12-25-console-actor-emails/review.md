# Review

## Metadata

The coordinator ran all three design reviews with Claude Opus 5.6. The reports are in `/mnt/f/Dev/Orca/Workspace/Mastermind/projects/`.

| Round | Reviewed commit | Verdict | Report |
|---|---|---|---|
| 1 | `94204666a6` | REVISE | `correlia-console-actor-emails-review-1.md` |
| 2 | `6b0284b5db` | PASS | `correlia-console-actor-emails-review-2.md` |
| 3 | `550ddb269a` | REVISE | `correlia-console-actor-emails-review-3.md` |

## Findings

Round 1 had one blocker. The separate lookup needed a parser, a map and a query counter. D1 now joins the people in the existing query. The revision took all deletions and notes 1 to 4, including moving AE2 to the database fixture and narrowing AE7 to logs after a successful read.

Round 2 checked only those fixes and their effects. The reviewer confirmed the blocker was fixed and found no others. The reviewer agreed that current views cannot identify everyone who ever acted.

## After round 2

The owner answered item 636 on 2026-12-24 after round 2. S2 to S5 record approval of the drawing and build, both disclosure decisions and the addition of the first-admin cursor fix. In `design.md`, "the last design review" at the time of those answers means round 2.

The proposal uses round 2's corrected viewer warning. AE2 and AE3 share a name covering both exact matches and removal. The owner chose the notice, so the conditional alternative in note 2 no longer applies.

## Round 3

The owner authorized round 3 with "Yes, one short review". The reviewer checked the changes since `6b0284b5db` and found one blocker in task 3.1. Focusing the token before the fields became editable left the browser input read-only. Dropping focus at submission instead let the reviewer type in Chromium, Firefox and WebKit.

For CS2 and CS8, "red" is an exception to the test map's general definition. The reviewer observed the busy-frame assertion fail in the widget test. The browser failure was intermittent.

`Reader.type` checks the active element and whether Flutter has taken over editing. It does not check `readOnly`. The new browser case must add that check and wait without clicking.

## Confirmation after round 3

The owner authorized the check on item 636 with "Yes, check and build". Claude Opus 5.6 reported PASS at `fa4f46396a` in `correlia-console-actor-emails-review-4.md`. This was a word-for-word comparison, not a fourth design review.

The reviewer applied the four replacements from the round 3 report to `550ddb269a` and confirmed an exact match at `fa4f46396a`: task 3.1, the last cell of the CS2 and CS8 row, the first A1 paragraph and the reversal cost of S5. Nothing else in the proposal, design or tasks changed. The specs were unchanged.

## Verdict

The three design reviews and the confirmation together cover the current proposal, specs, design and tasks at `fa4f46396a`. No blocker remains.

VERDICT: APPROVE

CHANGES_APPLIED: n/a
