# Compose test map: network, demo and CI

Planning only. IDs count distinct test cases, not subcases, retries, CPUs or runner pairs. `new` and `change` need a failing observation before implementation. `keep` preserves an existing assertion, even when the harness changes. These are plans, not reported results. `E` = `tool/evaluation/test`, `P` = `tool/packaging/test`, `S` = `correlia_server/test/unit`, `D` = `correlia_server/tool/demo/test`. Dart stems end in `_test.dart`. Python tests below have the `test_` prefix.

| ID | Scenario | File | Test and evidence | Plan |
|---|---|---|---|---|
| 01 | PK2 | E/bundle | `missing_local_image_cannot_pull_or_build`: missing tag named, registry control untouched | keep |
| 02 | PK1 | E/bundle | `canaries_absent_from_context_image_history_args_and_logs`: check assembled standalone files, reuse image checks 03–04 instead of a second build | change |
| 03 | LI2 | P/image_inputs.py | `built_elf_machines_match_targets`: both target CPUs | keep |
| 04 | LI3 | P/image_inputs.py | `canaries_absent_from_context_and_layers`: tracked build, archive and decompressed layers | keep |
| 05 | LI4 | P/image_inputs.py | `config_selects_the_installed_version_without_a_checksum`: shipped sample, format 3, version, no digest | change |
| 06 | PC1 | E/bundle | `setup_requires_supported_daemon`: controlled version replies 28.3.2, 28.3.3, both supported pairs, unreadable version and failed daemon query. A newer CLI does not rescue an old daemon. Check observable setup result and absence of started services on refusal. | new |
| 07 | PK1 | E/lifecycle | `clean_folder_starts_loaded_image_and_reads_initialized_schema`: built console and signed-in read | change |
| 08 | PK11 | E/lifecycle | `dependency_and_schema_barriers_precede_readiness`: hold each stage, release, then read | change |
| 09 | PK12 | E/lifecycle | `database_auth_failure_leaves_data_intact_and_relays_closed` → wrong password, no serving app, no fallback | change |
| 10 | PK12 | E/lifecycle | `incompatible_stream_leaves_data_intact_and_relays_closed` → refuse without stream mutation or serving | change |
| 11 | PK12 | E/lifecycle | `migration_refusal_leaves_the_active_snapshot_and_relays_unchanged` → failed migration, no ready app, snapshot unchanged | change |
| 12 | PK19 | E/lifecycle | `no_automatic_start_after_crash_or_daemon_restart`: disposable CI runner only | change |
| 13 | PK24 | E/lifecycle | `under_pressure_console_reads_and_webhook_reports_retry`: startup succeeds, authenticated incident and member, pressure response with retry advice | keep |
| 14 | PK25 | E/lifecycle | `stop_with_held_delivery_waits_preserves_work`: release held acknowledgement, observe stop order and recoverable work | change |
| 15 | PK4 | E/network | `separate_peer_cannot_dial_any_listener`: one routed peer, positive controls and negative connections below | change |
| 16 | PC3 | E/network | `private_dependencies_leave_host_decoys_untouched`: signed-in read and matching retained output, decoys still answer | change |
| 17 | PK5 | E/network | `forwarding_never_bypasses_console_guard` → test production session and role, not bearer rejection by Host. Refuse anonymous read and subscription with spoofed headers and code POST with wrong origin. | change |
| 18 | PK20 | E/network | `either_port_collision_fails_without_partial_listener (18080)`: Docker names port, owner still answers, no web listener | change |
| 19 | PK20 | E/network | `either_port_collision_fails_without_partial_listener (18082)`: same proof with ports reversed | change |
| 20 | PK18 | E/network | `external_output_by_dns_and_tls`: one verified outbound delivery, including local start without destination | new |
| 21 | PK3, PK5 | E/receive | `chrome_reads_and_opens_local_stream`: `browser.mjs`, actual origin, protected snapshot, WebSocket, reload and sign-out | keep |
| 22 | PK6, PK13 | E/receive | `real_alertmanager_delivers_incident_and_nats_output_and_restart`: real sender, in-container acknowledgement, rendered incident, member and matching retained events across restart | change |
| 23 | PK7 | E/receive | `bad_or_absent_bearer_is_not_admitted`: no ingress or output | keep |
| 24 | LP1 | P/native_image.py | `compiled_production_listeners`: unset variable, two loopback listeners, off-address refusal and live local checks | change |
| 25 | LP2, PC2 | P/native_image.py | `compiled_compose_listeners`: live wildcard sockets and successful bridge and host requests | new |
| 26 | PK4, PC2 | P/native_image.py | `stack_is_private` → actual Docker bindings for every service, no privileged container, no publication on the local run | change |
| 27 | LI1 | P/native_image.py | `image_runs_natively_with_its_system_packages`: actual CPU and libraries | keep |
| 28 | LI6 | P/native_image.py | `server_runs_with_every_restriction`: user, mount write failures, capabilities, no-new-privileges and tmpfs flags | keep |
| 29 | LI1, PK1 | P/native_image.py | `native_runtime_serves_built_console`: compare served assets to stage, assert runtime API URL and applied schema | change |
| 30 | LI4 | P/native_image.py | `published_pins_match_staged_lock`: both checksums stored, verify as image user, tree unchanged | keep |
| 31 | LI5 | P/native_image.py | `verify_rejects_changed_installed_file`: tamper only a disposable copy | keep |
| 32 | LI6 | P/native_image.py | `restricted_plugin_delivers_event_and_incident`: actual plugin process and correlated records | keep |
| 33 | LI9, LP1 | P/native_image.py | `mailed_code_and_delivery_on_native_cpu`: demo inbox, wrong and correct code, Argon2id, signed-in identity and delivery. Exercise the local launch as well as Compose. | change |
| 34 | LI8 | P/native_image.py | `foreign_key_blocks_start_without_disclosure`: unreadable runtime key, no ready app, safe error | keep |
| 35 | LP2 | S/production_bind | `both listeners use the selected address and keep their ports` | keep |
| 36 | LP3 | S/process_options | `invalid production address is a usage error` | keep |
| 37 | LP4 | S/production_config | `local production defaults and secure override` | keep |
| 38 | PK16 | tool/test/ci_workflow | `evaluation checks run on both supported pairs after the same build` | keep |
| 39 | PK17 | tool/test/ci_workflow | `evaluation receipts are required for Linux verification` | keep |
| 40 | LI10 | tool/test/ci_workflow | `native image jobs are required for Linux verification` | keep |
| 41 | LI9 | tool/test/ci_workflow | `native image jobs run the real check on their own CPU` | keep |
| 42 | M4 | D/browser_enrichment_demo | `Real Flutter app uses localhost after an API retry and clears a live alert` | keep |
| 43 | M4 | D/browser_enrichment_demo | `signed viewer sees the four rows clear` | keep |
| 44 | Workspace broker | correlia_server/test/plugin/natsdev | `test_owned_server`: ordinary tests keep embedded loopback | keep |
| 45 | Workspace broker | correlia_server/test/plugin/natsdev | `server_fails_to_start`: no fallback | keep |

