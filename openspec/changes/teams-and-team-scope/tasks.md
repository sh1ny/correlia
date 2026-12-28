# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| teams → Register and name a team | TM1 Exact identity | `correlia_server/test/db/teams_test.dart` | `TM1 Exact identity` | red |
| teams → Register and name a team | TM2 Duplicate create | `correlia_server/test/db/teams_test.dart` | `TM2 Duplicate create` | red |
| teams → Register and name a team | TM3 Invalid text | `correlia_server/test/db/teams_test.dart` | `TM3 Invalid text` | red |
| teams → Find a team by name | TM4 Narrow a search | `correlia_server/test/db/teams_test.dart` | `TM4 Narrow a search` | red |
| teams → Find a team by name | TM5 Search boundary | `correlia_server/test/db/teams_test.dart` | `TM5 Search boundary` | red |
| teams → Set a member's role | TM6 Set and clear | `correlia_server/test/db/teams_test.dart` | `TM6 Set and clear` | red |
| teams → Set a member's role | TM7 No implicit invitation | `correlia_server/test/db/teams_test.dart` | `TM7 No implicit invitation` | red |
| teams → Read a team's members | TM8 Continue past a removed member | `correlia_server/test/db/teams_test.dart` | `TM8 Continue past a removed member` | red |
| teams → Read a team's members | TM9 Empty or invalid page | `correlia_server/test/db/teams_test.dart` | `TM9 Empty or invalid page` | red |
| team-access → Empty registry on installation and upgrade | TA4 Install and upgrade without assignment | `correlia_server/test/db/team_access_schema_test.dart` | `TA4 Install and upgrade without assignment` | green |
| team-access → Empty registry on installation and upgrade | TA5 One role per person and team | `correlia_server/test/db/team_access_schema_test.dart` | `TA5 One role per person and team` | green |
| team-access → Empty registry on installation and upgrade | TA6 Registration activates stored evidence | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TA6 Registration activates stored evidence` | red |
| people → Team roles follow the person | P10 Removal clears every team role | `correlia_server/test/e2e/team_access_e2e_test.dart` | `P10 Removal clears every team role` | green |
| people → Team roles follow the person | P11 Failed removal preserves grants | `correlia_server/test/db/people_test.dart` | `P11 Failed removal preserves grants` | green |
| people → Team roles follow the person | P12 Grant against removal and invitation | `correlia_server/test/db/people_test.dart` | `P12 Grant against removal and invitation` | red |
| people → Team roles follow the person | P13 Admin and target demotion | `correlia_server/test/db/people_test.dart` | `P13 Admin and target demotion` | red |
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | red |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | red |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | LP5 Production request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | H15 No privilege from the site | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | H16 Revoked live access | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | AC13 Team rights stop at the incident | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC13 Team rights stop at the incident` | green |
| call-access → Exact access list | AC15 Team administration is installation wide | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC15 Team administration is installation wide` | red |
| call-access → Exact access list | AC16 All calls and streams | `correlia_server/test/db/sign_in_registry_test.dart`, `correlia_server/test/e2e/call_access_e2e_test.dart` | `only the listed calls survive a start and a rebuild`, `AC16 All calls and streams` | red |
| call-access → Exact access list | AC17 No resource bypass | `correlia_server/test/e2e/team_access_e2e_test.dart`, `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `AC17 No resource bypass`, `TR6 Refusing check`, `TA3 No caller bypass` | red |

## Size and gates

Draft for the coordinator's independent review, not permission to apply. Record the actual review and the owner's decision before implementation. Paths below are relative to `correlia_server` unless otherwise indicated.

| Work based on main | Hand-written code | Test lines before allowance |
|---|---:|---:|
| Step 30 and markers. Extend the 366-line team schema fixture. | 12 | 70 |
| Validation, protocol YAML, creation, search and pages. Reuse the 32-line People endpoint pattern. | 255 | 255 |
| Member edit and locks. Extend the 238-line People service and 469-line DB tests. | 88 | 185 |
| Endpoint, dispatch and sample. Reuse the 667-line call exercise, 1,037-line team exercise, 93-line fixture and existing TA3 and TR6. | 185 | 515 |
| Real-call load companion and contention beside the 146-line subscribed test and 308-line wide test. | 0 | 695 |
| Total | 540 | 1,720 |

14 tasks, five groups, four deltas, one new capability. 27 scenarios. At 1.7 times the test estimate allow 2,924 test lines, 3,464 hand-written lines in all. Allow 2,150 generated lines for three DTOs, exception and enum on both sides, dispatch, registries, client and test tools. The generated People exception and alert snapshot are 74 and 119 server lines. Allow 1,100 planning and documentation lines including review, evidence, ADR, guides and sync. At 50 bytes per hand-written line, 44 per generated line and 115 per planning line plus 45 kB context and headers, budget 439 kB and 155k review tokens including repeated planning context. Stop for a split decision above 20 tasks, eight groups, 4,000 hand-written lines, 1 MB or 250k tokens. Split the real-call load driver and current-method proof before enabling the five calls, then extend the proof in the API change. No split now.

Use mise, deterministic fixtures, isolated embedded PostgreSQL, explicit tier tags, observed barriers and injected clocks. Never read prose from a test. Keep cases independent under CI sharding. Run the gaming check before database or heavy work. No full builds, browser captures, load measurements or full suites in groups 1 through 4. Each group commits its tests and documentation. No release bump.

## 1. Prepare registry pages and the upgrade

