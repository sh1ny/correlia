# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| correlation-rules → An optional team names a registered key | AS1 JSON and YAML preserve keys | `correlia_server/test/unit/correlation/rules_test.dart` | `AS1 JSON and YAML preserve keys` | red |
| correlation-rules → An optional team names a registered key | AS2 Malformed assignment | `correlia_server/test/unit/correlation/rules_test.dart` | `AS2 Malformed assignment` | red |
| correlation-rules → An optional team names a registered key | AS3 First missing key | `correlia_server/test/db/correlation_publication_test.dart` | `AS3 First missing key` | red |
| correlation-rules → An optional team names a registered key | AS4 Guarded restore and transfer | `correlia_server/test/db/correlation_publication_test.dart` | `AS4 Guarded restore and transfer` | red |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | An older publisher attempts to erase correlation rules | `correlia_server/test/db/correlation_publication_test.dart` | `publisher version three cannot remove correlation` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The previous publisher cannot erase a reopen window | `correlia_server/test/db/correlation_publication_test.dart` | `the_previous_publisher_cannot_erase_a_reopen_window` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | The current publisher changes the configuration | `correlia_server/test/db/correlation_publication_test.dart` | `The current publisher changes the configuration` | red |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | A version-5 publisher cannot erase incident subscriptions | `correlia_server/test/db/correlation_publication_test.dart` | `A version-5 publisher cannot erase incident subscriptions` | green |
| correlation-rules → Fence configuration publishers that do not understand correlation rules | AS5 An old publisher cannot erase assignment | `correlia_server/test/db/correlation_publication_test.dart` | `AS5 An old publisher cannot erase assignment` | red |
| incident-correlation → An incident keeps its opening team | AS6 Independent openings | `correlia_server/test/db/team_assignment_test.dart` | `AS6 Independent openings` | red |
| incident-correlation → An incident keeps its opening team | AS7 Edit while admitting | `correlia_server/test/db/incident_admission_test.dart` | `AS7 Edit while admitting` | red |
| incident-correlation → An incident keeps its opening team | AS8 Reopen or replace | `correlia_server/test/db/incident_refire_test.dart` | `AS8 Reopen or replace` | red |
| incident-correlation → An incident keeps its opening team | AS9 Operator moves | `correlia_server/test/db/incident_operator_test.dart` | `AS9 Operator moves` | red |
| incident-correlation → An incident keeps its opening team | AS10 Two pins race | `correlia_server/test/db/incident_pipeline_race_test.dart` | `AS10 Two pins race` | red |
| alert-state → An alert stores the final applicable team label | AS11 Insert and recovery | `correlia_server/test/db/incident_selection_test.dart` | `AS11 Insert and recovery` | red |
| alert-state → An alert stores the final applicable team label | AS12 Replace and clear | `correlia_server/test/db/team_assignment_test.dart` | `AS12 Replace and clear` | red |
| alert-state → An alert stores the final applicable team label | AS13 Losing evidence | `correlia_server/test/db/alert_state_test.dart` | `AS13 Losing evidence` | red |
| alert-state → An alert stores the final applicable team label | AS14 Reconciliation | `correlia_server/test/db/icinga2_stream_state_test.dart` | `AS14 Reconciliation` | red |
| alert-state → An alert stores the final applicable team label | AS15 Exact text | `correlia_server/test/db/team_assignment_test.dart` | `AS15 Exact text` | red |
| alert-state → An alert stores the final applicable team label | AS16 Bad label input | `correlia_server/test/db/matcher_pipeline_test.dart` | `AS16 Bad label input` | red |
| alert-state → An alert stores the final applicable team label | AS17 Ordered fold | `correlia_server/test/db/incident_pipeline_race_test.dart` | `AS17 Ordered fold` | red |
| alert-state → Applied observations update state in place | ID-7c severity changes in place | `correlia_server/test/db/alert_state_test.dart` | `id_7c_severity_changes_in_place` | green |
| alert-state → Applied observations update state in place | ID-7b severity-labelled alerts are separate | `correlia_server/test/db/alert_state_test.dart` | `id_7b_severity_labelled_alerts_are_separate` | green |
| alert-state → Applied observations update state in place | Newer repeat with no visible change | `correlia_server/test/unit/state/transition_test.dart` | `newer_repeat_with_no_visible_change` | green |
| durable-pipeline → Assignment commits under the processing pin | AS18 Offline cutover | `correlia_server/test/db/incident_pipeline_upgrade_test.dart` | `AS18 Offline cutover` | red |
| durable-pipeline → Assignment commits under the processing pin | AS19 Retry and replay | `correlia_server/test/db/incident_pipeline_retry_test.dart` | `AS19 Retry and replay` | red |
| durable-pipeline → Assignment commits under the processing pin | AS20 Lost referenced team | `correlia_server/test/db/incident_pipeline_retry_test.dart` | `AS20 Lost referenced team` | red |
| durable-pipeline → Assignment commits under the processing pin | AS21 Query and rejection | `correlia_server/test/db/incident_selection_test.dart` | `AS21 Query and rejection` | red |
| team-access → Alert visibility follows crossed teams | TR1 Past teams win | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR1 Past teams win` | green |
| team-access → Alert visibility follows crossed teams | TR2 Crossing changes access | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR2 Crossing changes access` | green |
| team-access → Alert visibility follows crossed teams | TR3 Registered key | `correlia_server/test/db/team_alert_snapshot_test.dart` | `TR3 Registered key` | green |
| team-access → Alert visibility follows crossed teams | TR4 Fresh install and upgrade keep the firing index | `correlia_server/test/db/team_access_schema_test.dart` | `TR4 Fresh install and upgrade keep the firing index` | red |
| team-access → Alert visibility follows crossed teams | AS22 Registration without a new observation | `correlia_server/test/db/team_assignment_test.dart` | `AS22 Registration without a new observation` | red |

