# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| teams → Register and name a team | TM1 Exact identity | `correlia_server/test/db/teams_test.dart` | `TM1 Exact identity` | green |
| teams → Register and name a team | TM2 Duplicate create | `correlia_server/test/db/teams_test.dart` | `TM2 Duplicate create` | green |
| teams → Register and name a team | TM3 Invalid text | `correlia_server/test/db/teams_test.dart` | `TM3 Invalid text` | green |
| teams → Find a team by name | TM4 Narrow a search | `correlia_server/test/db/teams_test.dart` | `TM4 Narrow a search` | green |
| teams → Find a team by name | TM5 Search boundary | `correlia_server/test/db/teams_test.dart` | `TM5 Search boundary` | green |
| teams → Set a member's role | TM6 Set and clear | `correlia_server/test/db/teams_test.dart` | `TM6 Set and clear` | green |
| teams → Set a member's role | TM7 No implicit invitation | `correlia_server/test/db/teams_test.dart` | `TM7 No implicit invitation` | green |
| teams → Read a team's members | TM8 Continue past a removed member | `correlia_server/test/db/teams_test.dart` | `TM8 Continue past a removed member` | green |
| teams → Read a team's members | TM9 Empty or invalid page | `correlia_server/test/db/teams_test.dart` | `TM9 Empty or invalid page` | green |
| team-access → Empty registry on installation and upgrade | TA4 Install and upgrade without assignment | `correlia_server/test/db/team_access_schema_test.dart` | `TA4 Install and upgrade without assignment` | green |
| team-access → Empty registry on installation and upgrade | TA5 One role per person and team | `correlia_server/test/db/team_access_schema_test.dart` | `TA5 One role per person and team` | green |
| team-access → Empty registry on installation and upgrade | TA6 Registration activates stored evidence | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TA6 Registration activates stored evidence` | green |
| people → Team roles follow the person | P10 Removal clears every team role | `correlia_server/test/e2e/team_access_e2e_test.dart` | `P10 Removal clears every team role` | green |
| people → Team roles follow the person | P11 Failed removal preserves grants | `correlia_server/test/db/people_test.dart` | `P11 Failed removal preserves grants` | green |
| people → Team roles follow the person | P12 Grant against removal and invitation | `correlia_server/test/db/people_test.dart` | `P12 Grant against removal and invitation` | green |
| people → Team roles follow the person | P13 Admin and target demotion | `correlia_server/test/db/people_test.dart` | `P13 Admin and target demotion` | green |
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | green |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | green |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | LP5 Production request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | H15 No privilege from the site | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | H16 Revoked live access | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | AC13 Team rights stop at the incident | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC13 Team rights stop at the incident` | green |
| call-access → Exact access list | AC15 Team administration is installation wide | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` (AC15 team rows) | green |
| call-access → Exact access list | AC16 All calls and streams | `correlia_server/test/db/sign_in_registry_test.dart`, `correlia_server/test/e2e/call_access_e2e_test.dart` | `only the listed calls survive a start and a rebuild`, `AC16 All calls and streams` | green |
| call-access → Exact access list | AC17 No resource bypass | `correlia_server/test/e2e/team_access_e2e_test.dart`, `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `AC17 No resource bypass`, `TR6 Refusing check`, `TA3 No caller bypass` | green |

### Shared coverage checked on main

- TA4 stays green. Both cases in `correlia_server/test/db/team_access_schema_test.dart:127-203` check empty tables, unassigned openings and restart, not the absence of an admin method. There is no obsolete assertion to remove. TM1 checks the create and rename results, not another database restart.
- AC15 retains its name on the five AC16 rows, not a second run. `correlia_server/test/e2e/call_access_e2e_test.dart:162-215,277-319` already drives admitted and refused roles, but not the new methods or demoted admin. Extend that driver in 4.1. Neither scenario starts green.
- AC1 already exercises all four public methods anonymously. `correlia_server/test/e2e/code_sign_in_test.dart:28-65,77-107` checks invitation, claim and code exchange successfully. AC16 adds one signed-in viewer for the public calls. Only protected methods require every role.
- TA3 checks eight operator methods including a saved retry. TR6 checks six list and detail methods plus stored simulation including both feeds under refusal. Retain these real calls and add the exercised-set assertions, not a second refusal suite.
- `correlia_flutter/test/incident_console_test.dart:3030-3286` covers masked links and a hidden merge. `console_shell_test.dart:1275-1614` covers LV10 through LV13 and `alert_feed_controller_test.dart:12-280` covers delayed and partial reads. A live disappearance and return in 5.2 complements these, without new comparison images.

