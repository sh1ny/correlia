# Enrichment demo design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Dart runner, Correlia child, JetStream and fixture endpoints communicate over sockets and child stdio. The existing NATS demo test covers only one source (`correlia_server/test/e2e/nats_demo_e2e_test.dart:18-25,43-55,70-85`). |
| T2 State | Yes | The run owns a cluster and moves through acquisition, startup, checks, two interactive waits and cleanup. |
| T3 Concurrency | Yes | EOF or a terminal interrupt can arrive during an asynchronous start. The current callback calls shutdown immediately (`correlia_server/lib/server.dart:78-80`). |
| T4 Boundaries | Yes | New CLI and development setting, Linux process signals and `flock`, HTTP/RPCs, and an ordered JetStream consumer. |
| T5 Volume | Yes | Stale folders can outlive killed runners; never-unlinked lock files accumulate. |
| T6 Risk | Yes | Removing an in-use cluster, signalling a foreign process, or inheriting a real configuration could harm data outside the demo. |

TIER: FULL

## Context

- The e2e child starts the Dart VM with `exec`, puts the server's output in a file, and supplies the cluster and listener settings (`correlia_server/test/support/child_server.dart:24-28,72-80,165-188`). Its retry uses one startup deadline and a maximum of three attempts, and its readiness checks the API listener belongs to the current PID (`correlia_server/test/support/child_server.dart:203-216,381-419`). Repository tools already import that child helper (`correlia_server/tool/icinga2_capture/rig.dart:10-11,139-147`).
- EOF is currently test-mode-only; the server can call shutdown while startup still mutates its started list (`correlia_server/lib/src/runtime/test_mode_switches.dart:17-35`, `correlia_server/lib/server.dart:78-80`, `correlia_server/lib/src/runtime/role_runtime.dart:113-134`). Startup is not ready until the shutdown callback and subsystems are in place (`correlia_server/lib/src/runtime/startup_state.dart:8-16`). The storage indicator is separate (`correlia_server/lib/server.dart:58-73`).
- The console asset key is `assets/config.json`; the bundle uses `apiUrl` and the app initializes its client with `getServerUrl()` (`correlia_flutter/pubspec.yaml:69-70`, `correlia_flutter/assets/config.json:1-3`, `correlia_flutter/lib/client.dart:13-15,26-28`). The default output is `web/app`; the route selects its directory on startup (`mise.toml:107-110`, `correlia_server/lib/src/runtime/console_subsystem.dart:23-36,51-55`).
- `natsdev serve` owns a loopback JetStream server and already uses stdin EOF to stop after startup. `stream` creates the stream and exits; `sub` subscribes to live core NATS traffic (`tool/natsdev/main.go:60-81,100-145`).
- Queue status uses admission's pressure logic. An on-disk database size above the configured watermark selects `storage` before the inbox bound; a blocking output requires at least 1,000 rows and 16 MiB (`correlia_server/lib/src/pipeline/queue_operations.dart:747-778`, `correlia_server/schema/0018_pipeline_partitions.sql:721-763`, `correlia_server/lib/src/ingest/pipeline_policy.dart:137-151`). A webhook output's 400 is permanent and 204 acknowledges it (`correlia_server/lib/src/output/webhook_output.dart:42-66`). The real simulator CLI calls the generated client and takes a server URL, an event ID and a timestamp (`correlia_server/tool/simulate.dart:19-35`, `correlia_server/tool/simulate_cli.dart:33-47,155-163`).
- Schema steps read files relative to the process working directory (`correlia_server/lib/src/schema/schema_steps.dart:77-115`). The generated server forwards the runtime directory to Serverpod (`correlia_server/lib/src/generated/serverpod.dart:29-33,43-49`). Thanos uses the Alertmanager webhook and source kind (`openspec/specs/integration-alertmanager/spec.md:129-141`). Icinga2 reports a recovered state as `info` severity and formats the summary from the host, service and state (`correlia_server/lib/src/ingest/icinga2/mapper.dart:33-42,49-70`).
- The matcher validates the assembled patch by rebuilding the canonical event. A failure identifies the failed action in the simulator, and the matcher can record a sanitized diagnostic by rule ID (`correlia_server/lib/src/matcher/matcher_evaluation.dart:434-468,599`). The queue response gives the occurrence and the raw key, including receipt time and snapshot ID (`correlia_server/lib/src/pipeline/queue_operations.dart:356-379,499-504`). The simulator reports active and stored snapshot IDs separately (`correlia_server/lib/src/simulator/rule_simulation.dart:418,445`).

## Decisions

### D1: Runner and operator interaction

- **Choice:** `mise run demo:enrichment` executes `correlia_server/tool/demo/enrichment_demo.dart`. It builds the console and pinned NATS executables, starts the private stack in development mode, checks firing observations, waits for Enter, checks recoveries, and waits for Ctrl-C. `--check` runs the same checks without waits. Reuse the e2e child process helper and run the real mise command in the e2e tier.
- **Rejected:** A shell-only runner or a fixture that calls pipeline internals. Neither verifies the operator command against the real process and wire boundaries.
- **Reversal cost:** medium
- **Important:** yes, user-visible command and acceptance boundary
- **Chosen by:** user, change 6 demo handoff (2026-11-25)

### D2: Child and folder ownership

- **Choice:** Use `.serverpod/demo/<run-id>/` and `.serverpod/demo-locks/<run-id>.lock`. Hold the parent lock before creating the folder. Use an inherited shared `flock` and an existence check before each child `exec`; return 75 if the lock is not acquired and 76 if the folder is unavailable. Never unlink the lock file. Teardown or sweep requires an exclusive lock, private path identities, clean exit evidence, and no live PID from `pgdata/postmaster.pid`. Keep managed children outside foreground terminal signal delivery.
- **Rejected:** Remove by age or by a PID file alone, or delete the lock with its folder. None proves the run is unused; unlinking permits two live lock inodes.
- **Reversal cost:** medium
- **Important:** yes, governs destructive operations and process lifetime
- **Chosen by:** user, change 6 demo handoff (2026-11-25); separate process groups close its foreground-interrupt finding

### D3: EOF latches startup and owns shutdown

- **Choice:** Honor `CORRELIA_EXIT_ON_STDIN_CLOSE=1` in every run mode and leave it off by default. Watch stdin before the first port start. Record EOF once. `RoleRuntime.start()` checks the latch before starting work, after `port.start()`, and after each started subsystem is recorded. Complete the in-flight call, leave ready false, and give shutdown to the same entry-point owner as a ready EOF. A real child's acknowledgement that it recorded EOF precedes release of the test startup gate.
- **Rejected:** Call `pod.shutdown()` concurrently with startup or give each subsystem a stop callback. Both can miss started work, and independent callbacks do not impose reverse order.
- **Reversal cost:** medium
- **Important:** yes, launch contract in every run mode
- **Chosen by:** user, change 6 demo handoff (2026-11-25); latch acknowledgement closes its startup test finding

### D4: Ports and final attempt

- **Choice:** Keep interactive development ports fixed (API 8080, Insights 8081, web 8082); fail a collision without adopting the listener. `--check` picks ports and retries a real bind loss on new ports. Both modes verify the owned listeners and the built Flutter config. The monotonic readiness deadline in Resource bounds includes the complete probe and any retry.
- **Rejected:** Automatically switch ports in interactive mode or verify only that a foreign port serves HTTP. The first breaks the fixed console instructions; the second could test a different server.
- **Reversal cost:** low
- **Important:** yes, operator URLs and port collision behavior
- **Chosen by:** user, change 6 demo handoff (2026-11-25); test the retry's served config and successful API

### D5: Isolate the demo console

- **Choice:** `CORRELIA_DEMO_CONSOLE_DIR` is development-only. Leave `CORRELIA_TEST_CONSOLE_DIR` in test mode and the default bundle unchanged. Build to the private run directory, write its `assets/assets/config.json` for each port attempt before spawning it, then fetch the path from the successful attempt's web port and compare the parsed API URL with that child's browser-facing URL. The runner's generated client checks the live snapshot over its separate, ownership-verified connection.
- **Rejected:** Patch `web/app` in the checkout or change the browser client's normal URL resolution. Either would affect other runs or modes.
- **Reversal cost:** low
- **Important:** yes, new config key and asset ownership
- **Chosen by:** user, item 224, event `e6050`: "Dev-only setting (recommended)"

### D6: Use storage and inbox pressure

- **Choice:** Publish a tiny storage budget on the demo cluster for a real 503. Publish the normal storage policy and cap pending work at one while starting only the API. Verify 429 with the slot occupied, then start the worker as part of role `all`, observe the slot clear, and retry. The protected status and positive `Retry-After` must corroborate each refusal.
- **Rejected:** Fill a blocking output during the demo. The minimum capacity would require an extra 1,000-intent fixture batch, which is not needed to prove 503 and recovery. The focused test keeps that qualification.
- **Reversal cost:** low
- **Important:** yes, selects the pressure proof the operator sees
- **Chosen by:** user, item 224, event `e6050`: "Tiny budget (recommended)"