45 automated cases in this part: 3 new, 19 changed, 23 retained. One separate forms walkthrough (`E/console_sign_in.mjs`) runs on Chromium, Firefox and WebKit. It covers sign-in before protected reads, first admin, invite, role change, reload, reconnect, removal and sign-out. Do not count three engines as three new tests. Delete three obsolete Go tests in `tool/evaluation/helper/relay_test.go`: half-close, stale sockets and second bind failure. Cases 18 and 19 cover the operator-visible collision behavior.

## Proof details

- **15–19:** On disposable hosted runners only, keep the veth namespace in `network_probe.py`, not a second peer. Use host IPv4 and IPv6 control listeners and a route to the test bridge via that host. Inspect live service IPs and actual bindings, including both demo services. Try 18080, 18081, 18082, 5432, 4222, 8222, 1025, 8025 and 19093 on the host's test addresses and assigned service addresses. Require a working control on each family. Verify intended service sockets from inside first. Require refusal or observed Docker drop for the routed probes. Correlate a filtered SYN with the matching Docker drop rule and counter on the isolated runner. Never count a test timeout, DNS error or missing route as a pass. A successful TCP handshake is a failure even on HTTP 401. Confirm direct egress to a control on the test peer and that a separate bridge client cannot access the private inbox. Never edit host firewall rules.
- **20:** Add a test-owned TLS-only NATS destination by DNS name with a matching certificate SAN and an ephemeral CA using `tls_ca_pem` (`docs/runbooks/output-nats.md:57-69`). Use a separate stock NATS container on the test project bridge, no host port, no hosts-file entry and no dependency edge. Start the package with that configured destination absent. Observe startup and local delivery. Bring the test broker up, prepare its stream with the existing test tooling, and observe a uniquely labelled alert there through the real installed output. The broker's TLS-only listener and retained identity prove more than successful name resolution. Case 15 checks a path off the bridge. Do not retest every client's TLS failures.
- **24–26:** Use separate throwaway projects and the same compiled bits on each CPU. For LP1 remove `ports` and the listen override with a test-only Compose reset, clear the inherited variable and check the final environment. Probe within the app namespace. For PC2 use the unmodified shipped service. Match `/opt/correlia/bin/main` descriptor inodes to TCP and TCP6 LISTEN rows (`P/native_image.py:344-357`), not to Docker DNS or other processes. Require exactly the two expected sockets per run. Request readiness and web assets from a bridge sibling and the host on PC2. Inspect both requested and effective port bindings across the running project, ignoring exposed ports with no host binding. Check `127.0.0.2` refuses both ports from the host. A mutated loopback-only process must fail PC2 even if its health check succeeds.
- Run the launched package, shipped inputs and synthetic fixtures only. No tests read prose. Bind fixed ports serially, never touch another stack and clean up only resources created by the run, including failed starts. Use observable barriers and generous hang guards, not sleep-based outcomes. Keep the two existing hosted Engine jobs and native jobs independent. No privileged containers or visible browsers.
