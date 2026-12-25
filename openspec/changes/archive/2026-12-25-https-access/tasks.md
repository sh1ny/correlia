# HTTPS access: build checklist

## Test map

**Approved to build.** Opus 5.6 closed B1 in round 2 and returned APPROVE_WITH_CHANGES on `c2e44802fb`. All edits are in the plan, and the reviewer confirmed them. See [the review](review.md). The owner approved the build on 2026-12-25: "Build the HTTPS pull request now? → Yes, build it".

Keep review IDs. Count each row once. Red means prove a new or changed behavior first. Green means rerun an existing case, not a planning result. `S` = `correlia_server/test`, `E` = `tool/evaluation/test`, `P` = `tool/packaging/test/native_image.py`, `D` = `correlia_server/tool/demo/test`. Dart stems end in `_test.dart`. `H` = `E/https_access`, `A` = `S/e2e/call_access_e2e`, `C` = `S/e2e/code_sign_in`, `G` = `S/db/sign_in_capacity`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Four active sign-in calls | H10 | G | 01 `twelve invitees leave room for a real alert` | green |
| Four active sign-in calls | H11 | G | 02 `both endpoints and every dispatch form share four places` | green |
| Four active sign-in calls | H12 | G | 05 `disconnect and failures return exactly one place after cleanup` | green |
| Acknowledge ordinary requests before lookup | H13, H14 | G | 06 `equal wire replies precede lookup and membership at lookup wins` | green |
| Four active sign-in calls | H11, H12, same row | C | 09 `a crowd for one address leaves connections for alerts` | green |
| Private email admission | E1, H13 | C | 10 `only invited mailbox receives a code` | green |
| Local production sign-in | LP8 | C | 11 `a page that asks for no cookie gets no session` | green |
| Private email admission | E2 | C | 12 `mail failure hides membership and body` | green |
| Health and alert intake stay separate | E10 | S/e2e/people_rpc | 13 `health and intake stay separate from signed reads` | green |
| Health and alert intake stay separate | E11 | S/e2e/people_rpc | 14 `retired files are inert and process restrictions hold` | green |
| Local production sign-in | LP7, LP8, H7 | S/e2e/local_production | 15 `only POST and the replacement page can use codes` | green |
| Browser sessions | LP9 | S/e2e/people_rpc | 16 `unauthorized callers cannot read or change people` | green |
| Code limits | E4 | S/db/code_limits | 17 `fifth try after two minutes works once` | green |
| Code limits | E5 | S/db/code_limits | 18 `wrong attempts and expiry exhaust proof` | green |
| Code limits | E6 | S/db/code_limits | 19 `address shares budget until success or expiry` | green |
| Exact access list | AC1 | A | 20 `AC1 Admitted calls` | green |
| Exact access list | AC2, H15 | A | 21 `AC2 Refused calls` | green |
| Exact access list | AC3, H15 | A | 22 `AC3 Absent even for admins` | green |
| Exact access list | AC4, LP5 | A | 23 `AC4 Installation boundary` | green |
| Changes take effect without another sign-in | AC6, H16 | A | 24 `AC6 Removal, sign-out or expiry` | green |
| First admin | LP6 | S/e2e/first_admin | 25 `claim survives restart and cannot repeat` | green |
| Incident operator fixture | H13 caller | S/e2e/incident_operator_delivery_e2e | 26 `Shared storage refusal does not inspect incidents` | green |
| Interactive demo | H13 caller | S/e2e/enrichment_demo_e2e | 27 `demo checks sign in without leaking proof` | green |
| Interactive demo | H13 caller | D/browser_enrichment_demo | 28 `signed viewer sees the four rows clear` | green |
| Interactive demo | H13 caller | D/browser_enrichment_demo | 29 `Real Flutter app uses localhost after an API retry and clears a live alert` | green |
| Browser sessions | H13 caller | E/credentials | 30 `fresh private keys support real email sign-in` | green |
| Maintain production queues as a signed-in person | H13 caller | E/upgrade | 31 `signed_in_maintenance_uses_the_shipped_recipe` | green |
| Browser sessions | H13 caller | E/console_sign_in.mjs | 32 `real forms survive reload and reconnect without exposing credentials` | green |
| Local production listeners | LP1 | P | 33 `test_compiled_production_listeners` | green |
| Local production listeners | LP1 | P | 34 `test_native_runtime_serves_built_console` | green |
| Local production listeners | LP1, H13 caller | P | 35 `test_mailed_code_and_delivery_on_native_cpu` | green |
| Local production listeners | LP2 | S/unit/production_bind | 36 `both listeners use the selected address and keep their ports` | green |
| Local production listeners | LP3 | S/unit/process_options | 37 `invalid production address is a usage error` | green |
| Local production listeners | LP4 | S/unit/production_config | 38 `local production defaults and secure override` | green |
| Local production listeners | PC2 | P | 39 `test_compiled_compose_listeners` | green |
| Publish locally and connect out through the production bridge | PK3 | E/receive | 40 `chrome_reads_and_opens_local_stream` | green |
| Publish locally and connect out through the production bridge | PK4 | E/network | 41 `separate_peer_cannot_dial_any_listener` | green |
| Publish locally and connect out through the production bridge | PK5 | E/network | 42 `production_calls_need_a_session_and_its_role` | green |
| Publish locally and connect out through the production bridge | PK18, H21 | E/network | 43 `smtp_by_dns_and_tls` | green |
| Publish locally and connect out through the production bridge | PK20 | E/network | 44 `either_port_collision_fails_without_partial_listener (18080)` | green |
| Publish locally and connect out through the production bridge | PK20 | E/network | 45 `either_port_collision_fails_without_partial_listener (18082)` | green |
| Enable HTTPS separately | H17, H18 | E/bundle | 46 `canaries_absent_from_context_image_history_args_and_logs` | green |
| Enable HTTPS separately | H17, H20 | H | 47 `host site reaches only loopback with real SMTP selected` | green |
| Enable HTTPS separately | H19 | H | 48 `missing origin site or key never opens a fallback` | green |
| Enable HTTPS separately | H18, H20 | H | 49 `only nginx publishes 443 and follows app replacement` | green |
| One name on one network | H1, H2, H3, H7 | H | 50 `site checks host and peer before pages config RPC stream and hooks` | green |
| Limit each sign-in sender | H6 | E/network_probe.py | 52 `two_sender_burst` (wire evidence in 3.3) | green |
| Preserve webhook delivery | H8 | H | 54 `bearer and signed bytes reach intake once` | green |
| Preserve webhook delivery | H9 | H | 55 `refusals preserve retry advice and hide secrets` | green |
| One browser origin and exact access list | H4, H5, H15, H16, H20 | H | 56 `built console claims signs in reloads receives a live alert and signs out` | green |
| One name on one network | H2, H18 | E/network_probe.py | 58 `remote_https_only` (routed peer evidence in 4.3) | green |
| Acknowledge ordinary requests before lookup | H13 caller | S/db/simulate_cli | 59 `the_executable_traces_a_stored_event` | green |
| Private email admission | E2, H13 caller | S/db/simulate_cli | 60 `refused command prints no trace or secret` | green |
| Acknowledge ordinary requests before lookup | H13 caller | S/e2e/m2_lab_dead_list_e2e | 61 `the lab lists its malformed row as a signed-in person` | green |
| Acknowledge ordinary requests before lookup | H13 caller | S/e2e/m2_lab_dead_list_e2e | 62 `the lab reads status and alerts as a signed-in person` | green |
| Save the installation choice once | H21, PC5 | E/credentials | 63 `base_and_demo_pass_only_selected_settings` | green |
| Save the installation choice once | H21, PK6 | E/receive | 64 `real_alertmanager_delivers_incident_and_nats_output_and_restart` | green |

