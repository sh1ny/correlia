# Sign-in acceptance and build inventory

Baseline: `1d9e9130`. Paths relative to the repository. Tests below name coverage, not results from this planning run. `db`, `e2e` and `unit` refer to `correlia_server/test` and widget tests to `correlia_flutter/test`. The task map assigns each delta scenario.

## What the four changes prove

| Owner point | Where met | How to check |
|---|---|---|
| Proof 1: Serverpod 4.1.0 hashing in the image | Preliminary image experiment, then #147 and #149 | `tool/evaluation/test/credentials_test.dart` fresh private keys and real mail, `tool/packaging/test/native_image.py` native proof. A health reply alone is insufficient. |
| Proof 2: one browser cookie for calls and live data | Experiment, #151 cookie client, now D4 | `tool/evaluation/test/console_sign_in.mjs` in Chromium, Firefox and WebKit, PK3, CS12. |
| Proof 3: code entry without sign-up or recovery | #147 plain endpoint and module restriction, now D2 | `e2e/people_rpc_test.dart` provider discovery negatives, `db/sign_in_registry_test.dart`, AC3. |
| Transition: admin only from the start, other access in stages | #147 people, #151 forms, #155 operator calls, this change retires staged reads | `e2e/people_rpc_test.dart` current admins and E10-11, AC1-4. |
| 1.1 First admin | `people/first_admin.dart` log token plus matching code, once. Restart replaces unclaimed token. | `db/first_admin_test.dart`, `e2e/code_sign_in_test.dart`, `first_admin_page_test.dart`. |
| 1.2 Invite, change or remove, all three roles, keep last admin | `people/people.dart`, admin API only | `db/people_test.dart` role, last admin, invite and removal races, `e2e/people_rpc_test.dart`. |
| 1.3 Same acknowledgement, invited mail only, no code logs | `people/code_sign_in.dart`, `sign_in_module.dart`, `sign_in_mail.dart`, #150 SMTP | `e2e/code_sign_in_test.dart` replies, mailbox and log canaries, `unit/people/smtp_submission_test.dart`. |
| 1.4 Six digits, ten minutes, five tries, five requests per hour | `people/sign_in_module.dart:22-29` | `db/code_limits_test.dart` valid, expired, exhausted and sixth request, `db/sign_in_module_test.dart` rollback. |
| 1.5 HttpOnly cookie, sign-out, 12 idle hours and seven days absolute | `people/sign_in_module.dart:17-20`, module and console, D3-4 | `db/session_limits_test.dart`, `e2e/people_rpc_test.dart` device isolation, CS12-17 and AC6-7. |
| 1.6 Future company identity keeps person and role | ADR 0046, stable auth-user link | `db/people_test.dart` linked identities share one role. No company provider here. |
| 2.1 Approved screens and real entry | #151 forms and archived `console-code-sign-in/evidence/visual-review.md`, D4 | `sign_in_layout_test.dart`, both page tests, CS1-3 and CS12, new owner comparison. |
| 2.2 Show email and role, no display name, end this device | `main.dart`, `console_session.dart` | `console_shell_test.dart`, `console_session_test.dart`, CS9-17 and browser checks, including both #151 defects. |
| 3.1 Explicit roles and deny unlisted | AC1-4, D1-2, CS1, CS15 | Independent registry before and after rebuild, four-caller wire matrix, `console_shell_test.dart`. |
| 3.2 Next call uses current role | D2, existing admin and operator guards | AC5, AC8-10, `e2e/incident_operator_e2e_test.dart`, `e2e/dead_letter_operations_e2e_test.dart`. |
| 3.3 Removal | Transactional deactivation plus module revocation, D3-4 | AC6-7, CS16, DB clock and real sockets, removal on a different process and against two devices. |
| 3.4 Demo and every reader signs in | Caller inventory below | AC11-12, PK3, signed CLI, e2e, evaluation and demo checks. |
| Scope and answers | Exact access table including installer and health exceptions. No identity from a client role. No new SQL text from input, file path parameter or caller-selected server write. | AC2-4 and E10-11, existing policy and source tests. Review changed queries for bound parameters and interfaces for paths. Check storage callbacks cannot run. |
| Delivery and exclusions | Four independently usable PRs as authorized. Reuse #151 forms, not #132 infrastructure. See design risks for exclusions. | Size below. After merge close #132 unmerged. No actor email change, teams, screens for management or buttons for actions. |

**Outstanding on main:** 3.1-4 for remaining readers, full live expiry in 1.5, and the two 2.2 edge cases. No owner point intentionally left unmet by this plan. Evidence for this change and visual acceptance remain outstanding until build. Do not treat the original experiments as today's test results.

## Caller plan

