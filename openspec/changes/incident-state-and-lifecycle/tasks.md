# Tasks

## Test map

Every scenario of the three spec deltas. Paths are from the repository root. Incident scenarios run against the embedded Postgres because each one crosses storage: the view the decider sees is read by SQL. The pure decider gets its own unit tests in `correlia_server/test/unit/incident/incident_decider_test.dart`, which need no rows here.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| incident-lifecycle → Incident status is open, resolved or closed | Open, then resolve when the last member clears | `correlia_server/test/db/incident_lifecycle_test.dart` | `open_then_resolve_when_the_last_member_clears` | green |
| incident-lifecycle → Incident status is open, resolved or closed | Closed is final | `correlia_server/test/db/incident_lifecycle_test.dart` | `closed_is_final` | green |
| incident-lifecycle → Acknowledgement records an owner without changing status | Ownership transfers and both actions are kept | `correlia_server/test/db/incident_operator_test.dart` | `ownership_transfers_and_both_actions_are_kept` | green |
| incident-lifecycle → Acknowledgement records an owner without changing status | Acknowledging a closed incident is refused | `correlia_server/test/db/incident_operator_test.dart` | `acknowledging_a_closed_incident_is_refused` | green |
| incident-lifecycle → Acknowledgement records an owner without changing status | A reopen keeps the owner | `correlia_server/test/db/incident_operator_test.dart` | `a_reopen_keeps_the_owner` | green |
| incident-lifecycle → Operator changes carry the version they saw | A stale version is refused | `correlia_server/test/db/incident_operator_test.dart` | `a_stale_version_is_refused` | green |
| incident-lifecycle → Operator changes carry the version they saw | The current version is accepted | `correlia_server/test/db/incident_operator_test.dart` | `the_current_version_is_accepted` | green |
| incident-lifecycle → Manual close keeps firing members attached (D6) | COR-7 close while alerts still fire | `correlia_server/test/db/incident_operator_test.dart` | `cor7_close_while_alerts_still_fire` | green |
| incident-lifecycle → Manual close keeps firing members attached (D6) | Closing a closed incident changes nothing | `correlia_server/test/db/incident_operator_test.dart` | `closing_a_closed_incident_changes_nothing` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | COR-7 a re-fire after close starts a linked incident | `correlia_server/test/db/incident_refire_test.dart` | `cor7_a_re_fire_after_close_starts_a_linked_incident` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A re-fire after close joins an admitting successor | `correlia_server/test/db/incident_refire_test.dart` | `a_re_fire_after_close_joins_an_admitting_successor` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A re-fire after close reopens a recently resolved successor | `correlia_server/test/db/incident_refire_test.dart` | `a_re_fire_after_close_reopens_a_recently_resolved_successor` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A re-fire after close reopens a recently resolved successor | `correlia_server/test/db/incident_refire_test.dart` | `a_re_fire_after_close_reopens_a_successor_resolved_under_another_key` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A former member's own open incident wins over the closed incident's rule | `correlia_server/test/db/incident_refire_test.dart` | `a_former_member_s_own_open_incident_wins_over_the_closed_incident_s_rule` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A re-fire after close keeps an existing link | `correlia_server/test/db/incident_refire_test.dart` | `a_re_fire_after_close_keeps_an_existing_cap_link` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | The closed link is still owed after the rule is removed and restored | `correlia_server/test/db/incident_refire_test.dart` | `the_closed_link_is_still_owed_after_the_rule_is_removed_and_restored` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A member that cleared before the close gets no closed link | `correlia_server/test/db/incident_refire_test.dart` | `a_member_that_cleared_before_the_close_gets_no_closed_link` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A cleared-before-close member keeps the normal succession link | `correlia_server/test/db/incident_refire_test.dart` | `a_cleared_before_close_member_keeps_the_normal_succession_link` | green |
| incident-lifecycle → A re-fire after close is a new alert of its group | A re-fire after close under a changed group key | `correlia_server/test/db/incident_refire_test.dart` | `a_re_fire_after_close_under_a_changed_group_key` | green |
| incident-lifecycle → Membership is relational | COR-3 partial recovery shrinks only the recovered member | `correlia_server/test/db/incident_lifecycle_test.dart` | `cor3_partial_recovery_shrinks_only_the_recovered_member` | green |
| incident-lifecycle → Membership is relational | COR-3 members beyond a display limit still count | `correlia_server/test/db/incident_lifecycle_test.dart` | `cor3_members_beyond_a_display_limit_still_count` | green |
| incident-lifecycle → One incident per group admits new members | COR-1 concurrent problems enter one uncapped group | `correlia_server/test/db/incident_locking_test.dart` | `cor1_concurrent_problems_enter_one_uncapped_group` | green |
| incident-lifecycle → One incident per group admits new members | ID-1 delimiter-bearing tuples open two incidents | `correlia_server/test/db/incident_lifecycle_test.dart` | `id1_delimiter_bearing_tuples_open_two_incidents` | green |
| incident-lifecycle → One incident per group admits new members | A second admitting incident is rejected by the store | `correlia_server/test/db/incident_locking_test.dart` | `a_second_admitting_incident_is_rejected_by_the_store` | green |
| incident-lifecycle → Membership is relational | A second active membership is rejected by the store | `correlia_server/test/db/incident_locking_test.dart` | `a_second_active_membership_is_rejected_by_the_store` | green |
| incident-lifecycle → The admission marker is a latch | A resolve keeps the marker | `correlia_server/test/db/incident_lifecycle_test.dart` | `a_resolve_keeps_the_marker` | green |
| incident-lifecycle → The admission marker is a latch | A close clears the marker | `correlia_server/test/db/incident_lifecycle_test.dart` | `a_close_clears_the_marker` | green |
| incident-lifecycle → Writers lock groups before incident rows | COR-2 a join races a close | `correlia_server/test/db/incident_locking_test.dart` | `cor2_a_join_races_a_close` | green |
| incident-lifecycle → Writers lock groups before incident rows | A batch locks incident rows in ascending ID order | `correlia_server/test/db/incident_locking_test.dart` | `a_batch_locks_the_lower_incident_row_first` | green |
| incident-lifecycle → Writers lock groups before incident rows | A recovery batch locks incident rows in ascending ID order | `correlia_server/test/db/incident_locking_test.dart` | `a_recovery_batch_locks_the_lower_incident_row_first` | green |
| incident-lifecycle → Writers lock groups before incident rows | Two multi-alert transactions in opposite group order | `correlia_server/test/db/incident_locking_test.dart` | `two_multi_alert_transactions_in_opposite_group_order` | green |
| incident-lifecycle → Writers lock groups before incident rows | Re-fires into each other's groups link closed incidents without deadlock | `correlia_server/test/db/incident_locking_test.dart` | `re_fires_into_each_other_s_groups_link_closed_incidents_without_deadlock` | green |
| incident-lifecycle → Writers lock groups before incident rows | A link insert does not wait for an incident row lock | `correlia_server/test/db/incident_locking_test.dart` | `a_link_insert_does_not_wait_for_an_incident_row_lock` | green |
| incident-lifecycle → Writers lock groups before incident rows | A batch opens an incident and then joins it | `correlia_server/test/db/incident_locking_test.dart` | `a_batch_opens_an_incident_and_then_joins_it` | green |
| incident-lifecycle → Writers lock groups before incident rows | A membership that moved after discovery forces a retry | `correlia_server/test/db/incident_locking_test.dart` | `a_membership_that_moved_after_discovery_forces_a_retry` | green |
| incident-lifecycle → An operator transaction acts on one incident | An operator transaction acts on one incident | `correlia_server/test/db/incident_locking_test.dart` | `an_operator_transaction_acts_on_one_incident` | green |
| incident-lifecycle → Writers lock groups before incident rows | A first-seen alert locks its groups before its row exists | `correlia_server/test/db/incident_locking_test.dart` | `a_first_seen_alert_locks_its_groups_before_its_row_exists` | green |
| incident-lifecycle → Writers lock groups before incident rows | A failed lock set refuses writes | `correlia_server/test/db/incident_locking_test.dart` | `a_failed_lock_set_leaves_the_writer_refusing_writes` | green |
| incident-lifecycle → Writers lock groups before incident rows | A write through another transaction fails | `correlia_server/test/db/incident_locking_test.dart` | `a_write_through_another_transaction_is_refused` | green |
| incident-lifecycle → Writers lock groups before incident rows | A change without the group lock fails | `correlia_server/test/db/incident_locking_test.dart` | `a_change_without_the_group_lock_fails` | green |
| incident-lifecycle → Writers lock groups before incident rows | Apply takes only the changes prepare planned | `correlia_server/test/db/incident_locking_test.dart` | `apply_takes_only_the_changes_prepare_planned` | green |
| incident-lifecycle → Writers lock groups before incident rows | Inputs changed after prepare apply as planned | `correlia_server/test/db/incident_locking_test.dart` | `inputs_changed_after_prepare_apply_as_planned` | green |
| incident-lifecycle → The writer takes each applied alert change once | A duplicate observation adds nothing | `correlia_server/test/db/incident_lifecycle_test.dart` | `a_duplicate_observation_adds_nothing` | green |
| incident-lifecycle → The writer takes each applied alert change once | A duplicate observation adds nothing | `correlia_server/test/unit/incident/incident_input_test.dart` | `only applied and repaired outcomes reach the incident writer` | green |
| incident-lifecycle → The writer takes each applied alert change once | A rolled-back count is counted once on retry | `correlia_server/test/db/incident_lifecycle_test.dart` | `a_rolled_back_count_is_counted_once_on_retry` | green |
| incident-lifecycle → A new firing alert joins, opens or reopens | COR-5 uncapped group keeps one incident | `correlia_server/test/db/incident_admission_test.dart` | `cor5_uncapped_group_keeps_one_incident` | green |
| incident-lifecycle → A new firing alert joins, opens or reopens | A repeated firing observation changes no membership | `correlia_server/test/db/incident_admission_test.dart` | `a_repeated_firing_observation_changes_no_membership` | green |
| incident-lifecycle → A new firing alert joins, opens or reopens | A repeat that causes the first crossing | `correlia_server/test/db/incident_admission_test.dart` | `a_repeat_that_causes_the_first_crossing` | green |
| incident-lifecycle → A new firing alert joins, opens or reopens | A repeat that newly matches a second rule | `correlia_server/test/db/incident_admission_test.dart` | `a_repeat_that_newly_matches_a_second_rule` | green |
| incident-lifecycle → A new firing alert joins, opens or reopens | A rule edit leaves active members in place (D30) | `correlia_server/test/db/incident_admission_test.dart` | `a_rule_edit_leaves_active_members_in_place` | green |
| incident-lifecycle → A cleared member that fires again rejoins its open incident | Rejoin after a rule edit changed the key | `correlia_server/test/db/incident_admission_test.dart` | `rejoin_after_a_rule_edit_changed_the_key` | green |
| incident-lifecycle → A cleared member that fires again rejoins its open incident | A removed rule does not reactivate a former member | `correlia_server/test/db/incident_admission_test.dart` | `a_removed_rule_does_not_reactivate_a_former_member` | green |
| incident-lifecycle → A cleared member that fires again rejoins its open incident | Rejoin past the cap | `correlia_server/test/db/incident_admission_test.dart` | `rejoin_past_the_cap` | green |
| incident-lifecycle → A cleared member that fires again rejoins its open incident | Rejoin past the cap | `correlia_server/test/db/incident_admission_test.dart` | `rejoin_after_another_alert_ended_admission` | green |
| incident-lifecycle → A cleared member that fires again rejoins its open incident | A new alert after the cap does not rejoin | `correlia_server/test/db/incident_admission_test.dart` | `a_new_alert_after_the_cap_does_not_rejoin` | green |
| incident-lifecycle → A former member keeps its membership row in a destination | A former member reopens past the cap after two key changes | `correlia_server/test/db/incident_admission_test.dart` | `a_former_member_reopens_past_the_cap_after_two_key_changes` | green |
| incident-lifecycle → A former member keeps its membership row in a destination | A former member rejoins an admitting incident that is not its latest | `correlia_server/test/db/incident_admission_test.dart` | `a_former_member_rejoins_an_admitting_incident_that_is_not_its_latest` | green |
| incident-lifecycle → The cap ends admission and opens a linked successor | COR-5 capped incident hands new alerts to a successor | `correlia_server/test/db/incident_admission_test.dart` | `cor5_capped_incident_hands_new_alerts_to_a_successor` | green |
| incident-lifecycle → The cap ends admission and opens a linked successor | Admission does not resume for an earlier observation processed late | `correlia_server/test/db/incident_admission_test.dart` | `admission_does_not_resume_for_an_earlier_observation_processed_late` | green |
| incident-lifecycle → The cap ends admission and opens a linked successor | COR-5 each incident resolves only on its own members | `correlia_server/test/db/incident_admission_test.dart` | `cor5_each_incident_resolves_only_on_its_own_members` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | Reopen inside the window | `correlia_server/test/db/incident_admission_test.dart` | `reopen_inside_the_window` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | After the window a linked incident opens | `correlia_server/test/db/incident_admission_test.dart` | `after_the_window_a_linked_incident_opens` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | An observation from before the resolve, processed late, reopens | `correlia_server/test/db/incident_admission_test.dart` | `an_observation_from_before_the_resolve_processed_late_reopens` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | An observation at the exact resolve time reopens | `correlia_server/test/db/incident_admission_test.dart` | `an_observation_at_the_exact_resolve_time_reopens` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | An incident resolved after its admission ended does not reopen | `correlia_server/test/db/incident_admission_test.dart` | `an_incident_resolved_after_its_admission_ended_does_not_reopen` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | A cap refusal inside the window ends admission | `correlia_server/test/db/incident_admission_test.dart` | `a_cap_refusal_inside_the_window_ends_admission` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | A newer admitting incident takes a late alert | `correlia_server/test/db/incident_admission_test.dart` | `a_newer_admitting_incident_takes_a_late_alert` | green |
| incident-lifecycle → A resolved incident reopens within its reopen window | A window of zero never reopens | `correlia_server/test/db/incident_admission_test.dart` | `a_window_of_zero_never_reopens` | green |
| incident-lifecycle → Recovery shrinks and resolves | COR-4 one recovery resolves several incidents | `correlia_server/test/db/incident_lifecycle_test.dart` | `cor4_one_recovery_resolves_several_incidents` | green |
| incident-lifecycle → Recovery shrinks and resolves | A clear for an alert with no membership changes nothing | `correlia_server/test/db/incident_lifecycle_test.dart` | `a_clear_for_an_alert_with_no_membership_changes_nothing` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | Threshold of three distinct active alerts | `correlia_server/test/db/incident_counting_test.dart` | `threshold_of_three_distinct_active_alerts` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | A re-crossing records nothing new | `correlia_server/test/db/incident_counting_test.dart` | `a_re_crossing_records_nothing_new` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | A reopen keeps the crossing | `correlia_server/test/db/incident_counting_test.dart` | `a_reopen_keeps_the_crossing` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | Threshold of one crosses at once | `correlia_server/test/db/incident_counting_test.dart` | `threshold_of_one_crosses_at_once` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | A host-less first alert under a host threshold of one | `correlia_server/test/db/incident_counting_test.dart` | `a_host_less_first_alert_under_a_host_threshold_of_one` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | Observation count survives clears and the cap | `correlia_server/test/db/incident_counting_test.dart` | `observation_count_survives_clears_and_the_cap` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | Observations stop at resolve and close and continue after a reopen | `correlia_server/test/db/incident_counting_test.dart` | `observations_stop_at_resolve_and_close_and_continue_after_a_reopen` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | A below-threshold incident is marked for consumers | `correlia_server/test/db/incident_counting_test.dart` | `a_below_threshold_incident_is_marked_for_consumers` | green |
| incident-lifecycle → Threshold crossing is a one-time latch | Distinct hosts count only active members with a host | `correlia_server/test/db/incident_counting_test.dart` | `distinct_hosts_count_only_active_members_with_a_host` | green |
| incident-lifecycle → A member's host contribution follows its latest observation | A member's host changes | `correlia_server/test/db/incident_counting_test.dart` | `a_member_s_host_changes` | green |
| incident-lifecycle → A member's host contribution follows its latest observation | A NUL in a host selector opens its incident | `correlia_server/test/db/incident_counting_test.dart` | `a_nul_in_a_host_selector_opens_its_incident` | green |
| incident-lifecycle → A member's host contribution follows its latest observation | An edited selector applies only to new incidents | `correlia_server/test/db/incident_counting_test.dart` | `an_edited_selector_applies_only_to_new_incidents` | green |
| incident-lifecycle → Current and peak severity | Current falls, peak stays | `correlia_server/test/db/incident_counting_test.dart` | `current_falls_peak_stays` | green |
| incident-lifecycle → Current and peak severity | Severity of an active member changes | `correlia_server/test/db/incident_counting_test.dart` | `severity_of_an_active_member_changes` | green |
| incident-lifecycle → Current and peak severity | No active member | `correlia_server/test/db/incident_counting_test.dart` | `no_active_member` | green |
| incident-lifecycle → Incidents keep their opening rule version | An edited cap does not apply to an open incident | `correlia_server/test/db/incident_counting_test.dart` | `an_edited_cap_does_not_apply_to_an_open_incident` | green |
| incident-lifecycle → Incidents keep their opening rule version | An edited threshold does not apply to an open incident | `correlia_server/test/db/incident_counting_test.dart` | `an_edited_threshold_does_not_apply_to_an_open_incident` | green |
| incident-lifecycle → Incidents keep their opening rule version | A removed rule's member still updates its incident | `correlia_server/test/db/incident_counting_test.dart` | `a_removed_rule_s_member_still_updates_its_incident` | green |
| incident-lifecycle → Incidents keep their opening rule version | A removed rule's incident still resolves | `correlia_server/test/db/incident_counting_test.dart` | `a_removed_rule_s_incident_still_resolves` | green |
| incident-lifecycle → Every visible incident change is recorded in the ledger | Opening and crossing at once | `correlia_server/test/db/incident_ledger_test.dart` | `opening_and_crossing_at_once` | green |
| incident-lifecycle → Every visible incident change is recorded in the ledger | A reopen that crosses | `correlia_server/test/db/incident_admission_test.dart` | `a_reopen_that_crosses_records_reopened_then_crossed` | green |
| incident-lifecycle → Every visible incident change is recorded in the ledger | A failed change leaves no entry | `correlia_server/test/db/incident_ledger_test.dart` | `a_failed_change_leaves_no_entry` | green |
| incident-lifecycle → Sub-effects fold into one ledger entry | A cap successor's entries | `correlia_server/test/db/incident_ledger_test.dart` | `a_cap_successor_s_entries` | green |
| incident-lifecycle → Sub-effects fold into one ledger entry | A closed link added to an existing incident | `correlia_server/test/db/incident_ledger_test.dart` | `a_closed_link_added_to_an_existing_incident` | green |
| incident-lifecycle → Sub-effects fold into one ledger entry | The last member's clear writes one resolved entry | `correlia_server/test/db/incident_ledger_test.dart` | `the_last_member_s_clear_writes_one_resolved_entry` | green |
| incident-lifecycle → Sub-effects fold into one ledger entry | A join that raises current severity | `correlia_server/test/db/incident_ledger_test.dart` | `a_join_that_raises_current_severity` | green |
| correlation-rules → Count threshold contributions per rule | An active alert updates without adding a member | `correlia_server/test/unit/correlation/policy_test.dart` | `stable fingerprint and distinct applied event IDs` | green |
| correlation-rules → Count threshold contributions per rule | Hosts are distinct by namespace and unknown hosts add zero | `correlia_server/test/unit/correlation/policy_test.dart` | `distinct hosts are scoped by namespace and missing adds none` | green |
| correlation-rules → Count threshold contributions per rule | Recovery, stale event and duplicate cannot inflate the count | `correlia_server/test/unit/correlation/policy_test.dart` | `no new contribution for recovery stale or duplicate` | green |
| correlation-rules → Count threshold contributions per rule | Crossing at, above, and while already over the threshold | `correlia_server/test/unit/correlation/policy_test.dart` | `crossing requires rising from below threshold` | green |
| correlation-rules → Count threshold contributions per rule | The count drops below and recrosses | `correlia_server/test/unit/correlation/policy_test.dart` | `a later increase can recross` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | An older publisher attempts to erase correlation rules | `correlia_server/test/db/correlation_publication_test.dart` | `publisher version three cannot remove correlation` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The previous publisher cannot erase a reopen window | `correlia_server/test/db/correlation_publication_test.dart` | `the_previous_publisher_cannot_erase_a_reopen_window` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The current publisher changes the configuration | `correlia_server/test/db/correlation_publication_test.dart` | `the_current_publisher_changes_the_configuration` | green |
| correlation-rules → A rule sets a reopen window | Default and explicit default canonicalize | `correlia_server/test/unit/correlation/rules_test.dart` | `default_and_explicit_default_canonicalize` | green |
| correlation-rules → A rule sets a reopen window | Zero is kept | `correlia_server/test/unit/correlation/rules_test.dart` | `zero_is_kept` | green |
| correlation-rules → A rule sets a reopen window | The opening rule version supplies the window | `correlia_server/test/db/incident_admission_test.dart` | `the_window_is_the_one_stored_at_open` | green |
| correlation-rules → A rule sets a reopen window | The preview shows the window | `correlia_server/test/unit/simulator/correlation_simulation_test.dart` | `preview shows the effective reopen window` | green |
| correlation-rules → A rule sets a reopen window | The preview shows the window | `correlia_server/test/unit/tool/simulate_cli_test.dart` | `text shows each rule's reopen window` | green |
| correlation-rules → A rule sets a reopen window | Invalid window | `correlia_server/test/unit/correlation/rules_test.dart` | `invalid_window` | green |
| change-feed → Append-only activity ledger | Firing then resolved writes two entries | `correlia_server/test/db/activity_ledger_test.dart` | `firing_then_resolved_writes_two_entries` | green |
| change-feed → Append-only activity ledger | Rolled-back change leaves no entry | `correlia_server/test/db/activity_ledger_test.dart` | `rolled_back_change_leaves_no_entry` | green |
| change-feed → Append-only activity ledger | Rolled-back change leaves no entry | `correlia_server/test/db/incident_ledger_test.dart` | `a_rolled_back_change_leaves_no_state_or_entry` | green |
| change-feed → Append-only activity ledger | An operator action names its actor | `correlia_server/test/db/incident_operator_test.dart` | `an_operator_action_names_its_actor` | green |
| change-feed → Append-only activity ledger | An operator action without an actor is refused | `correlia_server/test/db/incident_operator_test.dart` | `an_operator_action_without_an_actor_is_refused` | green |
## 1. ADR and carried constraints