## Size and gates

Draft for the coordinator's independent review, not permission to apply. Record the actual review and the owner's decision before implementation. Paths below are relative to `correlia_server` unless otherwise indicated.

| Work based on main | Hand-written code | Test lines before allowance |
|---|---:|---:|
| Validation, protocol YAML, creation, search and pages. Reuse the 32-line People endpoint pattern. | 235 | 220 |
| Member edit and locks. Extend the 238-line People service and 469-line DB tests. | 88 | 185 |
| Endpoint, dispatch and prompt. Reuse the 667-line call exercise, 1,037-line team exercise, 93-line fixture and existing TA3 and TR6. | 185 | 435 |
| Single calls, five console runs and one mixed writer run beside the 146-line subscribed test and 308-line wide test. | 0 | 400 |
| Total | 508 | 1,240 |

12 tasks in five groups. Four specs, one new. 27 scenarios, 17 red and ten green. At 1.7 times the test estimate allow 2,108 test lines, 2,616 hand-written lines in all. Allow 2,150 generated lines for three DTOs, exception and enum on both sides, dispatch, registries, client and test tools. The generated People exception and alert snapshot are 74 and 119 server lines. Allow 1,000 planning and documentation lines including review, evidence, ADR, guides and sync. At 50 bytes per hand-written line, 44 per generated line and 115 per planning line plus 45 kB context and headers, budget 386 kB and 137k review tokens including repeated planning context. Stop for a split decision above 20 tasks, eight groups, 4,000 hand-written lines, 1 MB or 250k tokens. No split now.

Use mise, deterministic fixtures, isolated embedded PostgreSQL, explicit tier tags, observed barriers and injected clocks. Never read prose from a test. Keep cases independent under CI sharding. Run the gaming check before database or heavy work. No full builds, browser captures, load measurements or full suites in groups 1 through 4. Each group commits its tests and documentation. No release bump.

## 1. Record the activation conditions

- [x] 1.1 Draft ADR 0060 as proposed, carrying C1, C2 and C3. Mark it proposed in `../openspec/architecture.md` and correct M4 change 2 in `../openspec/roadmap.md` as specified. Check the index links, attribution timing and access criteria. Keep the creation ban until 4.3. Re-run TA4 and TA5 in `test/db/team_access_schema_test.dart` to guard the existing registry. No schema or lifecycle change.

## 2. Register teams and page by name and person

- [x] 2.1 Write TM1 through TM5 and TM8 through TM9 against the administration service. Show the missing behavior first. Include distinct admins, competing renames, exact Unicode and wildcard cases, an empty prefix, key lookup beyond 50 identical names, removed anchors, page sizes 0, 50, 51 and 101, malformed cursors, duplicate creation and the opening compatibility barrier in D2. Use existing fixture grants until group 3.
- [x] 2.2 Implement D1 validation and non-table protocol models, People admin admission, create, rename, search and member reads. Generate with `mise run generate`. Run the group 2 cases and flip passing rows. Check only bound SQL values and no team row `FOR UPDATE`. Document keys, order, errors and paging in `../docs/sign-in.md`.

## 3. Serialize membership edits

- [x] 3.1 Write TM6, TM7, P12 and P13 first. Exercise both lock orders with two administrators, including an admin target, caller removal and demotion, a removed address, a first and repeated invitation, no-op deletes and a transaction rolled back after mutation. Verify failures do not change other grants, sessions or invitation state.
- [x] 3.2 Implement the shared People transaction and one-pair mutation in D2. Keep the existing last-admin path and installation errors. Run `test/db/{teams,people}_test.dart` and P10 in `test/e2e/team_access_e2e_test.dart`, including P11 through P13. Flip the new passing rows and document the retry and re-invite behavior next to the calls.

## 4. Prove the boundary and expose all five calls together

