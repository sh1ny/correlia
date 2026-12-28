# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1 on `bf62a43d`, REVISE with one blocker. It also proposed cuts and five notes.
- **Reviewer:** Opus 5.6, independent reviews arranged by the coordinator, one worker per round. GPT Astra wrote the design.
- **Reviewed:** Round 1 covered the proposal, design, delta specs, tasks and `changes/0.2.0.md` at `bf62a43d` against main `23e55ef6`, with the affected server code. Round 2 covered the changes from `bf62a43d` to `0f756a53` and what they touch: the raw processing transaction, plan validation, the alert state service, `correlia_lock_alerts`, configuration publication, the startup error path, the access rule, the tests named in the coverage notes, the bundle lifecycle test and the operator guide.

The owner approved the six-part teams plan on 2026-12-25: "Yes, approve the plan". This review does not claim approval of this part's plan or its build.

## Findings

### Critical (blocking)

None open.

- Round 1, closed: D4 treated a locked winner without a selected event as a changed plan. A batch over the fanout bound would then have been retried forever instead of failing once with `batch_bound`. D4 step 2 now leaves the key null and does not throw. Diagram T3 and task 2.2 agree. In the code, plan validation and the bound check run after the fold and before `writer.prepare` and `service.write`. A changed plan aborts the whole transaction. `batch_bound` rolls back to a savepoint made before the alert rows are locked or inserted, then records the failure. Neither path keeps an inserted alert.

### Moderate

None open.

- Round 1, closed: `changes/0.2.0.md` said that old incidents could become restricted later. It now says that they stay readable to everyone signed in.
- Round 1, closed: Task 1.2 missed two expectations of schema step 28 in `tool/evaluation/test/lifecycle_test.dart`. It now names them.
- Round 1, closed: AS13 could pass without the change. Task 2.1 now stores a key through a winner first.

### Suggestions

- Round 1, closed: AS10, AS20 and AS22 are gone, and AS4 and AS21 are smaller. The tests named in `tasks.md` exist and cover the removed cases.
- Round 1, closed: The gaming check precedes every test that starts a database. The release notes and task 3.2 give the recovery steps for an unknown team. One query replaces the manual diagnosis.
- Round 1, closed: The registry lookup on an exact restart stays. Skipping it would need another branch or change which error is reported first.
- Round 2, for task 1.3: In `changes/0.2.0.md`, put the backup before the start of the first upgraded process. The line about not going back "once an incident has a team" suggests that going back is otherwise safe. The step 29 line requires the backup in every case, so merge the two.
- Round 2, for task 4.3: The query gives the teams that decide, but not whether the person belongs to them. Return that person's role and team memberships too, or tell the reader how to check them. Include the alert's status, because Alerts lists only firing alerts.
- Round 2, for task 2.2: `pipeline_routing_test.dart` does not count alerts after `batch_bound`. `incident_capacity_test.dart` does. Keep both in the run.

## Verdict

VERDICT: APPROVE

This verdict covers the design at `0f756a53`. The reviewer ran strict validation, but no tests, build, database or speed measurement.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
