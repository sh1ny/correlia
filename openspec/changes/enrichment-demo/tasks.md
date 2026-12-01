# Enrichment demo tasks

## Test map

| Requirement | Scenario | Test file or owner task | Test name | State |
|---|---|---|---|---|
| Opt-in shutdown when stdin closes | Parent closes stdin after readiness | `correlia_server/test/e2e/shutdown_e2e_test.dart` | EOF stops a ready embedded server and its postmaster; SIGTERM during EOF shutdown waits for the same subsystem stop | green |
| Opt-in shutdown when stdin closes | Parent closes stdin during startup | `correlia_server/test/e2e/shutdown_e2e_test.dart` | EOF acknowledgement precedes release of the port or subsystem gate | green |
| Opt-in shutdown when stdin closes | Ordinary process starts without stdin | `correlia_server/test/e2e/shutdown_e2e_test.dart` | Closed stdin does not stop a server without opt-in | green |
| Simulated enrichment run | Four webhook variants reach JetStream | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | mise check verifies all eight delivered observations and releases its run | green |
| Simulated enrichment run | Delivered evidence differs | `correlia_server/test/unit/tool/enrichment_demo_evidence_test.dart` | Missing, duplicate, wrong-ID, wrong-subject and wrong-label rows fail; malformed retained records cannot become verified events | green |
| Enrichment and simulator evidence | Matcher and instant-query results agree with the demo table | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | mise check verifies all eight delivered observations and releases its run | green |
| Enrichment and simulator evidence | An instant query sends the wrong observation time | `correlia_server/test/unit/tool/enrichment_demo_evidence_test.dart` | A shared wrong query and event time fails against the independent receipt | green |
| Enrichment and simulator evidence | A capture exceeds the canonical label bound | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | mise check verifies all eight delivered observations and releases its run | green |
| Enrichment and simulator evidence | The simulator disagrees or fails | `correlia_server/test/unit/tool/enrichment_demo_evidence_test.dart` | Simulator malformed JSON and altered matcher actions fail | green |
| Queue recovery evidence | Replays reach their intended destinations | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | mise check verifies all eight delivered observations and releases its run | green |
| Queue recovery evidence | New work meets queue pressure | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | mise check verifies all eight delivered observations and releases its run | green |
| Queue recovery evidence | Replay is refused or does not match the listed failure | `correlia_server/test/unit/tool/enrichment_demo_evidence_test.dart` | Refused and mismatched replays cannot pass | green |
| Queue recovery evidence | Destination accepts before delivery recovery commits | `correlia_server/test/e2e/enrichment_demo_evidence_e2e_test.dart` | Demo replay does not report recovery until the reserved delivery commits | green |
| Interactive console check | Firing rows clear without a reload | Owner task 6.5 | Inspect the live bundle before and after sending recoveries | user |
| Interactive console check | A check-mode port is stolen | `correlia_server/test/e2e/enrichment_demo_server_test.dart`; `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` | Lost API port serves the final asset and the generated RPC uses that API; Real Flutter app uses the successful API after retry on the same origin | green |
| Interactive console check | Served asset does not identify the owned API | `correlia_server/test/e2e/enrichment_demo_server_test.dart` | Readiness rejects a served asset that is missing, invalid or stale | green |
| Interactive console check | An interactive fixed port is occupied | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | interactive fixed port collision does not touch the listener | green |
| Interactive console check | Serve a run-owned console in development only | `correlia_server/test/unit/console_subsystem_test.dart`; `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | Demo bundle is accepted only in development; mise check verifies all eight delivered observations and releases its run | green |
| Private demo Serverpod settings | Conflicting checkout settings | `correlia_server/test/e2e/enrichment_demo_server_test.dart` | Private boot ignores checkout settings and inherited destinations | green |
| Private demo Serverpod settings | Foreign web listener before bind | `correlia_server/test/e2e/enrichment_demo_server_test.dart`; `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | Lost web port identifies the failed listener with an ordinary clean stop; interactive fixed port collision does not touch the listener | green |
| Private demo Serverpod settings | Listener changes after the ownership check | `correlia_server/test/unit/tool/owned_http_test.dart` | Readiness, webhook and queue RPC reject takeover without any HTTP or credentials; an owned redirect still cannot send the next request | green |
| Ordered JetStream inspection | Start consuming after publication | `tool/natsdev/main_test.go` | `TestConsumePublishedBeforeStart` | green |
| Ordered JetStream inspection | Requested count is not available | `tool/natsdev/main_test.go` | `TestConsumeCountShortfall` | green |
| Ordered JetStream inspection | Consume without a count | `tool/natsdev/main_test.go` | `TestConsumeSnapshotExcludesLaterPublishes` | green |
| Ordered JetStream inspection | The captured snapshot has earlier deletions | `tool/natsdev/main_test.go` | `TestConsumeSnapshotWithInteriorAndTailGaps` | green |
| Ordered JetStream inspection | A captured message is lost or later publication arrives | `tool/natsdev/main_test.go` | `TestConsumeDeletedSnapshotRowCannotBeReplaced` | green |
| Ordered JetStream inspection | Retained snapshot is empty | `tool/natsdev/main_test.go` | `TestConsumeEmptySnapshot` | green |
| Ordered JetStream inspection | Output blocks past the consume deadline | `tool/natsdev/main_test.go` | `TestConsumeExitsWithBothOutputPipesFull` | green |
| Managed NATS stream setup | One-shot stream setup without a parent pipe | `tool/natsdev/main_test.go` | `TestUnmanagedStreamCompletesAfterStdinEOF` | green |
| Managed NATS stream setup | Parent closes stdin during stream setup | `tool/natsdev/main_test.go` | `TestManagedStreamEOFClosesStalledNegotiation`; `TestManagedStreamEOFClosesPendingRequest` | green |
| Managed NATS stream setup | Managed setup completes with parent alive | `tool/natsdev/main_test.go` | `TestManagedStreamCompletesWithStdinOpen` | green |
| Demo run ownership and shutdown | Completed run releases its resources | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | mise check verifies all eight delivered observations and releases its run | green |
| Demo run ownership and shutdown | Foreground Ctrl-C while starting or ready | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | foreground Ctrl-C during startup stops owned children; foreground Ctrl-C after Enter stops owned children | green |
| Demo run ownership and shutdown | Demo parent is killed | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | killed demo parent leaves a stopped server and broker for the next sweep | green |
| Demo run ownership and shutdown | Demo parent dies during a build or one-shot command | `correlia_server/test/e2e/demo_run_process_test.dart` | Parent EOF reaps owned helper commands and descendants | green |
| Demo run ownership and shutdown | Broker shutdown and log drain lag behind its readiness deadline or exit | `tool/natsdev/main_test.go`; `correlia_server/test/e2e/demo_run_process_test.dart` | `TestServeReadinessTimeoutReturnsFailureAfterProvedBrokerShutdown`; Broker exit joins its log reader without inventing a stop receipt | green |
| Demo run ownership and shutdown | A descendant exits before escalation | `correlia_server/test/e2e/demo_run_process_test.dart` | Exited adopted child cannot make the guard signal another process | green |
| Demo run ownership and shutdown | Sweeping races with a live postmaster or delayed child | `correlia_server/test/e2e/demo_run_process_test.dart` | Live postmaster is kept and delayed launch into a swept root refuses | green |
| Demo run ownership and shutdown | Launch started without shutdown proof | `correlia_server/test/e2e/enrichment_demo_server_test.dart` | A server killed before the postmaster PID is published blocks reuse; A stopped ready server without its clean receipt refuses cluster reuse | green |
| Demo run ownership and shutdown | Pre-ready bind rollback permits retry | `correlia_server/test/e2e/enrichment_demo_server_test.dart` | Real cached rethrow creates final rollback proof before replacement; thief receives no HTTP bytes | green |
| Demo run ownership and shutdown | A bind rollback cannot be proved | `correlia_server/test/e2e/enrichment_demo_server_test.dart`; `correlia_server/test/unit/tool/bind_rollback_test.dart`; `correlia_server/test/e2e/demo_run_process_test.dart` | Mismatched and missing evidence keep the run, including failed observation, live socket/identity, missing writer proof and real parent death after the candidate | green |
| Demo run ownership and shutdown | Run path or lock is substituted | `correlia_server/test/e2e/demo_run_process_test.dart` | Replaced root is not reclaimed; Replaced pgdata is not reclaimed; Replaced lock is not reclaimed | green |
| Demo run ownership and shutdown | Sweep is interrupted after retirement | `correlia_server/test/e2e/demo_run_process_test.dart` | Interrupted sweep resumes only the verified retired inode | green |
| Bounded demo resource use | A second check runs independently | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | concurrent mise checks use independent stacks | green |
| Bounded demo resource use | The active or retained limit is reached | `correlia_server/test/e2e/demo_run_process_test.dart` | Two active runs refuse a third without deletion; Eight retained runs refuse allocation without deletion | green |

