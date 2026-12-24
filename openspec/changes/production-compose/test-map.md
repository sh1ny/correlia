# Production Compose test inventory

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
| 11 | PK12 | E/lifecycle | `migration_refusal_leaves_the_active_snapshot_and_relays_unchanged` → `migration_failure_prevents_readiness`: on the fresh test database precreate `correlia_schema_versions` with a constraint rejecting positive step IDs. Require a real schema-step failure, no ready app and unchanged sentinel. Remove the SQL-only 999 case. | change |
| 12 | PK19 | E/lifecycle | `no_automatic_start_after_crash_or_daemon_restart`: disposable CI runner only | change |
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

`G` below is `tool/evaluation/helper/credentials_test.go`. Only the maintenance case survives in `E/upgrade`. Use the same test file for its current production check rather than duplicating or rebuilding a historical release.

| ID | Scenario | File | Test and evidence | Plan |
|---|---|---|---|---|
| 46 | PC4, PK28 | E/lifecycle | `fixed_project_selects_the_same_volumes_outside_the_checkout`: render unmodified shipped files, assert exact production project and durable volume names | change |
| 47 | PC4 | E/lifecycle | `unexpected_project_override_cannot_create_new_credentials_or_start`: use a throwaway override, never a real project | keep |
| 48 | PC4 | E/lifecycle | `fresh_production_ignores_other_projects`: two unique test identities. Put sentinels in the unrelated stopped project's two volumes and folder. Require an unclaimed, empty production start, unchanged unrelated contents and no attachment to them. Do not run any evaluation binary. | new |
| 49 | PC4 | E/credentials | `development_file_is_not_a_production_install`: synthetic development section, setup and preflight reject it without mutation. Check `correlia-eval` override with configuration and setup refusal only, never `up`. | new |
| 50 | PK8 | E/credentials | `setup_and_restart_keep_private_files_and_working_key`: URL, original modes and unchanged bytes | keep |
| 51 | PK9 | E/credentials | `setup_by_a_different_uid_never_writes_private_files` | keep |
| 52 | PK9 | E/credentials | `missing_invalid_sample_or_mismatched_files_stop_before_init` | keep |
| 53 | B3 | E/credentials | `partial keys never trigger replacement`: also remove both peppers from a production file, no automatic repair | change |
| 54 | B1 | E/credentials | `fresh private keys support real email sign-in`: repeat setup and sign in with private catcher | keep |
| 55 | PC8 | E/credentials | `retired_secrets_have_no_effect` → `machine_token_cannot_maintain_queues`: fresh install, no generated or staged queue file, unauthorized machine bearer. Drop the historical override fixture. | change |
| 56 | PK21 | E/credentials | `interrupted_setup_does_not_replace_credentials` | keep |
| 57 | B2, PK10 | E/credentials | `runtime_canaries_stay_out_of_container_metadata_and_logs`: check app file UID/modes, read-only mount, unchanged source owners, no stale files and no disclosures after good or failed start | change |
| 58 | PK29 | E/credentials | `existing_project_volume_blocks_new_credentials (postgres-data)` | keep |
| 59 | PK29 | E/credentials | `existing_project_volume_blocks_new_credentials (nats-data)` | keep |
| 60 | PK22 | E/receive | `guarded_rule_and_source_edit_applies_on_restart` | keep |
| 61 | PK23 | E/lifecycle | `stale_config_guard_keeps_active_revision` | keep |
| 62 | PK32, PC8 | E/upgrade | `signed_in_maintenance_uses_the_shipped_recipe`: correct operator, viewer, wrong code, replay identity and session cleanup | keep |
| 63 | PC5 | E/credentials | `base_and_demo_pass_only_selected_settings`: inspect rendered and running environments with all five ambient names empty and again with nonempty decoys. Check catcher delivery. | new |
| 64 | PC7 | E/credentials | `smtp_requires_nonblank_inputs`: absent and empty substitutions fail Compose for each field. Whitespace-only input fails preflight without echoing its value. | new |
| 65 | PC7 | E/credentials | `unusable_smtp_file_never_reuses_a_copy`: after successful staging, remove the source, make it unsafe or malformed, then recreate. Require no usable stale copy, no fallback, live app and a setting-only diagnostic. | new |
| 66 | PK8, PK9 | G | `TestPrivateFilesRejectUnsafeInputsAndKeepInstalledBytes` | keep |
| 67 | PK9 | G | `TestPreflightRefusesMalformedAdditionalSecret` | keep |
| 68 | PC8 | G | `TestRetiredQueueSecretsAreNeitherMadeNorStaged` → assert production setup creates only the current inputs, without constructing legacy files | change |
| 69 | PK21, PK29 | G | `TestExistingVolumeOrInterruptedInstallNeverCreatesNewCredentials` | keep |
| 70 | B1 | G | `TestFreshSetupGeneratesDistinctSignInKeysOnce`: strict production section | change |
| 71 | B3 | G | `TestIncompleteSignInKeysAreNeverRepaired`: production file, missing pair, equal and malformed fields | change |