Draft for the coordinator's independent FULL review. Do not apply until the review gate and owner approval. Red means prove the new behavior fails first, not that tests ran during planning. For each changed row run the named test and turn it green when it passes. Rerun carried green cases with their group. Use `correlia_server/` as the base for paths below.

## Size

| Change and reuse | Code | Tests before allowance |
|---|---:|---:|
| Step 29 and protocol updates, replacing the existing 36-line lock function and both guards. Reuse the 99-line upgrade and 344-line schema harnesses. | 95 | 170 |
| Final label and locked fold in the 370-line service and the call into it. Reuse selection and page encoding. | 83 | 325 |
| Rule field and one publication query in the 474-line document and 659-line repository. Reuse the 576-line publication tests. | 75 | 250 |
| Opening record in the 500-line store. Exercise placement, visibility, rollback and replay using the 512-line admission and 357-line alert read tests. | 17 | 405 |
| Total | 270 | 1,150 |

13 tasks in five groups. Five existing specs, none new. 33 scenarios. Allow 1.7 times the test estimate, or 1,955 test lines and 2,225 hand-written lines including code. No generated lines. Allow 950 planning and documentation lines including ADR, guides, measurement and archive sync. At about 50 bytes per hand-written line and 105 per planning line, plus 39 kB for context and headers, allow 250 kB and 100,000 review tokens including instructions and repeated plan context. No split. Stop for the coordinator if scope grows by half or exceeds a limit.

Use the existing test fixtures and shipped inputs, never prose. Give each `withServerpod` its tier tag. Use isolated embedded databases, injected clocks, explicit barriers and observable commit order. Never assert runner speed. Use `mise exec --` for targeted checks and keep every case independent. No manual team seeds outside fixtures. No screenshots, full builds or load runs in groups 1 through 4.

## 1. Upgrade both writers offline

- [ ] 1.1 Extend `test/db/correlation_publication_test.dart` and `incident_pipeline_upgrade_test.dart` for AS5, AS18 and the current publisher. Use fixture snapshot JSON for the assigned predecessor until group 3 adds the parser. Reproduce the accepted version-6 write and processor-2 completion on main. Cover a matching expectation, no teams, both trigger targets, missing versions, a populated 28 with old pins, fresh and concurrent starts, injected failure after replacing functions, restart and successful processing exactly once. Prove rejected pending updates and deletes roll back a preceding effect. Keep the older publisher and processor tests.
- [ ] 1.2 Implement D2 as one forward step, including the initial insert column. Register it and update both protocol markers. Adjust `test/support/storage_budget.dart` for 29, preserving earlier fixture markers, and `test/db/output_pressure_test.dart:820`. In `team_access_schema_test.dart` seed pre-27 and pre-28 rows with fixture SQL for those schemas, not today's processor against yesterday's fence. Preserve the populated notes, receipts, members, index failure and row comparisons. Run AS5, AS18, the four carried publisher cases including current, TA4, TR4, schema step, output pressure and publisher version tests. Confirm no repair drop or generated change.
- [ ] 1.3 Update `../docs/ingest-pipeline.md` for the step, backup, startup failure, mixed processes and recovery. Remove stale statements about unchecked live reads. Check `../changes/0.2.0.md` against the observed messages and stopped upgrade. Verify both documents distinguish write rejection from read safety. Do not edit 0.1.0 or `VERSION`.

## 2. Carry the accepted label to the alert write

