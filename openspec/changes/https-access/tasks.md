# HTTPS access: proposed build checklist

## Test map

Draft requested for the coordinator's review. **Do not apply.** The coordinator runs the Opus 5.6 design gate, at most two rounds. Record the actual review in `review.md` and reconcile this checklist after the verdict. The owner must separately approve the build. No review or implementation result is implied by file presence.

Each numbered row counts once, regardless of inputs, CPU, browser or Docker pair. `red` means new or changed behavior to prove first. `green` identifies a retained main case to rerun, not a result of this planning run. `S` = `correlia_server/test`, `E` = `tool/evaluation/test`, `P` = `tool/packaging/test/native_image.py`, `D` = `correlia_server/tool/demo/test`. Dart stems end in `_test.dart`. `H` = `E/https_access`, `A` = `S/e2e/call_access_e2e`, `C` = `S/e2e/code_sign_in`, `G` = `S/db/sign_in_capacity`. The two evidence cases use the shipped stack. They are not timing gates.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Four active sign-in calls | H10 | G | 01 `twelve invitees leave room for a real alert` | red |
| Four active sign-in calls | H11 | G | 02 `both endpoints and every dispatch form share four places` | red |
| Four active sign-in calls | H11 | G | 03 `optional identity never checks out a connection on sign-in` | red |
| Four active sign-in calls | H12 | G | 04 `disconnect does not free unfinished proof` | red |
| Four active sign-in calls | H12 | S/unit/people/sign_in_capacity | 05 `failures return exactly one place after cleanup` | red |
| Acknowledge ordinary requests before lookup | H13 | G | 06 `equal wire replies precede lookup and survive session close` | red |
| Acknowledge ordinary requests before lookup | H14 | G | 07 `removal before lookup wins` | red |
| Acknowledge ordinary requests before lookup | H14 | S/e2e/code_request_restart | 08 `lost unstarted request does not replay` | red |
| Four active sign-in calls | H11, H12, same row | C | 09 `a crowd for one address leaves connections for alerts` | red |
| Private email admission | E1, H13 | C | 10 `only invited mailbox receives a code` | green |
| Local production sign-in | LP8 | C | 11 `a page that asks for no cookie gets no session` | green |
| Private email admission | E2 | C | 12 `mail failure hides membership and body` | green |
| Health and alert intake stay separate | E10 | S/e2e/people_rpc | 13 `health and intake stay separate from signed reads` | green |
| Health and alert intake stay separate | E11 | S/e2e/people_rpc | 14 `retired files are inert and process restrictions hold` | green |
| Local production sign-in | LP7, LP8 | S/e2e/local_production | 15 `only POST and the replacement page can use codes` | green |
| Browser sessions | LP9 | S/e2e/people_rpc | 16 `unauthorized callers cannot read or change people` | green |
| Code limits | E4 | S/db/code_limits | 17 `fifth try after two minutes works once` | green |
| Code limits | E5 | S/db/code_limits | 18 `wrong attempts and expiry exhaust proof` | green |
| Code limits | E6 | S/db/code_limits | 19 `address shares budget until success or expiry` | green |
| Exact access list | AC1 | A | 20 `AC1 Admitted calls` | green |
| Exact access list | AC2 | A | 21 `AC2 Refused calls` | green |
| Exact access list | AC3 | A | 22 `AC3 Absent even for admins` | green |
| Exact access list | AC4, LP5 | A | 23 `AC4 Installation boundary` | green |
| Changes take effect without another sign-in | AC6 | A | 24 `AC6 Removal, sign-out or expiry` | green |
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
| Publish locally and connect out through the production bridge | PK18 | E/network | 43 `smtp_by_dns_and_tls` | green |
| Publish locally and connect out through the production bridge | PK20 | E/network | 44 `either_port_collision_fails_without_partial_listener (18080)` | green |
| Publish locally and connect out through the production bridge | PK20 | E/network | 45 `either_port_collision_fails_without_partial_listener (18082)` | green |
| Enable HTTPS separately | H17, H18 | E/bundle | 46 `canaries_absent_from_context_image_history_args_and_logs` | red |
| Enable HTTPS separately | H17, H20 | H | 47 `host site reaches only loopback with real SMTP selected` | red |
| Enable HTTPS separately | H19 | H | 48 `missing origin site or key never opens a fallback` | red |
| Enable HTTPS separately | H18, H20 | H | 49 `only nginx publishes 443 and follows app replacement` | red |
| One name on one network | H1, H2, H3 | H | 50 `site checks host and peer before pages config RPC stream and hooks` | red |
| One name on one network | H1 | H | 51 `reload serves the renewed certificate` | red |
| Limit each sign-in sender | H6 | E/network_probe.py | 52 `two_sender_burst` (wire evidence in 3.3) | red |
| Limit each sign-in sender | H7 | H | 53 `non POST cannot spend proof` | red |
| Preserve webhook delivery | H8 | H | 54 `bearer and signed bytes reach intake once` | red |
| Preserve webhook delivery | H9 | H | 55 `refusals preserve retry advice and hide secrets` | red |
| One browser origin | H4, H5, H20 | H | 56 `built console claims signs in reloads and receives a live alert` | red |
| Exact access list | H15, H16 | H | 57 `removal ends live access and old proof cannot reconnect` | red |
| One name on one network | H2, H18 | E/network_probe.py | 58 `remote_https_only` (routed peer evidence in 4.3) | red |

