# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| correlation-rules → An optional team names a registered key | AS1 JSON and YAML preserve keys | `correlia_server/test/unit/correlation/rules_test.dart` | `AS1 JSON and YAML preserve keys` | green |
| correlation-rules → An optional team names a registered key | AS2 Malformed assignment | `correlia_server/test/unit/correlation/rules_test.dart` | `AS2 Malformed assignment` | green |
| correlation-rules → An optional team names a registered key | AS3 First missing key | `correlia_server/test/db/correlation_publication_test.dart` | `AS3 First missing key` | green |
| correlation-rules → An optional team names a registered key | AS4 Guarded restore | `correlia_server/test/db/correlation_publication_test.dart` | `AS4 Guarded restore` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | An older publisher attempts to erase correlation rules | `correlia_server/test/db/correlation_publication_test.dart` | `publisher version three cannot remove correlation` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The previous publisher cannot erase a reopen window | `correlia_server/test/db/correlation_publication_test.dart` | `the_previous_publisher_cannot_erase_a_reopen_window` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The current publisher changes the configuration | `correlia_server/test/db/correlation_publication_test.dart` | `The current publisher changes the configuration` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | A version-5 publisher cannot erase incident subscriptions | `correlia_server/test/db/correlation_publication_test.dart` | `A version-5 publisher cannot erase incident subscriptions` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | AS5 An old publisher cannot erase assignment | `correlia_server/test/db/correlation_publication_test.dart` | `AS5 An old publisher cannot erase assignment` | green |
| incident-correlation → An incident keeps its opening team | AS6 Independent openings | `correlia_server/test/db/team_assignment_test.dart` | `AS6 Independent openings` | green |
| incident-correlation → An incident keeps its opening team | AS7 Edit while admitting | `correlia_server/test/db/incident_admission_test.dart` | `AS7 Edit while admitting` | green |
| incident-correlation → An incident keeps its opening team | AS8 Reopen or replace | `correlia_server/test/db/incident_refire_test.dart` | `AS8 Reopen or replace` | green |
| incident-correlation → An incident keeps its opening team | AS9 Operator moves | `correlia_server/test/db/incident_operator_test.dart` | `AS9 Operator moves` | green |
| alert-state → An alert stores the final applicable team label | AS11 Insert and recovery | `correlia_server/test/db/incident_selection_test.dart` | `AS11 Insert and recovery` | green |
| alert-state → An alert stores the final applicable team label | AS12 Replace and clear | `correlia_server/test/db/team_assignment_test.dart` | `AS12 Replace and clear` | green |
| alert-state → An alert stores the final applicable team label | AS13 Losing evidence | `correlia_server/test/db/alert_state_test.dart` | `AS13 Losing evidence` | green |
| alert-state → An alert stores the final applicable team label | AS14 Reconciliation | `correlia_server/test/db/icinga2_stream_state_test.dart` | `AS14 Reconciliation` | green |
| alert-state → An alert stores the final applicable team label | AS15 Exact text | `correlia_server/test/db/team_assignment_test.dart` | `AS15 Exact text` | green |
| alert-state → An alert stores the final applicable team label | AS16 Bad label input | `correlia_server/test/db/matcher_pipeline_test.dart` | `AS16 Bad label input` | green |
| alert-state → An alert stores the final applicable team label | AS17 Ordered fold | `correlia_server/test/db/incident_pipeline_race_test.dart` | `AS17 Ordered fold` | green |
| alert-state → Applied observations update state in place | ID-7c severity changes in place | `correlia_server/test/db/alert_state_test.dart` | `id_7c_severity_changes_in_place` | green |
| alert-state → Applied observations update state in place | ID-7b severity-labelled alerts are separate | `correlia_server/test/db/alert_state_test.dart` | `id_7b_severity_labelled_alerts_are_separate` | green |
| alert-state → Applied observations update state in place | Newer repeat with no visible change | `correlia_server/test/unit/state/transition_test.dart` | `newer_repeat_with_no_visible_change` | green |
| durable-pipeline → Assignment commits under the processing pin | AS18 Offline cutover | `correlia_server/test/db/incident_pipeline_upgrade_test.dart` | `AS18 Offline cutover` | green |
| durable-pipeline → Assignment commits under the processing pin | AS19 Retry and replay | `correlia_server/test/db/incident_pipeline_retry_test.dart` | `AS19 Retry and replay` | green |
| durable-pipeline → Assignment commits under the processing pin | AS21 Query under a pin | `correlia_server/test/db/incident_selection_test.dart` | `AS21 Query under a pin` | green |
| team-access → Alert visibility follows crossed teams | TR1 Past teams win | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR1 Past teams win` | green |
| team-access → Alert visibility follows crossed teams | TR2 Crossing changes access | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR2 Crossing changes access` | green |
| team-access → Alert visibility follows crossed teams | TR3 Registered key | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR3 Registered key` | green |
| team-access → Alert visibility follows crossed teams | TR4 Fresh install and upgrade keep the firing index | `correlia_server/test/db/team_access_schema_test.dart` | `TR4 Fresh install and upgrade keep the firing index` | green |

Coverage shared across scenarios (paths under `correlia_server/test/`):

- AS3 tests the absent local key and exact diagnostic, including the empty registry. That is also the check for a transferred file in AS4. `e2e/ingest_bootstrap_e2e_test.dart` already checks exit 1 and no input echo for malformed files.
- AS7 checks the two pins in sequence instead of AS10. `db/incident_pipeline_race_test.dart` already checks one opening, join and crossing in `COR-1 concurrent threshold crossing`.
- TA5 in `db/team_access_schema_test.dart` checks SQLSTATE 23503 and unchanged rows for a missing incident team. That covers the constraint behind AS20, not recovery of unsupported partial restores.
- AS16 covers the rejected patch formerly repeated in AS21. AS21 checks the accepted query result under its original pin.
- Instead of AS22, AS11 and AS15 prove storage, TR4 checks old public alerts and TR3 registers the exact key without another observation. `LV5 Historical alert, current rights` in `db/team_alert_snapshot_test.dart` checks the feed against current keys and `TR26 Alert over event` in `db/rule_simulator_test.dart` checks that stored simulation uses the alert over the event.

Draft for the coordinator's independent FULL review. Do not apply until the review gate and owner approval. Red means prove the new behavior fails first, not that tests ran during planning. For each changed row run the named test and turn it green when it passes. Rerun carried green cases with their group. Use `correlia_server/` as the base for paths below.

## Size

| Change and reuse | Code | Tests before allowance |
|---|---:|---:|
| Step 29 and protocol updates, replacing the existing 36-line lock function and both guards. Reuse the 99-line upgrade and 344-line schema harnesses. | 95 | 170 |
| Final label and locked fold in the 370-line service and the call into it. Reuse selection and page encoding. | 78 | 325 |
| Rule field and one publication query in the 474-line document and 659-line repository. Reuse the 576-line publication tests. | 75 | 210 |
| Opening record in the 500-line store. Exercise placement, visibility, rollback and replay using the 512-line admission and 357-line alert read tests. | 17 | 255 |
| Total | 265 | 960 |

13 tasks in five groups. Five existing specs, none new. 30 scenarios. Allow 1.7 times the test estimate, or 1,632 test lines and 1,897 hand-written lines including code. No generated lines. Allow 915 planning and documentation lines including ADR, guides, query, evidence and archive sync. At about 50 bytes per hand-written line and 105 per planning line, plus 39 kB for context and headers, allow 230 kB and 92,000 review tokens including instructions and repeated plan context. No split. Stop for the coordinator if scope grows by half or exceeds a limit.

Use the existing test fixtures and shipped inputs, never prose. Give each `withServerpod` its tier tag. Run the gaming check before any test that starts a database. Use isolated embedded databases, injected clocks, explicit barriers and observable commit order. Never assert runner speed. Use `mise exec --` for targeted checks and keep every case independent. No manual team seeds outside fixtures. No screenshots, full builds or load runs in groups 1 through 4.

## 1. Upgrade both writers offline

- [x] 1.1 Extend `test/db/correlation_publication_test.dart` and `incident_pipeline_upgrade_test.dart` for AS5, AS18 and the current publisher. Use fixture snapshot JSON for the assigned predecessor until group 3 adds the parser. Reproduce the accepted version-6 write and processor-2 completion on main. Cover a matching expectation, no teams, both trigger targets, missing versions, a populated 28 with old pins, fresh and concurrent starts, injected failure after replacing functions, restart and successful processing exactly once. Prove rejected pending updates and deletes roll back a preceding effect. Keep the older publisher and processor tests.
- [x] 1.2 Implement D2 as one forward step, including the initial insert column. Register it and update both protocol markers. Change the expected step from 28 to 29 in `../tool/evaluation/test/lifecycle_test.dart` (two places). Adjust `test/support/storage_budget.dart` for 29, preserving earlier fixture markers, and `test/db/output_pressure_test.dart:820`. In `team_access_schema_test.dart` seed pre-27 and pre-28 rows with fixture SQL for those schemas, not today's processor against yesterday's fence. Preserve the populated notes, receipts, members, index failure and row comparisons. Run AS5, AS18, the four carried publisher cases including current, TA4, TR4, schema step, output pressure and publisher version tests. Confirm no repair drop or generated change.
- [x] 1.3 Add "Upgrade for team assignment" to `../docs/ingest-pipeline.md` for the step, backup, startup failure, mixed processes and data lost on restore. Remove stale statements about unchecked live reads. Check `../changes/0.2.0.md` against the observed messages and stopped upgrade. Verify both documents distinguish write rejection from read safety. Do not edit 0.1.0 or `VERSION`.

## 2. Carry the accepted label to the alert write

- [x] 2.1 Write AS11 through AS17 and update both TR4 paths. In AS13 first process a winner and assert its non-null stored key before sending losing evidence. Check that the same key survives each loser. Show the empty initial key and wrong retained update on main. Use a fixed fingerprint for changes, including changes by enrichment, and a distinct fingerprint control. Include no rules, first recovery, accepted and rejected overrides, duplicate freshness, same-key conflicts, confirmation after a winner, a new tombstone and a cleared key in a multi-item fold. Force the forecast to lose and win under a controlled transaction barrier. Check legal escaped and multibyte values across a byte page boundary and the invalid canonical cases. Preserve the three existing display/version tests.
- [x] 2.2 Pass `_Selection.events` into the locked write as in D4. Project only the exact key, handle NUL without changing evidence, preserve source display and clear explicitly on omission. Keep both insert and dirty update paths and plan revalidation. Write C3 at `AlertStateService.locked`. Verify AS11 through AS17, TR4, all three carried alert-state cases and the existing tombstone, alert, stream state, incident selection and matcher pipeline files. Also run `test/db/pipeline_routing_test.dart` and `test/db/incident_capacity_test.dart`: a batch over the bound still fails once with `batch_bound`. Check the single insert takes no second UPDATE, no team lookup or extra activity. Check byte paging rather than assuming a fixed statement count for long text.
- [x] 2.3 Correct the step-28 note in `../docs/ingest-pipeline.md` for winners, stale updates, no backfill and the silent-sync exception. Document identity differences, NUL, unchanged versions, unknown labels and the effect on stored simulation. Compare with AS11 through AS17 and the release note. Confirm the guide never promises an expiry date for old public alerts.

## 3. Publish and load rule assignments

- [x] 3.1 Write AS1 through AS4. Use actual JSON and YAML loading, both supported formats, an old fixed byte and hash fixture, explicit defaults and a one-field digest comparison. Exercise null, empty, non-string, NUL, malformed Unicode, quoted scalars, spaces, case, display names, repeated keys and reversed priorities. Show the closed field list fails. Test both publication entries, first expectation, stale and missing guards, identical restart, removal and restore. In AS3 assert the exact field and message without the value. Check active state, imported secrets and rule order after refusal. Extend `test/db/rule_simulator_test.dart` for syntax-only drafts and unchanged preview fields.
- [x] 3.2 Implement D1 in the shared parser, canonical rules and `_publish`. Validate before writes, including on identical restart. Check zero lookups for omission and one bound lookup for 32 named rules. Run AS1 through AS5, existing correlation rules, publication, simulator, CLI and ingest configuration tests. Check unknown-team and invalid-team fields and no value leakage. Document both syntaxes, expectations and the difference between simulation and activation in `../docs/ingest-pipeline.md` without assigning the shipped example. Explain that an unknown key stops startup with exit 1 without changing the active configuration. Correct the key or remove `team`, then start again.

## 4. Pin ordinary incident openings and prove access

- [x] 4.1 Add AS6 through AS9, AS19 and AS21. Open through the pipeline and show the candidate's team is lost on main. In AS7 process two pins in sequence and assert the opening snapshot and team together. Exercise cap, close, reopen, rule edits, hidden counts, merge, split and link with operator rights on both sides. Use separate retry and explicit replay histories, including delivery-only replay. Test query acceptance and first crossing. Pair outsiders with an admin, members, a public control and a missing control on the reads.
- [x] 4.2 Implement D3 in the opening branch only. Verify AS6 through AS9, AS19, AS21, TA5 and TR1 through TR3. Run the existing admission, refire, operator, locking, race, selection, retry, raw and delivery replay, team read, feed and stored-simulation cases touched by these fixtures. Check opening snapshots, both assignments, counts and output bytes after rollback and retry. Confirm a hidden link or placement gives no rights and a readable incident still shows all members. No new access predicate.
- [x] 4.3 Record C1 and C2 in ADR 0059 and update `../openspec/architecture.md` and its ADR index. Add a false-label warning and one copyable read-only query to `../docs/ingest-pipeline.md`. For a tenant and fingerprint return the stored key, registration status and every crossed incident with team, rule and snapshot. Check former placements and an alert without incidents. Explain visibility in `../docs/console-feed.md`. Compare with the release note, TR1 through TR4 and ADRs 0055, 0057 and 0058. Check for misleading claims about old data, administration, audit, timers and outputs. No team administration or SEC-7 sign-off.

## 5. Check the finished upgrade and burst cost locally

- [x] 5.1 After the gaming check, run the existing `test/e2e/ingest_bootstrap_e2e_test.dart` and the two affected bundle lifecycle cases from 1.2. Keep builds here. No new screen or capture.
- [x] 5.2 [evidence] Compare the built SQL with the SQL measured in the design. Only if it differs, run the gaming check and repeat the comparison against main with the same isolated data, pages and long labels. Report statement counts, p50, p95, plans, sizes, burst delta and row budget pressure, then remove only this run's database. Otherwise cite the design measurements. Leave contention to 2f. Reconcile all 30 map rows, recount requirement descriptions and run `mise exec -- openspec validate team-assignment --strict` at the root. Record results without a CI timing gate → evidence/write-cost.md
