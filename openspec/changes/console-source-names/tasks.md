# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| source-ingress → Publish an optional source name | SN1 Old inputs and named sources | `correlia_server/test/unit/ingest/source_config_test.dart` | `SN1 Canonical names across input formats` | red |
| source-ingress → Publish an optional source name | SN2 Reject the field without printing the input | `correlia_server/test/unit/ingest/source_config_test.dart` | `SN2 Bounded source name errors` | red |
| source-ingress → Publish an optional source name | SN3 Rename or remove through publication | `correlia_server/test/db/ingest_config_test.dart` | `SN3 Rename and remove without rewriting pins` | red |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | SN4 The previous publisher cannot drop names | `correlia_server/test/db/correlation_publication_test.dart` | `SN4 Publisher 8 cutover` | red |
| change-feed → Resolve source names only for returned IDs | SN5 Alert snapshots and current feed rows | `correlia_server/test/db/team_alert_snapshot_test.dart` | `SN5 Names follow returned alerts` | red |
| change-feed → Resolve source names only for returned IDs | SN6 Incident opening scopes | `correlia_server/test/db/incident_console_feed_test.dart` | `SN6 Active names for authorized opening IDs` | red |
| change-feed → Resolve source names only for returned IDs | SN7 Members follow the readable parent | `correlia_server/test/db/incident_console_members_test.dart` | `SN7 Parent scope controls member names` | red |
| change-feed → Resolve source names only for returned IDs | SN8 Publication between reads | `correlia_server/test/db/incident_console_feed_test.dart` | `SN8 One configuration per read` | red |
| operator-console → Show source IDs without ambiguity on both lists | SN9 Read and copy a named source | `correlia_flutter/test/console_source_display_test.dart` | `SN9 Named source selection and speech` | red |
| operator-console → Show source IDs without ambiguity on both lists | SN10 Match and update names without reviving an alert | `correlia_flutter/test/alert_list_page_test.dart` | `SN10 Equal version rename refilters Alerts` | red |
| operator-console → Distinguish incidents that have the same rule and shared values | SN11 A named opening source is still a scope | `correlia_flutter/test/incident_namespace_test.dart` | `SN11 Named opening scope and refreshed members` | red |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | An older publisher attempts to erase correlation rules | `correlia_server/test/db/correlation_publication_test.dart` | `publisher version three cannot remove correlation` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The previous publisher cannot erase a reopen window | `correlia_server/test/db/correlation_publication_test.dart` | `the_previous_publisher_cannot_erase_a_reopen_window` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The current publisher changes the configuration | `correlia_server/test/db/correlation_publication_test.dart` | `The current publisher changes the configuration` | red |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | A version-5 publisher cannot erase incident subscriptions | `correlia_server/test/db/correlation_publication_test.dart` | `A version-5 publisher cannot erase incident subscriptions` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | AS5 An old publisher cannot erase assignment | `correlia_server/test/db/correlation_publication_test.dart` | `AS5 An old publisher cannot erase assignment` | green |
| operator-console → Show source IDs without ambiguity on both lists | UI36 source IDs are unambiguous and findable | `correlia_flutter/test/console_source_display_test.dart` | `ui36_source_ids_are_unambiguous_and_findable` (seven cases: suffix/search, breakpoint/fallback, keyboard, collision, late response, exact clipboard, reading position) | green |
| operator-console → Distinguish incidents that have the same rule and shared values | UI37 look-alike labels follow the displayed rows | `correlia_flutter/test/incident_namespace_test.dart` | `ui37_look_alike_labels_follow_displayed_rows`, `ui37 reserves the values before placing a short label` | green |
| operator-console → Distinguish incidents that have the same rule and shared values | UI38 the explanation names the opening scope and limits ordinary admission | `correlia_flutter/test/incident_namespace_test.dart` | `ui38_explanation_uses_the_opening_namespace` | green |
| operator-console → Distinguish incidents that have the same rule and shared values | UI39 namespace IDs share the source collision rules | `correlia_flutter/test/incident_namespace_test.dart` | `ui39_namespace_ids_share_the_source_collision_rules` | green |

The coordinator requested this draft before the external review. Do not apply it until the coordinator records the review outcome and the owner approves the drawings, part B plan and build. Run new cases red first, then green and update the map. Green rows are existing regression cases, not a claim that planning ran the tests. Use fixture data, real isolated embedded PostgreSQL for database invariants, lock witnesses, completers and injected clocks. No prose inputs, sleeps, retries or elapsed-time assertions. Commit each group only when all its tasks are ticked.

## 1. Publish names safely