## Size and checks

13 tasks in four groups. One new and four changed capabilities, five delta files, 37 scenarios. Two main purpose sentences change directly as required by the schema. 58 counted cases: 20 new (01-08 and 47-58), two changed (09 and 46), 36 retained. Red and green refer to behavior, not changes to helpers. Cases 52 and 58 are repeatable integration observations, not additional CI suite runs.

| Group | Code, config and instructions | Tests and fixtures | Total |
|---|---:|---:|---:|
| 1. Bound admission | 220 | 390 | 610 |
| 2. Early answer and callers | 120 | 410 | 530 |
| 3. Site and packaging | 230 | 360 | 590 |
| 4. Browser and routed install | 50 | 300 | 350 |
| Total | 620 | 1,460 | 2,080 |

Count additions and deletions, including ADR and instructions. Zero generated lines. Allow about 720 planning lines including review and evidence, 190 kB total diff and 80,000 tokens for one review with related source. The earlier estimate was 1,810 hand-written lines. Extra tests cover the pre-dispatch session check, asynchronous mail callers and the two installation modes. Stop for an owner split decision if the forecast exceeds 20 tasks, eight groups, roughly 2,700 hand-written lines, three new specs, 1 MB or 250,000 review tokens. Split #148 before nginx if needed.

Use the existing test tiers through mise. Every case gets its own inputs and cleanup. Read shipped executable files or test fixtures, never prose. Use only an owned embedded database or the isolated package database. No sleeps, elapsed-time gates or repeated attempts to turn a failure green. Await events, record order, use a single injected clock for every deadline under test and reserve a generous outer timeout only for hung runs. No privileged containers. Use unique Compose projects, private fake secrets and free ports. Test literal host ports and routed peers only on a disposable Linux runner. Never reuse a developer installation.

## 1. Bound all sign-in work

- [ ] 1.1 Write ADR 0052 and update the architecture sections and index listed in design. Record C3 and C4, the exact portions superseded, the owner decision on the separate file and the limits of local HTTP. Check the index against the immutable predecessors and confirm the existing roadmap sequence. Preserve the access list and the owner's manual restart policy.
- [ ] 1.2 Write 02-05 first. Use `PodFixture`, the real auth setup and `RecordingMail`, injected operations and `MovableClock`. Hold one of each method at entry to proof, rotating the mix so each can also be the fifth. Include path, endpoint plus query and endpoint plus JSON method. Hold all four, attach valid bearer and marked cookie inputs to excess calls, observe zero delegate/lookup/session work and unchanged proof, then free one place and use it. Check an authenticated protected call still reaches the delegate. Drop a client with work held. Inject open, transaction, mail and close failures, including synchronous throws, and prove no fifth admission until cleanup and no extra place afterward. Show the old code performs excess work. Do not depend on four incompatible proofs succeeding in one database. Exercise each valid proof in its own setup state.
- [ ] 1.3 Implement D1 and the exact D2 authentication delegation before startup. Keep ordinary work awaited in this group. Carry C2 to `initializeSignIn`. Adapt 09's setup crowd to distinguish an admitted row conflict from the generic capacity reply. Retain the alert, attempt and single-winner assertions. Document the four replies and retry advice in `docs/sign-in.md`. Run 02-05, 09 and 13-25, including tests against the production handler rather than a fixture that installs a different handler. Mark passing rows green.

## 2. Return before lookup and keep mail callers correct

- [ ] 2.1 Write 01, 06-08 before detaching work. Mount real ingress as in `S/db/ingress_http_test.dart:90-108`. Hold four distinct admitted sends with completers before transport timeouts. Submit eight more invited addresses. Verify all replies, four occupied places and a real authenticated 202 with a committed receipt before release. Drain all started work and show exactly four deliveries and a working fresh retry. For 06 hold the scheduled callback before lookup, observe all three complete HTTP replies with no service entry, then allow lookup and mail. Also drive the normal scheduler with ordered reply and lookup events so a barrier cannot mask inline lookup. Assert a different session, closure and no raw failure details. For 07 remove the person before release. For 08 use an owned test child held before lookup under the existing test-only gate convention (`L/runtime/registry.dart:45-49`), stop it after acknowledgement, await exit, restart on the same private data and verify no persisted work or message before the new request succeeds. No production switch.
- [ ] 2.2 Implement D2, C1 and C5. Keep the existing transaction and proof logic. Update server fixtures and 09-12, 15-16 and 26 for D5. Use completion events for all submitted work, including failed and unknown requests. In 09 hold the row until the ordinary crowd has really drained, not just replied. Use the existing test-only hooks for a count-only completion signal where a child needs one. No addresses, codes or public status endpoint. Keep each e2e test independent. Explain the normal code-sent step, no guaranteed delivery, retries and late invalid mail in `docs/sign-in.md`. Run 01-26 and mark passing rows green.
- [ ] 2.3 Update the private demo per D5. Do not hold SMTP acknowledgement while waiting for commit. Keep its ownership checks, atomic 0600 viewer file and proof redaction. Wait for a replacement file even if two successive codes match. Use only the demo's verified Unix database socket. Run 27-29, including actual operator and viewer sign-in.
- [ ] 2.4 Update `E/test/install.dart` including `deadLetters`, `E/test/console_sign_in.mjs` and `P/test/native_image.py` per D5. Capture the old message and OTP row before requesting. Check the fixture's committed state through its own database container, never a fixed host PostgreSQL port. Preserve exact recipient, count and redaction checks. Run 30-35, including the separately invoked real-form walkthrough. Keep the signed-in tools interactive. Mark passing rows green.

