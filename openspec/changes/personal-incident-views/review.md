# Review

## Metadata

- **Round:** 1 of 2, followed by one short confirmation on 2027-01-01. The confirmation was not a second round.
- **Prior round:** None. Round 1 returned REVISE on `876e576b` with two blockers. Both are fixed.
- **Reviewer:** Claude Opus 5.6 on medium effort, independently of the planner, in the round and the confirmation.
- **Reviewed:** Proposal, design, specs and tasks at `876e576b`, and the server and console code at `4a41a130`. No drawing existed then. For the confirmation the diff from `876e576b` to `c2a2e7f7`, the drawing's notes and the picture list.

The verdict below is the result after the confirmation at `c2a2e7f7`. The confirmation covers the Required Changes, the owner's answers and the designer's corrections. It did not look for new findings. This file records the independent report `correlia-personal-views-review-1.md`, which is kept outside this repository.

The reviewer ran strict validation, which passed at both commits. In the confirmation the reviewer also checked the hashes of the 54 pictures and the pinned drawing files, and opened six pictures. The reviewer ran no test suite, browser or load.

The owner answered on item 757:

> Button, as drawn
>
> Yes, both
>
> Yes, ask first
>
> The normal list: Built-in views work, saving is missing

The answers cover, in this order, one button beside the title (V1), the three built-in views with at most ten own views, the question before removal, and a new console on an older server.

Later on 2027-01-01 the owner answered on item 757:

> Correlia personal views: build them in one pull request or two? -> Two: Views first, then the numbers with their own plan
>
> one button beside the title, or a row of tabs? -> Button, as drawn
>
> keep the three built-in views, and at most ten of your own? -> Yes, both
>
> ask "Remove this view?" before removing one? -> Yes, ask first
>
> a new console meets an older server that has no saved views. What should it show? -> The normal list: Built-in views work, saving is missing
>
> Correlia personal views: approve the plan and build it? -> Approve plan and build

This covers the plan, the binding pictures and the build. It does not cover the merge, which gets its own question. `proposal.md`, `design.md` and `tasks.md` were written before the last answer and still call the plan and the build open.

## Findings

### Critical (blocking)

None open. Round 1 found two, and both are fixed:

- **B1.** A new console would have shown an error instead of the ordinary list on an older server. That contradicted IQ8 in `openspec/specs/change-feed/spec.md`, which stays in force.
- **B2.** Every view would have disappeared while a list loads and stayed away after a failed read. A person could then neither leave a slow view through another view nor remove it.

### Moderate

None open. Round 1 found about 845 lines the change does not need, and places in tests and guides that the tasks did not name. The Required Changes cover them.

### Suggestions

None open. The confirmation found two labels in diagram T3 of `design.md` that still said "check session". They now say "lock active person" and "read ten", in the reviewer's own words.

Round 1 had four notes, on the timeout phrase, copies of the default choices, the sentence about stored search text, and counting statements in PV12. The plan covers all four.

### Confirmation at `c2a2e7f7`

1. All Required Changes are applied with their intended meaning, apart from the two diagram labels above.
2. The designer's eleven corrections are in the plan. They contradict neither the Required Changes nor each other.
3. The 54 picture pairs are the 44 from round 1 and ten more. All match the recorded hashes. The picture of an older server shows the ordinary list with the built-in views, as the owner chose.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. On a server without saved views, show the ordinary list and the three built-ins. Leave out saved views, saving and removal.
2. Keep the saved views of the last accepted answer through a new choice, a loading list and a failed read.
3. Select the active person row in the locking statement. Drop the second session check, the two-second lock limit and its busy answer.
4. Drop the separate checking state. Keep the draft after an unknown outcome, read the list once and never repeat a write.
5. Store the plain incident address without a version mark or byte comparison. Open it only through the existing link reader.
6. Compare and sort names in Dart under the lock, without a name index or database case rules.
7. Use boxes inside the controls instead of modal dialogs. Let people switch views offline.
8. Test both removal orders in the `db` tier. Drop the disk comparison, the second upgrade rehearsal and the cross product of widths, themes and scales.
9. Name the missed places: `lifecycle_test.dart`, `correlation_publication_test.dart`, `docs/ingest-pipeline.md`, `openspec/architecture.md` and the Tab order in `console_sign_in.mjs`. Move PV14 and PV21 to group 4.
10. Say that a sign-in during a save can be refused, where the focus goes when a live answer removes the focused view, and that the views stay outside Filters at every width.

CHANGES_APPLIED: yes

## Rebuttals

None. The planner disputed no item.
