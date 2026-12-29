# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| operator-console → Navigate between live read-only console lists | UI1 switch tabs and return to the same place | `correlia_flutter/test/console_shell_test.dart` | `UI1 navigation preserves both live lists` | red |
| operator-console → Navigate between live read-only console lists | UI2 direct navigation and the existing alert list | `correlia_flutter/test/console_shell_test.dart` | `ui2_direct_navigation_and_the_existing_alert_list` | green |
| operator-console → Keep the approved layout accessible at every width | The system theme changes while the console is open | `correlia_flutter/test/console_shell_test.dart` | `folded text changes palette on the first theme frame` | green |
| operator-console → Keep the approved layout accessible at every width | UI29 narrow layouts and enlarged text fit without clipping | `correlia_flutter/test/incident_console_test.dart` | `ui29_narrow_layouts_and_enlarged_text_fit_without_clipping` | red |
| operator-console → Keep the approved layout accessible at every width | UI30 focus and selection operate independently | `correlia_flutter/test/incident_console_test.dart` | `ui30_focus_and_selection_operate_independently` | green |
| operator-console → Keep the approved layout accessible at every width | UI31 announcements and motion do not compete with reading | `correlia_flutter/test/incident_console_test.dart` | `ui31_announcements_and_motion_do_not_compete_with_reading` | green |
| operator-console → Navigate in the signed-in frame | FR1 A reader switches lists | `correlia_flutter/test/console_shell_test.dart` | `FR1 A reader switches lists` | red |
| operator-console → Navigate in the signed-in frame | FR2 Destinations that have not shipped | `correlia_flutter/test/console_shell_test.dart` | `FR2 Destinations that have not shipped` | red |
| operator-console → Navigate in the signed-in frame | FR3 Open and dismiss the phone menu | `correlia_flutter/test/console_shell_test.dart` | `FR3 Open and dismiss the phone menu` | red |
| operator-console → Navigate in the signed-in frame | FR4 The reader loses access in the menu | `correlia_flutter/test/console_shell_test.dart` | `FR4 The reader loses access in the menu` | red |
| operator-console → Navigate in the signed-in frame | FR5 The window changes size | `correlia_flutter/test/console_shell_test.dart` | `FR5 The window changes size` | red |
| operator-console → Open the shipped incident details without a page | FR6 Open twice and fold once | `correlia_flutter/test/incident_console_test.dart` | `FR6 Open twice and fold once` | red |
| operator-console → Open the shipped incident details without a page | FR7 A child control owns the key | `correlia_flutter/test/incident_console_test.dart` | `FR7 A child control owns the key` | red |
| operator-console → Read the frame in English | FR8 Counts and labels | `correlia_flutter/test/console_shell_test.dart` | `FR8 Counts and labels` | red |
| operator-console → Read the frame in English | FR9 Another browser language | `correlia_flutter/test/console_shell_test.dart` | `FR9 Another browser language` | red |

Draft only. The coordinator runs the independent FULL review. Do not apply until that review, owner decisions, approved drawings and explicit build approval are recorded. The unchanged green rows have existing coverage, not a new test result. UI1 replaces the horizontal-tab version. Keep its browser-history, focus, member paging and live-update assertions. UI29 changes the folds, not the requirement to read every fact.

Use the Dart and console skills in AGENTS.md. Run named widget files from `correlia_flutter` with `mise exec -- flutter test --no-pub test/<file>`. Use isolated fixtures, injected clocks, explicit completion barriers and observable states. No sleeps, speed gates, prose or mockup inputs in tests. No group commit until every task in it is ticked and the mapped tests pass. Include the affected tests and guide edits in the group that changes behavior.

## 1. English messages

