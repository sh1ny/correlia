# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1 on `537c8036`, REVISE with two blockers, both in the console. It also proposed cuts, merged tests and four notes.
- **Reviewer:** Opus 5.6, independent reviews arranged by the coordinator, one worker per round. GPT Astra wrote the design.
- **Reviewed:** Round 1 covered the proposal, design, delta specs, tasks, `measurement.md` and `probe.sql` at `537c8036` against main `69e2d6d9`, with the affected server and console code. Round 2 covered the changes from `537c8036` to `cb95b0ce` and what they touch: both list controllers, the console session and shell, the team access rules, the alert feed reader, the generated client, the affected tests, OpenSpec 1.16.0's scenario check, and main up to `6245d84e`.

The owner answered three questions on 2026-12-27:

- "Remove the warning on Alerts that recent changes may be missing?" Answer: "Yes, remove it"
- "Hide from viewers, in the alert API too, that a note was added?" Answer: "Yes, hide it"
- "How often should a list with more than 500 alerts reload?" Answer: "Every 10 seconds, as now"

These answers do not approve the plan or the build.

## Findings

### Critical (blocking)

None open.

- Round 1, closed: The timed reload compared `lastObservedAt`, so the held-back warning never appeared while sources repeated alerts. The owner chose to remove the warning. D6, UI26 and tasks 4.1 and 4.2 remove it and keep Delayed for stalled reads.
- Round 1, closed: One lost `me.get` after a rights change left a page that recovered only after a reload. D4, diagrams T2 and T3, LV10, LV12 and tasks 3.1 and 3.2 now mount the new lists at once and refresh the person beside them.

### Moderate

None open.

- Round 1, closed: Viewers received the time and version of every note through `note_added` entries. D7 and LV6 now require the existing operator rule, also for paging and the held check.
- Round 1, closed: `measurement.md` said that a hidden backlog is read once. It now says that each poll reads the held range again until the blocker ends. Task 4.3 carries that case and the Incidents backlog into 2f.
- Round 1, closed: LV9 promised the same stamp from two processes but named only a database test. TR5 in `team_access_e2e_test.dart` now compares two servers.

### Suggestions

- Round 1, closed: The lifecycle listener, the clock-based deadline, the extra check on `not_found` and the missing-stamp branch are gone. Round 2 checked in the code that a lost row still disappears within a minute when reads work. After one failed read it takes about 40 seconds for a silent loss and 20 for a changed role, plus the time of the calls.
- Round 1, closed: TR5, TR6 and UI26 are extended instead of repeating their set-up.
- Round 1, closed: The change notes cover `console_read_failed` on an old cursor and role resets without teams.
- Round 2, for the archive commit: OpenSpec refuses to rename a scenario inside a modified requirement, so the delta keeps the old UI26 name. After the archive, change that heading in `openspec/specs/operator-console/spec.md` to `#### Scenario: UI26 only stalled reads show Delayed`. Do not edit the delta spec for it.
- Round 2, for task 1.1: ADR 0058 should also record D6 and D7.
- Round 2, for task 2.4: The guide's definition of `heldBack` must say that it covers only activity this person may read.
- Round 2, for the builder: Main changed only documentation since `69e2d6d9`. `docs/console-feed.md` and `docs/sign-in.md` now describe access in 0.1.0. Keep those statements for 0.1.0 and describe the new behaviour separately.

## Verdict

VERDICT: APPROVE

This verdict covers the design at `cb95b0ce`. The reviewer ran strict validation, but no tests, build, database or speed probe. The new note condition is unmeasured. It affects only `note_added` entries, and 2f measures it.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
