# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | red |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | red |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | LP5 Production request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | H15 No privilege from the site | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | H16 Revoked live access | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | AC13 Team rights stop at the incident | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC13 Team rights stop at the incident` | green |
| call-access → Exact access list | AC15 Team administration is installation wide | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` | red |
| call-access → Exact access list | AC16 All calls and streams | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` | red |
| call-access → Exact access list | AC17 No resource bypass | `correlia_server/test/e2e/team_access_e2e_test.dart` | `AC17 No resource bypass` | green |
| incident-views → Keep views private to one person | PV1 Private even from admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `PV1 Private even from admins` | red |
| incident-views → Keep views private to one person | PV2 Names and limits | `correlia_server/test/db/incident_views_test.dart` | `PV2 Names and limits` | red |
| incident-views → Keep views private to one person | PV3 Competing devices | `correlia_server/test/db/incident_views_test.dart` | `PV3 Competing devices` | red |
| incident-views → Keep views private to one person | PV4 Bounded private data | `correlia_server/test/db/incident_views_test.dart` | `PV4 Bounded private data` | red |
| incident-views → Open only a complete supported description | PV5 All applied choices | `correlia_flutter/test/incident_query_test.dart` | `PV5 All applied choices` | red |
| incident-views → Open only a complete supported description | PV6 No partial opening | `correlia_flutter/test/incident_query_test.dart` | `PV6 No partial opening` | red |
| incident-views → Open only a complete supported description | PV7 Lost choice | `correlia_flutter/test/console_shell_test.dart` | `PV7 Lost choice` | red |
| incident-views → Install private storage without rewriting incidents | PV8 Fresh and restored databases | `correlia_server/test/db/incident_views_test.dart` | `PV8 Fresh and restored databases` | red |
| people → Remove personal incident views with the account | PV9 Removal and return | `correlia_server/test/db/people_test.dart` | `PV9 Removal and return` | red |
| people → Remove personal incident views with the account | PV10 Removal during a save | `correlia_server/test/e2e/call_access_e2e_test.dart` | `PV10 Removal during a save` | red |
| change-feed → Return private choices with incident windows | PV11 Private projection | `correlia_server/test/db/incident_console_feed_test.dart` | `PV11 Private projection` | red |
| change-feed → Return private choices with incident windows | PV12 Bounded projection | `correlia_server/test/db/incident_console_feed_test.dart` | `PV12 Bounded projection` | red |
| operator-console → Apply personal views as complete incident choices | PV13 Built-in queries | `correlia_flutter/test/console_shell_test.dart` | `PV13 Built-in queries` | red |
| operator-console → Apply personal views as complete incident choices | PV14 History and edits | `correlia_flutter/test/console_shell_test.dart` | `PV14 History and edits` | red |
| operator-console → Apply personal views as complete incident choices | PV15 Same criteria twice | `correlia_flutter/test/incident_console_test.dart` | `PV15 Same criteria twice` | red |
| operator-console → Apply personal views as complete incident choices | PV16 Reach every action | `correlia_flutter/test/incident_console_test.dart` | `PV16 Reach every action` | red |
| operator-console → Manage saved choices without losing the list | PV17 Save applied choices | `correlia_flutter/test/incident_console_test.dart` | `PV17 Save applied choices` | red |
| operator-console → Manage saved choices without losing the list | PV18 Remove or cancel | `correlia_flutter/test/incident_console_test.dart` | `PV18 Remove or cancel` | red |
| operator-console → Manage saved choices without losing the list | PV19 One outstanding write | `correlia_flutter/test/incident_feed_controller_test.dart` | `PV19 One outstanding write` | red |
| operator-console → Manage saved choices without losing the list | PV20 Session and version | `correlia_flutter/test/incident_feed_controller_test.dart` | `PV20 Session and version` | red |
| operator-console → Manage saved choices without losing the list | PV21 Offline and return | `correlia_flutter/test/console_shell_test.dart` | `PV21 Offline and return` | red |

## Working rules

Planning only until the coordinator supplies the independent review and the owner approves this part's drawing, plan and build. No earlier approval counts. Follow AGENTS.md including Dart and Flutter skills for each group. Use mise. Commit a group only when all its tasks are ticked. Recount against `4a41a130` after each group using the design limits. Keep browser runs, captures and measurements in group 5. Only the owner judges the whole simulated outage at M4 close. F1 covers the saved filtered list, not the later incident actions.

For red rows demonstrate the intended failure first, then turn the row green with the named test. Extend existing tables and helpers. Use generated endpoints through withServerpod, explicit tier tags, invented fixtures, separate committed sessions for races, barriers, injected clocks and controlled futures. Assert outcomes and ordering, never speed. No prose or drawing files as test input. Run only the named files and impacted callers, not suites. No new dependencies. Keep a rule at one layer: raw admission, database effects, pure codec, controller ordering, router navigation, widget interaction and actual browser-only behaviour.

## 1. Install and erase personal storage

