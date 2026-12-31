# Review

## Metadata

- **Round:** 2 of 2, 2026-12-30. Round 2 ends with the reviewer's confirmation of the Required Changes.
- **Prior round:** REVISE on `79478893`, with two blockers. The planner applied the corrections in `a97daf9a`.
- **Reviewer:** Claude Opus 5.6 on medium effort, independently of the planner, both rounds.
- **Reviewed:** The incident list controls plan at `79478893` and the corrections at `a97daf9a`. The reviewer used Flutter 3.47.9's route provider with a model of browser history and tried the menu with web key bindings. Neither review ran the browser journey, database or test suites.

This records the coordinator's independent reports `correlia-list-controls-review-1.md` and `correlia-list-controls-review-2.md`.

The planner applied the five Required Changes in `434675c4`. The reviewer then compared `a97daf9a` with `434675c4`, looked only at those five changes and at this file, and confirmed all of them at the end of `correlia-list-controls-review-2.md`. No third round ran.

On 2026-12-30 the owner answered the question "Correlia: approve the plan for filters, sorting and links, and start the build?" on item 757 with a condition: the build goes ahead if the code review does not spiral. The coordinator answered on the item that Astra stayed within three rounds on parts A and B under the same rules, so the condition is met. This approves the plan and the build of this change. It does not cover the merge, a release or parts D to F. The design and the tasks were written before this answer and still say that the approval is open.

With the approval the owner accepted four differences from the drawing:

1. The header says Connecting after changed rights, and briefly Connecting or Catching up after leaving a bad link.
2. The notice for new, moved and leaving rows reads "1 new incident, highest critical. 1 other would move. 1 would leave the list."
3. The line above the list names missing ended incidents without a filter too.
4. At 200% text, windows from 1360 px show the controls directly.

## Findings

### Critical (blocking)

- B1, closed in round 2. Changing the received address could trap Back. The router keeps the URI and returns no route information for undecodable bytes. The reviewer found no extra history step for any of the six addresses tried.
- B2, closed in round 2. The header now follows Alerts on invalid links. A choice no longer resets the connection label to Connecting. IQ15 distinguishes loading, recovery, read errors and a new pair of lists.

### Moderate

None open. Round 2 found no new blocker.

### Suggestions

Round 1 also covered the return link, sign-in and sign-out, held departures, the shared menu keyboard work, repeated tests and the build sequence. Round 2 confirmed that section moves remain moves, that the two frozen assertions belong to the incident suite and that reordering query keys alone does not push a history entry. The owner kept the order menu in C (D11).

Round 2 accepted 4,210 hand-written lines as a middle estimate with little margin. Count after group 4 and report above 2,450 before group 5. The slow-answer limitation in note 6 is recorded in the design risks.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In IQ6 allow a Flutter decoding diagnostic on Back to `st=%FF`. In 4.1 expect no route report or exception from the provider. In 6.1 distinguish the observer diagnostic from navigation failure.
2. In the design and IQ15 allow Connecting or Catching up on the first valid read after a bad link. List that transition for owner acceptance.
3. Drop the hidden return link on sign-out, expiry or a change of person, not a rights change. Keep the visible address.
4. Put the menu shortcuts inside `menuChildren` so the panel does not consume Tab first.
5. In 5.2 exercise IQ5 as well as IQ14 and IQ15 through the controls.

CHANGES_APPLIED: yes

## Rebuttals

None. The planner applied items 1 to 5 in the accompanying specs, design and tasks. The verdict covers `a97daf9a`, before those edits. The reviewer confirmed them at `434675c4`. No additional review ran.
