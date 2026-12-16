# Review

## Metadata

- **Round:** 2 of the D11 in-change amendment. It covers the owner-approved split, received-merge and per-row 80 px rules. D10/UI36 and the earlier design review are not reopened.
- **Prior round:** D11 round 1 returned APPROVE_WITH_CHANGES with eight Required Changes. All eight are now covered (see the table below).
- **Reviewer:** fresh-context Claude session (claude-opus-5-5), read-only. It ran no tests, builds or browser checks. Column widths are calculated from source, and text widths are estimates.
- **Reviewed:**
  - **Change artifacts:** `proposal.md`, `design.md`, `approval.md`, `review.md`, `tasks.md`, both spec deltas, `evidence/real-console.md`
  - **Project docs:** the review template, `docs/console-feed.md`, ADRs 0024, 0042 and 0043
  - **Skills:** Flutter responsive layout, architecture and widget tests
  - **Flutter source:** `incident_words.dart`, `incident_widgets.dart`, `incident_list_page.dart`, `incident_feed_controller.dart`, `console_source_ids.dart`, `console_reading_position.dart`
  - **Flutter tests:** `incident_namespace_test.dart`
  - **Server source:** `incident_console_reader.dart`, `incident_operator_writer.dart`, `group_key.dart`, schema step 0023, and by search `source_config.dart`, `correlation_document.dart` and `incident_store.dart`

## Findings

### Critical (blocking)

None.

### Moderate

1. **The 80 px rule does not say what happens to the rule ID (D11 Placement; UI37).**
   - **Evidence:**
     - At 1,240 px and above, the rule ID, values and label share one line. At 1,240 px that column is about 253 px wide, and ", source 4e5c91d7" needs about 115–120 px.
     - D11 says when the values have enough room. It does not say whether the rule ID may be shortened to create that room.
     - The current code shortens the rule ID to keep the label inline (`incident_widgets.dart:418-436`). With a long rule, it could leave the values 80 px by cutting the rule ID to about 45 px.
   - **Consequence:** Two implementations can both satisfy the text. One hides most of the rule ID, which is half of what makes the rows look alike.
   - **Fix:** Measure with the rule ID at its unlabelled width.

2. **The console documentation contradicts the split rule and omits the merge limits (`docs/console-feed.md:97-101`).**
   - **Evidence:**
     - It says that when displayed rows match with different scopes, "the console labels each one". D11 and UI37 never label split-off incidents.
     - It does not describe the split sentence or the "except those merged in" wording. It also omits that the merge wording depends on loaded Related facts.
     - A resolved split-off row reads only "Resolved" (`incident_words.dart:7-14`). When folded, nothing distinguishes it from a look-alike.
     - After a merge, the folded values are the opening values. The moved alerts may not share them.
   - **Consequence:** An operator could read a missing label as "same scope", or the folded values as true of every member. The display choice is settled, but its limits need documenting.
   - **Fix:** Correct the statement and add the limits.

3. **The existing UI37 test asserts the opposite of the approved split rule (`incident_namespace_test.dart:131,150-153`; task 6.4).**
   - **Evidence:**
     - Incident 2 has `splitFrom: '1'`, and the test expects its label to contain "source ending".
     - `_updateNamespaceLabels` also includes split rows (`incident_list_page.dart:289-300`).
     - No case in this file covers the split sentence, the received-merge sentence or the 80 px threshold.
   - **Consequence:** Unfinished code is expected because task 6.4 is open. However, adding new cases without reversing this one would leave contradictory tests or preserve the old behavior.
   - **Fix:** Make task 6.4 replace the old assertion and name the missing cases.

4. **A merge received while the incident is open can move the member being read (D11 Reading position; UI38).**
   - **Evidence:**
     - A Related refresh can now lengthen the first sentence, as well as add a Related line. Both sit above the member rows.
     - D11 preserves the position only "when labels change".
     - The code preserves it for source display changes and applied row changes, not for a panel refresh (`incident_list_page.dart:102-110,305`).
   - **Consequence:** A reader deep in the member list is shifted by a background refresh. The operator-console spec says loaded rows "SHALL keep their place through changes". The Related line already had this problem, and the new wording adds another trigger.
   - **Fix:** Extend the reading-position rule to the explanation and Related facts.

5. **Two requirement statements do not allow for split incidents (`specs/operator-console/spec.md:53,203`).**
   - **Evidence:**
     - Line 53 requires every expansion to explain "why the opening rule grouped its alerts". A split incident deliberately says whose grouping it keeps, because the rule did not group its alerts.
     - Line 203 states the folded-label condition without the split exclusion.
   - **Consequence:** The requirements and their scenarios disagree, and the main spec will inherit that.
   - **Fix:** Add the exception to both statements.

### Suggestions

1. Say that `<values>` in the split sentence uses the expanded form: full selector paths joined by "and". The folded form uses short names and commas.
2. Add a UI38 case where the merged-in incident never crossed its threshold. Its relation arrives with `crossed: false`, and the merge wording must still appear.
3. Test collapsing a frozen look-alike that removes the last distinguishing label. `_toggle` updates labels without preserving the reading position (`incident_list_page.dart:411-432`).
4. Update "INC1–INC61" at `design.md:342` to "INC1–INC63".
5. Update D11's "Chosen by" to cite the second approval. It mentions only the first, while `approval.md` records both.

### Prior D11 findings

