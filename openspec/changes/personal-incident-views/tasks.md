# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | green |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | green |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | LP5 Production request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | H15 No privilege from the site | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | H16 Revoked live access | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | AC13 Team rights stop at the incident | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC13 Team rights stop at the incident` | green |
| call-access → Exact access list | AC15 Team administration is installation wide | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` | green |
| call-access → Exact access list | AC16 All calls and streams | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` | green |
| call-access → Exact access list | AC17 No resource bypass | `correlia_server/test/e2e/team_access_e2e_test.dart` | `AC17 No resource bypass` | green |
| incident-views → Keep views private to one person | PV1 Private even from admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `PV1 Private even from admins` | green |
| incident-views → Keep views private to one person | PV2 Names and limits | `correlia_server/test/db/incident_views_test.dart` | `PV2 Names and limits` | green |
| incident-views → Keep views private to one person | PV3 Competing devices | `correlia_server/test/db/incident_views_test.dart` | `PV3 Competing devices` | green |
| incident-views → Keep views private to one person | PV4 Bounded private data | `correlia_server/test/db/incident_views_test.dart` | `PV4 Bounded private data` | green |
| incident-views → Open only a complete supported description | PV5 All applied choices | `correlia_flutter/test/incident_query_test.dart` | `PV5 All applied choices` | green |
| incident-views → Open only a complete supported description | PV6 No partial opening | `correlia_flutter/test/incident_query_test.dart` | `PV6 No partial opening` | green |
| incident-views → Open only a complete supported description | PV7 Lost choice | `correlia_flutter/test/console_shell_test.dart` | `PV7 Lost choice` | green |
| incident-views → Install private storage without rewriting incidents | PV8 Fresh and restored databases | `correlia_server/test/db/incident_views_test.dart` | `PV8 Fresh and restored databases` | green |
| people → Remove personal incident views with the account | PV9 Removal and return | `correlia_server/test/db/people_test.dart` | `PV9 Removal and return` | green |
| people → Remove personal incident views with the account | PV10 Removal during a save | `correlia_server/test/db/incident_views_test.dart` | `PV10 Removal during a save` | green |
| change-feed → Return private choices with incident windows | PV11 Private projection | `correlia_server/test/db/incident_console_feed_test.dart` | `PV11 Private projection` | green |
| change-feed → Return private choices with incident windows | PV12 Bounded projection | `correlia_server/test/db/incident_console_feed_test.dart` | `PV12 Bounded projection` | green |
| operator-console → Apply personal views as complete incident choices | PV13 Built-in queries | `correlia_flutter/test/console_shell_test.dart` | `PV13 Built-in queries` | green |
| operator-console → Apply personal views as complete incident choices | PV14 History and edits | `correlia_flutter/test/console_shell_test.dart` | `PV14 History and edits` | green |
| operator-console → Apply personal views as complete incident choices | PV15 Same criteria twice | `correlia_flutter/test/incident_console_test.dart` | `PV15 Same criteria twice` | green |
| operator-console → Apply personal views as complete incident choices | PV16 Reach every action | `correlia_flutter/test/incident_console_test.dart` | `PV16 Reach every action` | green |
| operator-console → Manage saved choices without losing the list | PV17 Save applied choices | `correlia_flutter/test/incident_console_test.dart` | `PV17 Save applied choices` | green |
| operator-console → Manage saved choices without losing the list | PV18 Remove or cancel | `correlia_flutter/test/incident_console_test.dart` | `PV18 Remove or cancel` | green |
| operator-console → Manage saved choices without losing the list | PV19 One outstanding write | `correlia_flutter/test/incident_feed_controller_test.dart` | `PV19 One outstanding write` | green |
| operator-console → Manage saved choices without losing the list | PV20 Session and version | `correlia_flutter/test/incident_feed_controller_test.dart` | `PV20 Session and version` | green |
| operator-console → Manage saved choices without losing the list | PV21 Offline and return | `correlia_flutter/test/console_shell_test.dart` | `PV21 Offline and return` | green |

## Working rules

V1 is approved. Wait for the coordinator's review and the owner's plan and build approval. Follow AGENTS.md including Dart and Flutter skills for each group. Use mise. Commit a group only when all its tasks are ticked. Recount against `4a41a130` after each group. Report after group 3 if projected above 3,400 hand-written lines. Stop before exceeding 4,000. Keep browser runs, captures and measurements in group 5. Only the owner judges the whole simulated outage at M4 close. F1 covers the saved filtered list, not the later incident actions.

For red rows demonstrate the intended failure first, then turn the row green with the named test. Extend existing tables and helpers. Use generated endpoints through withServerpod, explicit tier tags, invented fixtures, separate committed sessions for races, barriers, injected clocks and controlled futures. Assert outcomes and ordering, never speed. No prose or drawing files as test input. Run only the named files and impacted callers, not suites. No new dependencies. Keep a rule at one layer: raw admission, database effects, pure codec, controller ordering, router navigation, widget interaction and actual browser-only behaviour.

## 1. Install and erase personal storage