## 3. Ship the restricted site and optional service

- [ ] 3.1 Write 46-51 and 53-55 against the assembled artifact. Show the missing files and unavailable site first. Add exactly the example and overlay to the shipped-file inventory. In 47 reuse `E/network`'s verified submission fixture and run stock nginx separately against loopback in an isolated Linux environment. Inspect effective origin, cookie, host URLs and sockets. In 48 omit and empty the origin separately, then omit site and key. Verify no port 80 or default welcome page. In 50 use the name on the certificate with a wrong HTTP Host and a distinct denied address with forwarded headers. Cover every H2 route, both health prefixes and the empty API root. In 51 replace the test certificate and key, validate and reload, compare the serial over a new connection. Keep private inputs out of the bundle, history, arguments and test output.
- [ ] 3.2 Verify A1 before depending on it. Use 49 with a temporary copy of the proposed overlay and the checked image on both supported pairs. Force an actual address change in the disposable fixture, for example by changing a test-only static bridge address on a normal full Compose update. Inspect nginx's new start and get a fresh HTTPS response from the replacement. Do not count a reused IP as proof. Verify an explicit nginx recreation after `--no-deps`. Stop on contrary results and revise D3. Install D3 and D4 in `B/compose.https.yaml` and `B/nginx.conf.example`, stage both as 0644 in `E/build.sh`, leave base and Dockerfile untouched. Run 33-51 and 53. Confirm the default ships no new listener and the active profile changes only the intended service, mounts, environment and publication.
- [ ] 3.3 [evidence] Complete 52, 54 and 55 on the installed site. Use a fresh nginx zone and simultaneous requests released at a client barrier. Record 429 for one address across both endpoints and dispatch forms, the distinct second sender's independent response and unrelated read and hook results. Use the real nginx clock only for this wire observation, never as a CI speed assertion. Do not infer a rate from elapsed time. Check the effective zone, rate and burst with `nginx -T`. For hooks exercise bearer, path credential, idempotency, exact signed bytes, invalid proof, shared pressure and upstream outage. Compare status and retry headers with direct intake, receipts and logs with private canaries. Document D3 commands, operator-owned inputs, fail-closed gateway advice, NAT, renewal, manual restart, site recreation, switching back and hooks-only use in the bundle guide. Update `tool/packaging/README.md` and the sign-in and feed guides. Mark passing rows green and record versions, counts and outcomes without secrets → evidence/site.md

## 4. Prove the installed console and external boundary

- [ ] 4.1 Add 56-57 to the assembled-package checks using the existing headless browser harness and a private test issuer or pinned leaf. Use an admitted client with its own address, not the bridge gateway. Start with an unclaimed installation, exercise the built forms and the real mailbox, verify `Set-Cookie`, body, script access, numeric loopback and same-name cookie eligibility, origin refusals and native POST. Require the exact WebSocket path, live alert without reload, reload with retained identity, disconnect and authenticated reconnect. Check anonymous, viewer, admin and unlisted calls. Remove a viewer with a stream open, observe closure, reject the old session on read and reconnect, and confirm a later alert reaches the remaining admin only. Repeat sign-out on a fresh session. Use separate client IPs or fresh installations for independent flows, not a disabled limiter. Prove these cases fail without the site and pass with it.
- [ ] 4.2 Include `evaluation/test/https_access_test.dart` in `W/evaluation-verify.yml` alongside the existing serial bundle tests. Run 40-51 and 53-57 with the same checked bundle on both Docker pairs. Keep the local, signed-in, CI aggregation and native CPU checks. Verify that only the test project stops, with its exact files and profile, including when a setup assertion fails. Mark passing rows green.
- [ ] 4.3 [evidence] Run 58 on an owned disposable Linux runner. Reuse the routed peer and reachable positive controls in `E/network_probe.py:122-146`. Check actual listeners and publications before opt-in, with the site and after removing it. Only the admitted name on 443 may serve remotely. A denied peer gets 403, direct service ports remain closed on host and container addresses, and a valid alert arrives on the live console. Check hooks-only mode denies console, config, live and RPC while an authenticated source still delivers. Record what ran and what did not, without private inputs, and mark the row green → evidence/network.md