## 1. Server EOF and console selection

- [x] 1.1 Write failing role-runtime and real-child EOF tests for ready and startup paths: block both port and subsystem start, observe the latch acknowledgement before releasing each gate, then check no later start or ready event and reverse single-stop order. Include failure of the in-flight start after EOF, and a closed-stdin process without opt-in. Confirm new assertions fail on the old behavior.
- [x] 1.2 Implement one EOF latch and one ordered shutdown owner. Apply the opt-in across modes without broadening the test-only gates, and preserve the original startup error if startup fails. Add C7 to the `run` doc comment. Run `role_runtime_test.dart`, `test_mode_switches_test.dart`, `shutdown_e2e_test.dart` and the existing signal and start-failure cases; turn the three EOF rows green only after the real-child tests pass.
- [x] 1.3 Add and run failing console selection tests in `console_subsystem_test.dart`. Add the development-only directory setting without changing other modes, then rerun the console selection and server role tests. Keep the checkout-bundle part of the scenario red until the real demo passes.

## 2. Run locks and process ownership

- [x] 2.1 Verify A1 before depending on the launch wrapper: run a focused real Linux process test for `setsid` PID/session, inherited shared lock through `exec`, and EOF while the parent stdio is unavailable.
- [x] 2.2 Verify A4 before wiring any build or CLI stage: run a focused test of the launch handshake, pidfd capability, and subreaper with a detached descendant and the exit-before-escalation barrier. Confirm exact stop/reap observations or stop on a disproved assumption.
- [x] 2.3 Write failing ownership tests for late child, live postmaster, path substitution, interrupted retirement, and the two-active/eight-retained limits. Assert both process exit codes and absence of writes on refused launch, and leave independent processes and data intact.
- [x] 2.4 Implement the private catalog and run locks, checked directory identities, retirement/reclamation, bounded allocation and guard ownership. Record C8 on `DemoRun` and check C2 at its spec destination. Run `demo_run_process_test.dart`, including helper EOF, detached descendants and every reclamation case; update those rows once green.

