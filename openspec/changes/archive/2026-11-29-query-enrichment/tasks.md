# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| matcher-rules → Versioned instant-query targets | Guarded query configuration and restore | `correlia_server/test/db/query_publication_test.dart` | `guarded_target_edit_restore_and_pin` | green |
| matcher-rules → Versioned instant-query targets | Reject an unguarded URL-only edit without changing the active snapshot | `correlia_server/test/db/query_publication_test.dart` | `guarded_target_edit_restore_and_pin` | green |
| matcher-rules → Versioned instant-query targets | Reject invalid query configuration before activation | `correlia_server/test/db/query_publication_test.dart` | `invalid_query_configuration_leaves_active_unchanged` | green |
| matcher-rules → Versioned instant-query targets | Refuse an unsafe destination | `correlia_server/test/db/query_publication_test.dart` | `unsafe_query_destinations_are_refused` | green |
| matcher-rules → PromQL substitution uses original event text | Substitution preserves label selection | `correlia_server/test/unit/matcher/query_template_test.dart` | `substitution_keeps_one_exact_operand` | green |
| matcher-rules → PromQL substitution uses original event text | Exact operand with a quoted label name | `correlia_server/test/unit/matcher/query_template_test.dart` | `exact_operand_preserves_each_quoted_label_name` | green |
| matcher-rules → PromQL substitution uses original event text | Unsafe or missing template inputs | `correlia_server/test/unit/matcher/query_template_test.dart` | `unsafe_template_rejected_and_missing_value_cannot_render` | green |
| matcher-rules → PromQL substitution uses original event text | A missing field prevents earlier queries in the same rule | `correlia_server/test/db/query_pipeline_test.dart` | `missing_query_input_prevents_all_requests_from_the_rule` | green |
| matcher-rules → Instant queries contribute one label atomically | Scalar and single float sample stage a label | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `one_numeric_value_is_a_matcher_label_in_order` | green |
| matcher-rules → Instant queries contribute one label atomically | Evaluation time uses receipt, not source or upstream sample time | `correlia_server/test/unit/matcher/query_client_test.dart` | `query_uses_observed_time_clamped_to_one_phase_start` | green |
| matcher-rules → Instant queries contribute one label atomically | Empty vector does not erase a label | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `empty_result_leaves_label_and_trace_is_sanitized` | green |
| matcher-rules → Instant queries contribute one label atomically | Failed query leaves no effect from its rule | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `failed_query_discards_the_whole_rule_and_does_not_follow_redirects` | green |
| matcher-rules → Instant queries contribute one label atomically | An overlong finite sample fails before staging | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `large_finite_value_fails_without_exposing_sample` | green |
| matcher-rules → Query work is bounded | Query and row budgets are independent | `correlia_server/test/unit/matcher/query_client_test.dart` | `request_cutoff_and_shared_phase_limits` | green |
| matcher-rules → Query work is bounded | Oversized request or response does not stage a patch | `correlia_server/test/unit/matcher/query_client_test.dart` | `wire_limits_abort_before_an_oversized_result_can_apply` | green |
| matcher-rules → Query work is bounded | A form over 8 KiB never resolves the target | `correlia_server/test/unit/matcher/query_client_test.dart` | `encoded_form_checks_the_full_timeout_before_resolving_the_target` | green |
| matcher-rules → Query work is bounded | Slow DNS across simulations and workers | `correlia_server/test/unit/matcher/query_client_test.dart` | `expired_dns_keeps_its_shared_slot_until_completion` | green |
| rule-simulator → Simulated queries use only published targets | Draft and pipeline use the same action | `correlia_server/test/db/rule_simulator_rpc_test.dart` | `published_query_and_draft_agree_without_simulation_writes` | green |
| rule-simulator → Simulated queries use only published targets | Reject a draft target override | `correlia_server/test/db/query_publication_test.dart` | `a_draft_can_only_use_targets_from_the_active_registry` | green |
| rule-simulator → Simulated queries use only published targets | Run a valid draft against a target-only publication | `correlia_server/test/db/query_publication_test.dart` | `a_draft_can_only_use_targets_from_the_active_registry` | green |
| rule-simulator → Simulated queries use only published targets | A fileless API with the secret store can query an authenticated target | `correlia_server/test/db/query_publication_test.dart` | `restart_and_rotation_preserve_pinned_bearer` | green |
| rule-simulator → Simulated queries use only published targets | Empty or failed query in a simulation | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `empty_result_leaves_label_and_trace_is_sanitized` | green |
| rule-simulator → Simulated queries use only published targets | Query phase ends before the simulator matcher cutoff | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `local_rule_still_runs_after_query_phase_deadline` | green |
| rule-simulator → Simulated queries use only published targets | The simulator budget cancels a query in flight | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `the_simulator_budget_cancels_a_query_before_the_phase_ends` | green |
| durable-pipeline → Fenced matcher evaluation outside processing transactions | No processing locks during a query | `correlia_server/test/db/query_pipeline_test.dart` | `active_query_releases_the_processing_transaction` | green |
| durable-pipeline → Fenced matcher evaluation outside processing transactions | Expired lease takeover fences every old outcome | `correlia_server/test/db/query_pipeline_test.dart` | `takeover_fences_commit_error_and_deferral` | green |
| durable-pipeline → Fenced matcher evaluation outside processing transactions | A writer waiting for the raw lock cannot cross lease expiry | `correlia_server/test/db/query_pipeline_test.dart` | `post_lock_lease_expiry_fences_a_waiting_writer` | green |
| durable-pipeline → Fenced matcher evaluation outside processing transactions | Shutdown or commit rollback keeps work retryable | `correlia_server/test/db/query_pipeline_test.dart` | `rolled_back_query_attempt_keeps_its_original_pin` | green |
| durable-pipeline → Fenced matcher evaluation outside processing transactions | An evaluation cutoff leaves the commit budget whole | `correlia_server/test/db/query_pipeline_test.dart` | `evaluation_cutoff_discards_only_incomplete_optional_work` | green |
| durable-pipeline → Fenced matcher evaluation outside processing transactions | Staged patch application cannot exhaust the write reserve | `correlia_server/test/db/query_pipeline_test.dart` | `commit_admission_cutoff_keeps_accepted_and_baseline_effects` | green |
| durable-pipeline → Only retained staged patches use fanout capacity | A losing candidate cannot starve a retained event | `correlia_server/test/db/query_pipeline_test.dart` | `observation_and_quarantine_losers_spend_no_fanout` | green |
| durable-pipeline → Only retained staged patches use fanout capacity | A rejected large patch leaves room for a smaller one | `correlia_server/test/db/query_pipeline_test.dart` | `oversized_patch_does_not_charge_the_following_patch` | green |
| secret-store → Query bearer material stays keyed and private | Query secret survives restart and publication changes | `correlia_server/test/db/query_publication_test.dart` | `restart_and_rotation_preserve_pinned_bearer` | green |
| secret-store → Query bearer material stays keyed and private | Decoded credential echo is never staged | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `escaped_echo_fails_before_label_or_trace` | green |
| secret-store → Query bearer material stays keyed and private | Unused response fields are not echoed | `correlia_server/test/unit/simulator/query_simulation_test.dart` | `unused_echo_is_not_copied_or_counted` | green |
| secret-store → Query bearers join the historical reuse inventory | Distinct keyed bearer activates | `correlia_server/test/db/query_publication_test.dart` | `distinct_bearer_publishes_a_keyed_reuse_digest` | green |
| secret-store → Query bearers join the historical reuse inventory | Historical bare commitment prevents bearer reuse | `correlia_server/test/db/query_publication_test.dart` | `historical_bare_digest_blocks_query_bearer` | green |
| secret-store → Query bearers join the historical reuse inventory | Removed bearer still prevents a bare commitment | `correlia_server/test/db/query_publication_test.dart` | `removed_query_bearer_blocks_new_bare_digest` | green |
| secret-store → Query bearers join the historical reuse inventory | Same-publication conflict and pending backfill | `correlia_server/test/db/query_publication_test.dart` | `same_publish_conflict_and_pending_inventory` | green |
| secret-store → Only this release or newer publishes after the upgrade | Publication in flight at the cutover | `correlia_server/test/db/publisher_version_test.dart` | `publication_in_flight_at_the_cutover` | green |
| secret-store → Only this release or newer publishes after the upgrade | Older process publishes after the upgrade | `correlia_server/test/db/publisher_version_test.dart` | `older_process_publishes_after_the_upgrade` | green |
| secret-store → Only this release or newer publishes after the upgrade | Rollback after a password was published | `correlia_server/test/db/publisher_version_test.dart` | `rollback_after_a_password_was_published` | green |
| secret-store → Only this release or newer publishes after the upgrade | Version 2 publication in flight at the query cutover | `correlia_server/test/db/query_publication_test.dart` | `version_three_waits_for_version_two_inventory` | green |
| secret-store → Only this release or newer publishes after the upgrade | Version 2 publisher cannot ignore bearer reuse | `correlia_server/test/db/query_publication_test.dart` | `publisher_two_is_fenced_after_query_bearer` | green |

