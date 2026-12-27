# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| team-access → One incident access decision | TA1 Opposite roles | `correlia_server/test/db/team_access_test.dart` | `TA1 Opposite roles` | green |
| team-access → One incident access decision | TA2 Many memberships | `correlia_server/test/db/team_access_test.dart` | `TA2 Many memberships` | green |
| team-access → One incident access decision | TA3 No caller bypass | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `TA3 No caller bypass` | green |
| team-access → Alert visibility follows crossed teams | TR1 Past teams win | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR1 Past teams win` | green |
| team-access → Alert visibility follows crossed teams | TR2 Crossing changes access | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR2 Crossing changes access` | green |
| team-access → Alert visibility follows crossed teams | TR3 Registered key | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR3 Registered key` | green |
| team-access → Alert visibility follows crossed teams | TR4 Fresh install and upgrade keep the firing index | `correlia_server/test/db/team_access_schema_test.dart` | `TR4 Fresh install and upgrade keep the firing index` | green |
| call-access → Admission does not grant every row | TR5 Same session across a grant change | `correlia_server/test/db/incident_console_feed_test.dart` (held read), `correlia_server/test/e2e/team_access_e2e_test.dart` (committed changes) | `TR5 Same session across a grant change` | green |
| call-access → Admission does not grant every row | TR6 Refusing check | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR6 Refusing check` | green |
| call-access → Admission does not grant every row | TR7 Separate roles | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR7 Separate roles` | green |
| call-access → Admission does not grant every row | TR8 Active caller required | `correlia_server/test/db/incident_console_feed_test.dart` | `TR8 Active caller required` | green |
| call-access → Admission does not grant every row | LV1 One view per live read | `correlia_server/test/db/incident_console_feed_test.dart` | `LV1 One view per live read` | red |
| call-access → Admission does not grant every row | LV2 No bypass for a live admin | `correlia_server/test/e2e/team_access_e2e_test.dart` | `LV2 No bypass for a live admin` | red |
| change-feed → Feed reads only below the watermark | UI-3a a late-committing transaction is never skipped | `correlia_server/test/db/change_feed_test.dart` | `ui_3a_late_committing_transaction_never_skipped` | green |
| change-feed → Feed reads only below the watermark | Page limit | `correlia_server/test/db/change_feed_test.dart` | `page_limit` | green |
| change-feed → Snapshot and feed handover | Change committed during the snapshot | `correlia_server/test/db/change_feed_test.dart` | `change_committed_during_snapshot` | green |
| change-feed → Snapshot and feed handover | Repeated change in snapshot and feed | `correlia_server/test/db/change_feed_test.dart` | `repeated_change_in_snapshot_and_feed` | green |
| change-feed → Only readable rows enter snapshots | TR9 Four incident totals | `correlia_server/test/db/incident_console_feed_test.dart` | `TR9 Four incident totals` | green |
| change-feed → Only readable rows enter snapshots | TR10 Empty and partial windows | `correlia_server/test/db/incident_console_feed_test.dart` | `TR10 Empty and partial windows` | green |
| change-feed → Only readable rows enter snapshots | TR11 Omitted alerts | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR11 Omitted alerts` | green |
| change-feed → Follow incident changes without splitting the current view | CF8 commits during snapshot handover and pagination are not lost | `correlia_server/test/db/incident_console_feed_test.dart` | `cf8_commits_during_snapshot_handover_and_pagination_are_not_lost` | green |
| change-feed → Follow incident changes without splitting the current view | CF9 count-only changes move together | `correlia_server/test/db/incident_console_feed_test.dart` | `cf9_count_only_changes_move_together` | green |
| change-feed → Follow incident changes without splitting the current view | CF10 boundary replacements need no client guess | `correlia_server/test/db/incident_console_feed_test.dart` | `cf10_boundary_replacements_need_no_client_guess` | green |
| change-feed → Follow incident changes without splitting the current view | CF11 cursor rejection and stopped watermark | `correlia_server/test/db/incident_console_feed_test.dart` | `cf11_cursor_rejection_and_stopped_watermark` | green |
| change-feed → Follow incident changes without splitting the current view | CF12 visible chronology excludes notes | `correlia_server/test/db/incident_console_feed_test.dart` | `cf12_visible_chronology_excludes_notes` | green |
| change-feed → Follow incident changes without splitting the current view | CF13 one read sees both sides of a move | `correlia_server/test/db/incident_console_feed_test.dart` | `cf13_one_read_sees_both_sides_of_a_move` | green |
| change-feed → Follow incident changes without splitting the current view | CF27 projection changes without an incident version step | `correlia_server/test/db/incident_console_feed_test.dart` | `cf27_projection_changes_without_an_incident_version_step` | green |
| change-feed → Page only eligible activity | LV3 Hidden gaps and a full final page | `correlia_server/test/db/change_feed_test.dart` | `LV3 Hidden gaps and a full final page` | red |
| change-feed → Page only eligible activity | LV4 A blocker and a quiet team | `correlia_server/test/db/change_feed_test.dart` | `LV4 A blocker and a quiet team` | red |
| change-feed → Live projections respect the parent and peer | LV5 Historical alert, current rights | `correlia_server/test/db/team_alert_snapshot_test.dart` | `LV5 Historical alert, current rights` | red |
| change-feed → Live projections respect the parent and peer | LV6 Incident activity and private notes | `correlia_server/test/db/incident_console_feed_test.dart` | `LV6 Incident activity and private notes` | red |
| change-feed → Live projections respect the parent and peer | LV7 A hidden end of a link or move | `correlia_server/test/db/incident_console_feed_test.dart` | `LV7 A hidden end of a link or move` | red |
| change-feed → Live projections respect the parent and peer | LV8 Operational notices without teams | `correlia_server/test/e2e/team_access_e2e_test.dart` | `LV8 Operational notices without teams` | red |
| change-feed → List responses identify the rights used | LV9 Stable across calls and processes | `correlia_server/test/db/change_feed_test.dart` | `LV9 Stable across calls and processes` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI25 connection loss and recovery preserve the view | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui25_connection_loss_and_recovery_preserve_the_view` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI26 show held-back delay only for quiet Alerts reads | `correlia_flutter/test/alert_feed_controller_test.dart` | `ui26_show_held_back_delay_only_for_quiet_alerts_reads` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI27 refusal clears the whole console session | `correlia_flutter/test/console_shell_test.dart` | `ui27_refusal_clears_the_whole_console_session` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI28 server errors do not look like denied access | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui28_server_errors_do_not_look_like_denied_access` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI32 a first transport failure is offline rather than a server error | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui32_a_first_transport_failure_is_offline_rather_than_a_server_error` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI33 busy incident reads do not clear a list | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui33_busy_incident_reads_do_not_clear_a_list` | green |
| operator-console → Distinguish stale data, denied access and server failures | CS16 Session ends during use | `correlia_flutter/test/console_shell_test.dart` | `either list can end the session for both: $place` | green |
| operator-console → Replace both lists when rights change | LV10 Old cursors cannot hide a grant | `correlia_flutter/test/console_shell_test.dart` | `LV10 Old cursors cannot hide a grant` | red |
| operator-console → Replace both lists when rights change | LV11 No frozen exception | `correlia_flutter/test/console_shell_test.dart` | `LV11 No frozen exception` | red |
| operator-console → Replace both lists when rights change | LV12 Late replies and refusals | `correlia_flutter/test/console_shell_test.dart` | `LV12 Late replies and refusals` | red |
| operator-console → Replace both lists when rights change | LV13 Reconnect after a change | `correlia_flutter/test/console_shell_test.dart` | `LV13 Reconnect after a change` | red |
| operator-console → Recheck the firing set without an alert event | LV14 Silent gains and losses | `correlia_flutter/test/alert_feed_controller_test.dart` | `LV14 Silent gains and losses` | red |
| operator-console → Recheck the firing set without an alert event | LV15 Two quiet replacements | `correlia_flutter/test/alert_feed_controller_test.dart` | `LV15 Two quiet replacements` | red |

