# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | green |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | green |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Changes take effect without another sign-in | AC5 Same session | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC5 Same session` | green |
| call-access → Changes take effect without another sign-in | AC6 Removal, sign-out or expiry | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC6 Removal, sign-out or expiry` | green |
| change-feed → Wake-up stream liveness | UI-3b blocker without activity | `correlia_server/test/db/feed_watermark_test.dart` | `ui_3b_blocker_without_activity` | green |
| change-feed → Wake-up stream liveness | Stream dropped and resumed | `correlia_server/test/e2e/live_feed_e2e_test.dart` | `stream_dropped_and_resumed` | green |
| change-feed → Wake-up stream liveness | AC7 A quiet stream loses authority | `correlia_server/test/unit/feed/live_access_test.dart` | `quiet, blocked and paused streams expire` | green |
| change-feed → Read incidents through the local console boundary | CF1 local reads are separate from operator access | `correlia_server/test/e2e/incident_console_e2e_test.dart` | `cf1_local_reads_are_separate_from_operator_access` | green |
| change-feed → Read incidents through the local console boundary | CF2 denied requests do not inspect incidents | `correlia_server/test/e2e/incident_console_e2e_test.dart` | `cf2_denied_requests_do_not_inspect_incidents` | green |
| change-feed → Read incidents through the local console boundary | CF3 sensitive fields stay inside their boundaries | `correlia_server/test/e2e/incident_console_e2e_test.dart` | `cf3_sensitive_fields_stay_inside_their_boundaries` | green |
| change-feed → Bound incident read work without blocking correlation | CF25 competing reads get a bounded busy result | `correlia_server/test/db/incident_console_read_budget_test.dart` | `cf25_competing_reads_get_a_bounded_busy_result` | green |
| change-feed → Bound incident read work without blocking correlation | CF26 the read deadline closes its transaction | `correlia_server/test/db/incident_console_read_budget_test.dart` | `cf26_the_read_deadline_closes_its_transaction` | green |
| code-sign-in → Health and alert intake stay separate | E10 Existing clients | `correlia_server/test/e2e/people_rpc_test.dart` | `health and intake stay separate from signed reads` | green |
| code-sign-in → Health and alert intake stay separate | E11 Existing restrictions | `correlia_server/test/e2e/people_rpc_test.dart` | `retired files are inert and process restrictions hold` | green |
| evaluation-packaging → Keep network access local | PK3 Console reads and streams work from the host | `tool/evaluation/test/receive_test.dart` | `chrome_reads_and_opens_local_stream` | green |
| evaluation-packaging → Keep network access local | PK4 A separate peer cannot dial the stack | `tool/evaluation/test/network_test.dart` | `separate_peer_cannot_dial_any_listener` | green |
| evaluation-packaging → Keep network access local | PK5 Native and container console policy stays strict | `tool/evaluation/test/network_test.dart`; `correlia_server/test/unit/console/console_access_policy_test.dart` | `forwarding_never_bypasses_console_guard`; existing native policy tests` | green |
| evaluation-packaging → Keep network access local | PK18 Internal output works without an outbound path | `tool/evaluation/test/network_test.dart`; `tool/evaluation/test/receive_test.dart` | `separate_peer_cannot_dial_any_listener`; `real_alertmanager_delivers_incident_and_nats_output_and_restart` | green |
| evaluation-packaging → Keep network access local | PK20 An occupied port prevents the local relay from starting | `tool/evaluation/test/network_test.dart` | `either_port_collision_fails_without_partial_listener` | green |
| icinga2-event-streams → Consumer status | Status read locally | `correlia_server/test/e2e/icinga2_stream_consumer_e2e_test.dart` | `status_read_locally` | green |
| icinga2-event-streams → Consumer status | Holder died with no replacement | `correlia_server/test/db/icinga2_stream_status_test.dart` + `correlia_server/test/e2e/icinga2_stream_consumer_e2e_test.dart` | `holder_died_with_no_replacement` | green |
| icinga2-event-streams → Consumer status | Status method in production | `correlia_server/test/e2e/icinga2_stream_consumer_e2e_test.dart` | `status_method_in_production` | green |
| icinga2-event-streams → Consumer status | AC8 No status for viewers | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC8 No status for viewers` | green |
| integration-generic-webhook → Mapping preview | Preview with a draft mapping | `correlia_server/test/db/mapping_preview_test.dart` | `preview_with_a_draft_mapping` | green |
| integration-generic-webhook → Mapping preview | Preview of a sample with several errors | `correlia_server/test/db/mapping_preview_test.dart` | `preview_of_a_sample_with_several_errors` | green |
| integration-generic-webhook → Mapping preview | Preview reaches the serialized decode budget | `correlia_server/test/unit/ingest/generic_decoder_test.dart` | `preview_keeps_the_successful_prefix_at_the_decode_budget` | green |
| integration-generic-webhook → Mapping preview | Diagnostics over the cap | `correlia_server/test/db/mapping_preview_test.dart` | `diagnostics_over_the_cap` | green |
| integration-generic-webhook → Mapping preview | Several errors in one alert | `correlia_server/test/db/mapping_preview_test.dart` | `several_errors_in_one_alert` | green |
| integration-generic-webhook → Mapping preview | Dense unmapped subtree | `correlia_server/test/unit/ingest/generic_preview_collector_test.dart` | `dense_unmapped_subtree` | green |
| integration-generic-webhook → Mapping preview | Results computed with preview metadata | `correlia_server/test/db/mapping_preview_test.dart` | `results_computed_with_preview_metadata` | green |
| integration-generic-webhook → Mapping preview | Preview of an invalid draft | `correlia_server/test/db/mapping_preview_test.dart` | `preview_of_an_invalid_draft` | green |
| integration-generic-webhook → Mapping preview | Preview outside the console access policy | `correlia_server/test/db/mapping_preview_test.dart` | `preview_outside_the_console_access_policy` | green |
| integration-generic-webhook → Mapping preview | AC9 Preview is not ingestion | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC9 Preview is not ingestion` | green |
| operator-console → Required console entry | CS1 Direct entry without a session | `correlia_flutter/test/console_shell_test.dart` | `direct list links require a confirmed person` | green |
| operator-console → Required console entry | CS2 Forms fit and errors are accessible | `correlia_flutter/test/sign_in_layout_test.dart` | `both steps fit and expose focus labels and errors` | green |
| operator-console → Required console entry | CS3 Compare every state | `6.4` | `Owner compares every planned and built state` | green |
| operator-console → Required console entry | CS15 Check before connecting | `correlia_flutter/test/console_shell_test.dart` | `no list work before confirmation` | green |
| operator-console → Navigate between live read-only console lists | UI1 switch tabs and return to the same place | `correlia_flutter/test/console_shell_test.dart` | `ui1_switch_tabs_and_return_to_the_same_place` | green |
| operator-console → Navigate between live read-only console lists | UI2 direct navigation and the existing alert list | `correlia_flutter/test/console_shell_test.dart`, `correlia_flutter/test/alert_list_page_test.dart` | `ui2_direct_navigation_and_the_existing_alert_list`, `filter_narrows_the_list`, `filter_matches_nothing`, `a partial filter reports loaded matches and the full total` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI25 connection loss and recovery preserve the view | `correlia_flutter/test/incident_feed_controller_test.dart`, `correlia_flutter/test/alert_feed_controller_test.dart`, `correlia_flutter/test/console_shell_test.dart` | `ui25_connection_loss_and_recovery_preserve_the_view`, `ui25 a failed retry never claims the connection returned`, `ui25 Alerts claims a reconnect only after a wake-up or reply`, `ui25 a starting server is retried, not refused` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI26 show held-back delay only for quiet Alerts reads | `correlia_flutter/test/alert_feed_controller_test.dart` | `ui26_show_held_back_delay_only_for_quiet_alerts_reads` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI27 refusal clears the whole console session | `correlia_flutter/test/console_shell_test.dart` | `ui27_refusal_clears_the_whole_console_session`, `ui27 refusal moves focus` (tab, incident row and link, Show full, Show changes, Alerts filter)` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI28 server errors do not look like denied access | `correlia_flutter/test/incident_feed_controller_test.dart`, `correlia_flutter/test/alert_list_page_test.dart` | `ui28_server_errors_do_not_look_like_denied_access`, `first failed snapshot is not shown as loading`, `ui28 server-error retries do not announce a reconnect again` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI32 a first transport failure is offline rather than a server error | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui32_a_first_transport_failure_is_offline_rather_than_a_server_error` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI33 busy incident reads do not clear a list | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui33_busy_incident_reads_do_not_clear_a_list` | green |
| operator-console → Distinguish stale data, denied access and server failures | CS16 Session ends during use | `correlia_flutter/test/console_shell_test.dart` | `either list can end the session for both` | green |
| operator-console → Confirm the browser session | CS9 Restore the current person | `correlia_flutter/test/console_shell_test.dart` | `reload shows the current role on both live lists` | green |
| operator-console → Confirm the browser session | CS10 Missing or rejected proof | `correlia_flutter/test/console_session_test.dart` | `old metadata and a rejected cookie cannot confirm entry` | green |
| operator-console → Confirm the browser session | CS11 Interrupted or overlapping submissions | `correlia_flutter/test/console_session_test.dart` | `abandoned or unanswered submissions never replay or redirect` | green |
| operator-console → Confirm the browser session | CS12 Cookie and live connection | `tool/evaluation/test/console_sign_in.mjs` | `real forms survive reload and reconnect without exposing credentials` | green |
| operator-console → Sign out this browser once | CS13 Confirmed sign-out | `correlia_flutter/test/console_shell_test.dart` | `sign-out discards both list states even on Back` | green |
| operator-console → Sign out this browser once | CS14 Lost sign-out reply | `correlia_flutter/test/console_shell_test.dart` | `clear locally and warn once without replay` | green |
| operator-console → Sign out this browser once | CS17 Already signed out | `correlia_flutter/test/console_session_test.dart` | `already ended is not an uncertain sign-out` | green |
| rule-simulator → Simulate one event against active or draft rules | Simulate a pasted event against the active rules | `correlia_server/test/db/rule_simulator_test.dart` | `simulate_a_pasted_event_against_the_active_rules` | green |
| rule-simulator → Simulate one event against active or draft rules | Simulate a stored event against a draft | `correlia_server/test/db/rule_simulator_test.dart` | `simulate_a_stored_event_against_a_draft` | green |
| rule-simulator → Simulate one event against active or draft rules | Future-dated row and its later ready row | `correlia_server/test/db/rule_simulator_test.dart` | `future_dated_row_and_its_later_ready_row` | green |
| rule-simulator → Simulate one event against active or draft rules | Several rows at one key | `correlia_server/test/db/rule_simulator_test.dart` | `several_rows_at_one_key` | green |
| rule-simulator → Simulate one event against active or draft rules | Same-identity alerts in one raw batch | `correlia_server/test/db/rule_simulator_test.dart` | `same_identity_alerts_in_one_raw_batch` | green |
| rule-simulator → Simulate one event against active or draft rules | Stored duplicate from before this change | `correlia_server/test/db/rule_simulator_test.dart` | `stored_duplicate_from_before_this_change` | green |
| rule-simulator → Simulate one event against active or draft rules | Unknown stored event | `correlia_server/test/db/rule_simulator_test.dart` | `unknown_stored_event` | green |
| rule-simulator → Simulate one event against active or draft rules | Raw row no longer retained | `correlia_server/test/db/rule_simulator_test.dart` | `raw_row_no_longer_retained` | green |
| rule-simulator → Simulate one event against active or draft rules | Both or neither input given | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `both_or_neither_input_given` | green |
| rule-simulator → Simulate one event against active or draft rules | Partial or orphaned key fields | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `partial_or_orphaned_key_fields` | green |
| rule-simulator → Simulate one event against active or draft rules | Invalid pasted event | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `invalid_pasted_event` | green |
| rule-simulator → Simulate one event against active or draft rules | Oversized pasted event | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `oversized_pasted_event` | green |
| rule-simulator → Simulate one event against active or draft rules | Invalid draft | `correlia_server/test/db/rule_simulator_test.dart` | `invalid_draft` | green |
| rule-simulator → Simulate one event against active or draft rules | A draft equal to earlier content is still new | `correlia_server/test/db/rule_simulator_test.dart` | `a_draft_equal_to_earlier_content_is_still_new` | green |
| rule-simulator → Simulate one event against active or draft rules | No active matcher configuration | `correlia_server/test/db/rule_simulator_test.dart` | `no_active_matcher_configuration` | green |
| rule-simulator → Simulate one event against active or draft rules | Refused outside the local console policy | `correlia_server/test/db/rule_simulator_rpc_test.dart` | `refused_outside_the_local_console_policy` | green |
| rule-simulator → Simulate one event against active or draft rules | AC10 No lookup for viewers | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC10 No lookup for viewers` | green |
| workspace-tooling → Simulator command line | Trace a stored event | `correlia_server/test/db/simulate_cli_test.dart` | `trace_a_stored_event` | green |
| workspace-tooling → Simulator command line | Malformed timestamp | `correlia_server/test/db/simulate_cli_test.dart` | `malformed_timestamp_against_the_running_endpoint` | green |
| workspace-tooling → Simulator command line | Simulator error | `correlia_server/test/unit/tool/simulate_cli_test.dart` | `simulator_error` | green |
| workspace-tooling → Simulator command line | AC11 Command refuses access | `correlia_server/test/db/simulate_cli_test.dart` | `refused command prints no trace or secret` | green |
| workspace-tooling → Interactive console check | Firing rows clear without a reload | `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` | `signed viewer sees the four rows clear` | green |
| workspace-tooling → Interactive console check | Windows forwards the WSL demo through IPv6 loopback | `correlia_server/test/e2e/enrichment_demo_server_test.dart` | `Readiness rejects a served asset that is IPv4-only on the correct port` | green |
| workspace-tooling → Interactive console check | A check-mode port is stolen | `correlia_server/test/e2e/enrichment_demo_server_test.dart`; `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` | `Lost API port serves the final asset and the generated RPC uses that API; Real Flutter app uses localhost after an API retry and clears a live alert` | green |
| workspace-tooling → Interactive console check | Served asset does not identify the owned API | `correlia_server/test/e2e/enrichment_demo_server_test.dart` | `Readiness rejects a served asset that is missing, invalid or stale` | green |
| workspace-tooling → Interactive console check | An interactive fixed port is occupied | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `interactive fixed port collision does not touch the listener` | green |
| workspace-tooling → Interactive console check | Serve a run-owned console in development only | `correlia_server/test/unit/console_subsystem_test.dart`; `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `Demo bundle is accepted only in development; mise check verifies all eight delivered observations and releases its run` | green |
| workspace-tooling → Interactive console check | AC12 No demo exception | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `demo checks sign in without leaking proof` | green |

Green rows carry existing coverage. Rerun each in its owning group, including unaffected assertions. Red rows need a failing case before the change, then a passing run and a map update. See [coverage](coverage.md) for all callers and the four-PR proof. No prose or drawing inputs to automated tests. Use fixtures or shipped executable inputs, private resources, one controlled clock for time under test, readiness and exit events, no sleeps, wall-clock pass criteria or retries to make a test pass. Outer hang guards only. Each e2e test sets up independently. Use `readableFeed` for new immediate alert feed reads after an event. Do not take on #154.

## 1. Record the boundary

- [x] 1.1 Write ADR 0048 with C3, superseding only the temporary local-read clauses in 0044, 0046 and 0047. Update the architecture index and roadmap sequencing, not accepted ADRs. Check references against AC1-4 and the packaging handoff.
- [x] 1.2 Check A1 before D3: inspect `sign_in_module_test.dart` retained rows and run a small DB fixture with expired, revoked and multiple current sessions for one person. Verify only the exact live ID qualifies without touching last use. Record the per-user cost and pilot assumption. Stop for drift if a bounded lookup is necessary.

## 2. Close dispatch and admit current people

- [x] 2.1 Extend `sign_in_registry_test.dart` and write AC1-5, AC8-10 and E10 negatives first. Compare all 37 entries by module, method and kind before filtering, then 31 after start and rebuild. Inject callable public and protected siblings, new endpoint, stream, other module and IDP sibling. Prove an admin cannot invoke them, including direct storage GET, OPTIONS and POST, path, body/query and WebSocket forms. Check no effects, not just status.
- [x] 2.2 Test the fixed startup discriminator after the locality check, not for disallowed peers. Implement D1-2, C1 in the Exact access list delta, and the five reader guards. Run the independent registry and wire matrix with valid arguments, no session and each role, plus invalid business inputs to prove denial precedes lookup. Exercise same-session demotion, retired keys, source isolation, all health routes and E11. Rerun current people, operator and queue suites. Update the root guide and sign-in table.
- [x] 2.3 Move the DB readers to real signed clients. Keep the logging controls and run the preview, simulator RPC and CF25-26 tests. Update the preview instructions.
- [x] 2.4 Move child callers to signed clients. Cover raw and generated calls, both process roles serving reads, worker, production, startup, origin and peer negatives with valid sessions. Keep private SMTP and current peppers. Rerun CF1-3, the Icinga, NATS, secret, roles, race and live tests. Keep the status query as a fixture. Update status and local run instructions, including Alertmanager and NATS.

## 3. End live access

- [x] 3.1 Write failing AC6-7 cases with an injected clock and held completions: open/remove race, different process or missed notice, healthy quiet and busy subscribers, pause/resume, stalled poll and lookup, stale success, lookup failure, cancellation and shutdown. Test idle and absolute expiry without renewal. Replace the old assertion that an expired stream continues.
- [x] 3.2 Implement D3 and C2 at `AlertConsoleEndpoint.wakeUps`. Run the deterministic cases through each deadline, then DB watermark and real stream tests. Prove prompt framework revocation, per-device sign-out, removal of both sessions, next-call refusal, no late sends, no blocked peer, signed reconnect and cursor recovery. Update the feed guide.

## 4. Gate the console

- [x] 4.1 Add CS1, CS15-16, UI25 and UI27 widget and controller cases first. Hold identity pending, missing, expired with stale storage, locally refused and offline. Assert neither list starts or flashes Offline. For UI25 and the existing Server restart scenario, inject the not-ready reply separately from `me.get`, a list read, an expanded panel and the stream, then success. If the server answers while it is still starting, the console keeps the rows and the person, does not show the access heading, and reconnects without reader action once the server is ready. Test initial entry separately with no rows. Cover direct URLs, reload, Back, a lost session during members, generic stream close, late results and no automatic restart after refusal.
- [x] 4.2 Implement D4 entry, shared stop and reconnect rules. Recognize `server_starting` before local denial. Verify UI25 automatic restart recovery with ordinary backoff and UI27 explicit retry only for a real local denial. Migrate signed widget fixtures including source IDs, hidden lists and namespaces. Run UI1-2, UI25-28, UI32-33, CS1-2, CS9-11, CS15-16, both page suites and both controller suites. Verify confirmation after entry opens Incidents and a valid reload preserves its route.
- [x] 4.3 Write CS13-14 and CS17 failures for a real response, already ended and lost reply. Implement one-device sign-out and run session and shell tests, including no replay after reload and clearing on both lists. Use only approved copy. Update browser recovery instructions.

## 5. Sign in native and demo callers

- [x] 5.1 Add AC11 and CLI subprocess cases first. Implement simulator and M2 status and snapshot login as in the caller plan. Check help and invalid local input without mail, authenticated JSON, malformed timestamp, viewer denial, bad code, failed delivery, redaction and single sign-out. Rerun all simulator map rows and exercise both lab branches with private fixtures. Update usage and rerun instructions, not the separate dead-letter command.
- [x] 5.2 Write AC12 and private startup cases first. Reuse the demo operator for all phases, probes and owned simulator child. Move snapshot proof after sign-in. Test secret-free output, startup collisions, asset, operator and delivery assertions with the demo server and `mise run demo:enrichment -- --check`.
- [x] 5.3 Exercise the interactive viewer through the real form. Keep mail available and private across restarts. Run the headless demo browser case through final-port retry, four firing rows and live clearing. Rerun all interactive map cases, preserving localhost and the IPv4-literal rejection. Update the demo runbook.

## 6. Prove the installed result

- [x] 6.1 Change PK3 and PK5 checks first. Migrate current-image browser, network, startup, receive, pressure, credentials and upgrade readers. Verify PK3-5, PK18, PK20 and existing upgrade and restore assertions with retained data, fresh mail and unchanged source credentials in isolated Linux CI. Update bundle and recorded-day rerun instructions. Correct obsolete console and evaluation Purpose text with the spec changes.
- [x] 6.2 [evidence] Run CS12 and the signed-in, rejected, removed, transport loss, expired-cookie, sign-out and re-entry cases in Chromium, Firefox and WebKit. Verify HttpOnly cookie attributes, no usable secrets, no list traffic before confirmation, both live views, no reconnect after refusal and no false logout warning. Record sanitized results and the final four-PR proof against coverage.md → evidence/browser.md
- [x] 6.3 [evidence] Before 6.4 compare every changed screen and state including errors, as specified below. Provide accessible side-by-side pictures and list each difference and disposition for the owner and reviewers → evidence/visual-review.md
- [x] 6.4 [user] Before a walk or PR, judge CS3 using the pictures from 6.3. Accept each visible difference individually or send it back. Only the owner ticks this box.
- [x] 6.5 Recount the diff, run strict change validation, `mise run check`, changed DB and independent e2e cases and the existing evaluation jobs. Check every mapped case and outstanding owner point, document any gap and stop if one remains.

## Visual reference for 6.3

Recheck SHA-256 before building. Use the approved 2026-12-22 `console.html?#/signin` and `console.html?person=jonas#/first-admin` with the approved #151 wording corrections, no mockup bar or explanatory annotations. Stop on mismatch. The source folder has no Git revision. No automated test reads it.

- `console.html`: `8786acd8e472e535fdfef4933de228e59629f20d13a91f6d6555f5bd8afcc8e7`
- `assets/rec.js`: `243159de603875dc49e50039b9a2da89772953045118a5d905de786df80ba2d9`
- `assets/new.js`: `2e05fa0e53023729005337c57e3b347b5cd2b09c1d905213c7c9efc9f3a43900`

Keep both steps of both forms, including busy, error, resend, refusal and interrupted states. Cover list entry, checking, unknown identity, local refusal and retry, signed-in Alerts and Incidents, expanded members, loss while live, both sign-out outcomes and already-ended sign-out. Only the two original form drawings bind directly. Use #151 accepted comparisons where applicable. For undrawn transitions the Opus builder uses existing parts and labels new references as such. Show planned left and built right at equal size with comparable data, light and dark on desktop and phone. No layout or wording decisions by the planner. Fix differences or obtain individual owner acceptance. No owner approval is recorded here.

## Workflow follow-up

- Verify and archive only after owner checks. Keep the PR local until authorized. Close #132 without merging only once this change lands.