- [ ] 1.1 Resolve A1 before implementation. Attach the approved revision, manifest hashes, exact picture set, folds, text and differences to design.md. Record owner decisions on D1 carryovers and the proposed behaviours. Stop on any gap or mismatch. Check the coordinator's review and approval before continuing.
- [ ] 1.2 Start PV8 and PV9 red. Reuse team_access_schema_test.dart and people_test.dart patterns, fresh and populated installations, transactional fixtures for account edits, and a real competing writer with a controlled lock timeout. Preserve the last admin and other people's rows. Seed private rows directly for the removal test.
- [ ] 1.3 Add and register step 31, the personal FK and keys, and delete in People.remove. Add the composite exception to openspec/architecture.md. Pass PV8/9, schema_step_test.dart and affected removal fixtures. Document backup contents and restore consequences in docs/sign-in.md. No managed migration snapshots.

## 2. Write private copies and return them with the list

- [ ] 2.1 Start AC1, AC2, AC16 and PV1/10 red through the protected call table and real sessions. Include both methods, anonymous, inactive, viewer, operator, outsider, conflicting grants, admin, wrong owner, absent ID, bad input, immediate reinvitation and both removal orders. Hold a request before the person lock and prove the revoked session fails after release. Reuse the call fixture and sign_in_registry_test.dart.
- [ ] 2.2 Start PV2/3/4 and PV11/12 red. Use two devices, nine rows, duplicate names before quota, equal criteria, immutable stale IDs, rollback, ten text descriptions, both list SQL paths and a held read. Include 4096 and 4097 bytes, malformed input, SQL punctuation, Unicode controls and lower-case comparison on the installed locale. Compare activity and notifications without using a silence timeout.
- [ ] 2.3 Implement the two admitted methods, C1, validation, session recheck within the locked transaction, busy mapping, private record and nullable window field. Regenerate server, client, dispatch and test helpers. Bind the projection to ListScope in the existing budget. Pass 2.1 and 2.2. Run the unchanged green access rows in their mapped files, including the HTTPS cases in group 5, plus the incident read budget and registry tests. Check an older client request and decoder against the additive answer. Document the two viewer calls and privacy in docs/console-feed.md.

## 3. Use current choices and reconcile writes

- [ ] 3.1 Start PV5/6 in a small pure incident_query_test.dart and PV19/20 in incident_feed_controller_test.dart. Exercise all eleven choices, unsupported and malformed envelopes, one in-flight write, stale list completion, busy, offline, timeout, lost success, no replay, access replacement and missing collection on either reply including defaults. Add explicit compatible empty collections to current fakes, not to the old-server cases.
- [ ] 3.2 Implement C2 with incidentAddress and readIncidentLink. Add the built-in queries, no selection parameter, the console API adapter and session-bound write guard. Reuse pull and the existing access-before-support checks. Pass 3.1 without a timer or separate store. Verify existing grouping and name response checks still reject incompatible answers.
- [ ] 3.3 Start PV7/13/14/21 red in console_shell_test.dart. Drive the existing navigation callback through the shell fixture. Include invalid links, literal names, lost grants, retained history, hidden return target, no-op selection, exact filter edits, full draft replacement, sign-out and another account at the same address. Connect the controller to the existing shell and pass these cases. Leave the visual control to group 4.

## 4. Operate views at every width

- [ ] 4.1 Start PV15 through PV18 red with the current incident console helpers. Use the approved fixture, desktop and phone filtered saved list in both themes, all eight widths and both text scales. Check fold boundaries, keyboard and touch, long unbroken names, duplicate criteria, actual full field errors, focus return and no selection by color alone. Reuse existing menu and row shortcut cases.
- [ ] 4.2 Implement the approved view choices and overflow with existing controls and English ARB. Keep status, name menus, search, times, Clear, grouped headings and row keys unchanged. Pass PV15/16, including access to the last saved view and to all actions at double text. Update affected IQ13 and SG15 focus walks.
- [ ] 4.3 Implement save and confirmation, refusal, uncertainty, unavailable and offline states. Close private UI on session changes, preserve applied choices on deletion and prevent duplicate submissions. Pass PV17/18. Check the shell flow at the actual controls and document saved text, removal, ten places and shared links in correlia_flutter/README.md.

## 5. Verify the built screens, cost and upgrade together

- [ ] 5.1 [evidence] Follow design.md's Upgrade and rollback safeguards. Extend tool/evaluation/test/console_sign_in.mjs for real forward and reverse Tab order, cursor editing, modal closure, history and reload on the built surface. Run headless Chromium, Firefox and WebKit and the mapped HTTPS carryovers. Record accessibility tree, screen reader coverage and any real-phone limit → evidence/browser.md
- [ ] 5.2 [evidence] On a private restored synthetic installation record step 30 to 31 lock observations, wait and release, readiness, preserved data, second start, backup and rollback. Compare plain and source windows with zero and ten full saved descriptions on this disk. Record statement work and encoded bytes, no throughput verdict. Check sanitization, size and cleanup. Update upgrade instructions and changes/0.2.0.md only, not VERSION or older notes → evidence/measurements.md
- [ ] 5.3 [evidence] Follow the frozen A1 list for every changed screen. Record paths and hashes outside Git for left drawing and right build pairs, dimensions, scroll, complete rows lost versus E, focus, contrast and alignment. Have the reviewer inspect them. Fix each visible difference or record individual owner acceptance before the walk or PR. Record final size and remaining limits → evidence/visual-review.md