71 automated cases: 8 new, 26 changed, 37 retained. One separate forms walkthrough (`E/console_sign_in.mjs`) runs on Chromium, Firefox and WebKit. It covers sign-in before protected reads, first admin, invite, role change, reload, reconnect, removal and sign-out. Do not count three engines as three new tests.

Retire 12 tests: three Go relay tests (half-close, stale sockets and second bind failure), two Go tests for appending peppers to old files, and seven Dart tests for the pre-0026 restore, legacy migration failure, populated auth upgrade, old plugin replay, expiry, queued/delivering refusal and incorrect pin. Cases 18 and 19 keep the collision proof. No replay or expiry check disappears from the server's own suites.

## Proof details

- **15–19:** On disposable hosted runners only, keep the veth namespace in `network_probe.py`, not a second peer. Use host IPv4 and IPv6 control listeners and a route to the test bridge via that host. Inspect live service IPs and actual bindings, including both demo services. Try 18080, 18081, 18082, 5432, 4222, 8222, 1025, 8025 and 19093 on the host's test addresses and assigned service addresses. Require a working control on each family. Verify intended service sockets from inside first. Require refusal or observed Docker drop for the routed probes. Correlate a filtered SYN with the matching Docker drop rule and counter on the isolated runner. Never count a test timeout, DNS error or missing route as a pass. A successful TCP handshake is a failure even on HTTP 401. Confirm direct egress to a control on the test peer and that a separate bridge client cannot access the private inbox. Never edit host firewall rules.
- **20:** Use the shipped SMTP overlay and a separate test-only [Mailpit](https://mailpit.axllent.org/docs/configuration/smtp/) on the bridge under `smtp-test`, with mandatory STARTTLS and a login file. Use the existing pinned image, an ephemeral test CA and SAN for that name. Mount the CA in the test server's system trust bundle only. No app TLS override, published port, hosts entry, dependency or demo overlay. Start with the destination absent and prove internal delivery. Start the fixture, request a first-admin code and claim the account with the received code. Check the requested sender and recipient, no local catcher and no password canary in rendered settings, logs, arguments or inspection. This is the one outgoing TLS case. Case 15 checks a path off the bridge. Leave protocol failures to #150.
- **24–26:** Use separate throwaway projects and the same compiled bits on each CPU. For LP1 remove `ports` and the listen override with a test-only Compose reset, clear the inherited variable and check the final environment. Probe within the app namespace. For PC2 use the unmodified shipped service. Match `/opt/correlia/bin/main` descriptor inodes to TCP and TCP6 LISTEN rows (`P/native_image.py:344-357`), not to Docker DNS or other processes. Require exactly the two expected sockets per run. Request readiness and web assets from a bridge sibling and the host on PC2. Inspect both requested and effective port bindings across the running project, ignoring exposed ports with no host binding. Check `127.0.0.2` refuses both ports from the host. A mutated loopback-only process must fail PC2 even if its health check succeeds.
- Run the launched package, shipped inputs and synthetic fixtures only. No tests read prose. Bind fixed ports serially, never touch another stack and clean up only resources created by the run, including failed starts. Use observable barriers and generous hang guards, not sleep-based outcomes. Keep the two existing hosted Engine jobs and native jobs independent. No privileged containers or visible browsers.