- **CLI:** `correlia_server/tool/simulate.dart:24-42` connects lazily. After usage and file checks, prompt on stderr for invited email and code, read stdin with terminal echo off for the code and restore it in `finally`. Keep `--server` for the intended local instance. Use the generated code calls and an in-memory bearer on that client, sign out once in `finally`, close it. Keep JSON stdout, usage status 64 and failure 1. Distinguish a valid simulation error from sign-in, access and transport failures. No raw exception, credential argument or saved token. The M2 `drive.py:151-154` status and snapshot branches use the same flow with `--email`, hidden code and one final sign-out. Leave `dead-list` alone.
- **Demo:** `private_server.dart:221` must not request a snapshot before setup. Use owned startup health and the verified asset, then require a signed snapshot in the runner after `_start` attaches its operator (`enrichment_demo.dart:533-581`). Use that client for every probe, snapshot and replay across phases. Keep the real simulator entry and verified socket (`private_server.dart:430-444`, `simulator_entry.dart:9-19`). Pass the bearer only through the private guard child's explicit environment (`run_directory.dart:204-230`), not inherited by unrelated children. Attach it in the injected demo client, never read it in the public CLI. The runner owns that session, not each child. Preserve private settings, attempt identity, fixed ports, collision recovery and shutdown.
- **Interactive only:** invite `demo-viewer@example.test` before ending the admin session (`operator.dart:49-51`). Keep the existing private mailbox running through the final server phase. Make only the latest viewer code available in a fixed private file inside the run directory, owner-only, replace on each delivery, unlink at teardown, never print the code. No API accepts a path. Sign in through the real form, then choose Alerts. Keep `--check` unattended and browser-free. In the headless retry fixture use the form on the owned origin and confirm the final port gets the signed snapshot and socket after retry.
- **Server tests:** extend `TestPeople` with the existing isolated SMTP receiver (`test/support/test_people.dart:18-38,48-90`). Pass its settings through each child fixture, including the output environment whitelist. Sign in per test. For raw RPCs and separate generated streams supply the same real session. Use a valid session from an eligible sibling with the same DB and peppers to prove worker, production, host and origin refusal independently of missing auth. For DB endpoints reuse the real sign-in setup from `test/support/incident_operator_pipeline.dart:42-77`, including startup readiness, rather than faking scope. Keep authenticated logging controls and CLI subprocess checks. Move the Icinga status SQL read from human prose (`test/e2e/icinga2_stream_consumer_e2e_test.dart:146`) to a self-contained fixture in that test.
- **Evaluation:** use `EvaluationInstall` mail, claim and sign-in on current releases. Keep old-image legs unchanged. Sign in before post-upgrade and restored-data reads, and for pressure, origin and network controls. Preserve identity, previous incidents, source delivery and NATS assertions. In `browser.mjs:139-141`, complete sign-in before waiting for a protected snapshot. Pass codes privately via stdin, not process arguments. Reload with the actual cookie. Keep the real form tests in `console_sign_in.mjs` and prove session loss on a running page. Use `127.0.0.1:18082` and API `127.0.0.1:18080` for evaluation, the demo's own localhost pair for demo. No change to deployment settings.
- **Upgrade:** on an existing installation preserve data, people, two peppers, private files and source keys. Configure and verify the existing mail path, claim only if unclaimed with the latest token, invite readers and update scripts before removing the old version. Use the matching bundle's offline upgrade procedure. For older installs missing sign-in inputs follow the existing setup instructions. No new migration, credential rotation or production exception. Record that packaging can change run mode later only with the full table intact.

## Size and files

Estimate additions plus deletions from the current callers. Include the M2 driver in code. The single PR fits the limit without moving tests or leaving a public exception.

| Work | Hand-written code | Tests |
|---|---:|---:|
| Dispatch and endpoint admission | 190 | 430 |
| Live authority and race coverage | 160 | 320 |
| Flutter identity, recovery and both lists | 270 | 500 |
| Native tools and demo | 235 | 315 |
| Other DB and child readers | 0 | 635 |
| Evaluation and real browsers | 0 | 490 |
| Total | 855 | 2,690 |

19 tasks, six groups. One new and eight modified capabilities. 3,545 hand-written lines including tests. Allow 100 generated lines for propagated documentation, expect no protocol or lockfile change. Allow 15 planning files including metadata, inventory and review (about 1,200 lines, 120 kB), 350 lines of guides, ADR and evidence links. Budget about 410 kB and 115,000 review tokens including context and archive deltas. Keep pictures outside the diff with accessible evidence links. Recount before build and pre-ship. Stop for a split decision if a limit is crossed or the estimate grows by half.

### Existing build files (79)