## Size and checks

13 tasks, four groups, one new and four changed capabilities, 38 scenarios. 57 cases: 13 new (01, 02, 05, 06, 47-50, 52, 54-56, 58), three changed (09, 46 and 63), 41 retained. Cases 52 and 58 are integration observations, not timing gates.

| Group | Code, config and instructions | Tests and fixtures | Total |
|---|---:|---:|---:|
| 1. Bound admission | 200 | 295 | 495 |
| 2. Early answer and callers | 105 | 300 | 405 |
| 3. Site and packaging | 240 | 345 | 585 |
| 4. Browser and routed install | 75 | 215 | 290 |
| Total | 620 | 1,155 | 1,775 |

Estimate additions and deletions, including ADR and instructions. Zero generated lines. Allow 800 planning lines including review and evidence, 175 kB total and 74,000 review tokens including related source. Stop for an owner split decision above 20 tasks, eight groups, roughly 2,700 hand-written lines, three new specs, 1 MB or 250,000 review tokens. Split #148 before nginx if needed.

Use mise and the existing test tiers. Test shipped inputs and private fixtures, never prose. Use only owned databases, unique projects and free ports. Test fixed publications and routed peers on disposable Linux runners. No privileged containers. Use barriers, one injected clock and a generous outer hang guard. No sleeps, latency gates or retries. Run each group's mapped cases and mark passing rows green.