### D7: Inspect retained messages without waiting for future ones

- **Choice:** Add an ordered `natsdev consume --url URL [--count N] [--deadline 30s]`. Without a count it captures the retained count and stream boundary at invocation and reads that snapshot. Either mode fails on shortfall. Preserve live `sub`. Keep `stream` one-shot unless `--exit-on-stdin-close` is passed. The managed setup closes its connection on EOF, including when a request is pending.
- **Rejected:** Require a live subscriber or wait out a deadline for every read. One can miss completed messages; the other makes an exact snapshot check unnecessarily slow. Unconditional stream EOF handling would change existing noninteractive callers.
- **Reversal cost:** low
- **Important:** yes, CLI compatibility and output contract
- **Chosen by:** user, item 224, event `e6050`: "Opt-in flag (recommended)"

### D8: Generate the isolated failures through real inputs

- **Choice:** A generic mapping initially rejects one unmapped field. Correct the mapping, publish a guarded matcher change for the same source, and replay the recorded occurrence with the original input. Use a private HTTP receiver that returns 400 for the routed Alertmanager firing event and 204 only after the demo chooses to replay it. Compare the receiver's request bytes and event identity before and after the replay.
- **Rejected:** Insert failed rows, shorten production retry and evaluation clocks, or change the simulated sender body to make replay work. Those paths would bypass the failure or recovery mechanisms the operator is demonstrating.
- **Reversal cost:** low
- **Important:** no, these fixtures use the approved recovery operations without adding a service contract
- **Chosen by:** agent

### D9: Fail one matcher patch with a long capture

- **Choice:** Extract a 1,025-character ASCII capture into a label, one character above the canonical 1,024 limit (`proto/correlia/event/v1/event.proto:251-256`). Compare the failure and skipped patch on the event and in the simulator.
- **Rejected:** Force a regex timeout. That would make the demonstration depend on how quickly the runner executes the match or require a test-only timeout.
- **Reversal cost:** low
- **Important:** yes, part of the visible demonstration and its acceptance evidence
- **Chosen by:** user, change 6 demo handoff (2026-11-25)

### D10: Require an attempt-specific shutdown receipt

- **Choice:** Under the child lock record server entry before `exec`. Only the server may emit its ordinary clean shutdown receipt, after the awaited Serverpod shutdown. Require the exact attempt's proof before reusing or sweeping a root that entered server launch. D15 governs the one exception to a successful shutdown return. Also verify the locked path identities and postmaster. Keep and report an unproven root.
- **Rejected:** Treat an absent PID file as sufficient evidence, or introduce OS containment that is not already available to the repo in WSL and CI. A PID file may never have been published; the second choice adds platform setup.
- **Reversal cost:** medium
- **Important:** yes, deletion and restart can destroy or reuse live database state
- **Chosen by:** user, item 224, event `e6083`: "Shutdown receipt (recommended)"

### D11: Verify the browser independently on CI

- **Choice:** A separate headless Chrome CI test opens the real Flutter bundle after a forced API port retry and observes the app's API request. `mise run demo:enrichment` and `--check` have no browser dependency. The owner still verifies the live console.
- **Rejected:** Require Chrome for every `--check`. Any developer running the simulation would then need a browser, even without checking UI behavior.
- **Reversal cost:** low
- **Important:** yes, CI and development prerequisites
- **Chosen by:** user, item 224, event `e6083`: "Separate CI test (recommended)"

### D12: Own the Serverpod configuration

- **Choice:** Keep D5's console setting. Launch from a private runtime directory with minimal demo-only Serverpod YAML and passwords. It references only the repository schema and migrations. Do not rely on the checkout's development YAML, passwords or environment settings.
- **Rejected:** Supply a separate `ServerpodConfig` object in code. That still leaves Serverpod's password-file lookup to isolate and would introduce another startup path.
- **Reversal cost:** low
- **Important:** yes, prevents the demo from opening outside services or loading outside credentials
- **Chosen by:** user, item 224, event `e6083`: "Private per-run config (recommended)"

### D13: Bound active and abandoned runs

- **Choice:** Allow at most two active demos and eight retained roots per checkout. Check those limits before starting another run. Cap private JetStream storage and diagnostics. Refuse when an active or unproven root prevents reclaiming capacity.
- **Admission proof:** A run consumes an active slot until its lock and writers are verified. If verification fails, keep the folder and count the slot as active. A verified retired folder waiting for deletion consumes only a retained slot.
- **Rejected:** Let each run allocate a fresh server, cluster, broker and console with no checkout-wide limits. Repeated interruption or concurrent commands could exhaust the host.
- **Reversal cost:** low
- **Important:** yes, changes concurrent CLI admission and disk limits
- **Chosen by:** user, item 224, event `e6083`: "2 and 8 (recommended)"

### D14: Verify the connected Serverpod socket before sending HTTP

- **Choice:** Open TCP without sending HTTP. Verify that the accepted socket belongs to the exact Serverpod attempt and send through that same connection. Readiness, asset checks, fixture webhooks and simulator/queue RPCs use this transport, including reconnections. A replacement listener may see a bare TCP connection, never an HTTP request, body or credential.
- **Rejected:** Rely on listener ownership alone, or put Serverpod behind new network isolation. Listener ownership can change between the check and connect. A network namespace or private serving transport needs new browser access and Linux prerequisites.
- **Reversal cost:** medium
- **Important:** yes, controls where readiness and private fixture data can go
- **Chosen by:** user, item 224, event `e6115`: "Check the connection (recommended)"

### D15: Prove a pre-ready bind rollback separately

- **Choice:** Keep D10 for normal shutdown. If an attempt failed to bind a selected port before readiness and Serverpod rethrows that same cached bind error after teardown, accept distinct rollback proof only when the error is the sole teardown error and when the exact attempt, all its writers, the witnessed private postmaster and the private socket have stopped. Bind all records to the locked run and data-directory identities, attempt token and server process identity. Any extra error, missing process evidence or ambiguity preserves the root and blocks reuse.
- **Rejected:** Retry the whole check from revision 1 in a fresh root after each such collision. This leaves an unproven root even when the exact server and cluster demonstrably stopped. It can exhaust the active-run limit before reaching the configured attempt limit.
- **Reversal cost:** medium
- **Important:** yes, affects reuse and reclamation of a database after failed startup
- **Chosen by:** user, item 224, event `e6254`: "Proven rollback, retry (recommended)"

### D16: Authenticate the demo broker on every connection

- **Choice:** Give the run a unique TLS server certificate for `127.0.0.1`. The private broker generates a CA and a server certificate before serving, keeps the server key in memory, and writes only the public CA into the run root before reporting readiness. Stream creation, automated and printed inspection commands, and the real NATS output plugin all require TLS and use only that trust root. Check the IP SAN with normal TLS verification. The plugin checks the same private trust root on every reconnect.
- **Exit ordering:** Watch the exact guarded broker attempt from launch, before accepting readiness. Unexpected exit requests the same stop path as Ctrl-C but with a failure result; it wakes a wait for input and prevents the next phase. Before acting on Enter, check the exact broker still owns its listener. For the final `--check` pass, the runner sends a bounded stop command over that attempt's existing private stdin lease. Only the broker can attest that it received the command before orderly shutdown, and only the guard can prove that the broker and its log drain exited. Print the pass after those proofs and server cleanup succeed. An exit before the command was received cannot be relabelled intentional by a late exit notification. Bare EOF on parent death still allows clean shutdown and a later sweep; it cannot attest an intentional check-mode completion.
- **Sweep proof:** The guard publishes the exact broker launch record as reap proof only after joining the broker, log drain and all adopted writers. A later sweep needs that matching record as well as the broker's own stop receipt. A receipt without guard proof, including one left by an older launcher, preserves the root.
- **Plugin configuration:** Add an optional `tls_ca_pem` string to the output's `config`, not its `secret_refs`. It contains a nonempty bundle of public PEM CA certificates, not a credential or filesystem path. Reject wrong JSON types, non-CA certificates, any malformed or non-certificate material apart from surrounding or separating whitespace, and use with non-`tls://` URLs. Reject before dialing without fallback. If absent, keep the current transport and system trust. Document how to use the setting on an ordinary deployment.
- **Qualification:** Replace the original broker with a real broker on the same port that presents a different certificate and is ready to serve the same requested operations. Confirm the already configured output plugin makes a reconnect attempt while work is pending, then check it cannot acknowledge or store a publish. Guarded setup must not change the replacement's stream, and inspection must not print its rows. Check a wrong IP SAN issued by the configured CA, plus an ambient-root-only certificate that succeeds with the option omitted and fails with the custom pool.
- **Rejected:** Repeat the PID check before each client starts. This still leaves a gap after the check. Checking accepted sockets in each client would close it but add Linux-specific process ownership to the production NATS client.
- **Reversal cost:** medium
- **Important:** yes, controls destination trust and adds an output setting
- **Chosen by:** user, item 224, event `e6344`: "Per-run TLS certificate (adds plugin setting)"

