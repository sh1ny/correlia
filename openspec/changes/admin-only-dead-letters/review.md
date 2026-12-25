# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1, REVISE. Two blockers concerned the plan and one concerned Q2 in the first pull request. The reviewer closed all three in round 2.
- **Reviewer:** Opus 5.6, independent review arranged by the coordinator. This record transcribes the two reports.
- **Reviewed:** The six-part plan and the proposal, design, delta specs and tasks for `admin-only-dead-letters` at `d7a6bc7c`, then the revisions through `0d151ed9`. The reviewer checked UI26 against `correlia_flutter/lib/src/alert_feed_controller.dart:278`.

## Findings

### Critical (blocking)

- Round 1, closed: Hidden groups and old incidents without a team could expose alerts. The plan now counts only crossed incidents with a team before falling back to the label.
- Round 1, closed: A lost connection emptied both lists after a minute. Rows now stay on screen marked as possibly out of date.
- Round 1, closed: Q2 refused an admin who stayed an admin. It now says "becomes an operator or viewer".
- Round 2, plan only: The timed alert reload in 2d would reset the held-back count before the UI26 notice could appear. The first pull request has no blocking finding.

### Moderate

None reported.

### Suggestions

Restore the 24 unchanged test mappings. Handle escaped NULs in the simulator, include stream methods in the registry comparison and clarify when team attribution starts.

## Verdict

VERDICT: REVISE

REVISE, with one blocker, in 2d. The first pull request passes.

## Required Changes

The reviewer supplied this replacement for the plan's live-list rule:

> Alerts therefore replaces its snapshot every 30 seconds even for a complete, quiet list. This timed reload ends a held-back count only if it adds, removes or changes a row. Otherwise the count continues, so the held-back notice still appears after 30 seconds. Every other reload ends the count as today. 2d changes UI26 to say this and tests a quiet, held-back list across two timed reloads.

CHANGES_APPLIED: no

## Rebuttals

None. The reviewer will compare the revised text with the report. Only the reviewer sets the final verdict and changes the flag.
