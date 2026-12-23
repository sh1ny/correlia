# Review

## Metadata

- **Round:** 2
- **Prior round:** APPROVE_WITH_CHANGES — three required changes covering lease expiry, shutdown deadlines and forced-failure evidence.
- **Reviewer:** Cross-model CLI (OpenAI Codex, GPT-6.3 Astra)
- **Reviewed:** Revised `design.md` and `experiments.md`, proposal S2, both requested testing skills, ADRs 0014, 0017 and 0044, the workspace-tooling deadline requirement, and the affected test, fixture, lease, admission, feed and child-server source ranges. Read-only review limited to round 1 corrections. Git selectors were unavailable, so tracked-file status could not be independently verified.

## Findings

**What would an experienced operator set up here?** Keep parallel CI and the existing isolated test databases. Use the runner's timeout settings, existing child-server deadlines, the storage fixture's SQL clock, the feed's `heldBack` flag and PostgreSQL's `pg_blocking_pids`. Give installed Correlia its own PostgreSQL server. The revised design uses these existing facilities without changing production feed behaviour.

**What can we delete?** Nothing further from the reviewed corrections. The unnecessary file-wide timeout for test 1 is gone. The forced pauses, temporary positive assertion and lock-witness instrumentation remain experiments, not permanent machinery. No reviewed correction exceeds the brief.

### Critical (blocking)

**C1 — Test 6 still depends on machine speed (2a): FIXED.**

The revised design contains the required five-minute test guard, D5's deterministic SQL clock and the separate 35-second pre-pull experiment.

The correction matches the code. `ingress_pressure_test.dart:60-111` obtains `receipt` before acquiring the lease. `storage_budget.dart:37-63` replaces `correlia_now()` with the supplied instant and restores it during teardown. The lease acquisition and validity checks use that function (`lease.dart:40,84-94`), and admission checks the lease before capacity contention (`admission.dart:205-207`).

Both lock edges and all six outcome assertions remain. The recorded experiment distinguishes the runner timeout from lease expiry and reports a pass with the fixed clock.

**C2 — Test 5 retains a 30-second shutdown failure (2a): FIXED.**

The design now gives `withOutputProcess` an optional shutdown limit and `startOutputChild` an optional readiness limit, preserving other callers' defaults.

These are the correct control points. `output_process.dart:145-170` delegates shutdown to `tearDownChildren` and startup to `ChildServer.startOnSharedCluster`. The underlying helpers accept the proposed limits (`child_server.dart:97-113,503-526,630-644`).

Five minutes for readiness plus two minutes for shutdown fits the eight-minute test guard. The separate 35-second shutdown experiment crosses the existing deadline and exercises the intended correction.

**C3 — The forced-failure plan cannot establish every claimed fix (2a): FIXED.**

Both missing demonstrations are now specified correctly.

- Test 5's separate 50-second hold begins before the first webhook, covering `firstWake` at `live_feed_e2e_test.dart:93`. The later hold remains separate, preserving the disconnected-client recovery scenario.
- `basic_token_echoed_in_the_stream` sends a critical check and awaits delivery before scanning (`icinga2_stream_secrets_e2e_test.dart:436-497`; `icinga2_stream_pipeline.dart:103-138`). The same temporary non-empty-page assertion must fail before the fix and pass afterwards. It is not committed, so the legitimate no-alert scenario remains valid.

These are adequate planned demonstrations. The review does not mistake the newly specified experiments for completed runs.

### Moderate

**M1 — Lock order (non-blocking): FIXED.** The revised description correctly identifies the second API waiting for the first, followed by the pull waiting for the second (`ingress_pressure_test.dart:198-226`). The negative experiment targets the second witness correctly.

**M2 — CI cost qualification (non-blocking): FIXED.** The design distinguishes the estimated normal-path cost from the reported polling rate, explicitly states that CI was not measured, and gives approximately 660 calls per reader for a three-second hold.

**M3 — ADR and helper citations (non-blocking): FIXED.** ADR 0014 explicitly supersedes 0013. The added `output_process.dart:83-170` references establish the delegation path. The shared-cluster constructor's 60-second default is confirmed at `child_server.dart:104`.

### Suggestions

- **Fresh lock-witness hit log (non-blocking): FIXED.** `experiments.md` requires deleting the previous log before each run and rejects a missing or empty log as evidence.
- **Evaluation bundle wording (non-blocking): OPEN — assigned to tasks.** The proposed wording is correct: ADR 0044 confirms that the shipped Compose bundle supplies PostgreSQL. The author has assigned the clarification to the tasks, but no `tasks.md` was present to verify it. This does not block design approval.
- **Test 1 timeout scope (non-blocking): FIXED.** The five-minute guard now applies only to `delayed_notifications_in_any_order`, leaving unrelated ingestion tests unchanged.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **Applied and verified against source:** Give test 6 a five-minute guard and deterministic SQL clock, force the pre-pull pause, and preserve both lock edges and every outcome assertion.
2. **Applied and verified against source:** Give test 5 configurable readiness and shutdown limits, preserve unrelated defaults, account for shutdown in the outer guard, and specify a forced slow exit.
3. **Applied and verified against source:** Exercise test 5's initial wake-up separately and require identical temporary positive assertions in the old and new alert-producing stream-secret experiments.

CHANGES_APPLIED: yes

## Rebuttals

None. All three required design corrections are accepted.