### D17: Bind a retained read to its stream generation

- **Choice:** Capture the full JetStream stream creation timestamp with the retained count and sequence limits. For a nonempty count-free read, fetch fresh stream info after ordered-consumer setup and after each receive, before printing that row. This also covers a client reset that attaches to a same-name stream. Check again at completion. Missing, changed or unavailable generation data fails the read under the same context deadline. Keep `--count` semantics unchanged. A failure can leave output already printed from the original generation, never a successful snapshot of replacement rows.
- **Qualification:** On the same real broker, immediately delete and recreate the stream without a delay. Confirm JetStream returns a different full creation timestamp. Replace it between capture and ordered-consumer creation, and during an active read. In the latter test, observe a replacement row reaching validation after the consumer resets or reattaches; a timeout or consumer error before that point is not evidence that the per-row check worked. The command must exit non-zero without printing replacement rows.
- **Rejected:** Match sequence and count alone. They can repeat when a stream is recreated.
- **Reversal cost:** low
- **Important:** no, this preserves the approved snapshot contract
- **Chosen by:** user approved the fix on item 224, event `e6344`; agent selected the generation check.

### D18: Require the ready server's own acknowledgement for a check pass

- **Choice:** In check mode, send the bounded stop command over the exact ready server's stdin lease. Only the server may mark its clean receipt intentional, and only if command plus EOF triggered shutdown before a signal did. A late exit notification cannot replace the acknowledgement. Bare EOF still permits safe sweeping, and pre-ready bind rollback keeps its separate proof.
- **Rejected:** Treat an ordinary clean exit as proof that the runner requested it.
- **Reversal cost:** low
- **Important:** yes, this changes what check-mode success proves
- **Chosen by:** user, item 224, event `e6492`: "Fix round 9".

### D19: Local, single-user isolation

- **Choice:** The demo runs under one trusted Linux account. Its isolation boundary includes the existing ownership and destination checks, not containment of hostile local processes.
- **Rejected:** Treat the demo as a sandbox for mutually hostile local users or processes.
- **Reversal cost:** medium
- **Important:** yes, sets the scope of review and of the demo's isolation promises
- **Chosen by:** user, item 224, event `e6557`: "Fix both, add a threat model to scope the review".

### D20: Use `localhost` for the demo browser

- **Choice:** Print the web URL with `localhost` and write the same hostname with the selected API port into the private console asset. The browser resolves both names normally and can reach a WSL relay listening on Windows IPv6 loopback only. Keep the runner's HTTP destinations on explicit `127.0.0.1` with the existing accepted-socket proof. Do not change the normal console client, listener bindings or Windows networking settings.
- **Rejected:** Print `127.0.0.1` or require a WSL port proxy. On the owner's host Windows could fetch `localhost:8082` and `localhost:8080` over `::1`, but both IPv4 loopback ports refused connections. The old bundle told the browser to call `127.0.0.1:8080`.
- **Reversal cost:** low
- **Important:** no, a demo-only hostname within the owner-approved WSL browser requirement
- **Chosen by:** agent. The owner required the console to work from a Windows browser with the demo in WSL after the failed check on item 224, events `e6753` and `e6755`.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Place and scope of the simulated demo | Last M2 change, four webhook variants, no Event Streams simulation | Earlier demo or live services | Medium | yes | user |
| S2 | Queue and retention coverage | Raw and delivery replay, 429/503 and recovery; focused retention tests | Force expiry in the demo | Low | yes | user |
| S3 | Console and real-feed checks | Existing live console; real-feed day at milestone close | Substitute synthetic run or add a new console screen | Low | yes | user |
| D1 | Runner and interaction | Dart, one shared interactive/check flow, real e2e command | Shell-only runner or internal calls | Medium | yes | user |
| D2 | Run ownership | Private folders, persistent locks, child ownership, guarded cleanup | Age/PID-only sweep or lock unlink | Medium | yes | user |
| D3 | EOF | All-mode opt-in; latch and orderly shutdown | Concurrent or independent shutdown callbacks | Medium | yes | user |
| D4 | Ports | Fixed interactive, retry in check, verify owned final child | Interactive retries or unowned readiness | Low | yes | user |
| D5 | Console directory | Development-only setting and private bundle | Patch the default bundle or change browser resolution | Low | yes | user |
| D6 | Pressure | Real storage 503 and full-inbox 429 | 1,000-intent blocking-output batch | Low | yes | user |
| D7 | NATS CLI | Ordered snapshot or explicit count; opt-in stream EOF | Live-only reads or unconditional EOF | Low | yes | user |
| D8 | Replay fixtures | Mapping correction and permanent HTTP rejection | Seed failures or change clocks/sender bytes | Low | no | agent |
| D9 | Failed matcher patch | Capture over the canonical label limit | Force a regex timeout | Low | yes | user |
| D10 | Shutdown receipt | Require the attempt's receipt and private path identities | PID-only proof or an OS containment dependency | Medium | yes | user |
| D11 | Browser proof | Separate CI Chrome test; browser-free demo command | Chrome required for `--check` | Low | yes | user |
| D12 | Serverpod configuration | Private config, passwords and working directory | Another in-code configuration path | Low | yes | user |
| D13 | Run caps | Two active and eight retained roots per checkout | Unlimited concurrent and stale state | Low | yes | user |
| D14 | HTTP transport | Verify same accepted socket before sending HTTP | Listener-only check or network isolation | Medium | yes | user |
| D15 | Bind rollback | Prove the exact pre-ready `EADDRINUSE` rollback separately | Preserve the root and rerun from revision 1 in another root | Medium | yes | user |
| D16 | Broker trust | Unique per-run certificate, optional output trust root, verified on reconnect | Listener-only check or process-aware Go transports | Medium | yes | user (`e6344`) |
| D17 | Retained stream identity | Check the stream generation with one retained-read deadline | Match counts and sequence bounds alone | Low | no | user approved fix; agent chose mechanism |
| D18 | Check-mode Serverpod stop | Require the exact server's acknowledgement; preserve ordinary sweep proof | Credit any clean exit | Low | yes | user |
| D19 | Threat model | Local, single-user command with explicit isolation boundaries | Hostile-user sandbox | Medium | yes | user |
| D20 | Demo browser hostname | `localhost` for the printed web URL and private asset; explicit IPv4 for verified runner connections | Print an IPv4 literal or require a WSL port proxy | Low | no | agent, implementing the owner's WSL browser requirement |

## Threat model

The demo runs under one trusted Linux account in a trusted checkout. It sends synthetic alerts and uses disposable credentials, databases, brokers and bundles. It is not a production deployment or a way to run untrusted plugins.

**In scope.** Handle interrupted commands, parent death, overlapping runs, stale roots, and foreign listeners on the selected ports. Fail closed if a path identity, listener identity, the state of an owned writer, or shutdown proof cannot be established. Demo-controlled HTTP, including the simulator CLI, verifies the connected socket before sending HTTP bytes or credentials. The separate browser test checks that the bundle uses the new API after a bind retry at the same web origin. Private-trust NATS setup, inspection and publishing may dial only the configured endpoint, including on reconnect, and must authenticate it against the configured CA. The demo must not change real monitoring feeds, adjacent development services, the checkout's default console bundle, or another run's files.

**Out of scope.** A hostile process with the demo user's privileges can modify the checkout, executables, credentials or runtime files, or interfere with processes and sockets beyond the identity and ownership checks specified here. Root compromise, compromised dependencies and hostile multi-user hosting are also out of scope. The operator runs the development console on a trusted host and does not expose its ports to an untrusted network. An operator's browser does not verify socket ownership if they reopen a stale URL after the demo stops. These limits do not remove the guards against path substitution, port takeover or unproved shutdown while the demo runs.

### Follow-up issue list

- Hosting the demo on a shared or hostile development host would require containment for untrusted plugins and protection against deliberate same-UID tampering. The local demo does not promise either.

## Assumptions

