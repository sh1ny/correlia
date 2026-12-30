# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| incident-list-query → Match crossed incidents before limiting | IQ1 Every threshold and status | `correlia_server/test/db/incident_console_feed_test.dart` | `IQ1 Every threshold and status` | red |
| incident-list-query → Match crossed incidents before limiting | IQ2 A match beyond the default window | `correlia_server/test/db/incident_console_feed_test.dart` | `IQ2 A match beyond the default window` | red |
| incident-list-query → Order open matches and fill with ended matches | IQ3 Three orders with ties | `correlia_server/test/db/incident_console_feed_test.dart` | `IQ3 Three orders with ties` | red |
| incident-list-query → Order open matches and fill with ended matches | IQ4 Ended fill and null times | `correlia_server/test/db/incident_console_feed_test.dart` | `IQ4 Ended fill and null times` | red |
| incident-list-query → Share the incident criteria without widening them | IQ5 Canonical address | `correlia_flutter/test/console_shell_test.dart` | `IQ5 Canonical address` | red |
| incident-list-query → Share the incident criteria without widening them | IQ6 No partial parse | `correlia_flutter/test/console_shell_test.dart` | `IQ6 No partial parse` | red |
| change-feed → Capture the incident window and counts together | CF4 both sides of the 500 boundary | `correlia_server/test/db/incident_console_feed_test.dart` | `cf4_both_sides_of_the_500_boundary` | green |
| change-feed → Capture the incident window and counts together | CF5 ordering does not recalculate incident severity | `correlia_server/test/db/incident_console_feed_test.dart` | `cf5_ordering_does_not_recalculate_incident_severity` | green |
| change-feed → Capture the incident window and counts together | CF6 hidden groups are not omitted rows | `correlia_server/test/db/incident_console_feed_test.dart` | `cf6_hidden_groups_are_not_omitted_rows` | green |
| change-feed → Capture the incident window and counts together | CF7 publications without incident activity | `correlia_server/test/db/incident_console_feed_test.dart` | `cf7_publications_without_incident_activity` | green |
| change-feed → Capture the incident window and counts together | IQ7 The window changes but the ledger does not | `correlia_server/test/db/incident_console_feed_test.dart` | `IQ7 The window changes but the ledger does not` | red |
| change-feed → Capture the incident window and counts together | IQ8 Mixed versions and invalid input | `correlia_server/test/e2e/call_access_e2e_test.dart`, `correlia_flutter/test/console_shell_test.dart` | `IQ8 Mixed versions and invalid input` | red |
| team-access → Scope matches and rank before taking a window | IQ9 Hidden competitors | `correlia_server/test/db/incident_console_feed_test.dart` | `IQ9 Hidden competitors` | red |
| team-access → Scope matches and rank before taking a window | IQ10 No second route to data | `correlia_server/test/e2e/call_access_e2e_test.dart` | `IQ10 No second route to data` | red |
| operator-console → Navigate between live read-only console lists | UI1 switch tabs and return to the same place | `correlia_flutter/test/console_shell_test.dart` | `UI1 navigation preserves both live lists` | green |
| operator-console → Navigate between live read-only console lists | UI2 direct navigation and the existing alert list | `correlia_flutter/test/console_shell_test.dart` | `ui2_direct_navigation_and_the_existing_alert_list` | green |
| operator-console → Show the honest incident window and full counts | UI3 first snapshot is pending or empty | `correlia_flutter/test/incident_console_test.dart` | `ui3_first_snapshot_is_pending_or_empty` | green |
| operator-console → Show the honest incident window and full counts | UI4 complete list and no open incident | `correlia_flutter/test/incident_console_test.dart` | `ui4_complete_list_and_no_open_incident` | red |
| operator-console → Show the honest incident window and full counts | UI5 the 500 limit distinguishes omitted open and ended incidents | `correlia_flutter/test/incident_console_test.dart` | `ui5_the_500_limit_distinguishes_omitted_open_and_ended_incidents` | red |
| operator-console → Show hidden groups without changing list navigation | UI21 hidden counts have their own placement and grammar | `correlia_flutter/test/incident_console_test.dart` | `ui21_hidden_counts_have_their_own_placement_and_grammar` | green |
| operator-console → Show hidden groups without changing list navigation | UI22 an uncrossed group becomes listed | `correlia_flutter/test/incident_console_test.dart` | `ui22_an_uncrossed_group_becomes_listed` | green |
| operator-console → Show hidden groups without changing list navigation | UI23 first appearance and last removal respect the reader | `correlia_flutter/test/incident_console_test.dart` | `ui23_first_appearance_and_last_removal_respect_the_reader` | green |
| operator-console → Show hidden groups without changing list navigation | UI24 resolve and reopen transfer both numbers together | `correlia_flutter/test/incident_console_test.dart` | `ui24_resolve_and_reopen_transfer_both_numbers_together` | green |
| operator-console → Operate the incident controls at every width | IQ11 Choices and clear | `correlia_flutter/test/incident_console_test.dart` | `IQ11 Choices and clear` | red |
| operator-console → Operate the incident controls at every width | IQ12 No match or too many | `correlia_flutter/test/incident_console_test.dart` | `IQ12 No match or too many` | red |
| operator-console → Operate the incident controls at every width | IQ13 Fold and use a menu | `correlia_flutter/test/incident_console_test.dart` | `IQ13 Fold and use a menu` | red |
| operator-console → Restore the address without reusing another answer | IQ14 Shared address and history | `correlia_flutter/test/console_shell_test.dart` | `IQ14 Shared address and history` | red |
| operator-console → Restore the address without reusing another answer | IQ15 Late answer and loss of access | `correlia_flutter/test/incident_feed_controller_test.dart`, `correlia_flutter/test/console_shell_test.dart` | `IQ15 Late answer and loss of access` | red |
| operator-console → Hold changes within the same query | IQ16 A row leaves and another arrives | `correlia_flutter/test/incident_console_test.dart` | `IQ16 A row leaves and another arrives` | red |
| operator-console → Hold changes within the same query | IQ17 Offline with a filter | `correlia_flutter/test/incident_feed_controller_test.dart` | `IQ17 Offline with a filter` | red |

