# Production Compose test inventory

Planning only. IDs count distinct test cases, not subcases, retries, CPUs or runner pairs. `new` and `change` need a failing observation before implementation. `keep` preserves an existing assertion, even when the harness changes. These are plans, not reported results. `E` = `tool/evaluation/test`, `P` = `tool/packaging/test`, `S` = `correlia_server/test/unit`, `D` = `correlia_server/tool/demo/test`. Dart stems end in `_test.dart`. Python tests below have the `test_` prefix.

| ID | Scenario | File | Test and evidence | Plan |
|---|---|---|---|---|
| 01 | PK2 | E/bundle | `missing_local_image_cannot_pull_or_build`: target `stream-init` without dependencies instead of the deleted preflight. Missing tag named, registry control untouched | keep |
| 02 | PK1 | E/bundle | `canaries_absent_from_context_image_history_args_and_logs`: check assembled standalone files, reuse image checks 03–04 instead of a second build | change |
| 03 | LI2 | P/image_inputs.py | `built_elf_machines_match_targets`: both target CPUs | keep |
| 04 | LI3 | P/image_inputs.py | `canaries_absent_from_context_and_layers`: tracked build, archive and decompressed layers | keep |
| 05 | LI4 | P/image_inputs.py | `config_selects_the_installed_version_without_a_checksum`: shipped sample, format 3, version, no digest | change |
| 06 | PC1 | E/bundle | `setup_requires_supported_daemon`: reject 28.3.2 before writing or starting services and accept 28.3.3 with the same CLI | new |
| 07 | PK1 | E/lifecycle | `clean_folder_starts_loaded_image_and_reads_initialized_schema`: built console and signed-in read | change |
| 08 | PK11 | E/lifecycle | `dependency_and_schema_barriers_precede_readiness`: hold each stage, release, then read | change |
| 09 | PK9, PK12 | E/lifecycle | `database_auth_failure_leaves_data_intact_and_relays_closed` → change the app password after initialization. PostgreSQL passes TCP health, authentication fails, no ready app or fallback, original snapshot after repair | change |
| 10 | PK12, PC9 | E/lifecycle | `incompatible_stream_leaves_data_intact_and_relays_closed` becomes `incompatible_stream_prevents_start_without_mutation`. Check the live stream settings and reject each mismatch independently, as below | change |
| 11 | PK12 | E/lifecycle | `migration_refusal_leaves_the_active_snapshot_and_relays_unchanged` → `migration_failure_prevents_readiness`: on the fresh test database precreate `correlia_schema_versions` with a constraint rejecting positive step IDs. Require a real schema-step failure, no ready app and unchanged sentinel. Remove the SQL-only 999 case. | change |
| 12 | PK19 | E/lifecycle | `no_automatic_start_after_crash_or_daemon_restart`: unchanged on disposable GitHub-hosted runners. Correlia stays stopped with zero restarts after kill and daemon restart, then answers after manual startup | keep |
| 13 | PK24 | E/lifecycle | `under_pressure_console_reads_and_webhook_reports_retry`: startup succeeds, authenticated incident and member, pressure response with retry advice | keep |
| 14 | PK25 | E/lifecycle | `stop_with_held_delivery_waits_preserves_work`: release held acknowledgement, observe stop order and recoverable work | change |
| 15 | PK4 | E/network | `separate_peer_cannot_dial_any_listener`: one routed peer, positive controls and negative connections below | change |
| 16 | PC3 | E/network | `private_dependencies_leave_host_decoys_untouched`: signed-in read and matching retained output, decoys still answer | change |
| 17 | PK5 | E/network | `forwarding_never_bypasses_console_guard` → test production session and role, not bearer rejection by Host. Refuse anonymous read and subscription with spoofed headers and code POST with wrong origin. | change |
| 18 | PK20 | E/network | `either_port_collision_fails_without_partial_listener (18080)`: Docker names port, owner still answers, no web listener | change |
| 19 | PK20 | E/network | `either_port_collision_fails_without_partial_listener (18082)`: same proof with ports reversed | change |
| 20 | PK18, PC6 | E/network | `smtp_by_dns_and_tls`: one verified outbound submission, including local start without destination | new |
| 21 | PK3, PK5 | E/receive | `chrome_reads_and_opens_local_stream`: `browser.mjs`, actual origin, protected snapshot, WebSocket, reload and sign-out | keep |
| 22 | PK6, PK13, PK28 | E/receive | `real_alertmanager_delivers_incident_and_nats_output_and_restart`: real sender, in-container acknowledgement, signed-in member and matching retained records. Check the same incident ID, member, account, original source credential, key, configuration, file bytes and messages after stop/up and after down, recopy shipped files, setup and up. Reauthenticate, then prove a new hook with the original bearer succeeds. | change |
| 23 | PK7 | E/receive | `bad_or_absent_bearer_is_not_admitted`: no ingress or output | keep |
| 24 | LP1 | P/native_image.py | `compiled_production_listeners`: unset variable, two loopback listeners, off-address refusal and live local checks | change |
| 25 | LP2, PC2 | P/native_image.py | `compiled_compose_listeners`: live wildcard sockets and successful bridge and host requests | new |
| 26 | PK4, PC2 | P/native_image.py | `stack_is_private` → actual Docker bindings for every service, no privileged container, no publication on the local run | change |
| 27 | LI1 | P/native_image.py | `image_runs_natively_with_its_system_packages`: retain CPU, CA and libssl checks, remove `psql --version`. Case 07 runs the actual `curl` health check | change |
| 28 | LI6 | P/native_image.py | `server_runs_with_every_restriction`: user, mount write failures, capabilities, no-new-privileges and tmpfs flags | keep |
| 29 | LI1, PK1 | P/native_image.py | `native_runtime_serves_built_console`: compare served assets to stage, assert runtime API URL and applied schema | change |
| 30 | LI4 | P/native_image.py | `published_pins_match_staged_lock`: both checksums stored, verify as image user, tree unchanged | keep |
| 31 | LI5 | P/native_image.py | `verify_rejects_changed_installed_file`: tamper only a disposable copy | keep |
| 32 | LI6 | P/native_image.py | `restricted_plugin_delivers_event_and_incident`: actual plugin process and correlated records | keep |
| 33 | LI9, LP1 | P/native_image.py | `mailed_code_and_delivery_on_native_cpu`: demo inbox, wrong and correct code, Argon2id, signed-in identity and delivery. Exercise the local launch as well as Compose. | change |
| 34 | LI8, PK9, B3 | P/native_image.py | `foreign_key_blocks_start_without_disclosure`: wrong owner on bound key, no ready app or replacement key, safe error | keep |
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

