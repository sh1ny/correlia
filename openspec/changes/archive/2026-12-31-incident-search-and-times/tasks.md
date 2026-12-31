# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| operator-console → Navigate between live read-only console lists | UI1 switch tabs and return to the same place | `correlia_flutter/test/console_shell_test.dart` | `UI1 navigation preserves both live lists` | green |
| operator-console → Navigate between live read-only console lists | UI2 direct navigation and the existing alert list | `correlia_flutter/test/console_shell_test.dart` | `ui2_direct_navigation_and_the_existing_alert_list` | green |
| operator-console → Show hidden groups without changing list navigation | UI21 hidden counts have their own placement and grammar | `correlia_flutter/test/incident_console_test.dart` | `ui21_hidden_counts_have_their_own_placement_and_grammar` | green |
| operator-console → Show hidden groups without changing list navigation | UI22 an uncrossed group becomes listed | `correlia_flutter/test/incident_console_test.dart` | `ui22_an_uncrossed_group_becomes_listed` | green |
| operator-console → Show hidden groups without changing list navigation | UI23 first appearance and last removal respect the reader | `correlia_flutter/test/incident_console_test.dart` | `ui23_first_appearance_and_last_removal_respect_the_reader` | green |
| operator-console → Show hidden groups without changing list navigation | UI24 resolve and reopen transfer both numbers together | `correlia_flutter/test/incident_console_test.dart` | `ui24_resolve_and_reopen_transfer_both_numbers_together` | green |
| operator-console → Operate the incident controls at every width | IQ11 Choices and clear | `correlia_flutter/test/incident_console_test.dart` | `IQ11 Choices and clear` | green |
| operator-console → Operate the incident controls at every width | IQ12 No match or too many | `correlia_flutter/test/incident_console_test.dart` | `IQ12 No match or too many` | green |
| operator-console → Operate the incident controls at every width | IQ13 Fold and use a menu | `correlia_flutter/test/incident_console_test.dart` | `IQ13 Fold and use a menu` | green |
| operator-console → Submit a search or range without sending drafts | SG12 Draft, submit and clear | `correlia_flutter/test/console_shell_test.dart` | `SG12 Draft, submit and clear` | green |
| operator-console → Submit a search or range without sending drafts | SG13 Local time and correction | `correlia_flutter/test/console_shell_test.dart` | `SG13 Local time and correction` | green |
| operator-console → Submit a search or range without sending drafts | SG14 A broken time link | `correlia_flutter/test/console_shell_test.dart` | `SG14 A broken time link` | green |
| operator-console → Explain search results at every width | SG15 Operate the controls | `correlia_flutter/test/incident_console_test.dart` | `SG15 Operate the controls` | green |
| operator-console → Explain search results at every width | SG16 Reasons and changing matches | `correlia_flutter/test/incident_console_test.dart` | `SG16 Reasons and changing matches` | green |
| operator-console → Explain search results at every width | SG18 Busy, offline and lost access | `correlia_flutter/test/console_shell_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG18 Busy, offline and lost access` | green |
| incident-list-query → Share the incident criteria without widening them | IQ5 Canonical address | `correlia_flutter/test/console_shell_test.dart` | `IQ5 Canonical address` | green |
| incident-list-query → Share the incident criteria without widening them | IQ6 No partial parse | `correlia_flutter/test/console_shell_test.dart` | `IQ6 No partial parse` | green |
| incident-list-query → Share the incident criteria without widening them | SG1 A link keeps its meaning | `correlia_flutter/test/console_shell_test.dart` | `SG1 A link keeps its meaning` | green |
| incident-list-query → Find literal text and opening instants before the cut | SG2 Literal text and departed alerts | `correlia_server/test/db/incident_console_feed_test.dart` | `SG2 Literal text and departed alerts` | green |
| incident-list-query → Find literal text and opening instants before the cut | SG3 A field is not a document | `correlia_server/test/db/incident_console_feed_test.dart` | `SG3 A field is not a document` | green |
| incident-list-query → Find literal text and opening instants before the cut | SG4 Exact opening bounds | `correlia_server/test/db/incident_console_feed_test.dart` | `SG4 Exact opening bounds` | green |
| change-feed → Return search evidence only for the selected window | SG7 A scoped window without an event | `correlia_server/test/db/incident_console_feed_test.dart` | `SG7 A scoped window without an event` | green |
| change-feed → Return search evidence only for the selected window | SG8 No hidden influence | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_server/test/e2e/call_access_e2e_test.dart` | `SG8 No hidden influence` | green |
| change-feed → Return search evidence only for the selected window | SG9 ID-5 before list work | `correlia_server/test/e2e/call_access_e2e_test.dart` | `SG9 ID-5 before list work` | green |
| change-feed → Return search evidence only for the selected window | SG10 Mixed clients and servers | `correlia_server/test/e2e/call_access_e2e_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG10 Mixed clients and servers` | green |
| change-feed → Return search evidence only for the selected window | SG11 Quiet and saturated searches | `correlia_server/test/db/incident_console_read_budget_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG11 Quiet and saturated searches` | green |

On 2026-12-31 the owner chose "Approve plan and build" on item 757. Both FULL review rounds and the disposable A2 check preceded approval. Green identifies existing regression coverage to rerun. Red means a new or changed case. With two files run the named case on both sides before marking it green. Use mise and the skills in AGENTS.md. Reuse fixtures, injected clocks, explicit zones and barriers. No sleeps, timing gates or tests of prose. Recount each complete group before committing it with its evidence.

Manual description counts for specwright#395, excluding headings and scenarios: 491 for the address, 265 for navigation, 469 for threshold lines and 364 for controls. Recount after amendments.

## 1. Find readable matches in one view

- [x] 1.1 Start SG2 to SG4 and SG7 to SG8 red in the existing database suite. Use one shared table of text and absolute time cases for server and console. Include KÖLN against köln, with the expected match under en_US.utf8 and no match under C. Cover direct, past, missing and multi-placement alerts, literal punctuation, Unicode limits, redaction, all orders, ties, equal-version changes and 499/500/501 cuts. Use a concurrent commit barrier. Assert exact numbers, reasons, omissions and ledger equality.
- [x] 1.2 Add the server halves of SG8 to SG11 to IQ8, IQ10 and CF25/26. Submit raw and generated calls across the existing admission matrix. Check typed HTTP 400 before budget admission, invalid types, error priority, no echo, old requests, empty pages and the injected deadline.
- [x] 1.3 Add the nullable fields in D4. Generate the paired models and helpers. Confirm no migration or new method. Reuse EventTimestamp and IncidentConsoleException in both admitted calls. Pass SG9 including zone-free wire input, exact fractions, empty, equal and reversed bounds.
- [x] 1.4 Implement the scoped selection and C3 evidence without an extra lookup. Pass server SG2 to SG4 and SG7 to SG11, IQ1 to IQ4 and IQ7 to IQ10, CF4 to CF7, CF25/26, TR9 to TR14 and LV6/7. Confirm no summary scan without text or repeated scan for counts. Document the query and errors in docs/console-feed.md.

## 2. Carry only the applied query through history and recovery

- [x] 2.1 Write SG1, SG10, SG11, SG14 and SG18 boundary cases. Replace the obsolete q=text rejection in console_shell_test.dart:2549. Exercise sign-in, duplicate decoded keys, invalid UTF-8, unknown keys, old windows with both counts, off-tab ticks, delayed responses, panels, retry and A/B/A with completers.
- [x] 2.2 Extend incident_query.dart and the router for C1, exact UTC conversion and structural versus correctable errors. Read the SG4/9 fixture from task 1.1. Distinguish setNewRoutePath from onChoose even for equivalent choices. Pass IQ5/6, SG1, routing SG14, UI1/2, IQ14 and CS13/14. Prove Back and Forward do not push even on a reordered, defaulted or offset link. Document sharing and sign-out in correlia_flutter/README.md and docs/sign-in.md.
- [x] 2.3 Check both answers before any page effect. Keep UI28 unchanged. In SG18 reject a new query after a successful different one. Check Error without the old rows, Try now and the normal timed retry with the same criteria. Preserve identity-before-recovery, stale revision rejection and C's badge and phases. Pass SG10/11, controller SG18, IQ8/15/17, UI25 to UI28, UI33 and LV10 to LV13. Check no new stream, timer or queue and no stale error or namespace effect.
- [x] 2.4 In incident_feed_controller_test.dart:1123 extend SR5 with signals during a busy member wait without fireSafety(). Expect exactly one list read when the retry fires. Correct the show() comment at incident_feed_controller.dart:229: the subscriptions and safety schedule stay, not the random waits.

## 3. Enter text and local time

- [x] 3.1 Add failing SG12 to SG15 cases with the clock and zone fixtures in D2. Test blur, paste, both repeated-hour choices in each bound, a skipped interval crossing midnight, an old date with no valid candidate or transition, dirty fields across midnight, precision, validation, focus and speech. Check layout on both sides of each fold, not every state at every width. Reuse the shell and list drivers. In SG12 type text and times during wake and busy waits, then apply changed values. Check the waits survive typing and SR4 cancels them on apply.
- [x] 3.2 Implement T1 with the existing controller clock, a local conversion function and strict calendar checks. Pass SG13 and the input half of SG14, including Berlin and a half-hour transition. Test the same instant in a second reader's zone. Never use the host zone as an expectation.
- [x] 3.3 Extend IncidentControlsState, the existing scrollable top and English labels. Pass SG12/15 and IQ11/13 for keyboard submission, focus warning, immediate clear actions, pending status through the shell, solid button alone on first Error, unrelated drafts, Ended only and focus after resize. Check no request or URL publishes unsent text.
- [x] 3.4 Reveal and focus the first bad field on local submit and received link. Keep the old result only on an invalid draft. Pass SG14/18, IQ6/15 and UI29 to UI31. Check folded correction, disabled controls, reset, keyboard traversal, full applied values, speech and reduced motion.

## 4. Explain results in place

- [x] 4.1 Add SG16 to the list suite with reasons beyond the first member page, empty and partial answers, disappearance while selected, frozen zero, re-entry and collapse. Check focus, anchor, announcements, totals, live targets and a draft beside an actionable Show changes.
- [x] 4.2 Render and speak the reason from the accepted window. Extend the restriction check through headings, empty states, threshold lines and speech. Pass SG16/18, UI3 to UI8, UI21 to UI24, IQ12/16/17 and LV11/12. Retain the existing placement algorithm.
- [x] 4.3 Document database locale differences, limits, exposure, server-first upgrade, reload and rollback in docs/console-feed.md and changes/0.2.0.md. Verify examples against exercised responses and run scoped analysis, formatting and strict validation. Do not change VERSION or 0.1.0.

## 5. Verify the complete change before a walk or PR

- [x] 5.1 [evidence] Extend tool/evaluation/test/console_sign_in.mjs for headless Chromium, Firefox and WebKit. Capture the applied link, reload, one-step Back, Forward, Tab and reverse Tab on Incidents, keyboard correction, timezone conversion with fixed browser contexts and a fixed clock, offline edit before identity, team loss and sign-out. Check affected selectors in the demo and HTTPS journeys. Record outcomes, focused names and speech checks without credentials → evidence/browser.md
- [x] 5.2 [evidence] Repeat A2 with the measurement protocol against the built calls. Include short and long history, scope, all three terms, comparison calls, executed plans, bytes, saturation, reads caused by wake-ups, competing reads, cleanup and any capacity decision. Run fresh control and five-search cases with the same SR1 to SR5 schedule: independent 0 to 1,000 ms incident wake and busy draws, immediate Alerts. Apply the unchanged pass rule in design.md to these runs only, not the pre-#204 results. Repeat a failed run once on a quiet computer. Stop for the owner if the search case still fails. Update measured limitations in the guide and release note. Recount the actual diff. No timing assertion in CI → evidence/measurements.md
- [x] 5.3 [evidence] Verify the approved hashes. Capture the first-change pictures under the binding rules in design.md, both themes, all folds, 200% and short screens. Include the four held-kept cases without the extra heading and a separate reviewer capture of a draft with Show changes. Make one pair per drawn screen outside Git, drawing left and build right. Record hashes, dimensions, alignment, contrast, focus and every difference. Have the reviewer inspect the pairs. Fix each difference or obtain the owner's individual acceptance before a walk or PR → evidence/visual-review.md
