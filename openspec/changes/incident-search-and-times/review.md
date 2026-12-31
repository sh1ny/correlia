# Review

## Metadata

- **Round:** 2 of 2, followed by one short check on 2026-12-31. The short check was not a third round.
- **Prior round:** Round 1 was REVISE on `b5f410a3` with one blocker. Round 2 was REVISE on `95461653` with one text blocker. Both are fixed.
- **Reviewer:** Claude Opus 5.6 on medium effort, independently of the planner, in both rounds and the short check.
- **Reviewed:** Proposal, design, specs and tasks at `b5f410a3` and `95461653`, then the diff from `faa5587e59` to `901251dc51`. For the short check also `correlia_flutter/lib/src/incident_feed_controller.dart` and the requirement "Spread live reads" (SR1 to SR5) in `openspec/specs/operator-console/spec.md`.

The verdict covers the plan at `901251dc51`. This file records the independent reports `correlia-search-and-times-review-1.md` and `correlia-search-and-times-review-2.md`, which are kept outside this repository, and the short check.

The rebase onto main at `de9c35b4` changed the commit ids. `b5f410a3` is now `298114b5` and `95461653` is now `9195cf1c`. The coordinator compared the five older planning commits with range-diff and found them unchanged.

On 2026-12-31 the owner answered on item 757:

> Correlia: approve the plan for search and opening times, and its build? -> Approve plan and build

This covers the plan and the build of this part. It does not cover the merge.

## Findings

### Critical (blocking)

None open.

- B1, raised in round 1, closed. The load measurement left out the reads that each open list makes after a wake-up. The planner added wake-ups, busy retries and the longest gap per console to the protocol.
- B2, raised in round 2, closed. The pass rule for five searches already failed with ordinary lists alone. In the reviewer's small run with 700 incidents, 25 ordinary lists and no search, the worst gaps were 39.1 and 40.0 seconds. The planner added a control with 30 ordinary lists and a rule that compares the search case with it, using the reviewer's replacement text.

### Moderate

None open.

### Suggestions

None open. Round 1 had six notes and round 2 had four. The planner declined one: `COLLATE "C.utf8"` in the product, because an installed database may lack that collation. The reviewer agreed in round 2. Only the load database uses it.

### Short check at `901251dc51`

1. The statements about the incident wake and the busy wait agree with the merged controller and with SR1 to SR5. A fixed 500 ms incident wait remains only in the results marked as older than PR #204.
2. Applying text or times cancels a running wait and requests a read at once through the existing filter path. The read waits behind a running call and needs a connected, checked console. Typing a draft touches no wait. The design, SG12, SG18 and the tasks agree.
3. The operator-console delta still applies to the changed main spec, and strict validation passes.
4. The changed line references point at the right code.
5. Task 5.2 describes the new schedule, compares only fresh runs and leaves the pass rule unchanged.
6. The owner's answer is quoted correctly, and the plan claims no merge approval.
7. The four replacement passages from round 2 are in the plan. The later update extended the one in task 5.2 with the new schedule and kept its meaning.

The planner's load test passed before the owner's answer, on the schedule before PR #204. Task 5.2 repeats it on the built calls. The reviewer did not run that test, any test suite or a browser.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None open.