- **A1:** Linux `setsid` without `--fork` preserves the PID of a Dart `Process.start` child that is not already a process-group leader. Prove the PID, group and inherited lock with real processes before using the launcher. Depends on D2.
- **A2:** The Serverpod 4.1.0 private-boot probe saw ordinary EOF return from `shutdown(exitProcess: false)` and remove the witnessed postmaster, database socket and socket lock. With the API port held by a decoy, the process also removed the witnessed postmaster and socket, but rethrew the cached `EADDRINUSE`; that is not a clean return. Before using D15, qualify the attempt's typed observer from before startup through teardown, including clean EOF, startup cancellation, and a real partial bind failure with private process and socket observations before and after. Qualify rejection of a different bind error, unrelated errors before and after the matching report, and incomplete observation, including attachment or flush failure. Until all checks pass on the pinned version, do not enable D15. Depends on D10 and D15.
- **A3:** The pinned web build with an empty `SERVER_URL` define uses the runtime asset, including after navigation with an earlier port choice. Prove this with the separately run headless browser test. The browser test requires executable Chrome on the Linux CI image and must fail if it is absent. Depends on D11.
- **A4:** The pinned build executables and Dart CLI helpers complete or stop without detached descendants that retain run files. Prove the launcher's handshake and Linux pidfd escalation, and prove that the guard can reap its own adopted descendants without signalling a reused PID. Test a child that detaches and one that exits between discovery and the guard's escalation. Withhold stop proof when either targeting or reaping cannot be established. Depends on D2 and D10.
- **A5:** The Dart IO client and generated Serverpod client can send on an already-connected `Socket` provided by `HttpClient.connectionFactory`, without making a second connection. Prove it against the pinned client and Serverpod on Linux, including IPv4-mapped accepts, delayed accept, connection loss/reconnect, redirect refusal and replacement at the ownership barrier. Depends on D14.
- **A6:** Pinned `nats.go` 1.55.0 can cancel negotiation as well as requests, and its ordered consumer honors start positions and resets across gaps. Under the pinned broker, `State.Msgs` is the count of retained rows at capture; `State.LastSeq` sets an inclusive sequence ceiling, not a requirement that that row still exists. Qualify against a real broker with interior and tail deletion before capture, deletion after capture, and later publication. Qualify negotiation against a stalled peer. Depends on D7.
- **A7:** Explicit `serverDirectory` and `--apply-migrations` select the private YAML, password and migration paths in pinned Serverpod. Verify the real boot with decoy checkout and environment settings, including a real connection to the private Unix socket, required migrations and an application database operation. Depends on D12.
- **A8:** The pinned Go NATS client verifies the IP SAN against only the explicit private CA pool on initial connection and reconnect. Verify with a different certificate on the same port, a certificate signed by the right CA for the wrong IP, and an ambient-root-only certificate with the custom field set and omitted. Verify the pinned broker reports a different full creation timestamp immediately after deletion and recreation. Depends on D16 and D17.
- **A9:** On the owner's host, the WSL relay accepts Windows `localhost` connections over `::1` and reaches the private Serverpod listeners. Serverpod sees a loopback peer, so the loopback-only read API and wake-up stream answer (`openspec/specs/operator-console/spec.md:72-79`). Qualify both with the Windows browser check below. If either fails, report it without relaxing the loopback rule or changing the bindings. Depends on D20.

## Carried constraints

- **C1:** Verify a port retry's actual `/assets/assets/config.json`, not a guessed Flutter asset path or first chosen port. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Interactive console check`.
- **C2:** Hold a shared run lock across child `exec`, including the subsequent folder check. Remove only with an exclusive lock, verified path identities, stop proof under D10 or D15, and no live postmaster. Never unlink a run lock. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Demo run ownership and shutdown`.
- **C3:** EOF during startup must not start another subsystem or publish readiness. Kind: invariant. Destination: `spec: specs/process-roles/spec.md → Requirement: Opt-in shutdown when stdin closes`.
- **C4:** Neither retention expiry nor Icinga2 Event Streams belongs in the synthetic run. Kind: deliberate gap. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Queue recovery evidence`.
- **C5:** A count or captured snapshot that cannot be read in full is a failure. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Ordered JetStream inspection`.
- **C6:** A human checks the running console with the runbook before and after sending recoveries; a browser test is not a substitute. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Interactive console check`.
- **C7:** The real child's startup latch acknowledgement precedes release of a test start gate. Kind: invariant. Destination: `doc comment: correlia_server/lib/server.dart run`.
- **C8:** A child that cannot lock the run exits 75. A child that locks after the root is removed or retired exits 76 before it opens run files. Kind: invariant. Destination: `doc comment: correlia_server/tool/demo/run_directory.dart DemoRun`.
- **C9:** Ordinary startup uses the normal Serverpod settings; the demo selects only its private working directory and config. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Private demo Serverpod settings`.
- **C10:** Only a separately proved pre-ready bind rollback can replace the ordinary clean Serverpod receipt. An unrelated error or missing process evidence leaves the root intact and blocks retry. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Demo run ownership and shutdown`.
- **C11:** Demo clients use only the run CA on every broker connection. Ordinary output trust is unchanged when the optional setting is absent. Kind: invariant. Destinations: `spec: specs/workspace-tooling/spec.md → Requirement: Private demo broker`; `spec: specs/integration-nats/spec.md → Requirement: Optional private NATS trust root`.

## Diagrams

### T1: Components

```mermaid
flowchart LR
  Demo -->|HTTP and RPC| Server[Correlia dev server]
  Demo -->|spawn and stdin lease| Nats[Private JetStream]
  Server -->|authenticated TLS delivery| Nats
  Server -->|instant query and output| Fixtures[Loopback fixture HTTP]
  Server --> PG[Run-owned embedded PostgreSQL]
  Browser -->|web and feed| Server
  Demo -->|authenticated TLS setup and consume| Nats
```

### T2: Run state

```mermaid
stateDiagram-v2
  [*] --> Acquiring
  Acquiring --> Checking: shared lock, private root, children ready
  Checking --> AwaitingEnter: firing and queue checks match
  Checking --> Recovering: check mode
  AwaitingEnter --> Recovering: Enter
  Recovering --> AwaitingInterrupt: recoveries match, interactive
  Recovering --> Stopping: recoveries match, check mode
  AwaitingInterrupt --> Stopping: Ctrl-C
  Checking --> Stopping: failure or Ctrl-C
  Acquiring --> Stopping: failure or Ctrl-C
  AwaitingEnter --> Stopping: EOF or Ctrl-C
  Stopping --> [*]: children exited, reclaim if safe
```

### T3: EOF during a start

```mermaid
sequenceDiagram
  participant P as Demo parent
  participant E as Server entry point
  participant R as RoleRuntime
  participant S as Subsystem
  E->>R: Start with shutdown latch
  R->>S: Start current subsystem
  P-->>E: Close stdin or die
  E->>E: Latch EOF, emit acknowledgement
  S-->>R: Finish start
  R-->>E: Record subsystem, return interrupted
  E->>R: Shut down once through Serverpod
  R->>S: Stop started subsystems in reverse order
```

### T4: Evidence boundaries

```mermaid
flowchart LR
  Input[Fixture bytes and scoped credentials] -->|HTTP| Ingest[Ingest and pinned configuration]
  Ingest -->|outbox| Stream[JetStream retained messages]
  Stream -->|CLI subject and JSON| Table[Expected results comparison]
  Ingest -->|stored key| Sim[Simulator CLI]
  Ingest -->|sanitized list and status| Ops[Queue operator RPC]
  Sim --> Table
  Ops --> Table
```

## State & ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Run catalog and release eligibility | One holder of the catalog lock for admission/sweeping; active parent or launched child holds its own shared run lock | Checkout lifetime; one generation per short run ID | Sweep only the bounded catalog. A retired or unproven run never becomes an active candidate again. | Private directory identities and kernel locks |
| Run lock inode | Created once under the owner-only lock directory; processes acquire but never delete it | Checkout lifetime | None. An existing lock file without a holder is not an active run. | Kernel lock on the stable inode |
| Launch and stop evidence | Each managed server or broker guard records the launch and separately proves its whole tree stopped. The broker writes its own stop receipt. The server writes its own stop receipt or bind-rollback candidate; the runner verifies both sources before writing final rollback proof. | Until run cleanup | Partial, mismatched and stale records do not authorize reuse or sweep. | Exact launch and reap records, plus own stop receipt or final rollback record |
| Process and stop state | One parent owner per child attempt; server entry point for its subsystems | Until the exact process is reaped | Register the child's exit and stop path immediately; release one owner at a time. | pidfd for runner escalation, unreaped direct child for guard escalation, and `/proc` PID/start/session for independent observations |
| Config, secret imports, console bundle, logs | Demo runner writes the inputs; build tools and one server attempt write their own output | One run | Fresh secrets per run; patch the asset before each spawn, never an old running child. | Owner-only run directory |
| Durable state and retained messages | Production pipeline, queue API and output relay | One run | New run starts empty; deliberate server restarts in the same run reuse only that run's cluster and key. | Embedded PostgreSQL and JetStream |
| Expected rows and fixture HTTP state | Checked-in demo definitions and one runner | Data fixed in source; receipt state exists only while running | Build sender clocks from one per-phase UTC reference. A mismatch fails rather than updating expectations. | Independent expected values and actual received bytes |

## Failure & visibility

