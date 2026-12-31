# Review

## Metadata

- **Round:** 1 of 2, 2026-12-31, then one short check of the applied text. No second round ran.
- **Prior round:** none
- **Reviewer:** Claude Opus 5.6 on medium effort, independently of the planner, for the round and the check.
- **Reviewed:** Round 1 read the whole plan at `675d0d74`, both feed controllers with their tests and fakes, the main specs, and the source and raw results of the first comparison. The short check read only the difference between `675d0d74` and `3d4185c9`. The reviewer ran no test suite and no load measurement.

This records the independent report `correlia-spread-reads-review-1.md`.

Round 1 found no blockers and recommended five text changes. The short check covered four points and nothing else:

1. The reviewer's text for the retry, the Alerts stream loss, the measurement and the widget tests is in the plan.
2. No part of the plan gives Alerts a wait. `Live alert list` is unchanged, and Alerts gets only the fix for a lost stream.
3. The spec, the test map and the tasks agree, and each of SR1 to SR5 has a row.
4. Both owner answers are quoted correctly, and the plan claims no merge approval.

All four hold at `3d4185c9`. The reviewer did not review the paired trials under D2, which were run after round 1.

The owner answered two questions on item 782 on 2026-12-31:

- "Correlia: how long may a console wait, at most, before it reads after a change? -> Up to one second (recommended)"
- "Correlia: approve the plan for the console reads and build it, with only Incidents waiting? -> Build it, only Incidents waits (recommended)"

These answers approve the plan and its build. They do not cover the merge or a release.

## Findings

### Critical (blocking)

None.

### Moderate

None open. Round 1 listed its five notes as non-blocking. They are the Required Changes below.

### Suggestions

None open.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Retry a busy read after a fresh draw alone, without the fixed 500 ms. Say in the design that the first comparison used 500 ms plus a draw and that task 2.2 measures the new version.
2. Ask the owner whether Alerts waits at all, and record the answer as D2. The owner chose that only Incidents waits.
3. In Alerts, clear `_pullAgain` in `_lostStream`, so that an old reply cannot start a read while offline.
4. Make task 2.2 repeatable. Name the fixture and the change statement, drive the real controllers if possible, run main and the build in the same session, and keep the driver's scheduling code in the evidence.
5. In task 1.4, pick the wait by its registration and let no result depend on the drawn value.

CHANGES_APPLIED: yes

## Rebuttals

None. The planner applied all five changes by `3d4185c9`, and the reviewer confirmed them there.
