# Proposed tasks
Do not apply. The coordinator owns the design review. The owner has not approved implementation.
## Test map
Paths start at `correlia_server/test/` except P = `tool/packaging/test/native_image.py`. E = `e2e/local_production_test.dart`, A = `e2e/call_access_e2e_test.dart`, I = `e2e/icinga2_stream_consumer_e2e_test.dart`, F = `e2e/incident_console_e2e_test.dart`. Each row counts one named test, not each input or CPU. Red means a planned failing case, green an unchanged test from main, not a run in this planning step.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Local production listeners | LP1 Compiled local start | P | 01 `test_compiled_production_listeners` | red |
| Local production listeners | LP1 Compiled local start | P | 02 `test_native_runtime_serves_built_console` | green |
| Local production listeners | LP1 Compiled local start, LP6, LP8 | P | 03 `test_mailed_code_and_delivery_on_native_cpu` | green |
| Local production listeners | LP2 Explicit selection | `unit/production_bind_test.dart` | 04 `bind choices preserve options and outbound destination` | red |
| Local production listeners | LP3 Invalid selection | `unit/process_options_test.dart` | 05 `invalid production address is a usage error` | red |
| Local production listeners | LP4 Effective settings | `unit/production_config_test.dart` | 06 `local production defaults and secure override` | red |
| Local production sign-in | LP6 Claim across restarts | E | 07 `production rotates only unclaimed setup` | red |
| Local production sign-in | LP6 Claim across restarts | `e2e/first_admin_test.dart` | 08 `claim survives restart and cannot repeat` | green |
| Local production sign-in | LP7 Reject an untrusted page | E | 09 `foreign and repeated origins do no code work` | red |
| Local production sign-in | LP8 Use the configured origin | E | 10 `replacement origin and native sign-in` | red |
| Local production sign-in | LP8 Use the configured origin | `e2e/code_sign_in_test.dart` | 11 `a page that asks for no cookie gets no session` | green |
| Local production sign-in | LP9 Local browser session, CF1 | E | 12 `production cookie reads streams and signs out` | red |
| Local production sign-in | LP9 Local browser session | `e2e/people_rpc_test.dart` | 13 `unauthorized callers cannot read or change people` | green |
| Exact access list | AC1 Admitted calls | A | 14 `AC1 Admitted calls` | green |
| Exact access list | AC2 Refused calls | A | 15 `AC2 Refused calls` | green |
| Exact access list | AC3 Absent even for admins | A | 16 `AC3 Absent even for admins` | green |
| Exact access list | AC3 Absent even for admins | `db/sign_in_registry_test.dart` | 17 `only the listed calls survive a start and a rebuild` | green |
| Exact access list | AC3 Absent even for admins | `db/sign_in_registry_test.dart` | 18 `a call nobody listed does not run, even for an admin` | green |
| Exact access list | AC4 Installation boundary, LP5 Production request, AC1 | A | 19 `AC4 Installation boundary` | red |
| Exact access list | AC4 Installation boundary | `e2e/people_rpc_test.dart` | 20 `retired files are inert and process restrictions hold` | green |
| Exact access list | LP5 Production request, AC4 | `unit/console/console_access_policy_test.dart` | 21 `production_requires_request_and_serving_role` | red |
| Read incidents through the local console boundary | CF1 local reads are separate from operator access | F | 22 `cf1_local_reads_are_separate_from_operator_access` | green |
| Read incidents through the local console boundary | CF2 denied requests do not inspect incidents | F | 23 `cf2_denied_requests_do_not_inspect_incidents` | green |
| Read incidents through the local console boundary | CF3 sensitive fields stay inside their boundaries | F | 24 `cf3_sensitive_fields_stay_inside_their_boundaries` | green |
| Consumer status | Status read locally | I | 25 `status_read_locally` | green |
| Consumer status | Holder died with no replacement | I | 26 `holder_died_with_no_replacement` | green |
| Consumer status, Event Streams setup documentation | Status method in production, Setup items present | I | 27 `status_method_in_production` | red |
| Consumer status | AC8 No status for viewers, Setup items present | A | 28 `AC8 No status for viewers` | green |
| Session regression | AC5 Same session | A | 29 `AC5 Same session` | green |
| Session regression | AC6 Removal, sign-out or expiry | A | 30 `AC6 Removal, sign-out or expiry` | green |
## Size and checks
9 tasks, 3 groups, 0 new and 5 changed specs, 21 scenarios. 30 mapped tests: 8 new, 3 replacements (19, 21, 27), 19 unchanged. Task 3.3 also includes one browser walkthrough outside the automated count. Tests 02 and 03 keep their assertions but run on the production candidate. No second access matrix. Estimates count additions and deletions once, including fixtures, config and operator instructions.

| Group | Code and instructions | Tests | New or changed tests |
|---|---:|---:|---|
| Startup | 190 | 155 | 04-06 |
| Access and setup | 140 | 275 | 07, 09, 10, 19, 21, 27 |
| Browser and compiled candidate | 40 | 170 | 01, 12 |
| Total | 370 | 600 | 11 |