## 1. Bound all sign-in work

- [x] 1.1 Write ADR 0052 and update the architecture sections and index in design. Record C3, C4, D1's short optional session lookup, saved file and profile selection and the local cookie risk. Include both owner-accepted C6 limits on the listed network: wrong-code timing and the fourth place after three known invitations. Check the superseded portions and leave the existing roadmap sequence alone.
- [x] 1.2 Write 02 and 05 first with `PodFixture`, `RecordingMail`, completers and `MovableClock`. Hold four mixed operations before proof and rotate each method through fifth place. Exercise path, query and body dispatch. Check all busy replies, no new sign-in transaction or mail, unchanged proof and a successful retry after release. Disconnect during held work. Inject synchronous and asynchronous failures. Prove no reuse before cleanup and exactly one place freed afterward. Show the old code admits excess work.
- [x] 1.3 Implement D1 with ordinary work still awaited in this group. Keep framework authentication intact. In 09 distinguish setup contention from capacity refusal. Keep the alert, attempt and single-winner assertions. Document replies and retries in `docs/sign-in.md`. Run 02, 05, 09 and 13-25.

## 2. Return before lookup and keep mail callers correct

- [x] 2.1 Write 01 and 06 first. Mount real ingress as in `S/db/ingress_http_test.dart:90-108`. Hold four invited sends before transport timers. Request eight more, verify twelve matching replies, four occupied places and a 202 with a committed alert receipt before release. Drain and count four deliveries, then obtain a fresh working code. In 06 hold scheduled work before lookup. Compare invited, unknown and invalid wire replies and remove another invitee during the hold. Release, await completion and check only the active invitee gets a usable code. Verify order with the normal scheduler too. Extend 05 to cover the separate session, including failures opening, running and closing it.
- [x] 2.2 Implement D2, C1 and C5. Apply D5 to the server fixtures and 09-12, 15-16 and 26. Check absence of mail after service completion in process, not after a child reply. Move the held-row ordinary request part of 09 into the in-process fixture so the test can await the work before unlocking. Keep the child alert and exchange checks. In `S/db/simulate_cli_test.dart` (59-60) await fresh committed mail before typing, including viewer and wrong-code inputs. At lines 292-296 await the attempted send, signalled by `beforeSend` just before it throws, then check that nothing was delivered. In `S/e2e/m2_lab_dead_list_e2e_test.dart` (61-62) capture the old count before each command. After either prompt use `waitForCodes(email, earlier + 1)` and wait for commit, never the used code from `join`. Preserve redaction, exit and session checks. Document the normal reply, possible loss and late mail in `docs/sign-in.md`. Run mapped 01-26 and 59-62.
- [x] 2.3 Update the private demo per D5. Keep the ownership checks, atomic 0600 viewer file and proof redaction. Observe replacement even if digits repeat. Run 27-29.
- [x] 2.4 Update `E/test/install.dart` including `deadLetters`, `E/test/console_sign_in.mjs` and `P/test/native_image.py` per D5. Check fresh recipient, count, commit and redaction. Run 30-35, including the separately invoked real-form walkthrough. Keep human prompts interactive.