The owner approved the drawing and D5 to D9 only. Do not apply until the coordinator records the independent review and obtains the owner's plan and build approvals. Green identifies existing regression coverage, not a run in planning. For two files use the same scenario name for the two sides. Mark green only after both pass.

Read the Dart and Flutter section of AGENTS.md and the matching skills for each group. Use mise and the existing fakes, team fixture and embedded database. Each new case must fail for the specified outcome before its fix. Use barriers, injected clocks, isolated synthetic inputs and independent end-to-end cases. Never test prose or elapsed time. Tick and commit only complete groups.

Planning check for specwright#395: counted each MODIFIED description separately, excluding the heading and scenarios. The change-feed block has 446 characters. The operator-console blocks have 278, 299 and 462 in file order. All four fit 500. Repeat after any amendment.

## 1. Match, rank and count in the incident read

- [ ] 1.1 Before any implementation measure the longest valid combination at 680 effective list px in Flutter's own fonts, including margins, buttons and gaps. If it does not fit, stop and ask the owner. Never change the fold. Record the result with 6.2.

- [ ] 1.2 Add IQ1 through IQ4 and IQ7 red to the existing database suite. Use one table of status and severity combinations, independent expected orders, numeric ties, null times, notes, 499/500/501 boundaries and concurrent handover barriers. Check exact rows, six counts and unchanged activity, not just sizes.
- [ ] 1.3 Add the by-name query model, optional named arguments and nullable result counts. Run `mise run generate`, check both generated clients, endpoint dispatch and test helpers, and confirm no table or migration. Verify old calls still compile.
- [ ] 1.4 Implement D1 and D3 in the existing endpoint and reader. Pass IQ1 to IQ4, IQ7, CF4 to CF7, existing feed handover, projection and budget cases. Document C1 and the typed query, defaults and counts in `docs/console-feed.md`. Check against the exercised wire examples.

## 2. Verify scope and wire compatibility

- [ ] 2.1 Extend the existing grants and raw call fixtures for IQ9, IQ10 and the server half of IQ8. First exercise filtered requests against the earlier contract to expose ignored criteria. Compare viewer, operator, admin, outsider, no session, revoked membership and deny-all. Include hidden peers, empty results, forged data, malformed enums and older payloads. Keep the access inventory unchanged.
- [ ] 2.2 Enforce C3 in both calls and preserve the existing failure codes. Pass IQ9, IQ10 and the server half of IQ8 plus TR5, TR8 to TR10 and LV6 to LV7. Verify the same access query count across team sizes and no returned hidden ID, name or error detail. Document strict decoders and the server-first rollout in `changes/0.2.0.md`.

