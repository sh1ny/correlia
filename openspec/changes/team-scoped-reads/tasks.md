# Tasks

## Test map

The coordinator runs the independent Opus 5.6 review. Round one returned APPROVE_WITH_CHANGES. The selected query exceeded 250 ms on mixed history. Wait for the owner’s decision on that result, round two and approval of the plan, drawing and build. Green means existing behaviour, not a run in this planning step. First demonstrate each red failure. Mark it green only after its assertions pass.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| team-access → One incident access decision | TA1 Opposite roles | `correlia_server/test/db/team_access_test.dart` | `TA1 Opposite roles` | green |
| team-access → One incident access decision | TA2 Many memberships | `correlia_server/test/db/team_access_test.dart` | `TA2 Many memberships` | green |
| team-access → One incident access decision | TA3 No caller bypass | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `TA3 No caller bypass` | green |
| team-access → Alert visibility follows crossed teams | TR1 Past teams win | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR1 Past teams win` | red |
| team-access → Alert visibility follows crossed teams | TR2 Crossing changes access | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR2 Crossing changes access` | red |
| team-access → Alert visibility follows crossed teams | TR3 Registered key | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR3 Registered key` | red |
| team-access → Alert visibility follows crossed teams | TR4 Empty upgrade | `correlia_server/test/db/team_access_schema_test.dart` | `TR4 Empty upgrade` | red |
| call-access → Admission does not grant every row | TR5 Same session across a grant change | `correlia_server/test/db/incident_console_feed_test.dart` (held read), `correlia_server/test/e2e/team_access_e2e_test.dart` (committed changes) | `TR5 Same session across a grant change` | red |
| call-access → Admission does not grant every row | TR6 Refusing check | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR6 Refusing check` | red |
| call-access → Admission does not grant every row | TR7 Separate roles | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR7 Separate roles` | red |
| call-access → Admission does not grant every row | TR8 Active caller required | `correlia_server/test/db/incident_console_feed_test.dart` | `TR8 Active caller required` | red |
| change-feed → Only readable rows enter snapshots | TR9 Four incident totals | `correlia_server/test/db/incident_console_feed_test.dart` | `TR9 Four incident totals` | red |
| change-feed → Only readable rows enter snapshots | TR10 Empty and partial windows | `correlia_server/test/db/incident_console_feed_test.dart` | `TR10 Empty and partial windows` | red |
| change-feed → Only readable rows enter snapshots | TR11 Omitted alerts | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR11 Omitted alerts` | red |
| change-feed → A member page belongs to its parent | TR12 Hidden equals absent | `correlia_server/test/db/incident_console_members_test.dart` | `TR12 Hidden equals absent` | red |
| change-feed → A member page belongs to its parent | TR13 Syntax does not probe | `correlia_server/test/db/incident_console_members_test.dart` | `TR13 Syntax does not probe` | green |
| change-feed → A member page belongs to its parent | TR14 Parent defines membership | `correlia_server/test/db/incident_console_members_test.dart` | `TR14 Parent defines membership` | red |
| change-feed → Inaccessible references disclose only link existence | TR16 Hidden and visible links | `correlia_server/test/db/incident_console_members_test.dart` | `TR16 Hidden and visible links` | red |
| change-feed → Inaccessible references disclose only link existence | TR17 Mask history at source | `correlia_server/test/db/incident_console_feed_test.dart` | `TR17 Mask history at source` | red |
| change-feed → Inaccessible references disclose only link existence | TR18 Other placements and moves | `correlia_server/test/db/incident_console_members_test.dart` | `TR18 Other placements and moves` | red |
| change-feed → Inaccessible references disclose only link existence | TR19 Combined relation budget | `correlia_server/test/db/incident_console_members_test.dart` | `TR19 Combined relation budget` | red |
| change-feed → Inaccessible references disclose only link existence | TR20 No inferred link | `correlia_server/test/db/incident_console_members_test.dart` | `TR20 No inferred link` | red |
| operator-console → Show only accessible snapshot and detail facts | TR21 Only hidden links | `correlia_flutter/test/incident_console_test.dart` | `TR21 Only hidden links` | red |
| operator-console → Show only accessible snapshot and detail facts | TR22 Mixed and replaced links | `correlia_flutter/test/incident_console_test.dart` | `TR22 Mixed and replaced links` | red |
| operator-console → Show only accessible snapshot and detail facts | TR23 Neutral history | `correlia_flutter/test/incident_console_test.dart` | `TR23 Neutral history` | red |
| operator-console → Show only accessible snapshot and detail facts | TR24 Page ownership | `correlia_flutter/test/incident_feed_controller_test.dart` | `TR24 Page ownership` | red |
| rule-simulator → Authorize stored candidates before selection | TR26 Alert over event | `correlia_server/test/db/rule_simulator_test.dart` | `TR26 Alert over event` | red |
| rule-simulator → Authorize stored candidates before selection | TR27 Event only | `correlia_server/test/db/rule_simulator_test.dart` | `TR27 Event only` | red |
| rule-simulator → Authorize stored candidates before selection | TR28 Escaped zero | `correlia_server/test/db/rule_simulator_test.dart` | `TR28 Escaped zero` | red |
| rule-simulator → Authorize stored candidates before selection | TR29 Disposition order | `correlia_server/test/db/rule_simulator_test.dart` | `TR29 Disposition order` | red |
| rule-simulator → Authorize stored candidates before selection | TR30 No diagnostic oracle | `correlia_server/test/db/rule_simulator_rpc_test.dart` | `TR30 No diagnostic oracle` | red |
| rule-simulator → Authorize stored candidates before selection | TR31 Internal notices | `correlia_server/test/db/rule_simulator_rpc_test.dart` | `TR31 Internal notices` | red |

