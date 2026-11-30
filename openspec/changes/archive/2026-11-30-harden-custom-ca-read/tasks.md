# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Sender transport and diagnostics | Rejected delivery leaves no secret in Icinga 2 logs | `correlia_server/test/unit/ingest/icinga2_versions_test.dart` | `rejected_delivery_leaves_no_secret_in_icinga_2_logs` | green |
| Sender transport and diagnostics | Hostile inherited environment | `correlia_server/test/unit/ingest/icinga2_versions_test.dart` | `hostile_inherited_environment` | green |
| Sender transport and diagnostics | Configured CA is the only trust | `correlia_icinga2_notify/test/sender_test.dart` | `configured_ca_is_the_only_trust` | green |
| Configured CA validation and deadline | Symbolic link to a configured CA | `correlia_icinga2_notify/test/sender_test.dart` | `symbolic_link_to_a_configured_ca` | green |
| Sender transport and diagnostics | URL without a scheme or with a loopback name | `correlia_icinga2_notify/test/sender_test.dart` | `url_without_a_scheme_or_with_a_loopback_name` | green |
| Sender transport and diagnostics | Plain HTTP to a remote host | `correlia_icinga2_notify/test/sender_test.dart` | `plain_http_to_a_remote_host` | green |
| Sender transport and diagnostics | Non-regular credential file | `correlia_icinga2_notify/test/sender_test.dart` | `non_regular_credential_file` | green |
| Sender transport and diagnostics | Credential file larger than its check | `correlia_icinga2_notify/test/sender_test.dart` | `credential_file_larger_than_its_check` | green |
| Sender transport and diagnostics | Blocking file after the check | `correlia_icinga2_notify/test/sender_test.dart` | `blocking_file_after_the_check`, `late_configured_ca_success_reports_deadline`, `late_configured_ca_error_reports_deadline`, `pending_configured_ca_read_does_not_keep_cli_alive` | green |
| Configured CA validation and deadline | Configured CA parsing reaches the deadline | `correlia_icinga2_notify/test/sender_test.dart` | `late_configured_ca_parse_failure_reports_deadline`, `late_configured_ca_parse_success_does_not_connect` | green |
| Configured CA validation and deadline | Non-regular configured CA | `correlia_icinga2_notify/test/sender_test.dart` | `non_regular_configured_ca` | green |
| Configured CA validation and deadline | Configured CA cannot be opened | `correlia_icinga2_notify/test/sender_test.dart` | `configured_ca_that_cannot_be_opened_is_unreadable` | green |
| Configured CA validation and deadline | Oversized configured CA | `correlia_icinga2_notify/test/sender_test.dart`, `correlia_icinga2_notify/test/custom_ca_file_test.dart` | `oversized_configured_ca`, `metadata_rejection_does_not_read_ca_bytes` | green |
| Configured CA validation and deadline | Configured CA read reaches the size limit | `correlia_icinga2_notify/test/custom_ca_file_test.dart` | `short_reads_stop_at_the_configured_ca_byte_limit` | green |
| Sender transport and diagnostics | Credential file readable by others | `correlia_icinga2_notify/test/sender_test.dart` | `credential_file_readable_by_others` | green |
| Configured CA validation and deadline | Configured CA writable by others | `correlia_icinga2_notify/test/sender_test.dart` | `configured_ca_writable_by_others` | green |
| Sender transport and diagnostics | Peer never answers | `correlia_icinga2_notify/test/sender_test.dart` | `peer_never_answers` | green |
| Sender transport and diagnostics | Only 202 counts as delivered | `correlia_icinga2_notify/test/sender_test.dart` | `only_202_counts_as_delivered` | green |
| Sender transport and diagnostics | Redirect is not followed | `correlia_icinga2_notify/test/sender_test.dart` | `redirect_is_not_followed` | green |
| Sender transport and diagnostics | Concurrent signed notifications beyond the cap | `correlia_server/test/unit/ingest/icinga2_versions_test.dart` | `concurrent_signed_notifications_beyond_the_cap` | green |

## 1. Read configured CA files consistently

- [x] 1.1 Verify A1 against the Linux x64 and arm64 UAPI and libc declarations. Check syscall numbers, buffer sizes, field offsets, flags, and FFI argument and return types before writing the native binding.
- [x] 1.2 Write the defensive tests before implementing the change. Confirm a missing configured CA is not yet reported as `unreadable --ca-file`. Use real files for the compatibility checks and a controlled clock and recording reader for ordering, bounds and cleanup. Record failures of changed behavior separately from preserved behavior that already passes.
- [x] 1.3 Implement D1 through D4 and carry C1 through C4 to their specified destinations. Verify the sender and reader test files, including descriptor identity, error precedence, process exit while the worker is pending, and no connection for rejected inputs. Flip the verified test map rows to green.
- [x] 1.4 Re-run the three named capture checks for unchanged sender transport behavior. Build the standalone sender with offline resolution for Linux x64 and arm64. Run both binaries against real CA files to verify TLS delivery, mode rejection and size rejection. Use local emulation for arm64 if needed. Do not publish a bundle.

## 2. Refresh the qualified Linux x64 sender captures

- [x] 2.1 Build with `mise run build:icinga2-notify`. Leave `CAPTURE_ONLY` unset and run the webhook capture tool on Icinga 2 2.13.14, 2.14.10, 2.15.7 and 2.16.6. Verify the generated captures with `icinga2_versions_test.dart` and check that every manifest records the built binary's SHA-256. Linux verification runs the unchanged binary reproducibility test before archive.
