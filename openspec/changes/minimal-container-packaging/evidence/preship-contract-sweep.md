# Pre-ship contract sweep

The [test map](../tasks.md#test-map) links all 38 scenarios to their tests or CI jobs. In [run 50048698934](https://github.com/sh1ny/correlia/actions/runs/50048698934), commit `8c8be5d188` passed the image build and the full runtime exercise on both supported pairs: Engine 29.6.0 with Compose 5.1.4, and Engine 29.10.2 with Compose 5.8.1. The native console policy and carried PostgreSQL and NATS tests also passed their focused local runs.

## Negative checks

The Engine 29.10.2 runner changed one contract at a time in throwaway inputs. It counted a mutation as rejected only when the test failed at the expected assertion. All 16 were rejected.

| Mutation | Assertion that caught it |
|---|---|
| Do not submit the synthetic alert to Alertmanager | `real_alertmanager_delivers_incident_and_nats_output_and_restart`: Alertmanager does not list the fixture alert. |
| Give the private service namespace a bridge route | `separate_peer_cannot_dial_any_listener`: the database no longer owns a `none` namespace. |
| Bind the host relay to all IPv4 interfaces | `separate_peer_cannot_dial_any_listener`: a separate peer opens a TCP connection that must be refused. |
| Accept private files with unsafe permissions | `missing_invalid_sample_or_mismatched_files_stop_before_init`: the unsafe input starts successfully instead of being refused. |
| Automatically restart Correlia | `no_automatic_start_after_crash_or_daemon_restart`: Docker reports `unless-stopped` instead of `no`. |
| Skip the check for pending input pinned to the old plugin | `unfinished_old_pin_or_incorrect_candidate_blocks_migration`: the drain command accepts the incompatible pin. |
| Change the shipped Compose project name | `fixed_project_selects_the_same_volumes_outside_the_checkout`: the project name differs from `correlia-eval`. |
| Trust PostgreSQL loopback TCP connections without a password | `database_auth_failure_leaves_data_intact_and_relays_closed`: startup accepts the wrong password. |
| Start migrations without the offline gate | `migration_refusal_leaves_the_active_snapshot_and_relays_unchanged`: startup accepts an unsupported schema version. |
| Let non-loopback peers through the native console policy | `non_loopback_peer_refuses`: the request no longer throws `ConsoleAccessDeniedException`. |
| Let Compose pull the Correlia image when absent | `missing_local_image_cannot_pull_or_build`: Compose attempts a registry request instead of reporting only the missing local image. |
| Remove Engine 29.10.2 from the Linux verification matrix | `evaluation checks run on both supported pairs after the same build`: the required Engine version is absent. |
| Copy a synthetic credential into the Docker context | `canaries_absent_from_context_image_history_args_and_logs`: the staged context contains the credential. |
| Copy a synthetic credential into the shipped install folder | `canaries_absent_from_context_image_history_args_and_logs`: the standalone bundle contains the credential. |
| Omit the tracked Serverpod migration JSON | `canaries_absent_from_context_image_history_args_and_logs`: the saved image lacks the required migration definitions. |
| Mark expired JetStream deliveries as delivered | `normal_dead_letter_expiry_unblocks_upgrade_without_acknowledgement`: the expected three discarded rows are absent. |

No mutated file or image was used for the successful runtime checks. The temporary push trigger and mutation harness were removed before review. The branch also ran the [normal Linux verification workflow](https://github.com/sh1ny/correlia/actions/runs/50052883153) with the temporary trigger removed.

## Cross-check

- ADR 0044, the change specs and the runbook agree on the two local IPv4 ports, unchanged console guard, private PostgreSQL and JetStream, disabled Insights, and no outbound network path. The probe checked the private namespace and both Docker and Linux peers.
- Setup, the shipped Compose files and the runbook use the same fixed install identity and credential names. The image and install bundle contain no credentials. Runtime checks covered unsafe files, bad password authentication, old volumes without their credentials, and container arguments and logs.
- The runbook's real Alertmanager sender posts only on the host. It documents same-host replay and does not promise remote source access, enrichment or NATS output. [The clean-folder exercise](clean-folder-evaluation.md) verified the rendered incident and retained delivery across restart.
- The upgrade gate runs before migrations and refuses pending or replayable work pinned to the old plugin. A real old installation drained after replay, or after ordinary expiry without acknowledgement. The tests restored the stopped PostgreSQL and JetStream archives and verified the retained and pending work; missing and corrupt archives did not replace either volume.

## First review follow-up

Three targeted tests passed on Engine 29.6.0 with Compose 5.1.4 after the first Claude review. The hold test waited for Docker to send SIGTERM to Correlia before releasing the delivery lock; after restart, JetStream held all three original message IDs. The pressure test read a stored incident and its member while the webhook returned `503` with `Retry-After`. The upgrade test reopened a real pre-0026 incident before migrating: afterwards the console returned its original member and reported that it had reopened, without supplying timestamps the old version did not record.

## Second review follow-up

Three targeted upgrade tests passed on Engine 29.6.0 with Compose 5.1.4. The gate refused a different plugin for both queued and delivering intents produced by the old stack. A gate that inspected only dead rows failed the queued assertion; the unmodified gate passed. Missing and corrupt copies of either backup left both volume witness files intact. The Go helper tests also verified that repeating `./setup queue-ops` preserves a valid pair, and that setup refuses incomplete or mismatched credentials. The real replay exercise passed with the updated helper.

## Third review follow-up

The image proof built from a disposable checkout with owner-only permissions on the PostgreSQL access file and public scripts. It verified that the shipped access file had mode `0644` and that the shipped scripts had mode `0755`. The setup test verified that an interrupted first install without data volumes reports a different recovery instruction from an install that has lost its credentials.