## Size and checks

14 tasks in five groups. Five existing specs, none new. The four projected deltas alone contradict the explicit eight-call limit in `team-access`. Its correction carries TA1 to TA3, giving 32 scenarios, 28 red and four green. The limit is more than three **new** capabilities. No split recommended. Separating the predicate from its readers would leave the access contract inconsistent.

| Group and estimate basis | Code | Tests before allowance |
|---|---:|---:|
| Step 28, shared context, alert snapshot. Reuse 2b predicates, fixtures and the 228-line change-feed harness. | 174 | 300 |
| Snapshot and details. Modify the 348-line incident reader and 410-line member reader, not the writer. Reuse one window and unchanged actor projection. | 182 | 340 |
| Stored lookup. Keep the 247-line lookup's decode path and the existing 1,339-line database and 585-line RPC harnesses. | 95 | 225 |
| Generated reply inputs and Flutter. Two bits, panel propagation, status, grouping, departure, dated wording, semantics and width boundaries. Reuse icons and adjust both namespace checks. | 140 | 300 |
| Real calls. Reuse the team fixture, admission and override, no new server. | 35 | 165 |
| Total | 626 | 1,330 |

Tests with a 70% allowance: 2,261. Hand-written total: 2,887 changed lines including fixture changes. Allow 100 generated lines for two fields in server and client constructors, copy, read and serialization. No generated migration. Allow 1,200 planning and documentation lines including probe, measurement, review, ADR, guide, release text and synced specs. At 38 bytes per code line, 36 per test line, 52 per generated line and 120 per planning line, plus 30 kB context and rounding, allow 285 kB and 112,000 review tokens at 3.3 bytes per token plus 25,000. Stop for the owner above 20 tasks, eight groups, 4,000 hand-written lines, 1 MB, 250,000 tokens or 50% growth. If necessary split stored simulation into a separate change before live views, keeping creation disabled.

Use the existing tagged embedded Postgres and HTTP fixtures. Each test must pass alone in either shard. Reuse `test/support/team_fixture.dart`. Use made-up data and shipped schema, never prose. Compare visible, absent and inaccessible controls using an independent expected table. Use barriers, injected clocks, statement counts and outcomes, not elapsed time, sleeps or retries. Run via mise. Paths below are relative to `correlia_server/` unless qualified.

## 1. Share read access and scope Alerts

- [ ] 1.1 Record C1, C2 and C3 in ADR 0057 and `openspec/architecture.md` as described in design. Keep 0055 and 0056 and the two installation paths. Correct the stale Purpose of `openspec/specs/team-access/spec.md` directly during apply. Sync its changed requirement at archive.
- [ ] 1.2 Write TR4 against a populated step-27 database and fresh install. Prove the slot is absent first. Add step 28 and register it without an incident index. Check atomic failure, restart, repair preservation, null old and new keys, unknown fixture key, unchanged alert facts, and the existing schema, alert-state and incident upgrade cases. Update both schema expectations at `tool/evaluation/test/lifecycle_test.dart:82,168` from 27 to 28 for CI. Turn TR4 green.
- [ ] 1.3 Add TR1 to TR3 and TR11 with visible and missing controls, differing roles, multiple placements, a below-threshold crossing without an alert update, label registration and empty registry. Demonstrate the unfiltered snapshot fails. Reuse the existing override and seed actual people for direct `FeedReader` callers, including `test/db/matcher_pipeline_test.dart:294`. Run that file. Test that team count does not change statement count.
- [ ] 1.4 Implement D1 to D3 in `TeamAccess`, runtime, endpoint and snapshot query. Join firing alerts before grouping snapshot placements as in `measurement.md`. Keep departed evidence (TR1), count each firing alert once (TR11) and retain resolved alert checks in simulation (TR26). No registry shortcut or index. Preserve the global watermark and the separate feed method. Run TR1 to TR3, TR11, TA1 to TA3 and `test/db/change_feed_test.dart`, `test/db/feed_watermark_test.dart` and `test/e2e/live_feed_e2e_test.dart`. Compare return fields and order without teams. Turn the four new rows green.
## 2. Scope incidents and every member reference

