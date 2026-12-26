# Tasks

The owner approved implementation once the corrections are checked. Wait for the independent review record. Write failing behavior tests before each implementation, run the named files and switch each red row to green only after its assertions pass. AC1 and P11 can pass before the feature exists. They guard existing behaviour. Green rows identify retained coverage on main, not a run of this proposed change.

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| team-access → One incident access decision | TA1 Opposite roles | `correlia_server/test/db/team_access_test.dart` | `TA1 Opposite roles` | green |
| team-access → One incident access decision | TA2 Many memberships | `correlia_server/test/db/team_access_test.dart` | `TA2 Many memberships` | green |
| team-access → One incident access decision | TA3 No caller bypass | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `TA3 No caller bypass` | green |
| team-access → Empty registry on installation and upgrade | TA4 Install and upgrade without assignment | `correlia_server/test/db/team_access_schema_test.dart` | `TA4 Install and upgrade without assignment` | green |
| team-access → Empty registry on installation and upgrade | TA5 One role per person and team | `correlia_server/test/db/team_access_schema_test.dart` | `TA5 One role per person and team` | green |
| people → Current membership | P4 Manage a person | `correlia_server/test/db/people_test.dart` | `role follows the same person` | green |
| people → Current membership | P5 No delegated privilege | `correlia_server/test/e2e/people_rpc_test.dart` | `only current admins manage people` | green |
| people → Current membership | P6 Remove and invite again | `correlia_server/test/db/people_test.dart` | `reinvite restores no previous proof` | green |
| people → Current membership | P7 One person across sign-in methods | `correlia_server/test/db/people_test.dart` | `linked identities share one role` | green |
| people → Current membership | P10 Removal clears every team role | `correlia_server/test/e2e/team_access_e2e_test.dart` | `P10 Removal clears every team role` | green |
| people → Current membership | P11 Failed removal preserves grants | `correlia_server/test/db/people_test.dart` | `P11 Failed removal preserves grants` | green |
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | green |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | green |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | LP5 Production request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | H15 No privilege from the site | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | H16 Revoked live access | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | AC13 Team rights stop at the incident | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC13 Team rights stop at the incident` | green |
| call-access → Changes take effect without another sign-in | AC5 Same session | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC5 Same session` | green |
| call-access → Changes take effect without another sign-in | AC6 Removal, sign-out or expiry | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC6 Removal, sign-out or expiry` | green |
| call-access → Changes take effect without another sign-in | AC14 Same session after a team change | `correlia_server/test/e2e/team_access_e2e_test.dart` | `AC14 Same session after a team change` | green |
| incident-operator-api → Retried actions have one committed result | Lost replies do not repeat actions | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `Lost replies do not repeat actions` | green |
| incident-operator-api → Retried actions have one committed result | Concurrent use of the same key | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Concurrent use of the same key` | green |
| incident-operator-api → Retried actions have one committed result | Reusing a committed key with different inputs | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Reusing a committed key with different inputs` | green |
| incident-operator-api → Retried actions have one committed result | A refused action does not reserve the key | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `A refused action does not reserve the key` | green |
| incident-operator-api → Retried actions have one committed result | I5 Losing access hides a saved result | `correlia_server/test/e2e/team_access_e2e_test.dart` | `I5 Losing access hides a saved result` | green |
| incident-operator-api → Retried actions have one committed result | I6 Changed request names only accessible incidents | `correlia_server/test/e2e/team_access_e2e_test.dart` | `I6 Changed request names only accessible incidents` | green |
| incident-operator-api → Shared storage limits all new operator mutations | Shared storage refusal does not inspect incidents | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `Shared storage refusal does not inspect incidents` | green |
| incident-operator-api → Shared storage limits all new operator mutations | Receipts and private note reads work at the storage limit | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `Receipts and private note reads work at the storage limit` | green |
| incident-operator-api → Shared storage limits all new operator mutations | I7 A full store cannot reveal a hidden incident | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `I7 A full store cannot reveal a hidden incident` | green |
| incident-operator-api → Shared storage limits all new operator mutations | I8 A duplicate waits during sampling | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `A duplicate replays a receipt committed during sampling` | green |
| incident-operator-api → Authorize incident calls by current person | I1 The person takes responsibility | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `The person takes responsibility` | green |
| incident-operator-api → Authorize incident calls by current person | I2 Denial precedes lookup | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Denial precedes lookup` | green |
| incident-operator-api → Authorize incident calls by current person | I3 A retry needs current authority | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `A retry needs current authority` | green |
| incident-operator-api → Authorize incident calls by current person | I4 People and machines never share receipts | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `People and machines never share receipts` | green |
| incident-operator-api → Authorize incident calls by current person | I9 Hidden, absent and readable controls | `correlia_server/test/e2e/team_access_e2e_test.dart` | `I9 Hidden, absent and readable controls` | green |
| incident-operator-api → Authorize incident calls by current person | I10 Both sides before either state | `correlia_server/test/e2e/team_access_e2e_test.dart` | `I10 Both sides before either state` | green |
| incident-operator-api → Authorize incident calls by current person | I11 Private pages require current parent rights | `correlia_server/test/e2e/team_access_e2e_test.dart` | `I11 Private pages require current parent rights` | green |
| incident-operator-api → Team ownership of manual moves | I13 Two authorized teams | `correlia_server/test/e2e/incident_operator_moves_e2e_test.dart` | `I13 Two authorized teams` | green |
| incident-operator-api → Team ownership of manual moves | I14 Split inherits the source | `correlia_server/test/e2e/incident_operator_moves_e2e_test.dart` | `I14 Split inherits the source` | green |