- [ ] 1.1 Verify A1 before implementation. Match the reference hashes, decisions, corrected grid, unavailable destinations, real identity and expansion to the owner's approved interim drawings. Record their hashes and exact exceptions in design.md. Stop on any gap.
- [ ] 1.2 Write FR8 and FR9 against the existing navigation labels with server fixture counts of zero, one and several, an unsupported locale and a plus address. Observe the missing English count forms before adding messages. Keep the tests when the links move in group 2.
- [ ] 1.3 Add the SDK dependencies, generation setting, English ARB, delegates and frame messages to the existing app. Run `mise exec -- flutter gen-l10n` twice from the app and check identical output. Ensure clean setup generates before analysis. Pass FR8 and FR9 and rerun sign-in layout tests with English fallback. Mark both rows green.

## 2. One navigation for both widths

- [ ] 2.1 Write failing UI1, FR1 and FR2 shell tests. Exercise real counts at different arrival times, both routes, browser history and unavailable destinations by pointer, keyboard and semantics. Check failures identify the old tab bar or missing state.
- [ ] 2.2 Write FR3 to FR5 with a controlled role change, refusal, sign-out loss, late reply, long identity, short screen, resize in both directions and menu dismissal by Back and Escape. Verify the old shell lacks these behaviors.
- [ ] 2.3 Replace the bar with the approved frame, current title, status, glyphs and account. Use one navigation body and keep the list pair mounted. Pass UI1, FR1 and FR2, rerun UI2 and the existing four palette cases, and check C1 against the frame requirement. Mark new rows green.
- [ ] 2.4 Implement narrow navigation, traversal, dismissals and focus recovery. Clear overlays on replacement and sign-out. Pass FR3 to FR5, LV10 to LV13 and existing sign-out cases. Run `console_session_test.dart`, `alert_list_page_test.dart` and `console_source_display_test.dart`. Adapt changed shell expectations without losing coverage. Mark FR3 to FR5 green.
- [ ] 2.5 Update `docs/console-feed.md` and `docs/sign-in.md` for navigation and the real account. Check the 0.2.0 notes against both routes and one-browser sign-out. Preserve all earlier upgrade steps. Confirm the HTTPS and sign-in browser drivers still target visible controls, including opening the menu where needed.

## 3. Read the incident rows

- [ ] 3.1 Extend UI29 at 320, 390, 699/700/701, 900/901, 1000/1001, 1240, 1399/1400 and 1440, both themes and up to 200% text. Include actual body widths on each side of the member and fact thresholds, full counts, hidden-peer wording and long labels. Show the old folding failure. Write FR6 and FR7 and demonstrate the second Enter toggle or incorrect activation.
- [ ] 3.2 Implement C3 in the UI29 requirement and row layout, including skeletons, static threshold lines, scroll anchors and accessible folded facts. Pass UI29, `incident_namespace_test.dart` and source-display cases. Rerun UI31 with reduced motion and a controlled ten-second announcement interval. Mark UI29 green.
- [ ] 3.3 Separate open from toggle. Keep child actions, text selection and Escape independent. Pass FR6, FR7 and UI30, including offscreen focus and existing linked-row behavior. Run both feed controller test files. Mark FR6 and FR7 green, check C2 against the opening requirement and document both keys in the console guide.

## 4. Browser comparisons and measurements

- [ ] 4.1 [evidence] Run the existing built-console sign-in and HTTPS flows with isolated fixtures and headless browsers. Check direct routes, history, sign-out, session loss, grant replacement, selection and live updates on both lists. Record browser versions, results, accessible names, keyboard path and a screen-reader walk without credentials → evidence/browser.md
- [ ] 4.2 [evidence] Measure both palettes, hover and selected text at 4.5:1 or better, focus and control borders at 3:1, the 2 px ring, phone targets of at least 44 px, aligned baselines, no clipped controls or horizontal page scroll at every transition and 200% text. Compare list request and subscription counts before and after navigation and resize. Report timings locally only → evidence/measurements.md
- [ ] 4.3 [evidence] Verify all drawing hashes. Capture every changed state in design.md at both widths and both themes, plus boundary and enlarged cases. Publish each drawing-left and build-right pair outside the diff with matching data. Record links, hashes, sizes and each difference fixed or individually accepted before a walk or PR. Stop for an approved replacement if a drawing must change → evidence/visual-review.md