- [x] 1.1 Write `docs/adr/0039-incident-storage-and-lifecycle.md`: SQL-owned incident tables; counters and the crossing latch, superseding ADR 0017's `threshold_contributions` and `incident_transitions`; `FOR NO KEY UPDATE` for incident rows, replacing ADR 0017's `FOR UPDATE`; the reopen window (D12); counting after a reopen, extending ADR 0037:22-26 (D10); automatic links. It carries C1, C2, C4, C7, C8, C9, C10, C12, C13 and C15. Mark the superseded parts in ADRs 0017 and 0037, and add 0039 to the in-force index in `openspec/architecture.md`. Verify: each carried id's fact is in the ADR, and `mise exec -- openspec validate --all --strict` passes.
- [x] 1.2 Add `incidents`, `incident_alerts`, `incident_hosts` and `incident_links` to the reviewed SQL-owned exception list in `openspec/architecture.md` (Database), with the reason (partial unique indexes with a WHERE clause; one schema owner). Verify: the list names all four.
- [x] 1.3 Confirm the spec destinations of C5, C11 and C14 hold their facts: the threshold latch requirement names the consumer filter; the host contribution requirement names the stored selector; the rejoin requirement names the precedence of an open latest membership. Verify: `grep` of each requirement in `specs/incident-lifecycle/spec.md`.