## 3. Private Serverpod and connected HTTP

- [x] 3.1 Verify A2 and A7 with the real child before enabling reuse or fixture sends. Check awaited clean stop, cancel during start and partial bind failure against the exact postmaster and socket. Qualify full attempt-scoped observation of the cached error; reject other bind faults, unrelated errors injected before and after the matching report, and missing, lost or failed observation including failed flush. Boot a new private cluster with checkout/env decoys, verify private credentials, migrations, data directory and Unix-only socket.
- [x] 3.2 Verify A5 with a real socket and generated RPC before wiring the verifier: prove an owned IPv4 or IPv4-mapped accept is the socket used on the wire, and exercise delayed accept, close, reconnect and redirect with no HTTP to a foreign listener.
- [x] 3.3 Add failing real-process checks for the port retry (fast and stalling decoys), wrong asset, foreign web bind, replacement between listener check and connect, and wrong or absent shutdown proof. Include takeover on reconnect, a redirect and bounded header/body reads. Prove the real cached rethrow publishes final proof before replacement. Reject each A2 observer failure, stale proof, PID reuse, absent-before or live-after database/socket, surviving writers, a parent killed after candidate publication, and a failure after readiness. Assert no replacement and check the next sweep keeps a candidate-only root. Verify C1, C9 and C10 at their spec destinations.
- [x] 3.4 Implement the demo's explicit Serverpod directory/entry point, private config, ordinary receipt and proved bind rollback, then reuse the existing child harness capabilities for guarded startup and retry. Patch only the run bundle; verify its actual asset and direct RPC. Wire generated clients, webhook sends and the real CLI entry through the verified connection. Run `enrichment_demo_server_test.dart`, `bind_rollback_test.dart`, `child_server_harness_e2e_test.dart`, `shutdown_e2e_test.dart` and existing simulator CLI tests; turn rows green once every assertion for them passes.