## 3. Ship the restricted site and optional service

- [x] 3.1 Write 46-50 and 54-55 against the assembled artifact. Show the missing site first. Use plain Compose with the D3 `.env` choices. In 63 render base alone without `.env`, then each mail file separately. Keep the decoy checks, verify setup preserves the choice. Run 43 with the SMTP fixture selected in `.env`, not via `mailFiles`. In 47 reuse that fixture with host nginx and check origin, Secure, host URLs and sockets. In 48 omit and empty the origin separately, then omit site and key. Require no fallback site. In 50 check wrong Host, five denied routes with forwarded headers, direct probes and GET on a sign-in RPC. Match the refused address and 403 in the log.
- [x] 3.2 Verify A1 in 49 on both Docker pairs. Force an app address change on full update. Check nginx restarts and serves a fresh read. Exercise password replacement, explicit nginx restart, plain stop and start. Stop on contrary results. In 64 use saved demo mail. Check only the sender stops, the app still answers and the selection survives restart. Correct `B/setup`'s success hint. Ship D3 and D4 as `B/compose.https.yaml` and `B/nginx.conf.example`, stage both as 0644 in `E/build.sh` and update 46's inventory. Leave base and Dockerfile untouched. Run 33-50 and 63-64, checking both `nginx -t` forms.
- [x] 3.3 [evidence] For 52 release mixed sign-in calls at a client barrier on a fresh zone. Record one sender's 429 across both endpoints and dispatch forms, the independent second sender and unrelated reads and hooks. Check effective settings with `nginx -T`, never a CI speed assertion. For 54-55 test real bearer, path token, exact signed bytes, idempotency, invalid proof and a person cookie alone. Use a fixture upstream for 503 and `Retry-After`. Check both statuses and duration on 202 and upstream failure. Exclude query, token, emailed code, cookie and other private canaries from logs. Record outcomes without secrets → evidence/site.md

## 4. Prove the installed console and external boundary

- [x] 4.1 Add 56 using the built forms, a private issuer or pinned leaf and an allowed client other than the gateway. Exercise claim, ordinary sign-in, H15 with forwarding headers, token secrecy, cookie scope, origin refusals and native POST. Require the exact WebSocket path, live alert without reload, reload and reconnect. Sign out with the stream open. Check it ends without further alerts and reject the old session on read and reconnect. Keep removal and expiry in 24. Show failure without the site and success with it.
- [x] 4.2 Include `evaluation/test/https_access_test.dart` in `W/evaluation-verify.yml` beside the serial bundle tests. Run mapped 40-50, 54-56 and 63-64 on both Docker pairs. Keep browser and CPU checks. In `B/README.md` show D3's five choices, including no `.env` for base alone. Tell the operator to add the SMTP settings and origin to the same `.env`, not to create a second one or replace it (`:66`). Explain that explicit `-f` overrides `COMPOSE_FILE`. Remove `-f` and `--profile` from guide commands, including manual starts, demo mailbox, password replacement, source edits and backup (`:28-87,107-130,171-178`). Cover restricted proxies, packaged nginx restart after password changes, sign-in, renewal, remote hooks, hooks-only, NAT, rollback and preserving `.env`, `nginx.conf` and `tls/` (`:3,11,90-102,119,230`). Reconcile packaging, sign-in and feed guides. Verify the instructions against the installed files.
- [x] 4.3 [evidence] Run 58 with the routed peer and positive controls in `E/network_probe.py:122-146`. Check listeners before, during and after opt-in. Confirm a successful HTTPS read and live alert from another listed machine, not the host. A denied peer gets 403. Only port 443 is reachable from outside. Verify hooks-only denies console, config, live and RPC but still accepts a valid source. Remove only the test project with its files and profile. Record results and omissions → evidence/network.md