| Component | Failure | Recovery and safe retry | Who finds out |
|---|---|---|---|
| Build and setup | Missing utility, failed build, stream setup error, or stop before readiness | No later phase starts. Reap any acquired child. Fresh invocation starts its own run. | Terminal names the step and gives a bounded diagnostic. |
| Server start | Address in use, migration failure or expired readiness | Only check mode retries a real pre-ready bind loss. Reap the failed attempt and verify D10/D15 evidence before reusing the root. Other or unproved failures stop. | Terminal names failed ports or child output, then verified ports on success. |
| Runtime and fixture HTTP | Child exits or fixture input, RPC or output differs | Abort checks, stop children, report the failing case. Never reuse another service or silently retry an unexpected outcome. | Terminal names the case and expected/actual fields, without secrets. |
| Broker and stream identity | TLS peer is untrusted, the private broker exits, or a retained snapshot's stream generation changes | Do not connect in plaintext or use system roots in the demo. Fail the affected operation and the run. | Report the failed stage without printing broker configuration or replacement message data. |
| Parent dies | No parent runs `finally` | Kernel closes child pipes. Server and NATS stop; the helper guard reaps its own children and adopted descendants. A later sweep cleans only with positive proof and reports an unproven stage. | The next invocation reports retained unsafe roots, not an invented SIGKILL diagnostic. |
| Stop fails or PID is still live | EOF not honored, timeout, unreadable ownership or a stale PID names a live process | Stop later independent resources too. Signal the exact process only through its pidfd, or as the guard's own unreaped child. Without either, do not signal it and withhold stop proof. Never signal PostgreSQL by PID file. | Terminal reports the exact failed step and folder, exits non-zero. |

## Resource bounds

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Server attempts | One server/embedded cluster at a time; four sequential start phases. At most three attempts per phase in check mode; one in interactive mode. | Stop after the last bind attempt or any unrelated failure. | One 60 s monotonic readiness deadline per phase covers picking, spawn, owned probes and permitted retries. | Fixed sequence, independent of input. |
| Owned children | One NATS daemon; one active server; sequential build, stream and CLI helpers. Plugin and Postgres belong to the server. | No parallel helper launch by one run. A second run's independent Flutter build waits for the Flutter cache lock. | 5 min per build/cache acquisition combined; 60 s for stream setup, Go daemon readiness and CLI stages. Stop gives one server 30 s for EOF. After escalation the guard has 5 s to reap and the runner allows 1 s more for signal and exit handoff before killing a stuck guard. Postmaster verification has its own 10 s budget; independent resources are still closed. | At most two active demos, including reaping children still holding their shared locks. |
| Verification | Exactly eight retained alert rows. One raw failure and one captured delivery pair. Cap each server/fixture reply at its expected contract size and each `natsdev` record at the canonical wire limit plus a bounded subject. | A short, malformed, duplicate or unexpected result fails and stops children. | 30 s default for `consume`; 60 s for each evidence stage. A monotonic deadline governs both headers and body. | No configurable fixture count or unbounded retry. |
| Run storage | 32 MiB JetStream store per run. NATS keeps its 1 MiB rotated log bound from `tool/natsdev/main.go:60-65`. Cap each server/build attempt diagnostic file at 4 MiB and read in 64 KiB chunks with a bounded buffered line and tail. Disable request/session logging in the demo YAML. | Overflowed diagnostics are truncated; the reader still drains. Receipts do not share the log budget. | At most two live runs and eight roots; do not renew deadlines when a stage restarts. | Fixed checkout-wide admission. PostgreSQL and the bundle use their ordinary minimum disk space; no large fixture or remote data source can grow their workload during the waits. |
| Sweep and allocation | At most eight catalog entries, including retired folders; one allocation/sweep at a time. Stop enumerating on a ninth entry. | If no root can be reclaimed safely, reject the run and name the cap or unsafe root. | 5 s for the catalog lock; check the 30 s sweep budget between filesystem operations. On expiry leave the retired entry for a later sweep. | No sweep proportional to the lifetime count of lock files. |
| Lock identities | One stable inode per run, plus the catalog and Flutter build lock. The run lock can hold one bounded retirement record. | Never unlink run locks. | Holders release on EOF or process exit. | Lock inodes can accumulate; no scan of lock history. |

## Flow and state gaps

### Build, start and stop

Build `natsdev` and `output-nats` directly into the run directory with the pinned module paths and `-mod=readonly -trimpath` flags (`mise.toml:53-59`). Pin that run's plugin by SHA-256. Build Flutter to the run folder under the Flutter cache lock, with `--base-href / --dart-define=SERVER_URL= --no-web-resources-cdn`; do not forward extra Flutter options or define files. Arm cancellation in the first entry-point code. As soon as a spawn returns its process handle, register its stop path and check for pending cancellation before starting the next stage.

Admission takes an exclusive catalog lock, sweeps only the bounded catalog, counts active run locks, then allocates under that same catalog lock. Count a run as active if its shared lock is held, a writer is live, or a missing receipt means an unaccounted writer could still exist. Reserve a never-reused run ID using exclusive creation of its lock file. A separate `flock`/`cat` holder acquires the shared lock and acknowledges it before the directory is created. The holder keeps the FD while its parent pipe is open and does not depend on parent stdout.

Open the private checkout runtime, run and lock directories with no-follow semantics. Validate ownership and permissions, require a regular owner-only lock file with one link, and compare the held file's device/inode with the catalog entry. Reserve only the runner's ID pattern. Under exclusive lock, check the open run directory against the catalog and its launch records. Inspect `pgdata/postmaster.pid` relative to the verified `pgdata` directory. Symlink, replacement, malformed PID record or unverified `/proc` result means preserve the run and report why. A live PID preserves the folder, even if it might have been recycled. Owner-only directories and catalog/run locks are the boundary; the demo does not defend its own files against arbitrary writes by the same OS user.

After proving the writers stopped, flush a retirement record of at most 4 KiB to the held run lock inode. Record the run ID, lock and root device/inode, optional `pgdata` device/inode and the final proved launch generation. A complete record retires the run: no delayed launcher may start while it exists. Move the root within its held parent to `.retired-<id>` and confirm the same inode. Delete relative to open directory FDs without following links. Re-check the opened `pgdata` identity at removal. A mismatch stops the removal path before touching the substituted directory.

The sweeper checks its budget between individual entries and filesystem operations. It holds both locks through its last operation; no asynchronous deleter survives lock release. A valid retirement record lets the next sweep resume under those locks, from the original name if interrupted before rename, or the retired name afterwards. It reopens and checks the recorded identities before deleting more; a missing `pgdata` in an already-retired root is progress, a different inode is a mismatch. A retired name with missing or partial proof is preserved. Any nonempty record blocks child launch. An interrupted record write under the original name cannot authorize deletion: re-prove the root before finishing the record. Retired entries count toward the eight-root cap until removal. Keep the permanent lock after removal; its record is found only by the associated root, not by scanning lock history. Test interruption immediately after rename and during recursive removal, and reject a substituted retired root.

Put each launcher outside the terminal's foreground group with `setsid` before it opens run state. It takes the shared lock on an inheritable FD and verifies the directory identity and retirement state before spawning its guarded target or `exec`ing NATS. Do not use `setsid --fork`. The demo parent owns the write end of each distinct EOF pipe. No tool or guard inherits a lease's write end or another child's pipe. The server guard closes its copy of the lease reader after handing it to the server. Keep server output independent of the demo parent: a bounded drain redirects to the private log, keeps reading after its cap, and holds the shared run lock until EOF. Drain and reap that writer too before claiming cleanup.

Before a server attempt can touch the cluster, record its token, server PID and start ticks, and the locked run and `pgdata` device and inode pairs. Use a server-launch subreaper guard as the target's parent, like the existing one-shot guard. This guard passes the dedicated EOF reader to the server unchanged, does not take over ordinary Serverpod shutdown, and proves its exact server child, adopted descendants and log drain are all reaped before atomically recording writer stop under its shared lock. That record does not depend on the runner still being alive, and the sweep requires it even with an ordinary server receipt. A nonblocking child wait that still sees live children is not proof; neither is an empty process group or log. A survivor after the server exits disqualifies rollback even if the guard can later reap it. The guard records the child identity before releasing it to `exec`, when the PID cannot be reused, and reports it over the launch acknowledgement; the runner uses the guarded server's identity, not the guard's, for socket ownership. Escalation goes to the guard's stable handle or its own unreaped child; never signal a postmaster from a PID file. Losing the guard before its report blocks reuse.

A private entry point calls the same `run()` as `bin/main.dart` and supplies typed lifecycle callbacks; there is no receipt-setting environment variable in ordinary startup. After `await pod.shutdown(exitProcess: false)` succeeds, the server atomically publishes the ordinary receipt in the private directory. This also applies to a startup failure that cleans up: preserve the original non-zero exit. Require exact child and writer stop and safe cluster checks before reuse even with an ordinary receipt. Kill before `postmaster.pid`, successful exit without proof, and a stale receipt from another attempt all leave the run unproven.