## Size and checks

14 tasks, five groups, four capability files (one new), 41 map rows. Count changed lines on both sides, including fixture helpers. Estimates use the existing 380-line schema test, 412-line people test and shared fixtures in the 650-line action, 925-line move and 1,175-line delivery tests. Add cases to those harnesses rather than building another server.

| Work | Hand-written code | Test estimate before margin | Basis |
|---|---:|---:|---|
| Schema and grant removal | 51 | 360 | One SQL step with standard timeouts, runner, one deletion. 180 for install, populated upgrade and constraints, 180 for people, barriers and reusable seeded grants. |
| Predicate | 125 | 150 | One error order, bound read and act expressions, one aggregate and decision. 150 for the independent role matrix and query count. |
| Admission | 185 | 160 | Split queue and incident guards, actor and typed inputs. Extend call matrix, replay against a refusing predicate. |
| Actions, notes and moves | 205 | 250 | 160 for transaction and page, 45 for split and caller updates. Paired orders, page, wire and move controls. |
| Retries and races | 0 | 210 | Saved results, changed requests, full sample, held grant and fresh-call checks in existing fixtures. No separate no-team suite. |
| Total | 566 | 1,130 | Tests with 70% margin: 1,921. Total hand-written: 2,487. |

Allow two generated diff lines for a client comment, zero generated schema lines and 775 planning lines including review, ADR, guide and spec sync. Allow 216 kB including context: 566 × 38 bytes, 1,921 × 36, 775 × 107, 18 kB context and 24 kB rounding and generator allowance. About 91,000 review tokens at 3.3 bytes per token plus 25,000 for instructions and sources. Recount during apply. Stop for the owner above 20 tasks, eight groups, 4,000 hand-written lines, 250,000 review tokens, or growth of half the estimate. Never narrow the review diff to fit.

Use the existing `db` and `e2e` tags, isolated embedded PostgreSQL, shipped schema and invented fixture data only. Reuse `test/support/incident_operator_process.dart` for real HTTP and `test/support/incident_operator_pipeline.dart` for injected clocks and barriers. Keep mail completion, not a race with inbox delivery. Each case must run alone in either CI shard. No sleeps, timing thresholds, shared grants between tests, prose assertions, new harness or external services. Test paths below are relative to `correlia_server/test/` unless otherwise stated.

## 1. Store empty teams and incident assignments

- [x] 1.1 Record C1 and C2 in ADR 0055 and `openspec/architecture.md` as described in design. Keep the 0053 queue rule and 0054 release entry. Verify links, supersession boundaries and the upgrade warning against the accepted ADRs.
- [x] 1.2 Write TA4 and TA5 against normal startup and a populated step-26 database. Show the absent tables and reference fail the tests. Include duplicate keys, identical names, invalid roles, dangling references and failed-step rollback. Pair the opening test with `db/sign_in_registry_test.dart` to prove even an admin has no creation call.
- [x] 1.3 Implement D1 and D2 in `schema/0027_team_access.sql` and `lib/src/schema/schema_steps.dart`. Run those cases, `db/schema_step_test.dart` and `db/incident_operator_schema_test.dart` through install, upgrade and second start. Compare previous receipts, notes, placements and people, and check a normal labelled opening stays unassigned. Turn TA4 and TA5 green.

## 2. Clear grants on removal