- [x] 4.1 Extend `test/db/sign_in_registry_test.dart` and `test/e2e/call_access_e2e_test.dart` with the independent fixture and persona drivers. Show AC1, AC2 and AC16 fail for the absent five methods. Label the team rows AC15 within AC16 and include valid and malformed inputs, a demoted admin, same-session checks and rejected effects. Compare exact dispatch and exercised sets. Run the four public calls anonymously and with one viewer, the 32 protected rows for all personas including sign-out and stream controls. Keep wrong-kind and dropped-call tests.
- [x] 4.2 Write TA6 and AC17 using the existing team evidence fixture. Activate via API, not test SQL. Use another API with the same sessions. Verify stored and crossed controls, unchanged stamp on creation, changed stamps on grant and withdrawal, old cursors and immediate visibility on both feeds, snapshots and stored simulation. Extend TA3 and TR6 with the exact refusing-check inventory and missing controls. Reuse TR5, TR7, LV2, LV5 through LV9 and the existing action retry and pressure cases rather than replaying their full setups. Verify the proof detects an omitted driver and the activation case fails before registration.
- [x] 4.3 Add `TeamsEndpoint`, list exactly five unary methods in `sign_in_module.dart`, regenerate client and test tools and update temporary test-only comments. Run both registry tests, mapped AC and TA cases including AC3, AC4, LP5 and AC13, the existing controls in 4.2, `code_sign_in_test.dart` and `people_rpc_test.dart`. Compare 35 unary methods plus one stream, the persona subsets from 4.1 and 15 resource methods under refusal. Flip only passing rows. Set ADR 0060 and its architecture entry to accepted only after this proof passes. Do not ship with a missing control, leak or unclassified call.
- [x] 4.4 Ship `tool/team_session.py` with an isolated real-call example test. Check one call per line, blank line, error and Ctrl+C sign-out, no token output, missing `role` refused locally without changing membership and explicit `"role":null` removing it. Link from `../docs/sign-in.md`, `../docs/ingest-pipeline.md` and `../tool/evaluation/bundle/README.md`. Correct obsolete claims there and in `../docs/console-feed.md`. Put the query below in the ingest guide with the warning that an empty result just after upgrade proves nothing. Wait for fresh alerts from every source, not duplicates. Reorder `../changes/0.2.0.md` per design. Walk fresh, upgraded, typo, grant loss and rollback cases including the loss of teams since backup. Preserve historical 0.1.0 statements, notice table, fences and earlier client changes. Verify against TA6 and the example, not tests of prose.

```sql
SELECT to_json(team_id) AS key, count(*) FILTER (WHERE status='firing') AS firing, count(*) AS stored
FROM alerts WHERE team_id IS NOT NULL GROUP BY team_id ORDER BY team_id;
```

- [x] 4.5 Add `test/load/team_scope_load_test.dart` and extend `test/load/incident_subscribed_test.dart` per the load protocol. Verify a small deterministic fixture and expected results, including released and held ranges, note visibility and real writes. Check load-only selection and analyze the affected files. Do not run full measurements yet.

## 5. Verify the finished installation locally

- [x] 5.1 [evidence] Load once, reuse the fixture for single calls and the five one-minute console runs, and run the mixed writer case separately. Record both hidden backlogs, held reads on every poll, `note_added`, p50 and p95, counts, errors, contention and recovery. No CI timing. Per D4 report the 100,000-entry hidden backlog on both feeds without applying normal speed goals. Report the heavy snapshot as agreed. Bring every other missed goal to the owner before merge with a proposed fix. → evidence/load.md
- [x] 5.2 [evidence] Run the generated-code check and H15 and H16 on a fresh isolated install. Exercise the shipped prompt, higher-revision activation and stopped upgrade. Reuse the 2c and 2d widget cases above. In a headless browser check one alert disappears on registration and returns after a grant. Record the registry, persona and denial results, startup and browser outcomes and only then assess SEC-7 for current calls. → evidence/activation.md

## Workflow follow-up

- At archive, update the stale purpose of `team-access` to include live reads and supported admin creation. Recount each requirement and check the synced specs strictly. Keep the M4 incident page and later calls on the roadmap.