The private entry point requests `pod.start(runInGuardedZone: false)` so a startup `ExitException` reaches Correlia's teardown instead of exiting inside Serverpod. Do not change ordinary startup. Attach the attempt's private framework log writer before startup and keep it through teardown. Flush startup entries before taking the teardown observation, and flush and verify the writer's observation before classifying. A missing, interrupted or failed observer disqualifies D15 even if the thrown error matches. Retain the typed error reports, not a match in terminal text. Confirm that the start failure is the pinned failure to bind the listeners and identifies exactly one selected API, web or Insights port that failed with `SocketException` and Linux `EADDRINUSE` (98). Do not use D15 after the app reported ready or for a different error. Before entering shutdown, witness the private postmaster's PID and start ticks, the configured private Unix socket and socket-lock entry, and the matching data directory. Failure to witness any of them disqualifies rollback.

If shutdown rethrows the same bind error, require its typed error report to be the only teardown error and to come from the corresponding request-receiving task. The child atomically writes a `.rollback` candidate with the launch identity tuple, failed port and pre-shutdown postmaster/socket witness. It exits non-zero. The runner checks the candidate and the guard's writer-stop report against the same immutable launch record, reaps the exact guard, then verifies that the observed postmaster PID is absent (a reused or unreadable identity does not qualify), the PID file, private Unix socket and socket lock are gone, and the attempt has no surviving writer or listener. Under the parent hold, publish final proof via the no-follow attempt-directory FD after matching the held lock, run and `pgdata` identities to those records. Only final proof authorizes a replacement in that root. The sweeper recognizes that same final identity tuple under the exclusive lock; if the parent died before the final write it preserves the candidate-only root. On another error, stale record, missing witness, reused PID or surviving writer, keep the run and stop. A clean shutdown return after a real bind failure may still use D10's ordinary proof with the normal exit and cluster checks. Interactive mode never retries.

Arm a Linux pidfd for each direct managed child before accepting its target launch. The launch shim waits on a private pipe; EOF before acknowledgement aborts it. After acquiring the pidfd, send a launch acknowledgement and require the still-running shim to echo the attempt token over its private reply pipe before treating the pidfd as signal authority. This proves it survived the acquisition rather than having been replaced before `pidfd_open`. For graceful stop, close stdin. If escalation is necessary later, send it through that acquired pidfd, not a numeric PID or process group. If the handshake or stable handle cannot be proved, do not accept the launch or attempt a numeric-PID fallback. The server's embedded cluster follows its orderly shutdown; a timeout that requires killing the server invalidates cleanup proof.

For build tools and one-shot helpers without EOF handling, an in-session launcher guard passes `/dev/null` for tool stdin and keeps the parent EOF read end for itself. Its log drain is independent of the parent. Linux child-subreaper semantics make orphaned descendants its direct children, including ones that create a new session or close their log FD. To stop the tree, signal only the guard's own unreaped direct children; stop the direct command before visiting its newly adopted descendants. A live or exited direct child cannot have its PID reused while the single wait owner has not reaped it. That owner uses a non-reaping observation before attempting a signal, never signals after reaping and never signals a descendant before adoption. Wait to reap the whole owned tree within the guard budget. On deadline, do not cut short the guard by group signal and claim cleanup; withhold proof and preserve the root until writers can be accounted for. Test normal and detached descendants, and force a child exit between its discovery and escalation to show the guard can reap it without signalling any unrelated process.

Stop in reverse dependency order: active command/helper, current server (including its plugin and embedded DB), fixture endpoints, then NATS. An ordinary Ctrl-C during either wait is cancellation, not a verification failure; a shutdown error still exits non-zero. Await child exit, verify the postmaster after server close even on restart, close the parent shared holder, then acquire the exclusive lock and remove only the run folder. On SIGKILL no parent cleanup runs; every direct long-lived child has an independent EOF path. `natsdev serve` must also observe EOF while waiting for initial readiness. The embedded cluster's own stop follows the server's ordered shutdown. Do not rely on killing a process group to stop the server normally.

For EOF on the server, keep the latch and actual shutdown separate. During startup the EOF callback can set the latch and acknowledge it but must not call `pod.shutdown()`. The start result switches the entry point to its ready or stopped path synchronously so there is no gap between the last latch check and transferring shutdown ownership. On a start failure, keep the original failure and run existing teardown. Do not emit a clean receipt when shutdown itself fails. Test both a blocked port start and a blocked subsystem start: close stdin, observe the latch acknowledgement, release the gate, and assert that later steps do not start and started steps stop once. Also let the in-flight start fail after acknowledgement; it must report the original error and must not report readiness.

### Owned Serverpod and browser paths

The private run directory contains `config/development.yaml` and `config/passwords.yaml`; link `migrations/` and `schema/` to the canonical tracked checkout directories for reading only. Launch an absolute Dart entry path from the run directory with `--mode development --apply-migrations`. The private launcher supplies that directory explicitly through `run()` to the generated `Serverpod(serverDirectory: …)`; the ordinary entry point keeps its current default. Start from the private CWD as well, because Correlia's SQL steps resolve their paths relative to it. The private YAML provides development API, Insights and web ports/public URLs, local `pgdata`, a Unix-only embedded database with an auto-selected socket port, no Redis, no Insights database access and no cookie auth. Generate its required secrets; never read the checkout's ignored passwords file. Clear inherited Correlia and Serverpod overrides, retain only the toolchain environment needed by the pinned runtime, and set the demo-owned inputs. Explicitly disable session persistence and console session logs.

The real-process isolation test provides distinct database/Redis destinations and invalid or conflicting settings in the fixture checkout and the child's inherited environment. Confirm those destinations saw no connections and the real child accepted the private credentials. Connect only to the fixture's private PostgreSQL socket and verify `data_directory`, applied Serverpod migrations, and Correlia schema. Also verify the owned postmaster has no TCP listener. Do not query another cluster to prove this.

Before probing readiness, check `/proc` for ownership of all three listeners by the current attempt. That listener check can avoid a premature connection; it cannot authorize HTTP. Open a TCP socket to the explicit loopback port without sending bytes. Find its server-side `ESTABLISHED` entry in `/proc/net/tcp{,6}` by matching both endpoint addresses and ports, with IPv4-mapped address handling. Wait only within the call's remaining budget for the server to accept. Verify the non-zero server-side inode is held by the attempt's exact PID and start ticks, then pass that same socket back to `HttpClient.connectionFactory`. Close it on a mismatch, missing proof, cancellation or expiry. Do not connect again after verification; every new connection goes through the same factory. An established TCP connection cannot migrate to a new listener when the verified peer dies. A takeover may see the preliminary TCP handshake but receives no HTTP bytes.

Use the same bounded transport for `/startupz`, the JSON asset, fixture webhook sends and generated console, simulator and queue RPCs. The generated client uses the verified connection factory through its package-http override (`correlia_client/lib/src/protocol/client.dart:218-242`); the override disables redirect following and caps response streams before decoding. The private demo helper calls the existing `tool/simulate.dart` entry function with a typed client factory, using the same subprocess CLI arguments, parsing, JSON and exit codes. The ordinary CLI still constructs its usual client and does not accept a demo PID through public flags or inherited environment. Disable proxies and redirects and permit only the current attempt's exact origins. Read only the status for `/startupz`, cap JSON and RPC bodies, and count connect, verify, headers and body against one monotonic deadline. Destroy the socket if the attempt exits or cancellation/deadline wins. Keep the listener identity checks after the startup probe to reject an attempt that died before it was declared ready.

Test a pre-bind API thief with a fast 200 and a stalled body, and a web-port takeover before bind. Separately block at the post-listener-check/pre-connect barrier, stop the checked process and bind a decoy to its port. The decoy may accept a socket, but it must see EOF before any HTTP byte. Exercise that barrier with readiness, an authenticated webhook and a protected generated RPC. Repeat on reconnect after an owned first request, and use a redirect destination to catch any bypass. Test an owned server that stalls headers and a verified response whose body exceeds its bound.

The per-attempt asset contains exactly the browser-facing API URL, `http://localhost:<api-port>/`. Readiness checks the served asset and the generated snapshot RPC over separate ownership-verified IPv4 connections. Neither check proves browser routing. The separate CI test uses the real bundle in Chrome with a temporary profile, with no default extensions or outside navigation. It first opens `localhost` at the initial web port, then stops the first server and forces an API bind retry using a foreign listener. It opens the same web origin with normal browser caching. Verify the app's own `alertConsole.snapshot` call and WebSocket reach the successful API at `localhost`, and that a fixture row clears on the same page after recovery. The thief must receive no browser API request. A stale injected `SERVER_URL` would fail this check. Keep the browser profile and fixture run independent of the interactive command. If the initial web port is lost too, fail the controlled setup rather than treating a different origin as cache evidence.