## 4. Ordered JetStream CLI and managed setup

- [x] 4.1 Verify A6 with the pinned broker and client using real connections: ordered start/reset, interior and tail deletion before capture, loss after capture, publish after capture, negotiation stalled until cancel. Verify no count replacement or lost deadline.
- [x] 4.2 Write failing `main_test.go` cases for consume snapshot/explicit-count and setup EOF, including no-flag and pipe-open compatibility, and both command output pipes stalled. Preserve the existing `sub` behavior and verify bounded diagnostics and private JetStream storage.
- [x] 4.3 Implement ordered consume, stream/serve EOF behavior and the demo broker limit. Check C5 at the ordered inspection spec. Run `mise exec -- go -C tool/natsdev test ./...` and include it in `mise run check`; turn the NATS rows green after the real-broker cases pass.

## 5. Demo command and evidence

- [x] 5.1 Write failing evidence tests for mismatched NATS rows, an incorrect time shared by event and query, bad simulator results, and refused or misidentified replay. Add the blocked delivery finalization case using the private test cluster. Exercise time and result comparisons without waiting for production deadlines.
- [x] 5.2 Write the initially failing public-command tests for `--check`, fixed-port conflict, actual foreground-group Ctrl-C during startup and after Enter, parent death, and overlapping checks. Use barriers, process/port ownership and generous hang guards; do not infer cleanup from a log line. Run the new checks at the e2e tier.
- [x] 5.3 Implement the Dart stage runner and `mise run demo:enrichment`: build pinned tools to the private paths, run the four server phases, apply the expected table, and check queue, query receipt, matcher, simulator and retained delivery outcomes. Keep runbook instructions in `docs/runbooks/enrichment-demo.md` for the printed URL, expected rows, Enter, `consume` and Ctrl-C. Record C4 and C6 at their spec destinations. Run `enrichment_demo_evidence_test.dart`, `enrichment_demo_evidence_e2e_test.dart` and `enrichment_demo_e2e_test.dart`; turn the demo, replay and lifecycle rows green for passing cases.

## 6. Browser, validation and owner check

- [x] 6.1 Verify A3 with a new headless Chrome test of the actual bundle. Observe the first app-originated request, then force an API port retry at the same web origin, open the real app and check its actual network and rendered row with ordinary browser caching. Confirm an earlier API URL or missing runtime asset cannot pass.
- [x] 6.2 Wire the browser test as a separate step in Linux verification. Keep Chrome out of both demo modes and the default test invocation. Turn the stolen-port row green only after both the server/asset and browser checks pass.
- [x] 6.3 Run `mise run check` and the named demo e2e tests, applying the gaming rule before heavy local work. Leave verification of these checks on the PR head to the CI gate below.
- [x] 6.4 Check that the runbook uses the same four firing rows and recovery behavior as the test table. Leave the day-long real-feed criterion to the milestone owner.
- [ ] 6.5 [user] Follow `docs/runbooks/enrichment-demo.md` and run `mise run demo:enrichment`. Open the printed console URL and check four firing rows: **Demo checkout latency**, **Demo Ruler capacity**, **demo-icinga!disk CRITICAL**, **Demo certificate expiry**. Press Enter in the terminal and confirm the same page clears without a reload. Stop with Ctrl-C and confirm the command releases its private run.

## Workflow follow-up

- Build approved by the owner on item 224, event `e6151`: "Build it (recommended)". This does not tick task 6.5 or authorize merging.
- Run pre-ship review and ship the branch for GitHub review. Code review and CI must pass on the PR head.
- Archive on the PR branch after the owner has checked the live console. Verify CI, both reviewer dispositions on the latest code head, no unresolved threads, and archive-only changes after that head. The owner merges.