- [x] 2.1 Install the SQL steps before removal in `db/people_test.dart` and `db/sign_in_capacity_test.dart`, outside held sign-ins. In the `people_test.dart` setup, delete `team_member` rows before `person` rows. Add seeded memberships to the existing reinvite path. Show P10 fails for retained grants. Use P11 to check rollback. Include another member, a role change, the last admin and a deliberate failure after deletion but before commit.
- [x] 2.2 Delete grants by the locked person's ID inside `People.remove`. Carry C4 there. Run P4 through P7, P10 and P11, the existing last-admin and removal races, `db/sign_in_capacity_test.dart` and `db/feed_watermark_test.dart`. Verify old proof and old sessions remain invalid on reinvite. Finish P10's private result check in group 5.

## 3. Check every named incident before actions or private reads

- [x] 3.1 Write TA1 and TA2 with a hand-built expected table, not a copy of the predicate. Include admin without grants, opposite roles, two IDs and 50 memberships in 1,000 teams. Show the installation-only check fails. Exercise the real SQL with two and 1,000 teams and count access statements, not elapsed time.
- [x] 3.2 Implement D4's shared SQL decision in `lib/src/people/team_access.dart`. Run TA1 and TA2 with an active and inactive person. Check query parameters, cardinality, admin, null assignment and pair order. No client or ORM model for the registry.
- [x] 3.3 Exercise TA3, AC1, AC13 and I9 through I11 on the old admission path. Write the failing variants of I5 to I7 and AC14 before changing retry behavior. In `e2e/incident_operator_delivery_e2e_test.dart`, change `Shared storage refusal does not inspect incidents`: take ID `99999` out of the `storage_capacity` loop and assert `not_found` separately at capacity and under a saved key with changed inputs, without teams. Keep the stale and authorized controls. For hidden and missing IDs compare callers with no operator rights against callers who still operate elsewhere. Cover every mutation, reversed pairs, empty notes, a second private page, invalid input and a refusing check for an admin with a committed result. Compare status and entire error payload, plus before and after rows.
- [x] 3.4 Change `OperatorRuntime`, both admission callers, `IncidentOperatorEndpoint` and `IncidentOperatorRepository` together. Carry C3 into the retry spec. Check valid targets once at the start of the first transaction or in the note query. Keep login, unauthenticated exceptions, POST restrictions, queue and tool denials, timers and existing lock retries. Run group 3's red rows, I1 to I4, AC1 to AC6, LP5, `db/sign_in_registry_test.dart` and `e2e/incident_operator_e2e_test.dart`. Exercise each inherited permission control. No broadening of the queue guard, even temporarily.

## 4. Preserve teams across manual moves

- [x] 4.1 Add I13 and I14 in the existing moves file. Test differing labels, link and merge versions, notes retained on a closed source and a split from both assigned and unassigned sources. Show the split child wrongly loses its assignment without the insert change. Include each refused direction from I10 and compare state, placements and output side effects.
- [x] 4.2 Copy the source team in `_splitOpening` in `incident_operator_writer.dart`. Check link, merge, reopen and normal persistence never overwrite assignments. Run the moves file and `e2e/incident_operator_membership_races_e2e_test.dart`, including rediscovery after a changed lock set. Verify delivery failure rolls back the child and placement.

## 5. Prove retries and publish the limits

- [x] 5.1 Complete the retry and demotion matrix I5 to I8, AC14 and the RPC part of P10. Exercise fresh and committed requests, changed IDs, reversed link with versions, directional merge, split child, private text, another actor, full and normal storage. Reuse the held sampling case for I8. Do not introduce a new retry loop.
- [x] 5.2 Hold an admitted writer, commit a grant change from another session, release the writer and retry through another API process with the same session. Use the existing transaction probe and a barrier. Verify the original effect occurs once and a later call gets the current decision. Restore access and recover the same result. Run the remaining red rows, both existing retry and pressure groups, `e2e/incident_operator_race_e2e_test.dart` and the delivery file including busy, deadline, storage and output failures. Fix any mismatch before marking green.
- [x] 5.3 Update `docs/sign-in.md` and `docs/ingest-pipeline.md` for D3, HTTPS, the empty upgrade and the unsupported manual-seeding risk. Add `team`, `team_member` and `incidents.team_id` to the preserve list in `docs/ingest-pipeline.md` (Repair migrations). Where the guide or release text describes errors, state that even without teams an operator's missing ID gives `not_found` instead of `storage_capacity` at capacity or `idempotency_conflict` under a saved key with changed inputs. Callers with no operator rights get `operator_access_denied` before lookup. Do not announce team isolation. Regenerate the pinned client and run `mise exec -- dart run tool/bin/tool.dart generated`. Inspect every changed line including SQL, migration inputs and generated changes. Check H15 and H16 through the existing HTTPS job. Validate this change strictly, confirm every map row is green and recount the complete review diff before handoff.