On WSL, qualify D20 and A9 with a Windows browser at `http://localhost:8082/` against the real interactive command. Record in the PR the old asset's IPv4 failure, the new asset's `apiUrl`, the browser's successful snapshot and WebSocket upgrade to `localhost:<api-port>`, and the four rows clearing on the same page after Enter. Use the actual browser's network and navigation events and rendered rows as evidence. If the Windows browser cannot be driven or observed, ask the owner for that evidence separately and leave 8.1 unchecked. This qualification does not replace the owner's task 6.5.

### NATS inspection and stream setup

For count-free reads, capture JetStream first sequence, last sequence ceiling, retained count and the full creation timestamp once. An empty stream completes immediately. Start an ordered consumer from the captured first sequence and accept only strictly increasing stream sequences no greater than the captured ceiling. Fetch fresh stream info after consumer setup, after each receive before output and at completion. Fail on missing, changed or unavailable generation data. Complete only when the captured count has been emitted and the final check still identifies that stream. Neither pre-existing interior holes nor a deleted tail have to be filled. Within that stream, a post-capture publication has a higher sequence and cannot substitute for a deleted captured row. If the consumer crosses the ceiling too soon or the deadline expires before the count is met, report a shortfall. Explicit-count mode reads from the stream start and can wait for future messages. One monotonic deadline covers the connection, metadata queries, fetch and output. Apply it to the handshake as well as the dial: a context-aware custom dialer retains the connection until negotiation finishes so cancellation can close it during a stalled handshake.

The `consume` command owns its exit path. Give its synchronous I/O to at most one outstanding row writer and await each acknowledgement. Reserve the lesser of 100 ms and one tenth of the overall deadline for reporting a failed read or write. On work timeout, close NATS, report how many rows were emitted on stderr if writable, and exit non-zero without waiting for either writer beyond the overall deadline. Do not enter `main`'s synchronous error printing. The process exits even if neither output pipe is drained. A verified prefix is allowed on failure. Use event barriers to test data published after capture, deletion between capture and consume, empty stream, explicit count shortfall, and a command with both output pipes full.

Managed `stream` starts its EOF watcher before connecting. Apply cancellation to the dial and request, close the connection on EOF, and publish the success line only on the completion path that won. The ordinary one-shot path does not watch stdin. Test EOF during connection and a pending JetStream request, plus successful managed and ordinary setup. `natsdev serve` arms the watcher before waiting for its own readiness.

### Demo phases and expected results

Each published revision is a file passed to the real startup path. Before any change of revision, close the old server and prove its cluster stopped. Wait for `/startupz` and current-attempt ownership rather than `/readyz` during the storage scenario. Use the generated client for protected queue status, list and replay; never configure or inspect another database.

| Phase | Action and independent expected evidence |
|---|---|
| 503, revision 1 / API | Set `disk_budget_bytes` to 1 and publish the initial matcher with explicit `expected_active_snapshot: null`. Send a fixed Thanos firing request with a fresh timestamp and an idempotency key. Expect `503`, positive `Retry-After`, `pressure=storage`, and no pending row. |
| 429, revision 2 / API | Remove the tiny budget, set `pending_max_rows` to one without a short age limit, and use the initial generic mapping. Accept the generic firing delivery first. Assert one pending row, then send the exact refused Thanos request again. Expect `429`, positive `Retry-After`, `pressure=inbox`, and still one pending row. |
| Resume, revision 2 / all | Restart with the identical revision. Read active snapshot ID via `ruleSimulator.simulate` on an independent pasted canonical input; compare it with the ID observed when revision 2 first started. Require the scoped `unmapped_field` failure's pin to equal it. Require inbox pressure to clear and retry the original Thanos request, expecting `202` and its query-enriched event. |
| Replay, revision 3 / all | Publish the corrected generic mapping and matcher with the independently observed revision 2 snapshot as `expected_active_snapshot`; check the active ID changed before replay. Require the exact occurrence's `queued` item and counts of one queued, zero refused. Require the resulting event's raw ref and observed time to match `workId`/`workAt` of the failed occurrence, its raw SHA-256 to match the original submitted bytes, and the simulator's stored pin to equal the confirmed revision 3 ID. |
| Firing checks | Route Alertmanager, Thanos, Icinga2 HARD and the replayed generic observation to NATS. Use recent-time derivatives of the captured Alertmanager/Thanos and Icinga2 shapes, plus the synthetic generic body. Icinga2 uses HMAC and the three other source instances use separate bearers. |
| Simulator CLI | Run the real CLI with `--json --server … --event-id … --observed-at …` on the Thanos query case, the Alertmanager matcher-failure case and the replayed generic case. All have exit 0, rule source `active`, active pin revision 3 and event kind `alert`. Thanos has stored pin 2, `demo-query` matched with `query` staged and applied, label `demo.cpu_load=0.75`, and final severity `warning`. AM has stored pin 3, `demo-annotate` matched with its label/severity/link/classify actions applied, `demo-delivery` matched with its added route applied, and `demo-capture-bound` failed with `too_long`. Its first failed-patch action is staged but not applied; extract is `failed: too_long` and not applied. Require final severity `critical`, hint `test`, labels and links as below. Generic has stored pin 3, `demo-generic` matched with its correction applied, final severity `warning` and no hint; both generic labels match below. Require other case-specific rules to be `not matched`, not failed or unattempted. |
| Delivery replay | Add the loopback webhook route only to the Alertmanager firing case. Return 400 on its first attempt. Before replay, the scoped `http_permanent` listing contains exactly that occurrence and its dedicated output lane has `usedRows == 1`. Switch the receiver to 204 and replay. Require that exact occurrence to be reported queued. Verify exactly two receiver requests with identical body bytes, event ID and signature, then wait for the scoped lane to report `usedRows == 0`, `usedBytes == 0` and no dead occurrence. A 204 alone does not pass: a test withholds relay finalization after the receiver returns 204 and proves the check does not claim recovery while the lane remains reserved. Assert the original NATS stream sequence and payload remain identical across the replay. This checks retained messages, not the number of publish attempts. |
| Interactive and recoveries | After all firing proof, print the table, verified console URL and a runnable `natsdev consume` command with the run's executable and JetStream URL. The owner checks the four firing rows, presses Enter, observes them disappear without a reload, then stops the still-running demo with Ctrl-C. `--check` sends the same recoveries immediately and requires their canonical rows plus an empty live snapshot. |

Both modes use the independent expected rows below. Keep the sender fixture separate from the expected field projections. Derive event IDs from the fixed inputs and deliberately generated source times with the v1 encoding, not from received IDs (ADR 0021). The source UUID is the namespace in each case, and the tenant is `default`; all four pairs use kind `alert` and generation zero. Subjects are exactly `correlia.v1.ev.default.alert.<source-kind>.<severity>` with the row's kind and severity tokens.

| Key | UUID and namespace | v1 alert fingerprint | Source identity inputs (no exclusions) |
|---|---|---|---|
| A | `a0000000-0000-4000-8000-000000000001` | `185383d8983a8c0797875505078c8d90edb64468ee67a21ce15fbdc47dd271e1` | `alertname=DemoCheckoutLatency`, `instance=checkout:9100`, `severity=warning` |
| T | `b0000000-0000-4000-8000-000000000001` | `6e89988e3d2a2e20176b65a7ea492f34ccca4f008d8fd17fd3cd7beda7839c15` | `alertname=DemoRulerCapacity`, `instance=demo-ruler:9090`, `replica=a`, `severity=warning` |
| I | `c0000000-0000-4000-8000-000000000001` | `0634bcb7923cacf3f956b3e55fd65a87da275eb6c6c1688a2e4359f5a9a6d042` | `host=demo-icinga`, `service=disk` |
| G | `d0000000-0000-4000-8000-000000000001` | `1dcd6aa11afc71920c0b9915907ded931ed843ac0171a234914c63e18cf33f68` | `host=demo-certificate`, `check=expiry` |

