# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1 on `140fd18e`, APPROVE_WITH_CHANGES with no blockers. It proposed six cuts and corrected the tests, the namespace labels, the limits on disclosure claims and the speed probe.
- **Reviewer:** Opus 5.6, independent review arranged by the coordinator. GPT Astra wrote the design. Another Claude worker drew the screens.
- **Reviewed:** Round 1 covered the proposal, design, delta specs, tasks and drawing at `140fd18e` against main `065f0e7b`, with the affected server and console code and tests. Round 2 covered the changes from `140fd18e` to `e8ae2047` and what they touch, including `measurement.md`, `probe.sql`, the drawing's `notes.md` and the Serverpod 4.1.0 source for schema checks and repair.

The owner answered two questions on 2026-12-26:

- "Should a merged incident show who merged it when the other incident is hidden?" Answer: "No, leave the name out".
- "Is the alert list fast enough if it misses the limit only with around 120,000 alerts firing at once?" Answer: "Yes, add the small index".

These answers do not approve the drawing, the plan or the build.

## Findings

### Critical (blocking)

None in either round.

### Moderate

- Round 1, closed: A split-off incident whose origin is hidden could get a namespace label, or cause one on another row, against UI37. The design, TR23 and task 4.2 now skip `admissionEnd='split'` in both places.
- Round 1, closed: Task 5.1 held real calls against the two-second read limit. The held read is now a database test with a replaced clock.
- Round 1, closed: The query and its index were chosen before any measurement. The record now compares them on mixed history, and the owner accepted the heavy case.
- Round 1, closed: Four existing test files that this change affects were missing from the tasks. Tasks 1.2, 1.3 and 3.2 now name them.

### Suggestions

- Round 1, closed: The snapshot and the incident feed now share one scoped window. The simulator does not check the operator role a second time. TR15, TR25 and TR32 are gone, and TR13 is green.
- Round 1, closed: The closer's name stays in the reply and off the screen.
- Round 1, closed: The design and the drawing notes now list three more conclusions a reader can draw.
- Round 1, not adopted: The event label could be read in Dart. The coordinator kept the approved SQL lookup.
- Round 2, no edit needed: The Assumptions section of `design.md` still says that the performance question "is open and blocks approval". The owner has answered it. D7 applies.
- Round 2, no edit needed: The drawing's `notes.md` still presents the closer's name as a choice. The owner's answer above settles it, and `states/alternative.html` is rejected.
- Round 2, for task 5.1: TR8 is mapped only to the incident snapshot tests. Also pass the removed person's identity to the alert snapshot and the stored lookup.
- Round 2, no edit needed: The measured p95 without teams is noisy. With 120,000 firing alerts, p50 rose by 8 to 14 ms and every p95 stayed below 250 ms.
- Round 2, for part 2f: The probe uses narrow alert rows. Real rows are wider, so a full scan can take longer. Check the whole call as planned.

## Verdict

VERDICT: APPROVE

The query keeps departed placements and past team incidents, so the list, its omitted count and the simulator follow the same rule. The partial index carries the same warning and repair risk as `alerts_silent_tombstone_idx`. This verdict covers the design at `e8ae2047`. The reviewer ran strict validation, but no tests, database or speed probe.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
