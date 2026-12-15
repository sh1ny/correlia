# Review

## Metadata

- **Round:** 1 of the D10 and UI36 in-change amendment. The earlier design review (rounds 1 and 2) covers the rest of the change and is not reopened.
- **Prior round:** The round 2 recheck returned APPROVE_WITH_CHANGES with all three Required Changes applied. It predates D10, UI36 and the test-map row for UI36.
- **Reviewer:** fresh-context Claude session (claude-opus-5-5), read-only. It ran no tests, builds or browser checks. Width figures and line-break behavior below are reasoned, not measured.
- **Reviewed:**
  - **Change artifacts:** `proposal.md`, `design.md`, `approval.md`, `review.md`, `tasks.md`, `specs/change-feed/spec.md`, `specs/operator-console/spec.md`
  - **Project docs:** `openspec/specs/operator-console/spec.md`, the review template, `AGENTS.md`, `docs/adr/0043-incident-console-history.md`, `docs/console-feed.md`
  - **Skills:** the three Flutter skills named in the request
  - **Flutter source:** `main.dart`, `alert_list_page.dart`, `alert_feed_controller.dart`, `incident_list_page.dart`, `incident_feed_controller.dart`, `incident_widgets.dart`, `console_foundation.dart`
  - **Flutter tests:** `alert_list_page_test.dart` in full; the other tests and fakes by search only
  - **Server source, by search only:** where the source instance comes from, its validation and its projection

## Findings

### Critical (blocking)

None.

### Moderate

1. **Wrapping at hyphens can conflict with copying the ID (D10; "Show source IDs without ambiguity"; UI36).**
   - **Evidence:**
     - Both artifacts require a full ID to break only at hyphens and row IDs to be selectable. Neither says what a copy must contain.
     - Standard Unicode line breaking does not allow a break between a hyphen and a following digit. Plain `Text` therefore will not reliably break a UUID at its hyphens.
     - The all-digit IDs used in this repo, such as `11111111-1111-4111-8111-111111111111` (`docs/ingest-pipeline.md:465`), would have no hyphen break at all. They would split mid-segment in a 160 px column.
   - **Consequence:** The obvious workaround is a zero-width space after each hyphen. That puts invisible characters in the copied ID, so it no longer matches in the filter, the configuration or a database query. The screen would look right and the lookup would fail without a visible cause.
   - **Fix:** Require the copied text to equal the received ID exactly, and test it with an all-digit UUID.

2. **A colliding ID in short mode has no guaranteed column width (D10; `incident_widgets.dart:1080-1093`).**
   - **Evidence:**
     - The 160 px incident Source column applies only "in the full mode". A collision shows full IDs in short mode too.
     - At 1,001 px the current wide member layout leaves about 403 px for three flexible columns. Source gets a quarter of that, about 100 px.
     - A UUID's last segment is 12 characters. At 15 px with tabular digits it probably needs slightly more than 100 px.
   - **Consequence:** The case the rule exists for can break mid-segment or clip, contrary to the hyphen rule and UI29.
   - **Fix:** Use the 160 px column whenever any full ID can appear in it, meaning in full mode or while a known collision exists.

3. **Switching the shared mode moves rows in both lists, and nothing preserves the reader's place (D10; UI1; "Hold structural changes while the reader is busy").**
   - **Evidence:**
     - A full ID at 160 px needs two or three lines, so a 34 px member row can roughly double in height. With 200 loaded members that can add several thousand pixels.
     - The control also changes the hidden list. UI1 promises that list keeps its original scroll.
     - The existing anchor code runs only when a new order is applied, and it records incident rows, not member rows (`incident_list_page.dart:276-279,356-390`).
     - A collision learned from the other list causes the same height change with no reader action.
   - **Consequence:** A reader deep in an expansion who presses Show full on Alerts returns to different alerts. With an expansion open above, the control can also move out of view while it still has focus.
   - **Fix:** Preserve the first visible row, including a member row, and its offset in both lists when the mode or a collision changes the display.