| Case | Source kind and instance | Status / severity | Expected summary and enrichment |
|---|---|---|---|
| AM fires | `alertmanager`, A | `firing` / `critical` | `Demo checkout latency`; source severity `warning`; label actions set `team=checkout`, `owner=checkout-oncall` and `kind=heartbeat`, and `classify(test)` sets `correlia.noise_class=test`; each has origin `matcher`. One added runbook link `https://docs.example.invalid/checkout`; matcher failure `demo-capture-bound` / `too_long`; no `demo.partial` or extracted label. |
| AM resolves | `alertmanager`, A | `resolved` / `warning` | Same summary and alert fingerprint, distinct event ID. Firing-only rule does not add owner, team, kind, noise class, runbook or capture failure. |
| Thanos fires | `alertmanager`, T | `firing` / `warning` | `Demo Ruler capacity`; matcher label `demo.cpu_load=0.75`, with no matcher failure. |
| Thanos resolves | `alertmanager`, T | `resolved` / `warning` | Same summary and alert fingerprint, distinct event ID; no firing-only query label. |
| Icinga2 fires | `icinga2`, I | `firing` / `critical` | `demo-icinga!disk CRITICAL`; HARD state, `PROBLEM` annotation; no matcher-written labels. |
| Icinga2 resolves | `icinga2`, I | `resolved` / `info` | `demo-icinga!disk OK`; `RECOVERY` annotation, same fingerprint and distinct event ID; no matcher-written labels. |
| Generic raw replay fires | `generic`, G | `firing` / `warning` | `Demo certificate expiry`; new mapped source label `region=lab` and `demo.mapping=corrected` from `matcher`; original raw ID and receipt. |
| Generic resolves | `generic`, G | `resolved` / `warning` | Same summary and fingerprint, distinct mapped observation ID; same `region=lab`; no firing-only correction label. |

For A and T, the labels in the identity table are the complete source label maps, including `severity=warning` in both statuses. Supply source annotations `summary` exactly as in the row, plus `description` of 1,025 ASCII `x` characters only for A firing. Use no external/generator URL or sender fingerprint: A firing has exactly the matcher `runbook` link with the displayed URL and text `Checkout runbook`, all other links are empty. I has no source labels or links; its only annotation is `icinga2.notification_type`, `PROBLEM` or `RECOVERY`, with original severity `CRITICAL` or `OK` respectively. Use check outputs `disk full` and `disk available` as descriptions. G has exactly `region=lab` from the source, plus the firing-only matcher label, and no annotation, description or link. Compare maps exactly and check source and matcher origins independently, using `source` for the canonical default if not explicitly serialized.

For A and T the same firing `startsAt` is supplied in both requests. Firing omits `endsAt`, recovery supplies a later `endsAt`. I uses state CRITICAL then OK, HARD both times, and increasing last-state-change microseconds. Its native observation key is the v1 JSON state tuple, not notification time (`correlia_server/lib/src/ingest/icinga2/mapper.dart:15-27`). G uses native IDs `cert-firing` and `cert-resolved` and exact submitted source timestamps. Check source time per decoder and distinct event IDs in each pair without relying on JetStream arrival order.

The query fixture accepts only `POST /api/v1/query`, form-encoded with `query=up{instance="demo-ruler:9090"}`, `time`, `timeout` and `X-Scope-OrgID: demo`, with no bearer. Configure a 2 s query deadline. Check `timeout` is a decimal duration from `1ms` through `2000ms`, inclusive, rather than expecting a stable runtime duration. Respond with `{"status":"success","data":{"resultType":"scalar","result":[1700000000,"0.75"]}}`. A fixed scalar sample timestamp keeps the response independent of the recorded request; the parser requires a finite timestamp and string value, not that it echo the request.

After the final Thanos `202`, obtain the exact accepted receipt through one parameterized lookup in a read-only transaction on the run's verified private Unix database socket. Match `transport_keys."sourceId"` to T and `transport_keys."key"` to the v1 transport hash of T and the submitted `Idempotency-Key` (`correlia_server/lib/src/event/identity.dart:507-520`). Match `"bodySha256"` to the independently hashed synthetic bytes, and join `"rawObservedAt","rawId"` to `raw_inbox(observed_at,raw_id)` with the same `source_id`. Require exactly one result, read only its ID and `observed_at`, and bound the whole read to 2 s. The receipt is written during admission, before the worker decodes it (`correlia_server/lib/src/ingest/admission.dart:163-166,202-225,242-247`). A refused attempt leaves no new receipt. Do not query another cluster or change queue state.

Compare that receipt's `observed_at` independently with the retained Thanos firing `observedAt` and with both recorded `time` values, one from the worker and one from the CLI. Require the retained raw reference and digest to identify the same receipt and body. This fixture's receipt precedes both evaluations, so the pinned time rule selects the receipt, not the source clock (`correlia_server/lib/src/matcher/query_client.dart:418-424`). Negative test: make a query and the retained event agree on the same incorrect time while supplying the real independent receipt; that shared error must fail the evidence check.

Both modes require exactly these `(fingerprint, summary, live severity)` rows before posting recoveries: A / `Demo checkout latency` / `warning`; T / `Demo Ruler capacity` / `warning`; I / `demo-icinga!disk CRITICAL` / `critical`; G / `Demo certificate expiry` / `warning`. Use the literal fingerprints above. The console retains the source severity, not the matched severity (`docs/ingest-pipeline.md:498-500`). After recovery, require an empty live snapshot.

Use stable per-observation idempotency keys and source times. Do not assert global or subscriber arrival order. Before reading a complete JetStream snapshot, use public status to prove the admitted batch and expected output intents have drained; wait for evidence of the committed result before treating a zero reservation as final. Compare the complete expected set by semantic case keys and report missing, duplicate retained rows, malformed and extra messages. The table also checks queue and CLI evidence independently. Do not print raw data, secrets or arbitrary upstream diagnostics on mismatch.

### Closeout and tests

Run the real `mise run demo:enrichment --check` as an owned subprocess in the e2e tier. A PTY drives `mise run demo:enrichment`, presses Enter at its public prompt and sends Ctrl-C to its foreground group; a separate invocation sends Ctrl-C at an acknowledged startup barrier. A lighter PTY test may isolate a race, but cannot replace the public command test. Embedded-DB tests watch exact process identities and listener/socket closure, including a stalled pre-PID launcher killed without a receipt. Parent-death tests kill only the exact parent after a readiness or build/CLI barrier. Independently observe child EOF, reaping, an unsafe abandoned root when proof is absent, and a later sweep of a cleanly stopped root. Add lock/root/pgdata substitution cases, a delayed spawn that tries to start after retirement, and an active second run and a foreign listener that remain intact. Use events, acknowledgements and generous hang guards, not elapsed-time assertions. Keep all test controls private to tests or test-mode gated; the public interactive PTY can use tooling instrumentation outside the shipped child.

## Mechanism ledger

| Mechanism | Build? | Reason | Evidence that would change the call |
|---|---|---|---|
| Shared/exclusive owner locks, conservative postmaster check | Yes | Parent exit alone does not establish that embedded PostgreSQL stopped; check and deletion must serialize with launch. | A supported ownership primitive with the same fail-closed semantics. |
| Independent child sessions and EOF protocol | Yes | Foreground Ctrl-C otherwise reaches the server directly and can bypass its ordered teardown. SIGKILL also cannot run Dart cleanup. | An equivalent tested process lifecycle that preserves child identity and shutdown order. |
| Check-mode bind retry only | Yes | The port-picker/bind race is real, while interactive URLs must stay fixed. | Removing the port handoff entirely without losing final listener proof. |
| Poll protected queue evidence | Yes | The RPC supplies current authoritative state, not a stream. Retry a read only until the expected state or its deadline; do not turn a timed-out test into a pass. | An existing public notification for the same committed transitions. |
| SQL seeding, process-name scans, fixed sleeps | No | They weaken evidence or can disrupt unrelated services. | None for this demo contract. |
| Retention clock or Event Streams fixture | No | Owner scope; those qualification tests already have separate boundaries. | Owner-approved scope change. |

## Risks and trade-offs

- Server restart is deliberate during the pre-console proof. It makes both refusals and raw replay deterministic without control hooks in development. Print the console URL only once the final server is ready.
- Start `--check` in the same development mode so it exercises the same runtime configuration. CI still runs it in the e2e tier. Test-only readiness/port controls are injected at the process helper boundary, not accepted from the demo environment.
- Clear inherited Correlia and Serverpod overrides and specify the demo's data path, ports, credentials and plugin path. The app, fixture and JetStream URLs are loopback. Serverpod keeps its normal development listener behavior. Console reads are loopback-only; operator methods use a separate random machine credential (`openspec/specs/operator-console/spec.md:72-79`, `docs/ingest-pipeline.md:1302-1313`). The runbook says to use a trusted development host and never forward the ports.
- The readiness budget is an operator deadline. Unit tests drive interruption and shortfall by events or injected time; real-process checks use the project e2e timeouts as hang guards, not as the asserted behavior. Keep the final named check bounded and diagnostics actionable on cold CI.

## ADRs

- **In force, constraining this change:** 0001, 0002, 0003, 0004, 0009, 0014, 0016, 0017, 0018, 0021, 0024, 0025, 0027, 0028, 0029, 0030, 0031, 0032, 0034, 0035 and 0036.
- **To record during apply:** None. The new operator-facing contracts belong in the process-role, workspace-tooling and NATS integration specs. The Linux launcher and fixture mechanisms apply to the demo rather than to future deployment design.

## Open questions

None.
