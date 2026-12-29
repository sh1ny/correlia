# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| operator-console → Navigate between live read-only console lists | UI1 switch tabs and return to the same place | `correlia_flutter/test/console_shell_test.dart` | `UI1 navigation preserves both live lists` | green |
| operator-console → Navigate between live read-only console lists | UI2 direct navigation and the existing alert list | `correlia_flutter/test/console_shell_test.dart` | `ui2_direct_navigation_and_the_existing_alert_list`, `UI2 loading shows the header and skeletons without a filter` | green |
| operator-console → Hold structural changes while the reader is busy | UI7 show changes preserves the reader's place | `correlia_flutter/test/incident_console_test.dart` | `ui7_show_changes_preserves_the_readers_place` | green |
| operator-console → Explain an incident without changing it | UI9 ownership and severity are separate from status | `correlia_flutter/test/incident_console_test.dart` | `ui9_ownership_and_severity_are_separate_from_status`, `ui9 ended rows keep outlined peak bars next to None at 390.0 px` | green |
| operator-console → Show who acted in incident rows and details | AE8 A long address owns an incident | `correlia_flutter/test/incident_console_test.dart` | `Owner address at 1440 light`, `Owner address at 390 light` | green |
| operator-console → Keep the approved layout accessible at every width | The system theme changes while the console is open | `correlia_flutter/test/console_shell_test.dart` | `folded text changes palette on the first theme frame` | green |
| operator-console → Keep the approved layout accessible at every width | UI29 narrow layouts and enlarged text fit without clipping | `correlia_flutter/test/incident_console_test.dart` | `ui29_narrow_layouts_and_enlarged_text_fit_without_clipping`, `UI29 phones show only a differing peak`, `UI29 expanded members and edges follow list width at 901 and 915`, `UI29 ended status icon and word are muted` | green |
| operator-console → Keep the approved layout accessible at every width | UI30 focus and selection operate independently | `correlia_flutter/test/incident_console_test.dart` | `ui30_focus_and_selection_operate_independently` | green |
| operator-console → Keep the approved layout accessible at every width | UI31 announcements and motion do not compete with reading | `correlia_flutter/test/incident_console_test.dart` | `ui31_announcements_and_motion_do_not_compete_with_reading` | green |
| operator-console → Distinguish incidents that have the same rule and shared values | UI37 look-alike labels follow the displayed rows | `correlia_flutter/test/incident_namespace_test.dart` | `ui37_look_alike_labels_follow_displayed_rows`, `ui37 reserves the values before placing a short label` | green |
| operator-console → Distinguish incidents that have the same rule and shared values | UI38 the explanation names the opening scope and limits ordinary admission | `correlia_flutter/test/incident_namespace_test.dart` | `ui38_explanation_uses_the_opening_namespace` | green |
| operator-console → Distinguish incidents that have the same rule and shared values | UI39 namespace IDs share the source collision rules | `correlia_flutter/test/incident_namespace_test.dart` | `ui39_namespace_ids_share_the_source_collision_rules` | green |
| operator-console → Identify the console without a development warning | BK3 Open a signed-in list | `correlia_flutter/test/console_shell_test.dart` | `identity and sign-out fit` | green |
| operator-console → Identify the console without a development warning | BK4 Read the packaged descriptions | `tool/packaging/test/native_image.py` | `NativeImage.test_native_runtime_serves_built_console` | green |
| operator-console → Navigate in the signed-in frame | FR1 A reader switches lists | `correlia_flutter/test/console_shell_test.dart` | `FR1 A reader switches lists` | green |
| operator-console → Navigate in the signed-in frame | FR2 Lists load independently | `correlia_flutter/test/console_shell_test.dart` | `FR2 Lists load independently` | green |
| operator-console → Navigate in the signed-in frame | FR3 Open and dismiss the phone menu | `correlia_flutter/test/console_shell_test.dart` | `FR3 Open and dismiss the phone menu` | green |
| operator-console → Navigate in the signed-in frame | FR4 The reader loses access in the menu | `correlia_flutter/test/console_shell_test.dart` | `FR4 The reader loses access in the menu` | green |
| operator-console → Navigate in the signed-in frame | FR5 The window changes size | `correlia_flutter/test/console_shell_test.dart` | `FR5 The window changes size` | green |
| operator-console → Navigate in the signed-in frame | FR6 A manually closed incident still has firing alerts | `correlia_flutter/test/incident_console_test.dart` | `FR6 A manually closed incident still has firing alerts` | green |
| operator-console → Read the frame in English | FR8 Counts and labels | `correlia_flutter/test/console_shell_test.dart` | `FR8 Counts and labels` | green |
| operator-console → Read the frame in English | FR9 Another browser language | `correlia_flutter/test/console_shell_test.dart` | `FR9 Another browser language` | green |

On 2026-12-29 the owner approved the corrected plan and the build of part A once the three B1 passages pass a word-for-word check. This does not approve a merge. Parts B to F each need their own plan and approval. The unchanged green rows have existing coverage, not a new test result. UI1 replaces the horizontal-tab version. Keep its browser-history, focus, member paging and live-update assertions. UI29 changes the folds, not the requirement to read every fact.