- [x] 1.1 Start PV8 red using team_access_schema_test.dart and schema_step_test.dart patterns. Cover fresh and restored populated step 30, held writer, controlled lock refusal, rollback, release and restart. Keep the fixture private and record outcomes for 5.2. No second rehearsal.
- [x] 1.2 Start PV9 red in people_test.dart. Seed private rows directly and check role changes, sign-out, refused and rolled back removal, the last admin, successful removal, reinvitation and isolation.
- [x] 1.3 Add and register step 31, the personal FK and composite key. Delete in People.remove. Update the ownership row and SQL exceptions in openspec/architecture.md, step 0031 in docs/ingest-pipeline.md and backup contents and restore consequences in docs/sign-in.md. Update both step expectations in tool/evaluation/test/lifecycle_test.dart:82,168 for CI. Limit the step 30 cutover in correlia_server/test/db/correlation_publication_test.dart:928-957 to steps through 30. Pass PV8/9, schema_step_test.dart and the affected publication and removal cases. No managed migration snapshots.

## 2. Write private copies and return them with the list

- [x] 2.1 Start AC1, AC2, AC16 and PV1 red through the protected call table and real sessions. Include both methods, anonymous, inactive, viewer, operator, outsider, conflicting grants, admin, wrong owner, absent ID and bad input. Reuse the call fixture and sign_in_registry_test.dart.
- [x] 2.2 Start PV2/3/4/10 and PV11/12 red in the mapped database files. Use barriers for both removal orders, two devices, nine rows, duplicate before quota, equal criteria, stale IDs, rollback, ten text descriptions and a held read. Cover 4096 and 4097 bytes, malformed inputs, SQL punctuation, controls and Dart lowercase including ALL INCIDENTS. Check activity without a silence timeout. Count statements with zero and ten views on both list paths, not elapsed time.
- [x] 2.3 Implement both admitted methods, C1, active person row lock, Dart name checks and sorting, private record and optional window field. Regenerate server, client, dispatch and helpers. Bind the projection to ListScope in the existing budget. Pass 2.1 and 2.2. Run green access rows in their mapped files except HTTPS in group 5. Check the registry, read budget, older client request and decoder. Document calls and privacy in docs/console-feed.md.

## 3. Use current choices and the existing queue

- [x] 3.1 Start PV5/6 in incident_query_test.dart and PV19/20 in incident_feed_controller_test.dart. Cover all eleven choices, equivalent spellings, unknown terms, one pending submission, named refusals, lost reply, no replay, access replacement and late responses. Reuse IQ8 defaults and existing D1, D2 and E error tests. Only fixtures exercising private views need explicit collections.
- [x] 3.2 Implement C2 with Uri.tryParse, readIncidentLink and incidentAddress. Build the three queries. Add the console adapter and one pending submission. Keep accepted choices beside `_openTotal`, not in the window cleared on a new choice. Use pull per PV19. Pass 3.1 without a new timer or separate checking state.
- [x] 3.3 Start PV7 and PV13 red at the shell's query callback and address boundary with existing fixtures, not through unfinished controls. Pass with the current router, access checks and exact identities. Check built-in membership, renamed and unavailable labels and history without private IDs. Report the projected hand total if above 3,400.

## 4. Operate views at every width

- [x] 4.1 Start PV14 and PV21 red in console_shell_test.dart and PV15 through PV18 in incident_console_test.dart. Use the existing helpers. Exercise one filtered saved flow on desktop and phone in both themes. Check overflow at 320 and double text, keyboard, touch and speech, live focused removal, an invalid link, offline changes and lost access. Hold a slow list then fail it and choose or remove again. Use representative states for each rule rather than a cross product.
- [x] 4.2 Put the V1 button in `_head` in correlia_flutter/lib/main.dart. Reuse the existing choices and nonmodal box in src/incident_controls.dart. Add English ARB, first load, old server, twins and no Save on built-ins. Preserve all filter folds. Pass PV14/15/16/21 and affected IQ13 and SG15 focus walks. Keep saved views reachable even on list error.
- [x] 4.3 Implement save, name errors, limits, retained draft, removal list, question with Cancel focused and lighter dark critical edge, lost reply and focus return. Pass PV17/18. Check the saved flow through the controls. Document private searches, fixed dates, removal, sign-in contention and shared links in correlia_flutter/README.md.

## 5. Verify the built screens and record evidence together

- [ ] 5.1 [evidence] Follow design.md's gaming, memory and headless safeguards. Update the `stops` list in `keepsChoices` in tool/evaluation/test/console_sign_in.mjs for the view button and applicable Save before Search. Check real forward and reverse traversal, cursor editing, box dismissal, history and reload. Run headless Chromium, Firefox and WebKit and the mapped HTTPS carryovers. Record accessibility tree, screen reader coverage and any real-phone limit → evidence/browser.md
- [ ] 5.2 [evidence] Record PV8 upgrade and lock outcomes and PV12 statement counts. Measure encoded window bytes for zero and ten full saved descriptions using the existing fixture. No disk comparison, load run or second upgrade rehearsal. Record size, sanitization and cleanup. Update the upgrade guide and changes/0.2.0.md, not VERSION or older notes → evidence/measurements.md
- [ ] 5.3 [evidence] Verify the drawing pins and compare exactly the 54 V1 files in design.md. Record external paths and hashes for left drawing and right build, dimensions, scroll, complete rows versus E, focus, contrast and alignment. Have the reviewer inspect them. Fix each visible difference or record individual owner acceptance before the walk or PR. Record final size and remaining limits → evidence/visual-review.md
