# Review

## Metadata

- **Round:** 2 of 2, a confirmation of the Required Changes only
- **Prior round:** round 1 returned APPROVE_WITH_CHANGES on `97265bcf`, with no blockers and six Required Changes.
- **Reviewer:** Opus 5.6 through the Claude CLI
- **Reviewed:** `design.md`, `tasks.md`, `proposal.md`, `specs/operator-console/spec.md`, `specs/change-feed/spec.md` and the round 1 `review.md`, in the working tree at `cbf14e57`. For claims in the changed passages, also `alert_feed_controller.dart`, `alert_list_page.dart`, `console_source_ids.dart`, `console_reading_position.dart`, `feed_reader.dart`, `incident_console_reader.dart` and `incident_member_reader.dart` in full, and parts of `incident_list_page.dart`, `incident_feed_controller.dart`, `incident_widgets.dart` and `bootstrap.dart`. The reviewer did not open the drawing files, did not inspect the commit diff, and ran no tests and no database.

The planner applied the changes below in `cbf14e57`. The coordinator checked that diff.

On 2026-12-30 the owner answered the question "Correlia source names: approve the plan and start the build?" with "Yes, build it". That covers the plan and the build of this change. It does not cover the merge or parts C to F. The design and the proposal were written before this answer and still say that the approval is open.

## Findings

### Critical (blocking)

None.

### Moderate

- Round 1, closed: Group 3 could not be committed with its tests passing, because SN10 needs the display work of group 4. `tasks.md` now has one group 3 for matching, refresh and display. Task 3.2 says that SN10 passes with task 3.4, and task 3.4 lists SN10. The proposal's count of 15 tasks in four groups matches. Required Change 1.

### Suggestions

- Round 1, closed: Drop the name update at an equal version in the Alerts feed (D5). D5, the decision summary, SN10, tasks 3.1 and 3.2 and the proposal agree. The code supports the claim. An Alerts snapshot clears all rows and versions first, and a feed reply at an equal version is discarded. Incident rows and members are replaced without a version check. Required Change 2.
- Round 1, closed: Use one lookup for every read (D4). D4 and task 2.3 name the same four reads and one shared fragment. The code has these four row queries, and the current feed row query has no order today, as the design says. Required Change 3.
- Round 1, closed: Trim repeated test cases. Tasks 1.1, 1.2, 2.1 and 2.2 hold the reduced sets. Required Change 4.
- Round 1, closed: Two sample-data differences were missing from the design. Both are now under "Where the examples differ from live data". This round did not compare them with the drawing. Required Change 5.
- Round 1, closed: Six notes on wording, name breaks, the reading position, type size and a code comment. All six are in the text. The two places that keep the reading position are in task 3.4 and match the code. Today only `_sourceChanged` does it in Alerts, and `_changed` does not do it in Incidents. Required Change 6.
- New, not blocking: "Standard tools checked" in `design.md` still says the application must choose "when an equal-version response is safe". D5 no longer adds such a choice. Remove that phrase at the next edit. D5 and the tasks are clear, so the build does not depend on it.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

All six Required Changes are present, and the changed passages agree on what to build. No blocker was found.

## Required Changes

All six are applied in the current text. They are kept here as the record.

1. Merge groups 3 and 4 of `tasks.md` under `## 3. Match, refresh and show the name with its ID` and renumber. In 3.2 end with "Pass the controller, stamp reset and panel cases without resetting selection or cursor. SN10 passes with task 3.4, before the group is committed." Add SN10 to the cases that task 3.4 must pass.
2. Replace the choice in D5 with "Change nothing in the version and tombstone rules. An Alerts snapshot replaces every row, so a rename shows at the next snapshot, within 30 seconds while connected, or with a newer version of the alert. Incident rows and members are already replaced at an equal version. Use the existing reading-position code when a name changes a row's height." Follow it in the decision summary, SN10 and tasks 3.1 and 3.2.
3. Replace the choice in D4 with "Define one SQL fragment, a materialized relation of `id` and `name` from the active snapshot's `publicJson` sources that have a name. Left join it by text in the Alerts snapshot, the current feed row query, the shared member detail SQL and the incident row query, there on `group_namespace`. Join after the access check and the limit, and keep the final order explicit. A miss gives null, never fewer rows. Never cast a namespace to uuid."
4. Put all name limits of SN2 in one table-driven test. In task 2.1 keep one hidden incident, one excluded alert, one mixed peer and the publication overlap. In task 2.2 keep one old fixture without the field and one tolerant old reader. In task 1.2 keep the 29 to 30 cutover, both triggers and the missing marker.
5. Under "Where the examples differ from live data" add that `open-split` links 1044 although only 1041 and 1042 are listed, and that `labels`, `labels-hover`, `labels-collision` and `labels-kinds` list incidents in another order than the product.
6. End SN11 with "Offline and frozen rows, and rows waiting behind Show changes, keep their last read names. Rows on screen update in place." In UI38 write "Apply SN11 in full mode and at 1,000 list px or below". Say that names break after each hyphen as `sourceIdSegments` does, also in the folded label and the sentence. Name both places that keep the reading position in the display task. Say in D6 that member cells use 14 px after Show full and Alerts 15 px. Add the comment on `BootstrapError.code` to the plan.

CHANGES_APPLIED: yes

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkFwcGxpZWQgdGhlIHNpeCByZXF1aXJlZCBjaGFuZ2VzIG9mIHJvdW5kIDEgaW4gY2JmMTRlNTcifV19 -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Applied the six required changes of round 1 in cbf14e57"
