# Proposed tasks
The design passed review round 2 on 2026-12-24. The owner approved the build and the POST rule in every mode the same day.
## Test map
Paths start at `correlia_server/test/` except P = `tool/packaging/test/native_image.py` and the browser script at the repo root. E = `e2e/local_production_test.dart`, A = `e2e/call_access_e2e_test.dart`, I = `e2e/icinga2_stream_consumer_e2e_test.dart`, F = `e2e/incident_console_e2e_test.dart`. Count each named test once, not each input, browser or CPU. Red means a planned failing case, green an unchanged test from main, not a run in this planning step. Keep the review numbers. Tests 10 and 12 are folded into other checks.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Local production listeners | LP1 Compiled local start | P | 01 `test_compiled_production_listeners` | green |
| Local production listeners | LP1 Compiled local start | P | 02 `test_native_runtime_serves_built_console` | green |
| Local production listeners | LP1 Compiled local start, LP6, LP8 | P | 03 `test_mailed_code_and_delivery_on_native_cpu` | green |
| Local production listeners | LP2 Explicit selection | `unit/production_bind_test.dart` | 04 `both listeners use the selected address and keep their ports` | green |
| Local production listeners | LP3 Invalid selection | `unit/process_options_test.dart` | 05 `invalid production address is a usage error` | green |
| Local production listeners | LP4 Effective settings | `unit/production_config_test.dart` | 06 `local production defaults and secure override` | green |
| Local production sign-in | LP6 Claim across restarts, LP8 native POST | E | 07 `production registers first admin and accepts native sign-in` | green |
| Local production sign-in | LP6 Claim across restarts | `db/first_admin_test.dart` | 31 `mismatched proof leaves setup open` | green |
| Local production sign-in | LP6 Claim across restarts | `e2e/first_admin_test.dart` | 08 `claim survives restart and cannot repeat` | green |
| Local production sign-in | LP7 Reject an untrusted page, LP8 Use the configured origin | E | 09 `only POST and the replacement page can use codes` | green |
| Local production sign-in | LP8 Use the configured origin | `e2e/code_sign_in_test.dart` | 11 `a page that asks for no cookie gets no session` | green |
| Local production sign-in, incident reads | LP7 marked calls from a wrong origin, LP9 Local browser session, CF1 shared cookie checks | `e2e/people_rpc_test.dart` | 13 `unauthorized callers cannot read or change people` | green |
| Local production sign-in, incident reads | LP9, CF1 browser behavior in evaluation | `tool/evaluation/test/console_sign_in.mjs` | 32 `prove` | green |
| Local production sign-in, incident reads | LP9, CF1 production cookie stream and viewer read | Task 3.3 | Browser walkthrough on isolated Linux, outside automated count | green |
| Exact access list | AC1 Admitted calls | A | 14 `AC1 Admitted calls` | green |
| Exact access list | AC2 Refused calls | A | 15 `AC2 Refused calls` | green |
| Exact access list | AC3 Absent even for admins | A | 16 `AC3 Absent even for admins` | green |
| Exact access list | AC3 Absent even for admins | `db/sign_in_registry_test.dart` | 17 `only the listed calls survive a start and a rebuild` | green |
| Exact access list | AC3 Absent even for admins | `db/sign_in_registry_test.dart` | 18 `a call nobody listed does not run, even for an admin` | green |
| Exact access list | AC4 Installation boundary, LP5 Production request, AC1 | A | 19 `AC4 Installation boundary` | green |
| Exact access list | AC4 Installation boundary | `e2e/people_rpc_test.dart` | 20 `retired files are inert and process restrictions hold` | green |
| Exact access list, Local production sign-in | LP5 Production request, AC4, LP7 repeated Origin and method | `unit/console/console_access_policy_test.dart` | 21 `production_requires_request_and_serving_role` | green |
| Read incidents through the local console boundary | CF1 local reads are separate from operator access | F | 22 `cf1_local_reads_are_separate_from_operator_access` | green |
| Read incidents through the local console boundary | CF2 denied requests do not inspect incidents | F | 23 `cf2_denied_requests_do_not_inspect_incidents` | green |
| Read incidents through the local console boundary | CF3 sensitive fields stay inside their boundaries | F | 24 `cf3_sensitive_fields_stay_inside_their_boundaries` | green |
| Consumer status | Status read locally | I | 25 `status_read_locally` | green |
| Consumer status | Holder died with no replacement | I | 26 `holder_died_with_no_replacement` | green |
| Consumer status, Event Streams setup documentation | Status method in production, Setup items present | I | 27 `status_method_in_production` | green |
| Consumer status | AC8 No status for viewers, Setup items present | A | 28 `AC8 No status for viewers` | green |
| Session regression | AC5 Same session | A | 29 `AC5 Same session` | green |
| Session regression | AC6 Removal, sign-out or expiry | A | 30 `AC6 Removal, sign-out or expiry` | green |
## Size and checks
9 tasks, 3 groups, 0 new and 5 changed specs, 21 scenarios. 30 automated tests: 6 new, 3 replacements (19, 21, 27) and 21 unchanged, including the existing setup and evaluation checks 31 and 32. One production browser walkthrough in 3.3. Tests 02 and 03 keep their assertions but run on the production candidate. Estimates count additions and deletions once, including fixtures, config and instructions.