The IDs after 46 reflect the round-one cuts. Keep the existing maintenance case in `E/upgrade` without rebuilding an old release.

| ID | Scenario | File | Test and evidence | Plan |
|---|---|---|---|---|
| 46 | PC4, PK28 | E/lifecycle | `fixed_project_selects_the_same_volumes_outside_the_checkout`: render shipped defaults without overrides, assert exact production project and durable volume names | change |
| 47 | PK8, PK21 | E/credentials | `shell_setup_preserves_private_inputs`: match the generated database and bearer pairs, check the storage key format, simulate interruption before `ingest.yaml`, require no ready service and no replacement on repeat | new |
| 48 | PK8 | E/credentials | `setup_and_restart_keep_private_files_and_working_key`: URL, separate file owners, modes and unchanged bytes under the new layout | change |
| 49 | B1, B2 | E/credentials | `fresh private keys support real email sign-in`: distinct production peppers, repeat setup and sign in with private catcher | keep |
| 50 | PC8 | E/credentials | `retired_secrets_have_no_effect` becomes `machine_token_cannot_maintain_queues`: fresh install, no generated or mounted queue file, unauthorized machine bearer. Drop the historical override fixture | change |
| 51 | B2, PK10 | E/credentials | `runtime_canaries_stay_out_of_container_metadata_and_logs`: UID and modes, failed writes to mounted inputs, no disclosure after successful startup or failed app login | change |
| 52 | PK29 | E/credentials | `existing_project_volume_blocks_new_credentials (postgres-data)` | keep |
| 53 | PK29 | E/credentials | `existing_project_volume_blocks_new_credentials (nats-data)` | keep |
| 54 | PK22 | E/receive | `guarded_rule_and_source_edit_applies_on_restart`: edit the bound import as its owner and recreate after replacing config | keep |
| 55 | PK23 | E/lifecycle | `stale_config_guard_keeps_active_revision` | keep |
| 56 | PK32, PC8 | E/upgrade | `signed_in_maintenance_uses_the_shipped_recipe`: correct operator, viewer, wrong code, replay identity and session cleanup | keep |
| 57 | PC5 | E/credentials | `base_and_demo_pass_only_selected_settings`: render and run with empty and nonempty ambient decoys. Check catcher delivery and absence of any SMTP password mount | new |
| 58 | PC7 | E/credentials | `smtp_requires_nonblank_inputs`: missing and empty substitutions fail Compose for each field. No file means no bind. Whitespace-only host or invalid mounted file disables only mail with a setting-only diagnostic | new |

