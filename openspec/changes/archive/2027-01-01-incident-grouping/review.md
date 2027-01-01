# Review

## Metadata

- **Round:** 1 of 2, followed by one short confirmation on 2026-12-31. The confirmation was not a second round.
- **Prior round:** None.
- **Reviewer:** Claude Opus 5.6 on medium effort, independently of the planner, in the round and the confirmation.
- **Reviewed:** Proposal, design, specs and tasks at `7cedb78b`, the approved drawing's notes and code, and the server and console code they change. For the confirmation the diff from `7cedb78b` to `d482052d` and the notes of the designer's seven additional states.

The verdict covers the plan at `7cedb78b`. The confirmation covers the Required Changes and the designer's corrections at `d482052d`. This file records the independent report `correlia-incident-grouping-review-1.md`, which is kept outside this repository.

The reviewer ran strict validation, which passed, and checked the picture lists and hashes. The reviewer ran no test suite, database, browser or load.

On 2026-12-31 the owner answered on item 757:

> Are the five new pictures right? -> As drawn
>
> What should a grouped list do on a server that is too old for it? -> Show an error
>
> Approve the grouping plan and start the build? -> Approve plan and build

This covers the plan, the link words `group=none|team|rule|owner`, the additional pictures (states 1, 2 and 4 on the phone, 5 and 7) and the build. It does not cover the merge. `design.md` was written before these answers and still calls them open.

On 2027-01-01 the owner answered about the four differences that `evidence/visual-review.md` lists:

> May the four small differences from the drawing stay in grouping? -> Accept all four

This covers those four only.

## Findings

### Critical (blocking)

None.

### Moderate

None open. Round 1 found more checks, pictures and load runs than the change needs, a load rule that could be read in two ways, and breakages that the tasks did not name. The Required Changes cover them.

### Suggestions

None open. Round 1 had three notes: a key for each heading, a look at hundreds of headings in the browser, and the search field at 680 px. The planner added all three to the tasks.

### Confirmation at `d482052d`

1. All Required Changes are applied with their intended meaning.
2. The viewer load runs depend on snapshot times only, where the report said "one of the viewer's calls". The reviewer accepts this, because both calls use the same view code.
3. The designer's corrections contradict neither the Required Changes nor each other. This covers Clear in SG12-G, the swap at place 500 in SG16-L, and the match reason and "1 incident would move." in SG17.
4. The 212 original and 47 additional picture pairs match the recorded lists. The pinned hashes match.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In the console, check only that the grouping map exists. Replace SG10-G and the check in task 2.2.
2. Put the team fields on every returned incident with a team, also in `updates`. Drop the separate copies and the saved label. Change SG7-G, its requirement and design item 3.
3. Measure the long history only, and compare grouping off with the slowest choice. Add the viewer runs only if grouping adds more than a tenth. Replace the pass rule for a failed control and the repeat rule.
4. Compare 212 original picture pairs instead of 408.
5. Prove each rule in one test layer, and lower the estimates for controls and placement. Plan about 2,600 lines and keep the stop at 3,540.
6. Add the case of one team with 501 matches.
7. Compare open or ended and the group as one value.
8. Drop the rollback step that removes the group term from shared links. Say what those links show instead.
9. Name the Tab stop list in `console_sign_in.mjs`, the console test fakes and the filter comparison in `incident_list_page.dart`. Do not push between groups.

CHANGES_APPLIED: yes

## Rebuttals

None. The planner applied every item.