| Group | Code and instructions | Tests | New or changed tests |
|---|---:|---:|---|
| Startup | 190 | 130 | 04-06 |
| Access and setup | 140 | 190 | 07, 09, 19, 21, 27 |
| Browser and compiled candidate | 40 | 60 | 01 |
| Total | 370 | 380 | 9 |

750 hand-written lines against 1,080 planned, zero generated. About 360 planning lines including review, 82 kB total and 36,000 review tokens including relevant source. Preserve both native CI checks. The owner checks both finished installs and backup at foundations close.
## 1. Bind production locally
- [x] 1.1 Record ADR 0049 for C1 and update `openspec/architecture.md`. Reconcile the M10 packaging entry with the approved folder and PR 5 order. Verify that only the run-mode restriction in ADR 0048 changes and that remote sign-in still waits for HTTPS and #148.
- [x] 1.2 Write 04-06 first. Use the real production YAML and Serverpod loader with isolated environment and fake passwords. Check LP4, absent Insights, cookie defaults and `SERVERPOD_AUTH_COOKIE_SECURE=true`. Exercise mode by argument and environment, both literals, unset, blank, padded, hostname, other IP and IPv6. Capture the two addresses and ports in an outer zone without opening a wildcard socket. Verify the wrong settings and wildcard default fail before the fix.
- [x] 1.3 Implement D1-D2 and LP4. Pass the parsed address through `lib/server.dart` to the adapter for every role. Keep worker 404 and nonproduction starts. Record C2 on `start`. In `test/support/child_server.dart` isolate inherited listener and cookie settings and omit Insights variables in production, including the injected port. Run 04-06 and the existing production children against their private sockets. Mark passing rows green. Document the two addresses and local-only default in `tool/packaging/README.md`.
## 2. Admit signed-in people and the installer
- [x] 2.1 Before opening production, run 14-18, 20, 22-26 and 28-30 unchanged. For 19 swap only the production refusal loop entry for a signed read with the shared session and an anonymous changed-Host 401. Keep unready, worker, host and stream denials. Replace `production_mode_refuses` in 21 with the production role/request rules, including a nonlocal peer and changed host, plus staging denial. In 27 join as operator on the production child itself and assert connected status, redaction and logging. Show the old policy refuses the valid cases.
- [x] 2.2 Write 07 and 09 with independent `SignInProcess` production children, AC4's empty ingest file and private database, fake credentials and SMTP receiver. In 07 verify that production issues the token, accepts the mailed claim and signs the admin in by native POST. Leave rotation to 31 and restart to 08. In 09 request a code from the replacement origin. Refuse the shipped origin on an unmarked POST to each method, plus GET and HEAD with URL arguments and no Origin, for both methods. Send five wrong codes by GET before the right one by POST. Check denial, no new mail or session and no lost guesses. Exchange the original code in cookie mode from the replacement origin. In 21 use constructed requests for duplicate Origin with the allowed value first and non-POST with an allowed Origin across modes. Show that missing registration fails 07 and that admission without C3 fails 09.
- [x] 2.3 Implement D3 and D4 together. Require POST first in the shared helper in all modes, then apply the existing development/test checks or production comparison (C3). Register first-admin setup without moving it or changing workers. Preserve dispatch, startup checks, session handling and all role gates. Update `docs/sign-in.md`, `docs/console-feed.md`, `docs/ingest-pipeline.md` and `docs/runbooks/generic-webhook.md` for POST, local production, private inputs, claim, origin and status. Run 07-09, 11, 19, 21, 27 and 31. Mark passing rows green. No new prose checks.
## 3. Check browser access and the compiled server
- [x] 3.1 Run 06 and 13 for production defaults and shared cookie behavior. Keep 32 on the evaluation bundle for browser sign-in, live updates, reload and sign-out, and run it once with the POST rule in, because CI does not. Document the exact URL, private SMTP settings, HTTP exception, origin and Secure overrides and why `localhost` differs. Verify the instructions match the shipped settings.
- [x] 3.2 Verify A1: add 01 before switching the candidate. Within the unprivileged test namespace match `/opt/correlia/bin/main` socket inodes from `/proc/<pid>/fd` to LISTEN rows in `/proc/net/tcp` and `tcp6` where present. Require exactly LP1, `/readyz`, console assets and both off-address refusals. Show the development image fails on its wildcard sockets. Stage `config/production.yaml` instead in `tool/packaging/stage.sh` and `check.py`. Switch only the private native test command and generated password section to production. Run 01-03 with `mise run package:candidate` then `mise run package:candidate:check` on the staged directory. Check both listeners and delivery with the existing isolated PG16, mail and NATS. Update candidate instructions. No evaluation change or published port.
- [x] 3.3 [evidence] Run the staged executable in production in the private network of `tool/packaging/test/compose.yaml`, with its own PostgreSQL and mailbox and a headless browser container in the same network. Never use the host network, where port 5432 can belong to another database. Open `http://127.0.0.1:18082` in a headless browser, claim with the logged token and mailed code, invite a viewer and sign in as that viewer. Verify the incident list loads, the stream opens in cookie mode without a bearer and a new alert triggers a wake-up and a visible change without reloading. Open a page from another port on `127.0.0.1` in the signed-in browser, let it open the stream and expect a 403. Reload, confirm the viewer remains signed in, then sign out and verify the same browser can no longer read. Record the commit, browser version and one result per step without secrets and mark the walkthrough green. Require the existing x86-64 and arm64 results before merge. → evidence/production-walkthrough.md