| Round 1 Required Change | Status |
|---|---|
| 1. Notice after operator moves | Covered by the owner-approved split and received-merge sentences, which replace the proposed notice. |
| 2. Later namespace change | Applied in D11 Boundary and `docs/console-feed.md:101-103`. |
| 3. Short label that does not fit | Covered by the per-row 80 px rule. Finding 1 closes a remaining gap. |
| 4. Reading position when labels change | Applied in D11, UI37 and task 6.4. Finding 4 covers a separate trigger. |
| 5. Scoped admission wording | Applied in INC19 and "Still admitting". |
| 6. Narrow-layout and idle-update docs | Applied. Finding 2 concerns the newer split and merge rules. |
| 7. Copying, wrapping and single-sentence semantics | Applied in UI39. |
| 8. Task 6.4 cases | Applied. Finding 3 adds to them. |

Of the round 1 suggestions, frozen rows, the age-limit wording, feed updates, the format-1 exception and ADR 0024 are covered. The three-row split case is superseded by the owner's exclusion. The pure label function was optional and has not been adopted.

**Checks that held:**

- **The split sentence is true.** A split child copies its parent's rule, namespace and display parts (`incident_operator_writer.dart:401-422`). This also holds for nested splits, later merges and every status.
- **Split takes precedence safely.** `splitFrom` is on the row itself, so the sentence does not depend on a member read.
- **Incoming merges are identifiable.** The relation read derives kind and direction from `merged_into_id`, even when the pair already had a manual or split link (`incident_console_reader.dart:119-125`).
- **The one-alert exception hides no merge.** Both incidents must be open, and an alert has at most one active membership per rule. A receiver therefore has at least two retained members.
- **Client input and server load are unchanged.** The amendment adds no request field, query or write. Label work is one scan of the displayed rows.
- **No new data reaches the browser.** `namespace`, `splitFrom` and Related are already returned behind the local access guard. The split sentence shows only the child's own stored values.
- **Consistency is unchanged.** Rule, values, namespace and split origin are fixed at opening, so labels depend only on which rows are displayed.
- **Denial still clears the collision record**, and replies from an older generation are rejected.
- **ADRs 0042 and 0043 are unaffected.** No stored fact, activity kind or writer behavior changes.

## Verdict

The approved rules fix the main truthfulness problem from round 1 without server work. The remaining changes settle one layout ambiguity, one reading-position gap, and text and tests that still describe the earlier behavior. None reopens an owner decision.

D11 verdict: APPROVE_WITH_CHANGES

## Required Changes

1. **`design.md` D11 Placement and UI37.** Add: "At 1,240 px and above, measure the space left for the values with the rule ID at the width it has without a label. Do not shorten the rule ID further to keep a label inline."
2. **`docs/console-feed.md`, Incidents, namespace bullet.**
   - Replace "When the rule and shared-value text match on displayed rows with different scopes, the console labels each one." with: "When the rule and shared-value text match on displayed rows with different scopes, the console labels each one, except incidents split off by hand. A split-off incident never shows or causes a label; expand it to see which incident's grouping it keeps."
   - Add: "Folded rows show the values recorded at opening. Alerts merged in by hand may not share them. For an incident with several alerts that was not split off, the expansion says so once its related incidents have loaded. Until then, or if that read fails, it shows the ordinary explanation."
3. **`tasks.md` 6.4.** Add: "Replace the existing UI37 assertion that a split-off row is labelled. Cover the split sentence with and without a namespace and in an ended state, the received-merge sentence before and after Related loads, and values just below and at the 80 px limit."
4. **`design.md` D11 Reading position, UI38 and `tasks.md` 6.4.**
   - Add to D11 and UI38: "When refreshed Related facts change the explanation or the Related list, keep the first visible row and its offset, including a member row."
   - Add a task 6.4 case that receives a merge while members are scrolled under the pinned incident row.
5. **`specs/operator-console/spec.md`.**
   - In "Explain an incident without changing it", change the opening to: "An expansion SHALL explain why the opening rule grouped its alerts or, for a split-off incident, which incident's grouping it keeps. It SHALL retain the stored grouping values and markers, and distinguish lifecycle, ownership and current versus peak severity."
   - In "Distinguish incidents that have the same rule and shared values", change the second sentence to: "It SHALL distinguish folded rows only when the displayed rule and shared-value text match but their namespaces differ, and SHALL exclude split-off incidents from that comparison and its labels."

D11 required changes applied: yes

## Rebuttals

1. The design and UI37 keep the rule ID at its unlabelled width.
2. The console docs describe folded values, split exclusion and when the received-merge sentence applies.
3. Task 6.4 replaces the split-label test and covers the responsive thresholds and Related states.
4. D11, UI38 and task 6.4 require the visible member to stay in place when Related changes.
5. The requirements now distinguish a split from normal grouping.

## Folded row breakpoint amendment

Claude Opus 5.5 reviewed the amendment read-only. The review found no
blocking issue and five changes to the specification, task and evidence.
The expanded facts switch at 1,240 px. The member table already shows all
columns above 1,000 px, including Source, and does not change.

The spec states both existing breakpoints and how enlarged text affects
the layout. Task 6.5 covers the folded row and header together and keeps
the expanded layout independent. The tests cover the specified widths,
plus a source-label case with less than 80 px of values. The browser
evidence and mutation results replace the earlier layout proof.

A second Claude Opus 5.5 pass verified both breakpoints and the source-label
rule. It found three issues: the narrow table could shorten counts and
ownership, an older observation or cutoff could read like today's time,
and the console docs omitted two read limits. Counts and “Not acknowledged”
now wrap. Expanded times on other days include the date and UTC offset;
same-day wording stays the same. The console docs list the tested
100,000-incident ceiling and the 16,384-reference cap.

VERDICT: APPROVE_WITH_CHANGES

CHANGES_APPLIED: yes

Claude rechecked all three corrections. No new required changes remain.
The focused test also checks the date of an age-limit successor in Related.
Group 7 still requires final real-browser captures after these corrections.