Draft for the coordinator's independent review. No apply until that review and the owner's plan and build approvals. Green means existing coverage on main, not a test run during planning. Red means prove the failure before implementing the behavior, then run the mapped test and turn it green. Rerun carried green rows with their groups. Use isolated fixtures, both visible and missing controls, injected clocks, barriers and one generous hang guard. Never time the runner, sleep to order work or test prose.

## Size

12 tasks in four groups. Four existing specs, none new. 47 scenarios, 16 red and 31 carried green. Recount against `69e2d6d9`:

| Work and reuse | Code | Tests before allowance |
|---|---:|---:|
| Reader stamp, three wire inputs and fixtures. Reuse 178 lines of team access and existing generated types | 70 | 155 |
| SQL, paging, peer masking and direct callers. Change the 172-line alert reader and the page in the 388-line incident reader, not the current projection. Reuse 233, 911 and 273 lines of database harnesses | 205 | 595 |
| Keyed reset, session and two controllers. Reuse the 1,434-line shell tests and current refusal path | 145 | 365 |
| Due reload, comparison and recovery. Reuse the 368 and 844-line controllers and 363 and 532-line controller test files | 140 | 255 |
| Total | 560 | 1,370 |

Allow 70% more tests, including changes to old fixtures: 2,329 test lines, 2,889 hand-written total. Allow 120 generated lines for three fields on two sides, no migration, and 1,450 planning and documentation lines including SQL, review, synced specs, ADR and guides. At 38, 36, 52 and 120 bytes per line respectively plus 30 kB context, round up to 316 kB and 121,000 review tokens at 3.3 bytes per token plus 25,000. No split. Stop for the owner above 20 tasks, eight groups, 4,000 hand-written lines, 1 MB, 250,000 tokens or 50% growth. If needed, split after group 2 with team creation still disabled and no claim of live revocation.