- [ ] 1.1 Add SN1 to SN3 to the mapped files. Compare fixed old canonical bytes and hashes in all three formats. Test webhook kinds, streams, omitted and explicit null, disabled, 1/64/65, invalid types, leading and trailing spaces, newline, case duplicates in reverse ID order, UUID and suffix lookalikes, sanitized errors and unchanged pins. Show failures for named input and error paths.
- [ ] 1.2 Add SN4 and update the current-publisher case and AS5 success setup in `correlia_server/test/db/correlation_publication_test.dart:732-805`. Prove 7 currently succeeds. Cover both triggers, empty and populated 29, missing marker, a matching expectation, lock order, failed replacement rollback, concurrent starts, retry and unchanged raw pins. Keep historical cutovers at their own steps.
- [ ] 1.3 Implement D1 and D2 in bootstrap, source parsing, publication and step 30. Update both latest-version checks in `tool/evaluation/test/lifecycle_test.dart:82,168`. Keep processor 3. Pass SN1 to SN4, all five carried publisher cases, bootstrap, publisher version, schema step, incident pipeline upgrade and lifecycle checks. Use only a separate synthetic installation for lifecycle checks.

## 2. Resolve names in authorized reads

- [ ] 2.1 Write failing SN5 to SN8 at the actual read boundaries. Include unauthenticated, unassigned, unknown key, past and current crossed teams, denied fallback, outsider, member, admin and demotion. Check excluded lookahead, off-window updates, mixed peer access, empty refresh, expired members, accept and later pages. Hold a read across publication and check both sides of the commit.
- [ ] 2.2 Add the three nullable fields and regenerate server and client via `mise run generate`. Prove old fixture JSON reads without a name and a pre-change tolerant reader can consume new JSON for all three shapes. Test null and non-null round trips, exact IDs and no extra data on entries. No managed migration. Keep this compatibility coverage with SN8.
- [ ] 2.3 Implement D3 and D4 in both `FeedReader` paths, incident config selection and projection, shared member details and mapping. Exercise same-version rename, explicit disable, absent name, removed source, old snapshots, null and named scope, lowercase UUID versus uppercase legacy text and missing active configuration. Pass SN5 to SN8, LV5 to LV7, TR12 to TR14, change feed, member projection and read budget checks. Verify exact response sets, order and counts, not query time.

## 3. Accept a rename on the next projection

- [ ] 3.1 Add failing SN10 and supporting cases in `correlia_flutter/test/alert_feed_controller_test.dart` and `incident_console_test.dart`. Drive equal, lower, higher, resolved and tombstoned versions, null clearing, a quiet feed until snapshot, a panel safety refresh, frozen departure, late reply after refusal and changed rights on the hidden tab. Check no unsolicited fetch or new activity announcement.
- [ ] 3.2 Implement D5 and case-insensitive local matching in `alert_list_page.dart`. Keep the old combined search intact. Verify summary, severity, full ID, suffix, name fragment, no match and re-match after rename. Pass SN10 and the controller, stamp reset and panel cases without resetting selection or cursor.

## 4. Show the name with its ID

- [ ] 4.1 Add failing SN9 and SN11 with the approved drawing data. Exercise both themes, short and full, cross-tab suffix collision, keyboard focus, tooltip, exact selection, long unbroken names, phone and two-line layouts, 200% text, held labels, frozen members, splits including hidden origin, merge grammar and non-source scopes. Test semantics separately from pixels.
- [ ] 4.2 Extend `ConsoleSourceLabel`, Alerts row speech, member rows, folded distinctions and opening prose using the existing English message generation and shared ID rules. Preserve Also in, Moved to, admission text, generator links, 80 px rule, adjustable row heights and scroll anchors. Pass SN9 and SN11, UI36 to UI39, alert list, incident and shell widget checks.
- [ ] 4.3 Update `docs/ingest-pipeline.md`, `docs/console-feed.md` and `changes/0.2.0.md` per design.md. Explain errors and restart, neutral names, legacy scopes, clients, row refresh, both offline starting points, publisher 8, processor 3 and backup loss. Check the shipped configuration fixture with the parser. Leave `VERSION` and 0.1.0 notes alone.
- [ ] 4.4 Run scoped static analysis, formatting, generated-code checks and strict validation. Reconcile all test map rows with the passing cases. Check both readers and their callers for hidden IDs, stale labels and client compatibility before capturing evidence.

## 5. Browser comparisons and measurements

- [ ] 5.1 [evidence] Use an isolated installation, made-up sources and a headless browser. Record versions, keyboard and screen-reader results, actual clipboard contents, filter, live rename and removal, reconnect, role loss and both lists after sign-out without recording secrets → evidence/browser.md
- [ ] 5.2 [evidence] Record statement counts for both snapshots, both feeds including empty, member page and refresh. Only if an added query proves necessary, compare it locally on identical synthetic 0/64-source fixtures with full windows and pages, never as a CI timing gate. Measure alignment, 4.5:1 text, 3:1 controls and focus, 44 px phone links, scrolling and clipping through 200% → evidence/measurements.md
- [ ] 5.3 [evidence] Verify approval and drawing hashes. Capture every changed state in the design and approved drawing list at matching sizes and data in both themes. Store pairs outside the repository, drawing left and build right. Link each pair with size, hash and every difference fixed or individually accepted before a walk or PR. A reviewer must inspect the pictures → evidence/visual-review.md