- [ ] 2.1 Write AS11 through AS17 and update both TR4 paths. Show the empty initial key and wrong retained update on main. Use a fixed fingerprint for changes, including changes by enrichment, and a distinct fingerprint control. Include no rules, first recovery, accepted and rejected overrides, duplicate freshness, same-key conflicts, confirmation after a winner, a new tombstone and a cleared key in a multi-item fold. Force the forecast to lose and win under a controlled transaction barrier. Check legal escaped and multibyte values across a byte page boundary and the invalid canonical cases. Preserve the three existing display/version tests.
- [ ] 2.2 Pass `_Selection.events` into the locked write as in D4. Project only the exact key, handle NUL without changing evidence, preserve source display and clear explicitly on omission. Keep both insert and dirty update paths and plan revalidation. Write C3 at `AlertStateService.locked`. Verify AS11 through AS17, TR4, all three carried alert-state cases and the existing tombstone, alert, stream state, incident selection and matcher pipeline files. Check the single insert takes no second UPDATE, no team lookup or extra activity. Check byte paging rather than assuming a fixed statement count for long text.
- [ ] 2.3 Correct the step-28 note in `../docs/ingest-pipeline.md` for winners, stale updates, no backfill and the silent-sync exception. Document identity differences, NUL, unchanged versions, unknown labels and the effect on stored simulation. Compare with AS11 through AS17 and the release note. Confirm the guide never promises an expiry date for old public alerts.

## 3. Publish and load rule assignments

- [ ] 3.1 Write AS1 through AS4. Use actual JSON and YAML loading, both supported formats, an old fixed byte and hash fixture, explicit defaults and a one-field digest comparison. Exercise null, empty, non-string, NUL, malformed Unicode, quoted scalars, spaces, case, display names, repeated keys and reversed priorities. Show the closed field list fails. Test both publication entries, first expectation, stale and missing guards, identical restart, removal, restore and another registry. Check active state, imported secrets and rule order after refusal. Extend `test/db/rule_simulator_test.dart` for syntax-only drafts and unchanged preview fields.
- [ ] 3.2 Implement D1 in the shared parser, canonical rules and `_publish`. Validate before writes, including on identical restart. Check zero lookups for omission and one bound lookup for 32 named rules. Run AS1 through AS5, existing correlation rules, publication, simulator, CLI and ingest configuration tests. Check unknown-team and invalid-team fields and no value leakage. Document both syntaxes, expectations and the difference between simulation and activation in `../docs/ingest-pipeline.md` without assigning the shipped example.

## 4. Pin ordinary incident openings and prove access

- [ ] 4.1 Add AS6 through AS10 and AS19 through AS22. Open through the pipeline, not by setting `incidents.team_id` after creation. Show that it loses the candidate's team. Race two real pinned workers in both orders. Exercise cap, close, reopen, reassignment edits, hidden counts, merge, split and link with operator rights on both sides. Test the missing-reference failure with an isolated inconsistent pin, without disabling a foreign key. Use separate retry and explicit replay histories, including delivery-only replay. Test query acceptance and rejection, first crossing and registration without an alert update. Pair outsiders with an admin, members, a public control and a missing control on the reads.
- [ ] 4.2 Implement D3 in the opening branch only. Verify AS6 through AS10, AS19 through AS22 and TR1 through TR3. Run the existing admission, refire, operator, locking, race, selection, retry, raw and delivery replay, team read, feed and stored-simulation cases touched by these fixtures. Check opening snapshots, both assignments, counts and output bytes after rollback and retry. Confirm a hidden link or placement gives no rights and a readable incident still shows all members. No new access predicate.
- [ ] 4.3 Record C1 and C2 in ADR 0059 and update `../openspec/architecture.md` and its ADR index. Add the read-only diagnosis procedure and false-label warning to `../docs/ingest-pipeline.md` and the visibility consequences to `../docs/console-feed.md`. Compare with the release note, AS22 and ADRs 0055, 0057 and 0058. Check for misleading claims about old data, administration, audit, timers and outputs. No team administration or SEC-7 sign-off.

## 5. Check the finished upgrade and burst cost locally

- [ ] 5.1 After the gaming check permits heavy work, exercise the built entry point with `test/e2e/ingest_bootstrap_e2e_test.dart` and a self-contained assignment fixture. Verify exit 1, the full AS3 field diagnostic without a supplied value, a valid unassigned restart and unchanged access on an empty registry. Use process readiness and exit barriers. Check any required build here only. No UI changed, so no browser capture is due. If a new visual state proves necessary, stop for the coordinator and obtain the approved drawing before building it.
- [ ] 5.2 [evidence] After the gaming check, compare final SQL with main on the design's isolated data, page sizes and long labels. Report statement counts, p50, p95, plans, sizes, burst delta and any pressure on the row budget. Remove only this run's database. Reconcile all 33 map rows, count modified descriptions again, run `mise exec -- openspec validate team-assignment --strict` at the root and record the results without a CI timing gate → evidence/write-cost.md
