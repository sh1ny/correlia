# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | red |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | red |
| dead-letter-operations → Bounded dead-letter listing | DUR-4 a failed output is visible to an operator | `correlia_server/test/e2e/dead_letter_recovery_e2e_test.dart` | `dur_4_dead_delivery_is_visible_and_replays` | red |
| dead-letter-operations → Bounded replay selection and audit | Malformed replay continuation | `correlia_server/test/e2e/dead_letter_operations_e2e_test.dart` | `malformed_replay_continuations_do_not_requeue_or_audit` | red |
| dead-letter-operations → Protected operational status | Pressure and recovery visible to the demo | `correlia_server/test/e2e/dead_letter_recovery_e2e_test.dart` | `operator_status_tracks_pressure_and_recovery` | red |
| dead-letter-operations → Authorize queue calls by current person | Q1 People inspect and replay failures | `correlia_server/test/e2e/dead_letter_operations_e2e_test.dart` | `admin_success_redacts_and_attributes` | red |
| dead-letter-operations → Authorize queue calls by current person | Q2 A selection grants no access | `correlia_server/test/e2e/dead_letter_operations_e2e_test.dart` | `a_selection_grants_no_access` | red |
| dead-letter-operations → Authorize queue calls by current person | Q4 Operators cannot inspect failures | `correlia_server/test/e2e/dead_letter_operations_e2e_test.dart` | `operators_cannot_inspect_failures` | red |
| dead-letter-operations → Authorize queue calls by current person | Q3 Unattended demo | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `mise check verifies all eight delivered observations and releases its run` | red |
| evaluation-packaging → Maintain production queues as a signed-in person | PK32 Maintenance with a code | `tool/evaluation/test/upgrade_test.dart` | `signed_in_maintenance_uses_the_shipped_recipe` | red |
| evaluation-packaging → Maintain production queues as a signed-in person | PC8 Maintenance refuses other credentials | `tool/evaluation/test/upgrade_test.dart` | `signed_in_maintenance_uses_the_shipped_recipe` | red |
| workspace-tooling → Interactive console check | AC12 No demo exception | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `demo checks sign in without leaking proof` | red |

