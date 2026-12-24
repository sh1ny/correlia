# Review

## Metadata

- **Round:** 1 of 2
- **Prior round:** none
- **Reviewer:** Claude Opus 5.6, separate worker dispatched by the coordinator
- **Reviewed:** plan at `94204666a6`, both spec deltas, incident reader, console, tests and drawing. The reviewer checked all 21 hashes and probed the joins on synthetic PostgreSQL data. Report: `/mnt/f/Dev/Orca/Workspace/Mastermind/projects/correlia-console-actor-emails-review-1.md`.

## Findings

### Critical (blocking)

1. The existing incident query can resolve all three actors with left joins. The separate lookup requires reference parsing, a map and a query-count hook without improving the result.

### Moderate

None.

### Suggestions

Reduce the tests, move repeated reads to the database fixture, check logs after success, match the narrow alignment and retain one bare UUID case. Clarify what each disclosure choice means.

## Verdict

VERDICT: REVISE

## Required Changes

CHANGES_APPLIED: n/a

## Rebuttals

- Fixed blocker 1 in D1, AE4 and tasks 2.1 and 2.4. The splitter join applies only to open children. No second query or counter.
- Accepted all deletions and notes 1 to 4. AE2 shares the database case with AE3. AE7 checks only the successful read's logs. AE11 accepts the one-off movement. Task 3.1 records the alignment.
- Added the retention warning and both conditional alternatives. Kept the existing viewer warning. The proposed "everyone who acknowledged" overstates disclosure: `incident_console_reader.dart:65-98,183-215` returns current views, not historical actors. Unacknowledging clears the owner (`incident_writer.dart:473`).

The coordinator runs round 2 on these fixes only. No approval yet. The owner decides the two questions and approves the drawing and design separately from the build.