## 3. Replace only the incident query

- [ ] 3.1 Add controller cases for IQ15 and IQ17 red. Delay snapshot, feed, page, refresh, reconnect and retry with completers. Drive A, B, A, coalescing, a changed stamp and offline edits with the existing fake clock. Test an earlier pair's answer after a new successful query, including obsolete refusal and namespace updates.
- [ ] 3.2 Extend IncidentConsoleApi, its adapter and FakeIncidentApi. Pass the same query to each list call. Reset only incident work on edit, preserving shared IDs, Alerts and D10's last authorized count. Verify IQ15 and IQ17 including zero, offline edit, invalidation and late answers, one drain, unchanged stream and timer counts and recovery during a change.
- [ ] 3.3 Add and pass the client half of IQ8 with old snapshot and feed fixtures, including an ignored sort. Reject nondefault results without both counts before applying updates. Re-run existing access replacement and busy cases. Confirm both halves of IQ8 pass.

## 4. Restore criteria from links and history

- [ ] 4.1 Add IQ5, IQ6, IQ14 and the shell half of IQ15 red. Cover all accepted tokens, explicit defaults, encoded duplicates, bad escapes, extra separators, direct and signed-out entry, stale form completions, hidden tab, reload, history, refusal, expiry and sign-out. Assert exact addresses and request counts.
- [ ] 4.2 Implement C2 in the existing parser, delegate, list links and form callbacks. Carry the last incident URI on Alerts. Gate invalid reads, close menus and reset only changed incident views. Verify IQ5, IQ6, IQ14, IQ15, UI1 and UI2 with the route provider and existing sign-in tests. Document shared link exposure and sign-in in `docs/sign-in.md`.

## 5. Operate the controls and read live results

- [ ] 5.1 Add IQ11 to IQ13 and extend UI4 and UI5 red with shared fixtures, the design width table, short heights, both themes and 200% text. Check rendered behavior and speech, not drawing or documentation files.
- [ ] 5.2 Put the controls in the scrollable top after the heading. Reuse shared menus and English ARB messages. Connect edits to the router. Pass IQ11 and IQ13 including resize with a menu open, clearing, `ended-critical`, the Unknown note, focus, touch, keyboard and reduced motion. Verify UI29 to UI31 and IQ15 with FR2, LV11, LV12 and FR4.
- [ ] 5.3 Add IQ16 red. Drive `held-leave`, mixed moves and exits, `frozen-none`, displacement without filters, re-entry and collapse with selection and an anchor. Verify spoken and visible departure notices, no hidden threshold banner, no false highest claim and no link to a departed incident. Exercise the pointer timeout separately from persistent busy states.
- [ ] 5.4 Implement match totals, notices and empty states. Cover `no-match-all`, two restrictions, each empty section, the Open only footer, no open wording for Ended only, both categories missing and waiting over a limit. Update old frozen and move assertions for actual departures. Pass UI3 to UI8, UI21 to UI24, IQ12, IQ16 and namespace and access regressions. Update `docs/console-feed.md` and `changes/0.2.0.md`. Check examples against fixtures. Run scoped analysis, formatting and strict validation. Leave VERSION and 0.1.0 alone.

## 6. Browser comparisons and local measurements

- [ ] 6.1 [evidence] Extend the existing headless browser flow with real shared entry, reload, Back, Forward, menu closure, reconnect, role loss and sign-out. Check the existing demo, sign-in and HTTPS drivers for affected selectors. Record browser versions, results, focus and accessible names without credentials → evidence/browser.md
- [ ] 6.2 [evidence] On isolated synthetic data repeat the design comparison at 25,000 incidents with the actual bound statements, empty and full windows, long history and full calls. Include statement counts, spread and simultaneous readers, medians, tails, busy replies, plan differences and cleanup. No speed gate. Record the initial 680 px fit and the built result, alignment, contrast, target sizes, clipping and text scale → evidence/measurements.md
- [ ] 6.3 [evidence] Verify approved drawing hashes. Capture every changed state in the design matrix at matching sizes and data in both themes, including enlarged text and folds. Store images outside Git. Index each pair, drawing left and build right, with hashes and differences. Have the reviewer inspect them and fix or obtain individual owner acceptance before any walk or PR → evidence/visual-review.md