Use the Dart and console skills in AGENTS.md. Run named widget files from `correlia_flutter` with `mise exec -- flutter test --no-pub test/<file>`. Use isolated fixtures, injected clocks, explicit completion barriers and observable states. No sleeps, speed gates, prose or mockup inputs in tests. No group commit until every task in it is ticked and the mapped tests pass. Include the affected tests and guide edits in the group that changes behavior.

## 1. English messages

- [x] 1.1 Check the owner approved B with Keep, the corrections and the build. Match the reference hashes and record approved exceptions. Use A1 for the width checks in groups 3 and 4. Stop on any gap.
- [x] 1.2 Write FR8 and FR9 against the existing navigation labels with server fixture counts of zero, one and several, an unsupported locale and a plus address. Observe the missing English count forms before adding messages. Keep the tests when the links move in group 2.
- [x] 1.3 Add the SDK dependencies, generation setting, English ARB, delegates and frame messages to the existing app. Run `mise exec -- flutter gen-l10n` twice from the app and check identical output. Ensure clean setup generates before analysis. Pass FR8 and FR9 and rerun sign-in layout tests with English fallback. Mark both rows green.

## 2. One navigation for both widths

- [x] 2.1 Extend `console_shell_test.dart` for UI1, UI2, BK3, FR1 and FR2. Show failures for `/`, the two direct paths, history, Watch, headings, counts arriving separately, first failure and offline retention. Exercise the Alerts filter above status, preserving loaded matches and partial totals.
- [x] 2.2 Write FR3 to FR5 with a controlled role change, refusal, sign-out loss, late reply, long identity, short screen, resize and offline menu. Back with the menu open changes page and closes it. Forward restores the page alone. Escape and outside dismissal restore focus without changing history. Demonstrate the old shell lacks these behaviors.
- [x] 2.3 Implement C1, explicit root routing, title, status, symbols, email, role and Sign out. Move the Alerts filter. Use one navigation body and keep the list pair mounted. Update `tab-incidents` in `sign_in_fakes.dart` and affected sign-in tests. Pass UI1, UI2, FR1, FR2 and the palette cases. Mark passing rows green.
- [x] 2.4 Implement narrow navigation, traversal and focus recovery. Clear overlays on replacement and sign-out. Pass BK3, FR3 to FR5, LV10 to LV13 and sign-out cases. Run `console_session_test.dart`, `alert_list_page_test.dart`, `incident_namespace_test.dart` and `console_source_display_test.dart`. Adapt changed shell expectations without losing coverage. Mark passing rows green.
- [x] 2.5 Update `docs/console-feed.md` and `docs/sign-in.md` for navigation, `/`, the menu, account and sign-out. Check the 0.2.0 notes. Update the button-role selectors and identity checks in `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`, `tool/evaluation/test/console_sign_in.mjs` and `tool/evaluation/test/https_browser.mjs` for real links, counts, email and menu access. Keep Sign out a button. Run the demo browser test headlessly and check BK4 with the existing packaged description case.

## 3. Read the incident rows

- [x] 3.1 Extend UI29 and UI37 in `incident_console_test.dart` and `incident_namespace_test.dart`. Exercise windows 320, 390, 699/700/701, 759/760, 900/901, 975/976, 1000/1001, 1050, 1093, 1216/1217, 1316/1317, 1366, 1399/1400 and 1440 in both themes and up to 200% text. Check actual list widths, 80 px label rule, peak after None, full and hidden merge status, 10,000 members, long owner, dates and wrapping. Demonstrate old width failures.
- [x] 3.2 Implement C3 in headers, cells, short status tags, skeletons, minimum heights, scroll estimates, anchors and expanded facts. Preserve threshold lines, pinned members, full speech, namespace and source collision behavior. Pass UI29, UI37 to UI39, `console_source_display_test.dart` and UI30 to UI31 including selection, child controls, linked rows, reduced motion and controlled announcements. Mark UI29 and UI37 green.
- [x] 3.3 Write FR6 for C2 before changing the count. Close an unowned incident manually with two of six members firing, then clear both. Check visible and spoken counts, current and peak severity, muted Not acknowledged, singular and plural, and unchanged firing-at-close facts in the expansion. Show the old zero-count wording fails, then implement the corrected count and weight. Run FR6, UI9 to UI11 and both feed controller test files. Mark FR6 green.

## 4. Browser comparisons and measurements

- [ ] 4.1 [evidence] Run the existing built-console sign-in and HTTPS flows with isolated fixtures and headless browsers. Check direct routes, history, sign-out, session loss, grant replacement, selection and live updates on both lists. Record browser versions, results, accessible names, keyboard path and a screen-reader walk without credentials → evidence/browser.md
- [ ] 4.2 [evidence] Measure both palettes, hover and selected text at 4.5:1 or better, focus and control borders at 3:1, the 2 px ring, phone targets of at least 44 px, aligned baselines, no clipped controls or horizontal page scroll at every transition and 200% text. Compare list request and subscription counts before and after navigation and resize. Report timings locally only → evidence/measurements.md
- [ ] 4.3 [evidence] Verify all drawing hashes. Capture every changed state in design.md at both widths and both themes, plus boundary and enlarged cases. Publish each drawing-left and build-right pair outside the diff with matching data. Record links, hashes, sizes and each difference fixed or individually accepted before a walk or PR. Stop for an approved replacement if a drawing must change → evidence/visual-review.md
