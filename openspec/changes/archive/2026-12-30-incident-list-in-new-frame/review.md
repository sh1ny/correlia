# Review

## Metadata

- **Round:** 2 of 2, followed by one short check of the corrected passages
- **Prior round:** Round 2 on `81076590`, REVISE with one blocker. Round 1 on `b9745752`, REVISE with four blockers.
- **Reviewer:** Opus 5.6, independent reviews arranged by the coordinator. GPT Astra wrote the design.
- **Reviewed:** Round 1 covered the earlier nine-part split and the whole plan of this change at `b9745752`. Round 2 covered `b9745752..81076590` and the shortened split, against the affected console and server code, the main spec, the tests in the test map and the pinned drawing. The last check covered only `git diff 81076590..d904df54`: the corrected passages in the design and in UI29, the three added details, the changed tasks and test map rows, and the record of the owner's answer. It was not a third round. This verdict is for the plan at `d904df5424`.

On 2026-12-29 the owner answered the question "Correlia new incident list: approve the plan with today's rules in those five places, and build the first pull request?" with "Yes, fix the plan and build". That covers this change's plan and its build. This review claims no other approval, and none for the merge or for parts B to F.

## Findings

### Critical (blocking)

None open.

- Round 1, closed: The split asked for more than the roadmap. It is now six parts, and each one shows something.
- Round 1, closed: Text search over private views could make the whole list fail. Search views now show no count.
- Round 1, closed: Laptop screens lost facts that main shows. Rows now keep every fact on two lines, and UI29 says so.
- Round 1, closed: The main spec would have contradicted itself after archive. The affected requirements, including UI37, are now modified.
- Round 2, closed: The binding drawing contradicted UI7, UI9 and AE8, which stay in force, and UI29 described the peak on phones wrongly. The design now says that the scenarios win in five named places, and UI29 is corrected. All three replacement texts are in the plan word for word.

### Moderate

None open.

- Round 2, closed: The plan did not settle the member layout in windows of 901 to 915 px, the Alerts loading state or the ended status color. The coordinator decided all three, and the design records them as the coordinator's. No scenario in force says otherwise.
- Round 2, closed: The new rail breaks `incident_namespace_test.dart` in group 2. Task 2.4 now runs it.
- Round 2, closed: `https_browser.mjs` finds controls by role and label. Task 2.5 now names it.

### Suggestions

- For group 2: Scale the 216 px rail with the text. At 1440 px and 150% text the rail still shows, and the tests name only 200%.
- For group 2: `_ConsoleParser` sends unknown paths to Alerts. Map `/` to Incidents and keep that fallback. If `_ConsoleRoute` entries are reordered, check that the `IndexedStack` still shows the right page.
- For group 3: Change the width constants and `incidentRowHeight` together. The 1240 limit is also used at `incident_widgets.dart:1107`, and `incident_list_page.dart:834` and `:971` must move from 700 to 760 with the row.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