4. **The collision record has no owner, admission point or bound (D10; State & Ownership; Resource Bounds; UI27).**
   - **Evidence:**
     - D10 adds two pieces of page state, but the State & Ownership table lists neither. The browser-data bound covers only windows, pages and open panels.
     - Both controllers discard late replies by generation (`alert_feed_controller.dart:253-266`, `incident_feed_controller.dart:325-331,486-487`). The design does not say IDs are recorded only after that check.
     - On denial the shell replaces both list pages (`main.dart:287-306`), so state kept in a page widget would be lost. D10 says the mode lasts until reload.
   - **Consequence:**
     - Recording IDs in the API adapter would let a late reply restore source IDs after denial, which UI27 forbids.
     - Recording at render time would miss IDs that were received but never drawn.
     - Keeping the state per page would break cross-list recognition.
   - **Fix:** Name one app-level owner, its admission rule, its lifetime and what it may hold.

5. **D10 is an important decision with no recorded owner approval (D10; Approval boundary; `approval.md`).**
   - **Evidence:**
     - D10 is marked `Important: yes` and chosen by the "Claude designer, relayed by Ormy".
     - `AGENTS.md` sends every important decision to the owner unless the owner hands it back, with a note saying so.
     - `approval.md` covers commit `f51acd1493` only.
     - `design.md:137` says the owner selected "the behavior above" on 2026-12-14. That sentence now sits below D10, which is dated a day later.
   - **Consequence:** The artifact reads as if the owner approved D10, and nothing in the folder shows that.
   - **Fix:** Record the owner's approval or delegation, and limit the 2026-12-14 sentence to the earlier decisions.

6. **The documentation does not describe the new display or its limit (`docs/console-feed.md`; task 7.1).**
   - **Evidence:** The doc says nothing about source IDs. Task 7.1 covers only the incident reads, and its text would not prompt this addition.
   - **Consequence:** A short ending is unique only among the IDs this page has received. An operator could quote it in a ticket as if it identified one source everywhere.
   - **Fix:** Document the short form, the collision scope and how to get the full ID.

7. **UI36 and its tasks do not pin the risky cases (UI36; tasks 7.3 and test map).**
   - **Evidence:**
     - One scenario and one test carry the whole rule.
     - Missing cases are exact copy, the 1,000/1,001 px boundary, a late reply after denial, a colliding ID in short mode, and the reading place after a switch.
     - The fixtures use `monitor-a` (`console_fakes.dart:21`, `incident_console_fakes.dart:83`). It is not a UUID, and it has only one hyphen.
     - `alert_list_page_test.dart:139-142` asserts the label `source monitor-a`, which this change must alter.
     - Implementation and tests are folded into 7.3, an `[evidence]` task about real-browser comparison.
   - **Consequence:** UI36 can turn green while findings 1 to 4 remain.
   - **Fix:** Extend the scenario and split the build work from the evidence task.

### Suggestions

1. Say that the toggle exists only above 1,000 px. The 700–1,000 px layouts keep a header row but drop the Source column, so "each Source header" is ambiguous there.
2. The Alerts header disappears when the last matching alert resolves or the filter matches nothing (`alert_list_page.dart:105`). If the toggle has focus then, name where focus goes.
3. The main spec requires row semantics to expose the source. The Alerts row label will now carry only the ending, while the source's own node carries what is shown. Add a sentence to the new requirement saying this satisfies the baseline, so the two do not appear to conflict at archive.
4. Add UI36 to the State coverage table. It currently names only UI29–UI31 for widths and input modes.
5. State that an ID of eight characters or fewer is shown whole and labelled as full. Server validation makes every real ID a UUID, but the browser contract is a plain string.

**Checks that held:**

- **No server change is needed.** `AlertView.sourceInstance` and the member `source` already carry the full ID. D10 sends no new input and adds no read, so access, consistency and correlation load are unchanged.
- **ADR 0043 is unaffected.** D10 stores nothing and adds no writer fact, activity kind or index.
- **Full-ID search already works.** The filter lowercases both sides and matches the full ID (`alert_list_page.dart:31-39`). Any visible ending is part of that ID.
- **"Unknown" is accurate.** The member source is null only when the alert record is absent, and Alerts rows always have a source.
- **The breakpoint is consistent with text enlargement.** `consoleLayoutWidth` divides by the text scale, which matches "1,000 px at normal text size".
- **Both controllers already share one denial signal,** so one shared record can be cleared with them.