## 2. Reopen window in rule configuration

- [x] 2.1 Write failing tests in `correlia_server/test/unit/correlation/rules_test.dart` for `default_and_explicit_default_canonicalize`, `zero_is_kept` and `invalid_window`; verify they fail because `reopen_seconds` is an unexpected field.
- [x] 2.2 Parse `reopen_seconds` (0 to 2147483647, default 300) in `CorrelationDocument.parse`, omit it from canonical content at 300, expose it on `CorrelationRule`, and add the C6 doc comment on `CorrelationDocument.parse`. Verify: the three tests pass, the existing correlation unit and publication tests still pass, and the rows turn green.

## 3. Schema step 0023 and the publisher floor

- [x] 3.1 Write failing tests in `correlia_server/test/db/correlation_publication_test.dart` for `the_previous_publisher_cannot_erase_a_reopen_window` and `the_current_publisher_changes_the_configuration`; verify they fail because version 4 is still accepted.
- [x] 3.2 Add `correlia_server/schema/0023_incidents.sql` and register it in `schema_steps.dart`: the four tables with the columns, foreign keys and indexes of D1 (partial unique admitting index; partial unique active membership; `(alert_id, rule_id, join_seq DESC)`; `(tenant, rule_id, group_digest, id DESC)`; the `join_seq` sequence), and the replaced `correlia_require_publisher_version()` refusing versions below 5. Set `configurationPublisherVersion` to 5. Verify: the two tests pass, `schema_step_test.dart` passes with the new step, the existing publisher-version and correlation-publication tests pass (adjusted only where they assert the old current version), and the rows turn green.
- [x] 3.3 Rerun `policy_test.dart`, `correlation_publication_test.dart` (`publisher version three cannot remove correlation`) and `activity_ledger_test.dart`; verify the green rows stay green.