The transport tests also prove that a query deadline closes a stalled TLS handshake
(`query_client_test.dart`, `expiry_closes_a_connected_socket_stalled_in_tls`).
The staged-effect test verifies that the write path reuses original-field captures
and does not repeat a query (`query_simulation_test.dart`,
`staged_effects_use_original_capture_and_do_not_repeat_query`).
The missing-field test checks zero requests and no patch from a rule with earlier
writes (`query_simulation_test.dart`, `missing_query_input_discards_prior_actions_before_sending`).
The shutdown test checks reclaiming a pending pin after the owner stops
(`query_pipeline_test.dart`, `stopping_a_worker_with_an_expired_query_keeps_its_pin`).
The lease expiry test checks that a resumed worker sends no query before a
replacement claims the row (`query_pipeline_test.dart`, `an_expired_lease_cannot_start_a_query`).
The TLS hostname test resolves both names to the same IP. It proves the wrong
name gets no HTTP request or bearer (`query_client_test.dart`,
`tls_checks_configured_hostname_before_sending_bearer`).

## 1. Record the decisions and compile templates

- [x] 1.1 Record ADR 0036 and update the architecture index and relevant sections, carrying C1, C3, C4, C5 and C7. Check the decision and references against `design.md`.
- [x] 1.2 Write `query_template_test.dart` first and observe its red result for exact operands, original-event substitution, escapes, unsafe contexts and missing fields.
- [x] 1.3 Compile and render the bounded typed templates with exact label comparison validation. Run `query_template_test.dart` and turn its two rows green.

