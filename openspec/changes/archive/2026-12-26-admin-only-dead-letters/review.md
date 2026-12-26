# Review

## Metadata

- **Round:** 2 of 2, followed by a text check of the reviewer's own replacement text and notes
- **Prior round:** Round 1, REVISE. Two blockers concerned the plan and one concerned Q2 in the first pull request. The reviewer closed all three in round 2.
- **Reviewer:** Opus 5.6, independent review arranged by the coordinator. This record transcribes the two reports. The reviewer wrote the final verdict after the text check.
- **Reviewed:** The six-part plan and the proposal, design, delta specs and tasks for `admin-only-dead-letters` at `d7a6bc7c`, then the revisions through `0d151ed9`. The text check covered the plan's corrections and this change at `5db00a74`. The reviewer checked UI26 against `correlia_flutter/lib/src/alert_feed_controller.dart:278`.

## Findings

### Critical (blocking)

- Round 1, closed: Hidden groups and old incidents without a team could expose alerts. The plan now counts only crossed incidents with a team before falling back to the label.
- Round 1, closed: A lost connection emptied both lists after a minute. Rows now stay on screen marked as possibly out of date.
- Round 1, closed: Q2 refused an admin who stayed an admin. It now says "becomes an operator or viewer".
- Round 2, plan only, closed: The timed alert reload in 2d would have reset the held-back count before the UI26 notice could appear. The plan now contains the reviewer's replacement text. The first pull request had no blocking finding in round 2.

### Moderate

None reported.

### Suggestions

All applied and checked: Restore the 24 unchanged test mappings. Handle escaped NULs in the simulator, include stream methods in the registry comparison and clarify when team attribution starts.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

Round 2 ended with REVISE because of one blocker in the plan, in 2d. That blocker is closed. The first pull request passes the design review. This verdict covers the design only. The owner decides separately on the plan and the build.

## Required Changes

1. Use this replacement from the reviewer for the plan's live-list rule. Applied word for word:

   > Alerts therefore replaces its snapshot every 30 seconds even for a complete, quiet list. This timed reload ends a held-back count only if it adds, removes or changes a row. Otherwise the count continues, so the held-back notice still appears after 30 seconds. Every other reload ends the count as today. 2d changes UI26 to say this and tests a quiet, held-back list across two timed reloads.

2. Give each of the 36 scenarios a row in this change's test map. Applied: 12 rows are red and 24 are green.

CHANGES_APPLIED: yes

## Rebuttals

None. The reviewer compared the revised text with the report, then set the final verdict and the flag.