## 4. Lock key and the pure decider

- [x] 4.1 Write failing unit tests in `correlia_server/test/unit/incident/lock_key_test.dart` for the C15 encoding (a fixed tuple gives a fixed signed 64-bit value; tenant, rule ID and digest each change it) and in `incident_decider_test.dart` for the selection order: active member, rejoin of an open latest membership, admitting join, cap refusal and successor, former-member exemption, reopen inside and outside the window, window 0, and link reasons. Verify they fail for missing code.
- [x] 4.2 Implement `lib/src/incident/lock_key.dart` and `lib/src/incident/incident_decider.dart`: a sealed view and sealed effects, the placement order with the D9 closed link and the D14 latest membership, the reopen window, severity order and the crossing check. The writer (group 5) evaluates the destination's host selector after placement (D5) and folds ledger entries (D4), including the final clear as one `resolved`. Verify: the unit tests pass and `mise exec -- dart analyze` is clean.

## 5. Incident writer: lifecycle, admission, counting and ledger

- [x] 5.1 Write failing db tests for the rows in `incident_lifecycle_test.dart`, `incident_admission_test.dart`, `incident_counting_test.dart` and `incident_ledger_test.dart`, each with an injected observed time and order assertions on ledger entries; verify they fail for the missing writer.
- [x] 5.2 Implement `lib/src/incident/incident_writer.dart`: `groupsFor`, `lockGroups`, `prepare` and `apply` (for fired and cleared changes) with raw SQL in the caller's transaction, a `beforeQuery` hook (C8), `lock_set_stale` and `group_not_locked`, counters and host reference counts, links, and one activity row per effect. Verify: the rows of 5.1 turn green, and a helper asserts after every mixed scenario that stored counters equal a recount from `incident_alerts` and `incident_hosts`.
- [x] 5.3 Add the C3 doc comment on `TombstoneSweep` in `lib/src/state/tombstone_sweep.dart`, and a db test that the sweep keeps an alert referenced by `incident_alerts`. Verify: the test passes.