- [ ] 1.1 Extend `test/db/team_access_schema_test.dart` first. Observe missing indexes, then check fresh start, populated step 27 through 30, populated registry fixture at 29, concurrent start, failure between builds, rollback of both indexes and marker, restart and preserved rows. Keep TA4, TA5 and TR4. Verify valid definitions, not plan choices or times.
- [ ] 1.2 Implement D3, register step 30 and change both current-version assertions in `../tool/evaluation/test/lifecycle_test.dart`. Leave historical step 29 and processor 3 checks alone. Run the targeted schema cases including TA4 and TA5. Update upgrade and repair instructions in `../docs/ingest-pipeline.md`. Verify first-start order and rollback against the schema runner.
- [ ] 1.3 Write ADR 0060 carrying C1, C2 and C3. Update `../openspec/architecture.md` and the M4 change 2 text in `../openspec/roadmap.md` as specified. Check the index links, attribution timing and the existing access criteria. Do not edit accepted ADRs or claim SEC-7 has passed.

## 2. Register teams and page by name and person

- [ ] 2.1 Write TM1 through TM5 and TM8 through TM9 against the administration service. Show the missing behavior first. Include distinct admin transactions, competing renames, the exact Unicode and wildcard cases, key lookup beyond 50 identical names, removed anchors, page sizes 0, 50, 51 and 101, malformed cursors, duplicate creation and the opening compatibility barrier in D2. Use existing fixture grants until group 3.
- [ ] 2.2 Implement D1 validation and non-table protocol models, People admin admission, create, rename, search and member reads. Generate with `mise run generate`. Run the group 2 cases and flip passing rows. Check only bound SQL values and no team row `FOR UPDATE`. Document keys, order, errors and paging in `../docs/sign-in.md`.

## 3. Serialize membership edits

- [ ] 3.1 Write TM6, TM7, P12 and P13 first. Exercise both lock orders with two administrators, including an admin target, caller removal and demotion, a removed address, a first and repeated invitation, no-op deletes and a transaction rolled back after mutation. Verify failures do not change other grants, sessions or invitation state.
- [ ] 3.2 Implement the shared People transaction and one-pair mutation in D2. Keep the existing last-admin path and installation errors. Run `test/db/{teams,people}_test.dart` and P10 in `test/e2e/team_access_e2e_test.dart`, including P11 through P13. Flip the new passing rows and document the retry and re-invite behavior next to the calls.

## 4. Prove the boundary and expose all five calls together

- [ ] 4.1 Extend `test/db/sign_in_registry_test.dart` and `test/e2e/call_access_e2e_test.dart` with the independent fixture and complete persona drivers in the design. First show that AC1, AC2, AC15 and AC16 fail for the absent five methods. Include exact dispatch and exercised-set comparisons, valid and malformed business inputs, role changes, rejected effects, all four public flows, sign-out and stream controls. Keep the wrong-kind and dropped-call tests.
- [ ] 4.2 Write TA6 and AC17 using the existing team evidence fixture. Activate via API, not test SQL. Use another API with the same sessions. Verify stored and crossed controls, unchanged stamp on creation, changed stamps on grant and withdrawal, old cursors and immediate visibility on both feeds, snapshots and stored simulation. Extend TA3 and TR6 with the exact refusing-check inventory and missing controls. Reuse TR5, TR7, LV2, LV5 through LV9 and the existing action retry and pressure cases rather than replaying their full setups. Verify the proof detects an omitted driver and the activation case fails before registration.
- [ ] 4.3 Add `TeamsEndpoint`, list exactly five unary methods in `sign_in_module.dart`, regenerate client and test tools and update temporary test-only comments. Run both registry tests, mapped AC and TA cases including AC3, AC4, LP5 and AC13, the existing controls in 4.2 and `people_rpc_test.dart`. Compare 34 unary plus one stream across every persona and 15 resource methods under refusal. Flip only passing rows. Do not ship with a missing control, leak or unclassified call.
- [ ] 4.4 Ship the editable Python API session under `tool/` with an isolated real-call example test, including sign-out on failure and no token output. Link from `../docs/sign-in.md` and `../tool/evaluation/bundle/README.md`. Correct obsolete creation and visibility claims there, in `../docs/console-feed.md` and in `../docs/ingest-pipeline.md`. Keep historical 0.1.0 statements. Reorder `../changes/0.2.0.md` per design. Walk the steps on paper for fresh, upgraded, typo, grant loss and rollback cases. Preserve the notice table, fences and all earlier client changes. Verify against TA6 and the example, not tests of prose.
- [ ] 4.5 Add `test/load/team_scope_load_test.dart` and extend `test/load/incident_subscribed_test.dart` per the load protocol. Verify a small deterministic fixture and expected results, including released and held ranges, note visibility and real writes. Check load-only selection and analyze the affected files. Do not run full measurements yet.

## 5. Verify the finished installation locally

- [ ] 5.1 [evidence] Run the named load files and record the full design matrix, p50 and p95, sample and error counts, whole reads, writes, contention, dashboard demand, recovery and proposed response to each miss. Keep CI independent of speed. Report normal misses before shipping. → evidence/load.md
- [ ] 5.2 [evidence] Run the generated-code check, the two affected lifecycle cases and H15 and H16 on a fresh isolated install. Exercise the shipped example, higher-revision activation and stopped upgrade. Reuse the 2c and 2d widget cases for masks, LV10 through LV14, late replies and recovery. Check live behavior in a headless browser against the binding 2c states at matching sizes and themes. Make side-by-sides for those states outside the repository and list any differences. Record the registry, persona and denial results, startup and browser outcomes and only then assess SEC-7 for current calls. → evidence/activation.md

## Workflow follow-up

- At archive, update the stale purpose of `team-access` to include live reads and supported admin creation. Recount each requirement and check the synced specs strictly. Keep the M4 incident page and later calls on the roadmap.