58 automated cases: 6 new, 23 changed, 29 retained. One separate forms walkthrough (`E/console_sign_in.mjs`) runs on Chromium, Firefox and WebKit. It covers sign-in before protected reads, first admin, invite, role change, reload, reconnect, removal and sign-out. Do not count three engines as three new tests.

Retire 23 existing tests: three Go relay tests, all eight Go credential tests, seven historical upgrade tests, one project override test and four Dart credential tests for installer UID, pre-init validation, pepper repair and interruption. Case 47 covers the shell's nonreplacement contract. Cases 18 and 19 keep the collision proof. No replay or expiry check disappears from the server suites.

## Proof details

- **10:** Inspect the new stream through `jetstream_probe.py --inspect`. Require `max_bytes = 943718400` and `discard = old`. Keep the wrong-subject check. In independent subcases change just the byte limit or just the discard policy to `new` on the test broker. Require a failed `stream-init`, no serving app, unchanged configuration and message digests, and the same active database snapshot. Use a retained test message. Prove the stock policy by the broker's effective settings, not by writing 900 MiB.

- **15–19:** On disposable hosted runners keep the veth namespace in `network_probe.py`. Use host IPv4 and IPv6 positive controls and a route to the test bridge through the host. Check the actual route, service addresses, internal listeners and effective bindings, including the demo. Try 18080, 18081, 18082, 5432, 4222, 8222, 1025, 8025 and 19093 on host test addresses and assigned service addresses. Require a working control on each family before and after the probes. Accept TCP refusal or a bounded connect timeout on a verified route, never DNS errors, missing routes or the harness timing out. A TCP handshake fails isolation even on HTTP 401. Confirm direct egress to the peer and that a separate bridge client cannot access the private inbox. No firewall counters or rule changes.
- **20:** Use the shipped SMTP overlay and a separate test-only [Mailpit](https://mailpit.axllent.org/docs/configuration/smtp/) on the bridge under `smtp-test`, with mandatory STARTTLS and a login file. Use the existing pinned image, an ephemeral test CA and SAN for that name. Mount the CA in the test server's system trust bundle only. No app TLS override, published port, hosts entry, dependency or demo overlay. Start with the destination absent and prove internal delivery. Start the fixture, request a first-admin code and claim the account with the received code. Check the requested sender and recipient, no local catcher and no password canary in rendered settings, logs, arguments or inspection. This is the one outgoing TLS case. Case 15 checks a path off the bridge. Leave protocol failures to #150.
- **24–26:** Use separate throwaway projects and the same compiled bits on each CPU. For LP1 remove `ports` and the listen override with a test-only Compose reset, clear the inherited variable and check the final environment. Probe within the app namespace. For PC2 use the unmodified shipped service. Match `/opt/correlia/bin/main` descriptor inodes to TCP and TCP6 LISTEN rows (`P/native_image.py:344-357`), not to Docker DNS or other processes. Require exactly the two expected sockets per run. Request readiness and web assets from a bridge sibling and the host on PC2. Inspect both requested and effective port bindings across the running project, ignoring exposed ports with no host binding. Check `127.0.0.2` refuses both ports from the host. A mutated loopback-only process must fail PC2 even if its health check succeeds.
- **All package callers:** Use a unique `COMPOSE_PROJECT_NAME` per test in setup and Compose, not template rewrites. Read and edit private test files as UID 10001 in a disposable container with only the test directory mounted. Restore test directory ownership before recursive cleanup, including failed Dart, Python and browser runs. Never pass secrets as arguments. Test log predicates as booleans, for example `expect(log.contains('snapshot'), isTrue)`, not matchers on entire logs (`E/lifecycle_test.dart:297,325`). Failures must not print server logs, token matches, secret file contents or inboxes.
- Run the launched package, shipped inputs and synthetic fixtures only. No tests read prose. Bind fixed ports serially, never touch another stack and clean up only resources created by the run, including failed starts. Use observable barriers and generous hang guards, not sleep-based outcomes. Keep the two existing hosted Engine jobs and native jobs independent. No privileged containers or visible browsers.
