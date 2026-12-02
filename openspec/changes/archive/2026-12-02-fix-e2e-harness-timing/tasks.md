# Tasks

Owner build approval: "Build it" (item 263, event `e7177`).

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| workspace-tooling → Child server tests budget their own deadlines | Slow but healthy child under full-suite load | `tool/test/server_test_timeouts_test.dart` | `every server child test declares its own timeout` (mechanical check; Linux CI covers the loaded runner) | green |
| workspace-tooling → Child server tests budget their own deadlines | Child never becomes ready | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `never_ready_fails_with_harness_error` | green |
| workspace-tooling → Child server tests budget their own deadlines | Readiness deadline while a real child is held in startup | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `never_ready_fails_with_harness_error` | green |
| workspace-tooling → Child server tests budget their own deadlines | New child server test without a timeout | `tool/test/server_test_timeouts_test.dart` | `a test without a timeout is reported with its line` | green |
| workspace-tooling → A child's exit and readiness describe the child the test owns | Caller waits on exit and readiness together | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `exit_and_readiness_race_sees_retried_attempt` | green |
| workspace-tooling → A child's exit and readiness describe the child the test owns | Another server answers on the stolen API port | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `stolen_api_port_answering_200_is_not_ready` | green |
| workspace-tooling → A child's exit and readiness describe the child the test owns | An unrelated descriptor closes during ownership inspection | `correlia_server/test/unit/support/child_server_test.dart` | `a vanished descriptor does not hide a live listener` | green |
| workspace-tooling → A child's exit and readiness describe the child the test owns | Teardown while a retry is pending | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `stop_during_pending_retry_starts_no_further_attempt` | green |

## 1. Listener ownership

- [x] 1.1 Extract the shared descriptor reader with the old all-or-nothing behavior, then add the real `/proc/self/fd` regression. Verify it fails at the vanished descriptor while the live socket remains open.
- [x] 1.2 Implement per-entry handling and receipt diagnostics (D1). Apply C1 in the `workspace-tooling` delta. Run the listener support tests, the ingress pressure scenario, and the ownership and retry caller scenarios in the test map; flip the descriptor row green.

## 2. Controlled startup deadline

- [x] 2.1 Write the gated real-child regression with registered teardown and a manual clock (D2). Verify it detects a harness that still uses runner time to decide expiry.
- [x] 2.2 Apply the same injected clock to all readiness deadline operations and document C3 at the clock parameter. Apply C2 in the `workspace-tooling` delta. Run the gated regression, the harness tests, and `server_test_timeouts_test.dart`; flip the gated row green. Check formatting and analysis on the changed Dart files.

## 3. CI follow-up

- [x] 3.1 Force a first-attempt API bind collision in `enrichment_demo_evidence_e2e_test.dart`. Verify the original client hits HTTP 503, then build it after readiness and verify the full demo replay succeeds.
- [x] 3.2 Use a PostgreSQL event trigger to cancel the older partition's DDL if either SQL deadline is armed. Verify the original fixture routes to `events_default` with `statement_timeout` in its retry row. Run both completion-order actors without per-statement deadlines and verify the partition maintenance tests pass, including the separate timeout cases.

## Workflow follow-up

- Run Claude pre-ship review, ship and watch the PR, and archive on its branch. Leave the PR unmerged.