## 2. Bound the query client and result decoder

- [x] 2.1 Start `query_client_test.dart` red for captured evaluation time, request and response bounds, cancellation and cross-phase DNS saturation. Use a manual clock and event-driven loopback tests for real request boundaries.
- [x] 2.2 Implement shared destination checks, the pinned TLS connection, per-phase and process admission, cancellation, decoded credential-echo checking and the single-value result contract (C8). Run `query_client_test.dart` and turn its rows green.

## 3. Evaluate query actions and trace results

- [x] 3.1 Start `query_simulation_test.dart` red for whole-rule staging, exact result spelling and write order, empty vectors, numeric label bounds, credential echoes and independent cutoffs.
- [x] 3.2 Parse query actions against typed targets. Split async evaluation and synchronous patch application. Add bounded staging for leased rows and preserve the local path and simulator traces. Run `query_simulation_test.dart` and the affected matcher and simulator unit files. Turn the simulation rows covered by the unit file green.

## 4. Publish targets and fence query bearer history

- [x] 4.1 Start `query_publication_test.dart` red for guarded publication, target-only registry, invalid destinations and drafts, restart and rotate, historical reuse in both directions, and publisher version 3 cutover. Use embedded PostgreSQL and barriers for the old publisher race.
- [x] 4.2 Add the Correlia-owned SQL state, extend the existing publisher and reuse inventory, and bind the shared query client to the configured process resolver. Load the published registry for the protected simulator and reject draft overrides (C2). Run `query_publication_test.dart` and existing publisher, reuse and matcher publication tests, including the three green carry-over tests. Turn the publication rows green.
- [x] 4.3 Document target and bearer provisioning, simulator behavior, rollback, query data sent to a configured service and the required offline drain and publisher fence in `docs/ingest-pipeline.md`. Check the documented configuration against the publication validator.

## 5. Evaluate query-bearing pins under a lease

- [x] 5.1 Start `query_pipeline_test.dart` red. Hold query responses and raw locks with barriers, advance the controlled lease/evaluation/commit clocks, and assert committed state, retry and outbox outcomes rather than elapsed time.
- [x] 5.2 Select the lease path before body reads, evaluate once after the lease commits, then fence success, deferral and error on the current lease. Apply ordered effects only to retained candidates within the fanout and write-reserve bounds (C6). Run `query_pipeline_test.dart` and the directly affected matcher pipeline, replay, output pressure and simulator DB files. Turn the remaining rows green.
- [x] 5.3 Update the operator processing and cutoff description with the meaning of a lease, safe takeover, speculative candidates and both cutoffs. Match the documented outcomes to the DB tests.