The table lists tests that change. Other scenarios inherit their green mapping by name from the archived test maps for [access](../archive/2026-12-24-local-production-mode/tasks.md#test-map), [listing and replay](../archive/2026-12-24-signed-in-operators/tasks.md#test-map), [status](../archive/2026-12-04-fix-icinga-stream-storage-budget/tasks.md#test-map) and [the demo](../archive/2026-12-24-signed-in-console-access/tasks.md#test-map). Rerun those checks with their groups.

Wait for the coordinator's design approval, the owner's approval of the split, design and build, and `https-access` on main. Use `mise`, tier tags, independent fixtures, injected clocks and barriers for commits, mail, readiness and exits. Never depend on runner speed or read prose as test input.

## 1. Record the admin boundary

- [ ] 1.1 Resolve A1 against merged main. Take in HTTPS, reconcile every overlapping file and refresh the full modified requirement blocks, including any new scenarios and map rows. Verify that only the four role minima change in the access list and run `mise exec -- openspec validate admin-only-dead-letters --strict`. Stop on conflicting behavior.
- [ ] 1.2 Record S1 and C1 in ADR 0053 after checking the next free number. Update the architecture's API description and index and align the M4b dead-letter text with admin reads and replay. Correct SEC-4 in `docs/plan/acceptance-scenarios.md` to match AC2: an otherwise eligible unary call returns a typed refusal with HTTP 400 for an insufficient role and 401 without a valid session. Do not change the transport. Verify against the real AC2 responses, not a test of the document. Limit ADR supersession to the queue minimum.

## 2. Require a current admin on every queue call

- [ ] 2.1 Update AC1 and AC2 in `call_access_e2e_test.dart` for all four calls. Keep AC5's operator transition on an actual operator method and add queue denial until admin promotion, then demotion on the same session. Run the tests and show that the old server admits the operator.
- [ ] 2.2 Cover Q1, Q2 and Q4 in `dead_letter_operations_e2e_test.dart`. Rename the success test for its two distinct admins. Try both kinds, valid single and batch work, unknown IDs, bad filters and valid and malformed continuations. Demote a selector to operator, then viewer, restore admin and continue. Compare failure rows, attempts, allowances, raw work, deliveries and ledger before and after refusals. Keep anonymous, expired, removed, source and old-token cases. In `support/denied_callers.dart` use an otherwise qualified admin for wrong-process and unready queue calls. Verify the operator case fails before D1.
- [ ] 2.3 Implement D1 in `OperatorRuntime.admit` and both endpoint callers. Preserve session and readiness checks, typed denials, registry and incident access. Update endpoint comments and regenerate with the pinned generator. Verify AC1 through AC5, LP5, Q1, Q2, Q4, the registry test and `incident_operator_e2e_test.dart`. Mark passing red rows green. Check that generated RPC signatures do not change.
- [ ] 2.4 Show that the old operator fixtures cannot inspect pressure, reach continuation validation or list the DUR-4 failure. Use admins for those checks and successful queue calls in `dead_letter_recovery_e2e_test.dart`, `incident_delivery_e2e_test.dart`, `people_rpc_test.dart` and `dead_letter_operations_e2e_test.dart`. Keep real operators for allowed non-queue actions. Verify these files, the denied-caller matrix and the inherited queue DB cases. Mark the three rows green. Keep historical machine attribution and the human actor kind unchanged.
- [ ] 2.5 Carry C2 through the queue delta and update the dead-letter purpose at spec sync. In `docs/sign-in.md`, `docs/ingest-pipeline.md` and the client changelog, correct the role table, code example, smoke check and replay instructions. Explain that pipeline references to operator replay mean a manual action, not permission for the operator role. Verify the admin example against the calls in Q1 and the operator refusal against Q4.

## 3. Run the private demo as an admin

- [ ] 3.1 Exercise Q3 and AC12 against D1. Assert both replay actors match the private runner, the visitor still cannot read status, and a wrong code stops the run without disclosing proof. Show the old runner fails at the first protected queue call.
- [ ] 3.2 Implement D2 in `tool/demo/operator.dart` and `tool/demo/enrichment_demo.dart` under `correlia_server`. Update the runner's role wording, the matching output and refusal assertions, `test/support/enrichment_demo_process.py` and `docs/runbooks/enrichment-demo.md`. In `enrichment_demo_evidence_e2e_test.dart` use an admin for delivery recovery. Keep the merged mail barriers. Run the demo rows above, the evidence test, `owned_http_test.dart` and the refused-sign-in case. Mark Q3 and AC12 green only after the actual run.

## 4. Ship the admin maintenance recipe

- [ ] 4.1 Exercise PK32 and PC8 in `tool/evaluation/test/upgrade_test.dart`. Invite a separate admin for paging and repaired replay. Test both commands as an operator and a viewer. Assert no data or replay on refusal, stable admin attribution on success and session cleanup. Keep the wrong-code and machine checks. Add operator denial to the raw lab listing in `m2_lab_dead_list_e2e_test.dart`. Show the old recipe still recommends an operator in `tool/test/dead_letters_test.dart`.
- [ ] 4.2 Carry C3 into the packaging delta. Correct the help and refusal in `tool/evaluation/bundle/dead-letters`, the bundle instructions and matching script expectations. Verify both commands and sign-out errors, interruptions and no automatic replay with the script and lab tests. Keep Icinga status available to operators.
- [ ] 4.3 Run the mapped installed check and `credentials_test.dart` serially on a private installation per `.github/workflows/evaluation-verify.yml`. Verify PK32, PC8, preserved HTTPS access, stable delivery identity, no leaked codes and no leftover test resources. Mark passing rows green. Recount against the approved size before shipping.