- `correlia_server/lib/server.dart`
- `correlia_server/lib/src/console/console_access_policy.dart`
- `correlia_server/lib/src/feed/feed_watermark_subsystem.dart`
- `correlia_server/lib/src/people/sign_in_module.dart`
- `correlia_server/lib/src/people/sign_in_runtime.dart`
- `correlia_server/lib/src/people/people.dart`
- `correlia_server/lib/src/pipeline/operator_runtime.dart`
- `correlia_server/lib/src/endpoints/alert_console_endpoint.dart`
- `correlia_server/lib/src/endpoints/incident_console_endpoint.dart`
- `correlia_server/lib/src/endpoints/icinga2_stream_endpoint.dart`
- `correlia_server/lib/src/endpoints/mapping_preview_endpoint.dart`
- `correlia_server/lib/src/endpoints/rule_simulator_endpoint.dart`
- `correlia_flutter/lib/main.dart`
- `correlia_flutter/lib/src/alert_feed_controller.dart`
- `correlia_flutter/lib/src/incident_feed_controller.dart`
- `correlia_flutter/lib/src/console_connection.dart`
- `correlia_flutter/lib/src/console_session.dart`
- `correlia_server/tool/simulate.dart`
- `correlia_server/tool/simulate_cli.dart`
- `correlia_server/tool/demo/private_server.dart`
- `correlia_server/tool/demo/enrichment_demo.dart`
- `correlia_server/tool/demo/operator.dart`
- `correlia_server/tool/demo/simulator_entry.dart`
- `correlia_server/test/db/feed_watermark_test.dart`
- `correlia_server/test/db/sign_in_registry_test.dart`
- `correlia_server/test/db/mapping_preview_rpc_test.dart`
- `correlia_server/test/db/mapping_preview_test.dart`
- `correlia_server/test/db/rule_simulator_rpc_test.dart`
- `correlia_server/test/db/simulate_cli_test.dart`
- `correlia_server/test/e2e/icinga2_stream_consumer_e2e_test.dart`
- `correlia_server/test/e2e/icinga2_stream_secrets_e2e_test.dart`
- `correlia_server/test/e2e/incident_console_e2e_test.dart`
- `correlia_server/test/e2e/incident_operator_race_e2e_test.dart`
- `correlia_server/test/e2e/live_feed_e2e_test.dart`
- `correlia_server/test/e2e/nats_demo_e2e_test.dart`
- `correlia_server/test/e2e/people_rpc_test.dart`
- `correlia_server/test/e2e/roles_e2e_test.dart`
- `correlia_server/test/e2e/secret_store_e2e_test.dart`
- `correlia_server/test/e2e/enrichment_demo_e2e_test.dart`
- `correlia_server/test/e2e/enrichment_demo_server_test.dart`
- `correlia_server/test/support/icinga2_stream_child.dart`
- `correlia_server/test/support/output_process.dart`
- `correlia_server/test/support/test_people.dart`
- `correlia_server/test/support/sign_in_fixture.dart`
- `correlia_server/test/unit/tool/simulate_cli_test.dart`
- `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`
- `correlia_flutter/test/console_shell_test.dart`
- `correlia_flutter/test/console_source_display_test.dart`
- `correlia_flutter/test/incident_namespace_test.dart`
- `correlia_flutter/test/console_session_test.dart`
- `correlia_flutter/test/session_fakes.dart`
- `correlia_flutter/test/alert_feed_controller_test.dart`
- `correlia_flutter/test/incident_feed_controller_test.dart`
- `correlia_flutter/test/sign_in_page_test.dart`
- `correlia_flutter/test/first_admin_page_test.dart`
- `correlia_flutter/test/sign_in_fakes.dart`
- `tool/evaluation/test/browser.mjs`
- `tool/evaluation/test/console_sign_in.mjs`
- `tool/evaluation/test/install.dart`
- `tool/evaluation/test/credentials_test.dart`
- `tool/evaluation/test/network_test.dart`
- `tool/evaluation/test/lifecycle_test.dart`
- `tool/evaluation/test/receive_test.dart`
- `tool/evaluation/test/upgrade_test.dart`
- `README.md`
- `tool/evaluation/bundle/README.md`
- `openspec/architecture.md`
- `openspec/roadmap.md`
- `docs/sign-in.md`
- `docs/console-feed.md`
- `docs/ingest-pipeline.md`
- `docs/runbooks/generic-webhook.md`
- `docs/runbooks/alertmanager-compatibility.md`
- `docs/runbooks/enrichment-demo.md`
- `docs/runbooks/output-nats.md`
- `docs/verification/m2-real-feeds/drive.py`
- `docs/verification/m2-real-feeds/REPORT.md`
- `docs/verification/m3-recorded-day/README.md`
- `docs/verification/m3-recorded-day/owner-checklist.md`

Also add `docs/adr/0048-signed-in-console-access.md`, `correlia_server/test/e2e/call_access_e2e_test.dart`, `correlia_server/test/unit/feed/live_access_test.dart` and the two evidence indexes in the tasks. If generated documentation changes, regenerate `correlia_client/lib/src/protocol/client.dart` and `correlia_server/test/integration/test_tools/serverpod_test_tools.dart`, never patch them. No dependency or schema change planned.

Archive updates `openspec/specs/{change-feed,code-sign-in,evaluation-packaging,icinga2-event-streams,integration-generic-webhook,operator-console,rule-simulator,workspace-tooling}/spec.md` and adds `openspec/specs/call-access/spec.md`. Correct only the obsolete Purpose lines of `operator-console` and `evaluation-packaging` alongside sync. No changes to the separate dead-letter script, its tests, strategy or dead-letter Purpose. Coordinate `docs/ingest-pipeline.md` (status and simulation only) and any overlapping browser setup in `tool/evaluation/test/credentials_test.dart` with the separate cleanup.