970 hand-written lines against 1,080 planned, zero generated. About 340 planning lines before independent review, 90 kB total and 40,000 review tokens including relevant source. Full existing requirements and the counted table add planning lines. Preserve both native CI checks. The owner checks both finished installs and backup at foundations close.
## 1. Bind production locally
- [ ] 1.1 Record ADR 0049 for C1 and update `openspec/architecture.md`. Reconcile the M10 packaging entry with the approved folder and PR 5 order. Verify that only the run-mode restriction in ADR 0048 changes and that remote sign-in still waits for HTTPS and #148.
- [ ] 1.2 Write 04-06 first. Use the real production YAML and Serverpod loader with isolated environment and fake passwords. Check LP4, absent Insights, cookie defaults and `SERVERPOD_AUTH_COOKIE_SECURE=true`. Exercise mode by argument and environment, both literals, unset, blank, padded, hostname, other IP and IPv6. Capture bind options in an outer zone without exposing a wildcard. Send bytes to a separate `127.0.0.2` receiver from the inner zone. Verify the wrong settings and wildcard delegation fail before the fix.
- [ ] 1.3 Implement D1-D2 and LP4. Pass the parsed address through `lib/server.dart` to the adapter for every role. Keep worker 404 and nonproduction starts. Record C2 on `start`. In `test/support/child_server.dart` isolate inherited listener and cookie settings and omit Insights variables in production, including the injected port. Run 04-06 and the existing production children against their private sockets. Mark passing rows green. Document the two addresses and local-only default in `tool/packaging/README.md`.
## 2. Admit signed-in people and the installer
- [ ] 2.1 Before opening production, run 14-18, 20, 22-26 and 28-30 unchanged. For 19 swap only the production refusal loop entry for a signed read with the shared session and an anonymous changed-Host 401. Keep unready, worker, host and stream denials. Replace `production_mode_refuses` in 21 with the production role/request rules, including a nonlocal peer and changed host, plus staging denial. In 27 join as operator on the production child itself and assert connected status, redaction and logging. Show the old policy refuses the valid cases.
- [ ] 2.2 Write 07, 09 and 10. Start independent production children via `p.operator.start` in `withSignInProcess` with AC4's private database, empty ingest file, fake credentials and SMTP receiver. Await readiness, mail and exits. Restart before and after claim, check both proofs, the role and log privacy. Verify missing setup fails 07. For each public method test wrong, `null`, two allowed, allowed then wrong and comma-joined origins with and without cookie mode. Use a raw socket for repeated fields. Check denial, mailbox, session and unchanged valid code. Replace `SERVERPOD_ALLOWED_ORIGINS` only in 10. Prove native omission, the new origin and marker-free exchange refusal. Verify the valid cases fail before admission. During 2.3 show that admitting production without C3 would let an unmarked foreign request send mail.
- [ ] 2.3 Implement D3 and D4 together, including C3 before opening production access. Register first-admin setup without moving it or changing workers. Preserve dispatch, startup checks, session handling and all role gates. Update `docs/sign-in.md`, `docs/console-feed.md`, `docs/ingest-pipeline.md` and `docs/runbooks/generic-webhook.md` for local production, private inputs, claim, origin and status. Run 07-11, 19, 21 and 27. Mark passing rows green. No new prose checks.
## 3. Check browser access and the compiled server
- [ ] 3.1 Add 12 using group 2's production fixture without origin or cookie overrides. Check credentialed CORS, all cookie attributes, no usable body token, a viewer incident read, foreign cookie call and handshake refusal, a real `alertConsole.wakeUps` event for committed activity, device sign-out and 401 on cookie reuse. Use Serverpod's stream messages over `/v1/websocket` with the cookie and Origin. Run 12-13, confirm the shipped settings work and mark passing rows green. Document the exact URL, private SMTP settings, HTTP exception, origin and Secure overrides and why `localhost` differs.
- [ ] 3.2 Verify A1: add 01 before switching the candidate. Within the unprivileged test namespace match `/opt/correlia/bin/main` socket inodes from `/proc/<pid>/fd` to LISTEN rows in `/proc/net/tcp` and `tcp6` where present. Require exactly LP1, `/readyz`, console assets and both off-address refusals. Show the development image fails on its wildcard sockets. Stage `config/production.yaml` instead in `tool/packaging/stage.sh` and `check.py`. Switch only the private native test command and generated password section to production. Run 01-03 with `mise run package:candidate` then `mise run package:candidate:check` on the staged directory. Check both listeners and delivery with the existing isolated PG16, mail and NATS. Update candidate instructions. No evaluation change or published port.
- [ ] 3.3 Check the built production console on an isolated Linux machine with its own PostgreSQL. Open `http://127.0.0.1:18082`, claim from the private log and mailbox, sign in as an invited viewer, see a live change, reload and sign out. Verify the same browser can no longer read. Keep the existing evaluation browser check. Mark 01 green after the local native pass. Require the existing x86-64 and arm64 results before merge.