## 1. Identify the rights behind a list

- [ ] 1.1 Record ADR 0058 and C1 to C3, update the architecture sections and index named in the design. Check the superseded clauses against 0017 and 0048. Write LV9 against serialized replies first and show the missing stamp, including an empty reply and reordered keys with punctuation. Verify two processes agree through the existing team access fixture.
- [ ] 1.2 Implement D3's list-only projection in `TeamReader` and `ReadScope`. Add the three response fields, regenerate server and client and thread the required authenticated reader through `FeedReader.feed`, endpoint and direct test callers. Check LV9, TA1 to TA3, TR1 to TR4 and TR8. Confirm non-list reads do not aggregate memberships and generation adds no migration. Document the field and rollout in `docs/console-feed.md`.

## 2. Scope the two feed pages

- [ ] 2.1 Write LV1 to LV4 with independent commits, including full and short final pages, same-transaction boundaries, released and late blockers, inaccessible probes, spoofed positions, empty windows, current inactive identities and an injected `NoAccess`. Verify failures on both feeds. Pause at a database barrier with the incident budget's replaced clock, never across a live two-second RPC deadline. Use real calls for the committed transitions and refusal.
- [ ] 2.2 Write LV5 to LV8 and verify the leaks before fixing them. Include previous placements, resolution, absent and uncrossed parents, current row newer than the event, lookahead-only rows, hidden-only links, both sides of moves, visible peer controls, a note body sentinel and every operational pair listed in the design. Assert on serialized answers, including `window` and `updates`. Check admin and non-admin behavior with no teams.
- [ ] 2.3 Implement D1 and D2 on both readers. Keep the existing `_view` and feed-independent watermark poll. Supply real parent rows in `feed_watermark_test.dart` (IDs 1 and 42), `incident_operator_race_e2e_test.dart` (90001), CF11 and any other orphan activity fixtures. Give CF8's `linked` a real readable peer. Assert the blocker boundary, not equality to an earlier unrelated xmin. Use an admin for the positive matcher assertions in `matcher_pipeline_test.dart` and retain a viewer negative control. Check LV1 to LV8 and all carried change-feed and call-access rows.
- [ ] 2.4 Run the affected DB files plus the existing live feed, incident console, rollback race, Icinga secrets, team access and call access e2e files. Check that `readable_feed.dart` is used only to await activity eligible on that feed. Confirm `NoAccess` reaches both endpoints and a global wake still contains no fields. Update `docs/console-feed.md`, relevant sign-in guidance and `changes/0.2.0.md` with the exact notice table, cursor behavior, limitations and client migration. Verify no change to 0.1.0 or VERSION.

## 3. Replace both tabs together

- [ ] 3.1 Write LV10 to LV13 in the shared shell with controllable replies. Trigger changes on each tab, during a snapshot, off tab, while busy and while offline. Include the same rows after a role-only change, changed caller with equal roles, an incompatible missing stamp, pending `me.get`, busy and denied replies, an old panel and a queued speech callback. Demonstrate stale rows or obsolete work on main.
- [ ] 3.2 Implement D3 and D4 with the keyed list pair and existing session replacement. Check before any mutation or source memory. Update fakes with stable stamps. Verify LV10 to LV13, UI25, UI27, UI28, UI32, UI33 and CS16, plus console session, source display and incident controller tests. Assert a normal window loss still freezes, but a reset removes focus, text, held state, panels and semantics even before fresh snapshots complete.
- [ ] 3.3 Document cleared state and recovery in `docs/console-feed.md`. Compare the running console with the approved existing loading, loaded, empty, held, frozen, offline and recovered states at matching widths and data, including the team-read references in the design. Capture planned and built views side by side for each affected screen before the owner walk. Report differences individually. Stop for approval before any new visual treatment.

## 4. Refresh Alerts without waiting for activity

- [ ] 4.1 Extend UI26 and write LV14 and LV15 first. Drive the injected ten-second ticks through two unchanged timed snapshots, a changed field at equal version, loss and gain without an event, a clear probe and a partial refill. Hold a feed with `more` across the deadline, fail a replacement, recover after a long gap and simulate a suspended tab returning. Check call counts, order, held speech and the missing replacement before implementation.
- [ ] 4.2 Implement D5 on the existing safety schedule. Check UI26 and LV14 to LV15, both controller files, the shell, older-version and partial-refill cases and the existing cursor and reconnect tests. Verify no extra periodic request, no missed deadline while draining pages and one notice per quiet episode. Document the UI26 exception, partial cost and timed refresh in the guide and `changes/0.2.0.md`.
- [ ] 4.3 Exercise both shipped clients against the upgraded API with and without seeded teams. Check initial handover, quiet pulls, membership loss, hidden links, removed person and reconnection using barriers and controlled clocks. Recheck the affected widget states, both feed test files and strict change validation. Compare final eligible queries with `measurement.md` using disposable data locally, report plan drift without a CI stopwatch and carry the real load matrix into 2f. Do not mark SEC-7 complete here.
