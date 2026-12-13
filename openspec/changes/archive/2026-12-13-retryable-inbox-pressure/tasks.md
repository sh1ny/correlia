# Tasks

## Review scope

The scope is the ingress refusal path, real sender behavior, and the docs and specs that describe both. External sender evidence and real concurrency are in scope.

## Test map

Paths starting with `test/` or `tool/demo/` are relative to `correlia_server/`.

| Requirement | Scenario | Test file or evidence | Test name | State |
|---|---|---|---|---|
| source-ingress: Per source request rate | Burst within budget | `test/unit/ingest/rate_limiter_test.dart` | `burst_within_budget` | green |
| source-ingress: Per source request rate | Budget exceeded | `test/db/ingress_credentials_test.dart` | `alertmanager_budget_exceeded_and_refilled` (bearer, HMAC) | green |
| source-ingress: Per source request rate | Non-Alertmanager budget exceeded | `test/db/generic_ingress_test.dart`, `test/db/ingress_credentials_test.dart` | `generic_admission_keeps_body_rate_and_transport_limits`, `icinga_budget_exceeded` | green |
| source-ingress: Per source request rate | Unauthenticated traffic spends no budget | `test/db/ingress_credentials_test.dart` | `unauthenticated_traffic_spends_no_budget` | green |
| source-ingress: Per source request rate | Stream source has no request budget | `test/db/ingress_credentials_test.dart` | `stream_source_holds_no_credentials` | green |
| source-ingress: Shared inbox and storage pressure | DUR-9 inbox limits and recovery | `test/e2e/ingress_pressure_e2e_test.dart`, `test/db/ingress_credentials_test.dart` | `dur_9_webhook_and_pull_pause_and_recover`, `age_and_storage_refusals_have_distinct_counters` | green |
| source-ingress: Shared inbox and storage pressure | Inbox and storage refusals stay distinguishable | `test/db/ingress_credentials_test.dart`, `test/e2e/dead_letter_recovery_e2e_test.dart` | `age_and_storage_refusals_have_distinct_counters`, `operator_status_tracks_pressure_and_recovery` | green |
| source-ingress: Shared inbox and storage pressure | An Alertmanager rate refusal is distinguishable | `test/db/ingress_credentials_test.dart` | `alertmanager_budget_exceeded_and_refilled` | green |
| source-ingress: Shared inbox and storage pressure | Concurrent admission at the last slot | `test/db/ingress_pressure_test.dart` | `two_apis_and_pull_contend_for_last_slot` | green |
| source-ingress: Shared inbox and storage pressure | Pending work ages while admission waits for capacity | `test/db/ingress_pressure_test.dart` | `pending_age_is_sampled_after_waiting_for_capacity` | green |
| source-ingress: Shared inbox and storage pressure | Sync admission contends with sync completion | `test/db/ingress_pressure_test.dart` | `sync_admission_orders_progress_before_count` | green |
| source-ingress: Shared inbox and storage pressure | Database pressure degrades readiness | `test/e2e/ingress_pressure_e2e_test.dart` | `oversize_database_pushes_back_and_degrades_readiness` | green |
| source-ingress: Shared inbox and storage pressure | Payload ceiling degrades readiness | `test/db/retained_storage_pressure_test.dart` | `logical_pressure_is_independent_of_sample_and_candidate_size` | green |
| source-ingress: Shared inbox and storage pressure | Refused work keeps a refreshed disk sample | `test/db/ingress_pressure_test.dart` | `refused_admission_persists_one_disk_measurement` | green |
| source-ingress: Shared inbox and storage pressure | Remaining storage fits only one reservation | `test/db/retained_storage_pressure_test.dart` | `webhook_and_pull_cannot_spend_the_same_storage_headroom` | green |
| source-ingress: Shared inbox and storage pressure | Recent sample has no room for projected writes | `test/db/retained_storage_pressure_test.dart` | `sample_retains_intervening_debits_and_unspent_allowances` | green |
| source-ingress: Shared inbox and storage pressure | Storage pressure from the next batch | `test/db/retained_storage_pressure_test.dart` | `webhook_and_pull_cannot_spend_the_same_storage_headroom` and `sample_retains_intervening_debits_and_unspent_allowances` | green |
| source-ingress: Alertmanager retry during transient ingress pressure | Pressure clears during an Alertmanager flush | `evidence/alertmanager-retry.md` | Docker: count, age, rate and four concurrent groups | green |
| source-ingress: Alertmanager retry during transient ingress pressure | Pressure outlasts an Alertmanager flush | `evidence/alertmanager-retry.md`, `test/db/ingress_credentials_test.dart` | Docker: sustained inbox refusal; DB: repeated rate refusal with no tokens, logging and no commit | green |
| workspace-tooling: Queue recovery evidence | Replays reach their intended destinations | `test/e2e/enrichment_demo_e2e_test.dart` | `mise check verifies all eight delivered observations and releases its run` | green |
| workspace-tooling: Queue recovery evidence | New work meets queue pressure | `test/e2e/enrichment_demo_e2e_test.dart` | `mise check verifies all eight delivered observations and releases its run` checks the demo's `--check` path | green |
| workspace-tooling: Queue recovery evidence | Replay is refused or does not match the listed failure | `test/unit/tool/enrichment_demo_evidence_test.dart` | `Refused and mismatched replays cannot pass` | green |
| workspace-tooling: Queue recovery evidence | Destination accepts before delivery recovery commits | `test/e2e/enrichment_demo_evidence_e2e_test.dart` | `Demo replay does not report recovery until the reserved delivery commits` | green |

## 1. Retryable refusals

- [x] 1.1 Verify A1, A2 and A3. Record the pinned Docker baseline and trace the versioned notifier, backoff and flush behavior.
- [x] 1.2 Write failing HTTP admission assertions for inbox pressure, Alertmanager bearer and HMAC rate refusals, and distinct diagnostics. Run them against the old code.
- [x] 1.3 Map inbox pressure and Alertmanager rate refusals to 503 (C1 and C2). Keep the existing gates, protected status and retry headers. Add reason labels and inbox and storage reason counts to the logs. Verify the HTTP, concurrency and operator status checks, including rate refusals that stay 429 on generic and Icinga routes.
- [x] 1.4 Update the demo, status documentation, source runbooks and acceptance plans. Record ADR 0041 (C4 through C6) and update the architecture index. Check the demo with its existing headless test.
- [x] 1.5 [evidence] Confirm in Docker that real Alertmanager retries after inbox count, age and rate refusals, including concurrent groups and sustained failure. Verify one firing row and incident per successful group, or no receipt on failure. Record both sides' logs and teardown → evidence/alertmanager-retry.md