## 6. Operator actions

- [x] 6.1 Write failing db tests for the rows in `incident_operator_test.dart` and `incident_refire_test.dart` (the re-fire fixtures need a close), including the rule removed and published again (owner approval Q1) and both former-member fixtures as rebuilt in design review round 9; verify they fail for the missing operator methods.
- [x] 6.2 Implement `acknowledge`, `unacknowledge` and `close` on the writer, each taking an expected version and an operator actor, with `stale_version`, `incident_closed`, `already_closed` and `actor_required`. Verify: the rows of 6.1 turn green.

## 7. Locking and concurrency

- [x] 7.1 Write the db tests in `incident_locking_test.dart` on separate connections, coordinated by completers and advisory-lock waits, never sleeps: COR-1, COR-2 in both lock orders, opposite-order batches, reciprocal re-fires, the link insert that does not wait, the batch that opens then joins, the moved membership that forces `lock_set_stale`, and the store's rejection of a second admitting incident. The lock plan already exists from 5.2, so for each test that passes on its first run, verify it fails when the step it proves is removed (group locks, ascending order, or the stale check), then restore the step. Verify: the rows turn green.

## 8. Integration

- [x] 8.1 Run `mise run check` and `mise run test -- --tags db`; verify both pass and every test map row is green.
- [x] 8.2 Run `mise exec -- openspec validate incident-state-and-lifecycle --strict`; verify it passes.

## Workflow follow-up

- Pre-ship review (OMP route, at most 4 rounds), then the pull request, the watch, and the archive on the PR branch.