## Verdict

The display rule is sound and needs no server work. The amendment leaves exact copying, short-mode collisions, reading position and state ownership open, and each has an easy wrong implementation. The edits below close them without changing the visual direction.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **`design.md` D10, Choice, and the operator-console requirement "Show source IDs without ambiguity on both lists".** Add: "Copying a displayed full ID yields exactly the received ID, with no added or invisible characters or line breaks. Hyphen breaks do not depend on the platform's default line breaking."
2. **`design.md` D10, Choice, and the same requirement.** Replace the full-mode-only width rule with: "The incident Source column is 160 px wide at normal text size in full mode, and in short mode while any received IDs collide."
3. **`design.md` D10 and the same requirement.** Add: "Changing the mode, or learning of a collision, keeps the first visible row and its offset in both lists, including a member row inside an expansion and the list on the hidden tab. If the reader used the control, it stays visible and focused."
4. **`design.md` State & Ownership and Resource Bounds.**
   - Add a state row: "Source display mode and received source IDs. Owner: one app-level notifier shared by both lists. Controllers record an ID only after accepting its reply for the current generation, whether or not the row is drawn. Denial clears the IDs and keeps the mode; reload clears both. Browser memory only."
   - Add to the browser-data bound: "Keep one entry per distinct source ID, with no alert or incident data."
5. **`design.md` Approval boundary and `approval.md`.**
   - Limit the 2026-12-14 sentence to S1–S4 and D1–D8, keeping the existing attributions.
   - Record the owner's approval or explicit delegation of D10 in `approval.md`, with its date and wording. If neither exists, ask the owner before task 7.3 is ticked. Do not record the designer's choice as the owner's.
6. **`docs/console-feed.md` and task 7.1.**
   - Document that wide lists show the last eight characters by default, and that IDs received by this page with the same ending appear in full.
   - State that a short ending is not a unique identifier outside the page. Use Show full to copy the full ID, and use the full ID for configuration or support.
   - Add this documentation to task 7.1.
7. **UI36 in `specs/operator-console/spec.md`.** Add these outcomes:
   - Copying a wrapped all-digit UUID returns it exactly.
   - At 1,000 px the full ID is under the summary, and at 1,001 px the Source column appears.
   - A colliding ID in short mode breaks only at hyphens at 1,001 px.
   - A reply that arrives after denial adds no ID to the collision record.
   - Switching the mode on one tab preserves the reading place on both.
8. **`tasks.md`.**
   - Move the UI36 tests and implementation out of 7.3 into their own task before it. Leave 7.3 as the real-browser evidence.
   - In the new task, require UUID fixtures and an update to the existing `source monitor-a` label assertion.
   - Split the UI36 test-map row if more than one test is needed.

CHANGES_APPLIED: yes

## Rebuttals

1. D10 and UI36 require exact copy. UI36 uses the clipboard to check a wrapped all-digit ID and checks the only wrap points are hyphens.
2. The 160 px Incident Source column also applies in short mode when a collision is known. UI36 checks 1,001 px with both IDs sharing a suffix.
3. The mounted rows preserve the first visible row and its offset on both tabs. UI36 checks both a scrolled Alerts row and a member in a hidden incident panel.
4. State & Ownership and Resource Bounds name one app-level record. Controllers admit only current-generation responses, and UI36 proves a late response cannot restore a collision after denial.
5. The owner separately approved D10 on 2026-12-15. `approval.md` records exactly which points were put to the owner and which came from the designer.
6. `docs/console-feed.md` describes the page-local scope of a suffix, the full-ID toggle and the existing search. Task 7.1 includes this documentation.
7. UI36 covers the 1,000/1,001 px boundary, clipboard, collision, late reply, focus and position. Task 6.3 covers implementation and tests; task 7.3 remains real-browser evidence.