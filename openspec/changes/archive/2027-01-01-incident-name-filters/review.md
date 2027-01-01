# Review

## Metadata

- **Round:** 1 of 2, followed by one short confirmation on 2027-01-01. The confirmation was not a second round.
- **Prior round:** None.
- **Reviewer:** Claude Opus 5.6 on medium effort, independently of the planner, in the round and the confirmation.
- **Reviewed:** Proposal, design, specs and tasks at `f6a2a9a8`, and the server and console code they change. No drawing existed then. For the confirmation the diff from `f6a2a9a8` to `98d91621` and the drawing's notes.

The verdict covers the plan at `f6a2a9a8`. The confirmation covers the Required Changes, the owner's answers and the designer's corrections at `98d91621`. This file records the independent report `correlia-name-filters-review-1.md`, which is kept outside this repository.

The reviewer ran strict validation, which passed at both commits. In round 1 the reviewer timed simplified queries in a private PostgreSQL 16.13 and removed it afterwards. In the confirmation the reviewer checked the picture lists and hashes. The reviewer ran no test suite, browser or load.

On 2027-01-01 the owner answered on item 757:

> Pictures -> As drawn
>
> Finding a name -> Follow typing
>
> A "No team" choice -> Add it
>
> The chosen person's internal ID in links -> Yes

"As drawn" covers layout E1 without a note about links. "Follow typing" means there is no Find button.

Later on 2027-01-01 the owner answered on item 757:

> Are the pictures right? -> As drawn
>
> Should the names follow your typing, or wait for a Find button? -> Follow typing
>
> Add a "No team" choice? -> Add it
>
> May a link contain the internal ID of the chosen owner? -> Yes
>
> Approve the plan, with the "No team" pictures, and build it? -> Approve plan and build
>
> Which message when no name matches? -> Nothing starts with "zz"

This covers the plan, all binding pictures, the message in all four menus and the build. It does not cover the merge. `proposal.md`, `design.md` and `tasks.md` were written before these answers and still call the plan and the build open. The pictures show the old message `No team starts with "zz".` The owner approved that difference.

After group 3 the projected size passed the plan. On 2027-01-01 the owner answered on item 757:

> Correlia name filters: may the build go up to 4,500 lines instead of 4,000? -> Yes, up to 4,500

After group 4 and the picture comparison the owner answered two more questions on item 757 on 2027-01-01:

> may the three small differences from the drawing stay? -> Accept all three

> how far may the build grow? It is at 4,510 lines and expects about 4,750. -> Up to 5,000

`evidence/visual-review.md` describes the three differences. The build now stops before 5,000 hand-written lines. `design.md` and `tasks.md` still name 4,000.

After the load test the owner answered one more question on item 757 on 2027-01-01:

> Correlia name filters: under very heavy load a name menu often says "busy" and you press Try again. Is that fine for now? -> Yes, and improve it before 1.0

The busy answer with Try again stays as built. The improvement belongs to the fair share per person in `openspec/roadmap.md`. `evidence/measurements.md` has the numbers.

The code review then found two older console texts that differ from the pictures. The owner answered on item 757 on 2027-01-01:

> Correlia: may these two older texts stay as they are in the console today? -> Keep both

They are the hint "Search incidents" in a narrow search field and the sentence for an incident with one alert. `evidence/visual-review.md` describes them.

## Findings

### Critical (blocking)

None.

### Moderate

None open. Round 1 found that a source filter without text would miss the two-second limit. It also found more paging, queueing, checks and load runs than the change needs, and tests that the tasks did not name. The Required Changes cover them.

### Suggestions

None open. Round 1 had three notes: try a menu on a real phone during the walk, shorten the owner's summary, and say that a removed source can appear by its ID. The planner applied all three.

### Confirmation at `98d91621`

1. All Required Changes are applied with their intended meaning. Two points differ from the report because of the owner's answers: the Find button and the link warning are gone.
2. Typing keeps the intent of Required Change 3. One request runs per menu visit, and each edit replaces the one remembered text.
3. Typing, "No team", low windows and the schedule of the 45 menu requests contradict neither the Required Changes nor each other.
4. The 67 original and 11 additional picture pairs match the recorded lists. The pinned hashes match.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Send a source filter without text through the existing text statement with an empty text. Inspect its plan for a source with no, few and most alerts.
2. Drop Next and Previous. Return the first 50 names and whether more exist, with an exact key or ID first.
3. Drop the client queue. Run one request at a time per menu visit, and ignore answers of older visits.
4. Count each chosen name in SG15. Give the text field its own key handling, and prove the cursor movement in the browser test.
5. Time each filter alone first, and stop if a request fails or takes over two seconds. Run the live comparison only for the admin's slowest filter. Report it separately if fewer than half the menu requests return names.
6. Name the missed tests: `_protected` in `call_access_e2e_test.dart`, the reader calls in `incident_console_feed_test.dart`, and IQ13 and SG15 in `incident_console_test.dart`.

The report also asked for about 700 fewer lines, the new menus in the three places of `incident_controls.dart` that list all menus, and 67 picture pairs.

CHANGES_APPLIED: yes

## Rebuttals

None. The planner applied every item.
