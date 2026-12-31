# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| incident-list-query → Share the incident criteria without widening them | IQ5 Canonical address | `correlia_flutter/test/console_shell_test.dart` | `IQ5 Canonical address` | green |
| incident-list-query → Share the incident criteria without widening them | IQ6 No partial parse | `correlia_flutter/test/console_shell_test.dart` | `IQ6 No partial parse` | red |
| incident-list-query → Share the incident criteria without widening them | SG1 A link keeps its meaning | `correlia_flutter/test/console_shell_test.dart` | `SG1 A link keeps its meaning` | red |
| incident-list-query → Find literal text and opening instants before the cut | SG2 Literal text and departed alerts | `correlia_server/test/db/incident_console_feed_test.dart` | `SG2 Literal text and departed alerts` | red |
| incident-list-query → Find literal text and opening instants before the cut | SG3 A field is not a document | `correlia_server/test/db/incident_console_feed_test.dart` | `SG3 A field is not a document` | red |
| incident-list-query → Find literal text and opening instants before the cut | SG4 Exact opening bounds | `correlia_server/test/db/incident_console_feed_test.dart` | `SG4 Exact opening bounds` | red |
| incident-list-query → Group only the chosen open incidents | SG5 One assignment per incident | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_flutter/test/incident_console_test.dart` | `SG5 One assignment per incident` | red |
| incident-list-query → Group only the chosen open incidents | SG6 A group spans or misses the cut | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_flutter/test/incident_console_test.dart` | `SG6 A group spans or misses the cut` | red |
| change-feed → Return search evidence only for the selected window | SG7 A scoped window without an event | `correlia_server/test/db/incident_console_feed_test.dart` | `SG7 A scoped window without an event` | red |
| change-feed → Return search evidence only for the selected window | SG8 No hidden influence | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_server/test/e2e/call_access_e2e_test.dart` | `SG8 No hidden influence` | red |
| change-feed → Return search evidence only for the selected window | SG9 ID-5 before list work | `correlia_server/test/e2e/call_access_e2e_test.dart` | `SG9 ID-5 before list work` | red |
| change-feed → Return search evidence only for the selected window | SG10 Mixed clients and servers | `correlia_server/test/e2e/call_access_e2e_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG10 Mixed clients and servers` | red |
| change-feed → Return search evidence only for the selected window | SG11 Quiet and saturated searches | `correlia_server/test/db/incident_console_read_budget_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG11 Quiet and saturated searches` | red |
| operator-console → Navigate between live read-only console lists | UI1 switch tabs and return to the same place | `correlia_flutter/test/console_shell_test.dart` | `UI1 navigation preserves both live lists` | green |
| operator-console → Navigate between live read-only console lists | UI2 direct navigation and the existing alert list | `correlia_flutter/test/console_shell_test.dart` | `ui2_direct_navigation_and_the_existing_alert_list` | green |
| operator-console → Show hidden groups without changing list navigation | UI21 hidden counts have their own placement and grammar | `correlia_flutter/test/incident_console_test.dart` | `ui21_hidden_counts_have_their_own_placement_and_grammar` | green |
| operator-console → Show hidden groups without changing list navigation | UI22 an uncrossed group becomes listed | `correlia_flutter/test/incident_console_test.dart` | `ui22_an_uncrossed_group_becomes_listed` | green |
| operator-console → Show hidden groups without changing list navigation | UI23 first appearance and last removal respect the reader | `correlia_flutter/test/incident_console_test.dart` | `ui23_first_appearance_and_last_removal_respect_the_reader` | green |
| operator-console → Show hidden groups without changing list navigation | UI24 resolve and reopen transfer both numbers together | `correlia_flutter/test/incident_console_test.dart` | `ui24_resolve_and_reopen_transfer_both_numbers_together` | green |
| operator-console → Submit a search or range without sending drafts | SG12 Draft, submit and clear | `correlia_flutter/test/console_shell_test.dart` | `SG12 Draft, submit and clear` | red |
| operator-console → Submit a search or range without sending drafts | SG13 Local time and correction | `correlia_flutter/test/console_shell_test.dart` | `SG13 Local time and correction` | red |
| operator-console → Submit a search or range without sending drafts | SG14 A broken time link | `correlia_flutter/test/console_shell_test.dart` | `SG14 A broken time link` | red |
| operator-console → Read grouped live results at every width | SG15 Operate the controls | `correlia_flutter/test/incident_console_test.dart` | `SG15 Operate the controls` | red |
| operator-console → Read grouped live results at every width | SG16 Empty and partial groups | `correlia_flutter/test/incident_console_test.dart` | `SG16 Empty and partial groups` | red |
| operator-console → Read grouped live results at every width | SG17 Groups change while reading | `correlia_flutter/test/incident_console_test.dart` | `SG17 Groups change while reading` | red |
| operator-console → Read grouped live results at every width | SG18 Busy, offline and lost access | `correlia_flutter/test/console_shell_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG18 Busy, offline and lost access` | red |

Draft for the coordinator's review after the drawing. No review has run. The coordinator owns the FULL gate and at most two rounds. Do not apply until the owner settles the input and approves the drawing and plan, the load question is closed, the review passes and the owner authorizes the build. Pin the drawing and revise the scenarios and test map to match the answers first.

Green means existing coverage to rerun, not a test run during planning. For two files use the same test name on each side and mark green only when both pass. Start new behavior red. Reuse the access tables, shared fakes, clock and fixtures. Use independent synthetic cases, barriers and one injected clock per case. No sleeps, speed gates, prose inputs or new harness. Use mise and the skills in the Dart and Flutter section of AGENTS.md. Recount additions and deletions at each group. Tick only verified tasks and commit only a complete group with its evidence.

For specwright#395 the three MODIFIED descriptions were counted separately from the heading and scenarios: 494 characters for the address, 265 for navigation and 482 for hidden groups. All fit 500. Repeat after any amendment.

## 1. Search the readable set and count groups

- [ ] 1.1 Cover SG2 through SG8 in the existing database tests. Extend IQ1 to IQ4, IQ7 and IQ9 fixtures with past and missing alerts, multiple placements, literal punctuation, Unicode lengths, direct versus summary priority, local and hidden facts, exact boundaries, crossed status, all three orders, ties, equal-version changes and 499/500/501 cuts. Use a concurrent commit barrier and assert actual numbers, returned maps and ledger equality. Start the new cases red.
- [ ] 1.2 Add the server halves of SG8 to SG11 to IQ8, IQ10 and CF25/26. Submit raw and generated calls as viewer, operator, admin, outsider, anonymous, removed, revoked and deny-all. Check typed HTTP 400 before budget admission, invalid enums, priority, no echo, old requests, empty pages and the injected deadline. Keep the access inventory unchanged.
- [ ] 1.3 Extend the existing query, snapshot and view with the fields in D4. Generate both clients and helpers with mise. Verify no migration and no new method. Reuse EventTimestamp and IncidentConsoleException in both admitted calls. Pass SG9 and the old-request cases including direct naive filters, both bounds and exact fractional precision.
- [ ] 1.4 Implement the scoped selection, C2 and C3 evidence without an extra lookup. Pass the server cases of SG2 to SG11, IQ1 to IQ4 and IQ7 to IQ10, CF4 to CF7, CF25/26, TR9 to TR14 and LV6/7. Verify no summary work without text, no lookup per team or incident and no repeated scan for counts. Update the query and error contract in docs/console-feed.md against the wire examples.

## 2. Carry only the applied query through history and recovery

- [ ] 2.1 Write SG1, SG10, SG11, SG14 and SG18 boundary cases. Replace the obsolete q=text rejection in console_shell_test.dart:2529. Exercise received and emitted URIs, sign-in, two windows with different offsets, duplicate decoded keys, invalid UTF-8, an old window with both counts, off-tab ticks, delayed snapshot, feed, panels, retry and A/B/A with completers. Check phase, badge, request count, stamp and stale effects.
- [ ] 2.2 Extend incident_query.dart and the existing router for C1, precise UTC conversion and structural versus correctable errors. Check the same valid and invalid vectors as SG4/9, including gap and fold offsets and retained nanos. Pass IQ5, IQ6, SG1, the routing half of SG14, UI1/2, IQ14 and CS13/14. Prove Back and Forward do not push even on a reordered, defaulted or offset link. Document sharing and sign-out in correlia_flutter/README.md and docs/sign-in.md.
- [ ] 2.3 Extend the existing controller response check before any page effect. Route field errors to correction without retry. Preserve identity-before-recovery, stale revision rejection and C's badge and phase rules. Pass SG10/11, controller SG18, IQ8/15/17, UI25 to UI28, UI33 and LV10 to LV13. Check no new stream, timer or read queue and no stale error or namespace side effect.

## 3. Enter text and local time

- [ ] 3.1 Verify A1 against the pinned drawings. Measure actual fonts, targets, margins and longest choices at 680 effective pixels. Add failing SG12 to SG15 cases in the existing shell and list tests. Use one width table for both themes and scales. Include 320, short heights, focus crossing the fold, IME, touch, speech, the local example, every error and the two Berlin clock changes. Stop on a fit or design conflict.
- [ ] 3.2 Extend IncidentControlsState with Search, privacy copy, local From and Until, Apply, Group and generated English labels. Reuse existing menus and scrollable top. Pass SG12/13 and IQ11/13 for explicit submit, unchanged submit, unrelated drafts, Clear, immediate menus, Ended only and the committed address. Confirm no request, URL, log or announcement publishes unsent text.
- [ ] 3.3 Reveal and focus the first bad field on submit, received link and current server rejection. Keep the old result only on an invalid draft. Pass SG14/15, IQ6, IQ15 and UI29 to UI31. Check actual keyboard traversal in both directions, folded disclosure counts, clear focus, resizing, full applied values, speech and reduced motion. Verify SG18's shell behavior through real controls.

Recount after group 3. Expect 2,635 hand-written lines. Report projected overrun before starting placement.

## 4. Place grouped rows and explain matches

- [ ] 4.1 Add SG5/6 and SG16/17 in the list suite. Include a group wholly omitted, only ended omissions, repeated names and missing values, held owner and rank moves, equal-version rename, last match gone, frozen-only group, re-entry and collapse. Check exact visible and spoken notices, anchor, focus and live link targets. Reuse the existing busy, namespace and omission cases.
- [ ] 4.2 Partition the returned open rows in first-seen order and render static headers, count forms and summary reasons. Apply the extended restriction rule across headings, empty states, threshold lines and announcements. Pass SG5/6, SG16, UI3 to UI5, UI21 to UI24, IQ12 and the namespace tests. Confirm full counts without loading member pages and both omission notices in every included section.
- [ ] 4.3 Extend placed identity and movement accounting. Retain the previous grouping only while necessary, preserve keyed focus and skip non-row stops. Pass SG17/18, IQ16/17, UI6 to UI8 and LV11/12 with a selection, pointer timeout, persistent busy states, offline edit, access loss and stale refusal. Check the last expansion can collapse to zero results.
- [ ] 4.4 Update docs/console-feed.md and changes/0.2.0.md with limits, scope, field errors, shared text, old clients, C's ignored keys, the required response check, server-first upgrade, reload and rollback. Verify examples against exercised responses and run scoped analysis, formatting and strict validation. Do not change VERSION or 0.1.0.

## 5. Verify the complete change before a walk or PR

- [ ] 5.1 [evidence] Extend tool/evaluation/test/console_sign_in.mjs for headless Chromium, Firefox and WebKit. Capture the applied link, reload, one-step Back, Forward, Tab and reverse Tab on Incidents, keyboard correction, timezone conversion, offline edit before identity, team loss and sign-out. Check affected selectors in the demo and HTTPS journeys. Record outcomes, focused names and speech checks without credentials → evidence/browser.md
- [ ] 5.2 [evidence] Verify A2 with the measurement protocol against the built calls. Include short and long history, scope, all three terms, comparison calls, executed plans, bytes, saturation, competing reads, cleanup and any capacity decision. Update measured limitations in the guide and release note. Recount the actual diff. No timing assertion in CI → evidence/measurements.md
- [ ] 5.3 [evidence] Verify the approved hashes. Capture every changed state in the drawing matrix, both themes, all folds, 200% and short screens. Make one pair per screen outside Git, drawing left and build right. Record hashes, dimensions, alignment, contrast, focus and every difference. Have the reviewer inspect the pairs. Fix each difference or obtain the owner's individual acceptance before a walk or PR → evidence/visual-review.md