- [ ] 2.1 Write TR9, TR10 and TR17 before changing the snapshot. Include ties, an entirely hidden window, member counts and an unreadable newer incident that affects reopen eligibility. Pass the request identity across the internal-session boundary. Scope counts, both windows, selected details and history together. Run the feed file including CF4 to CF13 and existing actor cases. Check shared feed entries and off-window updates, plus unchanged snapshot and feed results without teams. Turn these rows green.
- [ ] 2.2 Keep TR13 green alongside CF16 and CF20 to CF24. Write failing TR12, TR14, TR16 and TR18 to TR20 for first and later pages, revoked access, empty and link-only refresh, exclusions, stale boundaries, mixed links, a moved member, no links and 16,384 versus 16,385 visible references. Include 16,385 hidden links and hidden pairs ahead of readable ones. Compare whole serialized replies and absence of peer facts, not just row lengths.
- [ ] 2.3 Implement the parent gate, peer filtering, history projection, combined probe and D5 reply fields for both endpoints. Regenerate server and client together. Run all group 2 rows, `test/db/incident_console_history_test.dart`, `test/db/incident_console_read_budget_test.dart`, `test/unit/feed/incident_member_projection_test.dart` and `test/e2e/incident_console_e2e_test.dart`. Retain CF14 to CF28 paging and budget cases. Verify no membership writer lock or extra query per row. Turn remaining group 2 rows green.

## 3. Authorize stored simulation

- [ ] 3.1 Write TR26 to TR31 first. Use the existing raw batch, changed pin, missing evidence, disposition and query-client fixtures. Include a literal backslash pair, odd and even runs before u0000, genuine escaped NUL in another field, a readable sibling and exact wrong-key controls. Check the complete failure and absence of downstream reads and external work.
- [ ] 3.2 Implement D6 and carry C4 at `lookupStoredEvent`. Supply callers and run `test/db/duplicate_order_test.dart:149` as an installation operator and `test/db/output_pressure_test.dart:1558` as admin to retain `raw_unavailable`. Keep pasted validation, installation role, pinned decode, ambiguity, preview and read-only behaviour. Run both simulator files, `test/db/simulate_cli_test.dart` and `test/unit/simulator/kept_member_test.dart`. Compare CLI diagnostics for missing and hidden keys and the admin notice control. Turn TR26 to TR31 green.

## 4. Present restricted history

- [ ] 4.1 Add failing TR21 to TR24 to the Flutter tests. Use fixed local times for today, another day and missing time. Check exact visible and accessible text, icon, focus, navigation and no duplicate announcement. Cover hidden-only, mixed, visible-only and removed links, loading, rebase, omitted refresh, stale replies and failed retry. Include readable and hidden incoming merges, hidden split origin, namespace and source suffixes, legacy missing times, enlarged text and widths 390, 699, 700, 1,000 and 1,001. Check Alerts counts with its existing controller tests.
- [ ] 4.2 Carry the flag with accepted relations. Update `incidentStatus` and `incidentExplanation` in `incident_words.dart` for neutral closure and open split before the cap branch. In `incident_widgets.dart`, pass the bit to `_OpeningGrouping`, add the final plain Related line in `_statusFacts` and suppress absent departure content in `_MemberRow`. Keep `_statusIcon`, member state and Also in unchanged. In `incident_list_page.dart:338,781` exclude `admissionEnd='split'` as well as a visible origin in `_updateNamespaceLabels` and `distinguishNamespace`. Test both sides of UI37 with a hidden origin. Run the mapped cases plus `correlia_flutter/test/incident_namespace_test.dart` and `correlia_flutter/test/alert_feed_controller_test.dart`. Check the approved hashes manually. Capture planned-left, built-right images with matching data, both themes, admin and member states at 1,440 and 390, plus mixed links at 1,001, 1,050 and 1,100. Fix or obtain owner approval for each difference before the walk or PR. Turn TR21 to TR24 green.

## 5. Prove the boundary and describe the release

- [ ] 5.1 Hold TR5 only in a database test inside `IncidentReadBudget.run` with `elapsedForTest` as in CF25 and CF26. Acquire the snapshot, commit a grant change elsewhere and release by barrier. For TR8 pass the just-removed person’s identity to the reader. Through real calls check TR5 only before and after committed grant changes with the same session, including another process. Exercise TR6 and TR7 with the override, an admitted admin and opposite roles. Never hold a real RPC against its deadline.
- [ ] 5.2 Complete the five call paths and verify TR5 to TR8, TA3, `test/e2e/call_access_e2e_test.dart`, `test/db/sign_in_registry_test.dart` and `test/e2e/incident_operator_delivery_e2e_test.dart`. Compare status, body, counts, cursor shape and absence of effects. Keep admission before validation, admin-only failed work, operator-only notes, current process and HTTPS checks. No creation call or live isolation assertion. Turn remaining rows green.
- [ ] 5.3 Update `docs/console-feed.md`, `docs/sign-in.md`, `docs/ingest-pipeline.md` including repair preservation, and `changes/0.1.0.md`. State the internal-notice error change, legacy departure display fix, no backfill, empty registry, manual-seeding risk and remaining feed gaps. Do not claim team isolation, SEC-7 or concealment of merges, moves, movement counts, actor names in replies, other team claims, transaction activity or local times. Check generated output with `mise exec -- dart run tool/bin/tool.dart generated` and validate the change strictly. Recount the full diff and verify every scenario has a passing test.
