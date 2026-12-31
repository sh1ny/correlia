# Review

## Metadata

- **Round:** 1, 2026-12-31
- **Prior round:** none. The author's `SKIPPED_LIGHT` entry is replaced by this review.
- **Reviewer:** Claude Opus 5.6 on medium effort, independent of the planner (GPT Astra).
- **Reviewed:** Proposal, design and tasks at `d236e48d`, every range the design cites, the test file, the console's menu and sign-in form, the drawer and its animation in Flutter 3.47.9, and the archived design of pull request 184. This was a code reading. No build, browser or test ran.

The owner answered the question "Correlia: fix the browser test that sometimes fails, in its own small pull request now?" on item 782 on 2026-12-31 with "Yes, fix it now (recommended)". That covers the plan and the build. The merge is not approved.

The LIGHT triage holds. No trigger applies, the cited ranges support their claims, and C1 has one destination.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

1. `_evaluate` alone does not refresh the accessible names in the failure report. If the menu stalls, the report lists the names from before the click, including "Open navigation". Calling `rendered('Close navigation')` in each poll, as `_find` does, keeps the list current and leaves the name of the wait unchanged.
2. The comparison names no batch size. Use at least 15 openings per side with the 120 ms delay. The investigation missed 7 of 15 that way.
3. A missed close in the control leaves the menu open. Record it, then close the menu at rest before the next opening.

## Verdict

The end condition cannot hold early. Flutter places the strip's right edge at the animation value times the window width. The value only rises, and Flutter clamps it at 1, so the edge reaches the window width and stays there. The test measures the same page element that receives the click. The page cannot scroll, so no scrollbar narrows it.

"Open navigation" is hidden from the page's elements until the drawer has fully closed. The next opening therefore cannot start during the closing slide or see the old strip. No other click in the file aims at a moving target.

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
