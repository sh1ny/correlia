# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The test, supervisor, sweep and PostgreSQL take part in the ordering (`correlia_server/test/db/icinga2_stream_stop_test.dart:492-519`, `correlia_server/lib/src/ingest/icinga2/stream/supervisor.dart:229-235`). |
| T2 State | No | The test observes an existing transaction and row. No schema or state machine changes. |
| T3 Concurrency | Yes | Stop closes the sweep connection while its pre-commit hook is pending (`correlia_server/lib/src/ingest/icinga2/stream/supervisor.dart:306-325`, `correlia_server/lib/src/state/tombstone_sweep.dart:153-156`). |
| T4 Boundaries | No | No contract or format changes. The test uses the existing embedded PostgreSQL and hook. |
| T5 Volume | No | The test holds one sweep and checks one cutoff row. |
| T6 Risk | No | The change uses a disposable test database and leaves unhooked sweeps unchanged. |

TIER: FULL

## Context

See `proposal.md` for the CI failure and scope. The old fixture starts a supervisor with one stream target (`correlia_server/test/db/icinga2_stream_stop_test.dart:155-173,492-504`). The supervisor starts the consumer without waiting for it, then reaches the sweep (`correlia_server/lib/src/ingest/icinga2/stream/supervisor.dart:223-231`). The test calls `stop()` at sweep pre-commit, and the stop path closes the consumer's HTTP client, including pending requests (`correlia_server/test/db/icinga2_stream_stop_test.dart:493-501`, `correlia_server/lib/src/ingest/icinga2/stream/supervisor.dart:309-316`, `correlia_server/lib/src/ingest/icinga2/stream/stream_holder.dart:157-164,389-396`, `correlia_server/lib/src/ingest/icinga2/stream/https_client.dart:207-215,275-285`). The fake server reads the entire POST body before detaching its event socket and reports errors other than its recognized socket disconnects (`correlia_server/test/support/icinga2_consumer_loopback.dart:57-84,120-125,152`). Stop can therefore interrupt the fake server's body read before its event stream exists.

The sweep uses a one-second budget before pre-commit and wraps the whole transaction in a matching timer. Its cutoff-lock hook already lets a fixture own timing after the initial SQL settings check (`correlia_server/lib/src/state/tombstone_sweep.dart:15-53,153-165`). The current test calls stop inside pre-commit so the sweep cannot hit its own deadline after the hook signals readiness but before stop is called. That still leaves the real deadline before hook entry (`correlia_server/test/db/icinga2_stream_stop_test.dart:489-501`). The supervisor only forwards the pre-commit hook in test mode (`correlia_server/lib/src/ingest/icinga2/stream/supervisor.dart:110-115,229-232`).

The standard branch gate found the Orca-created branch already checked out. The manual gate confirmed that its tree was clean, `HEAD`, `main` and freshly fetched `origin/main` all pointed to `7c4249148ca77beb3814e10f4e2037e54c8c7b83`, and no matching archive existed. Code and planning are in the same worktree. The pinned `sw` 0.39.1 was already installed and reported interface 3.

## Decisions

### D1: Run the sweep without stream targets

- **Choice:** Build a dedicated supervisor in this test with an empty target list and no HTTP fixture. Stop it after the live sweep reaches pre-commit.
- **Rejected:** Wait for the fake subscription and then arrange shutdown. The HTTP stream is unrelated to the row-lock assertion, and the initial sweep does not wait for the HTTP request.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** user.

### D2: Let the gated pre-commit fixture own sweep timing

- **Choice:** When `beforeCommit` is non-null and no cutoff-lock hook is supplied, start with fixture-owned timing. This skips the elapsed budget, per-statement sweep timeouts and the outer `work.timeout`. Open the fixture's maintenance connection with the existing `_blockedQueryTimeout` as a driver hang guard and disable its idle-in-transaction timeout so the test controls when the hook returns. If a cutoff-lock hook is supplied, retain its initial settings check and timing handoff. Keep all three sweep bounds when neither hook is supplied.
- **Rejected:** Remove the HTTP fixture but keep the sweep's real pre-commit deadline. A slow runner could then miss the pre-commit event. The owner also ruled out extending production timeouts or retrying the test.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Standalone maintenance, report neighboring patterns | Shared HTTP changes or sibling fixes | Low | No | User |
| D1 | Test setup | Real sweep, no HTTP target | Wait for the unused stream | Low | No | User |
| D2 | Sweep timing | Existing gated hook owns timing | Leave a real deadline in the fixture | Low | No | User |

## Assumptions

None.

## Carried constraints

- **C1:** The supervisor's test-mode gate must remain in place. A supplied pre-commit hook owns timing only for that fixture, never for a normal sweep. Kind: invariant. Destination: `doc comment: correlia_server/lib/src/state/tombstone_sweep.dart TombstoneSweep.beforeCommit`.
- **C2:** Do not extend production timeouts or retry this test to prove cancellation. Kind: rejected alternative. Destination: `doc comment: correlia_server/test/db/icinga2_stream_stop_test.dart stop_cancels_a_live_reclamation_pass`.
- **C3:** Verify lock release and rollback while the test still holds the hook. Kind: invariant. Destination: `doc comment: correlia_server/test/db/icinga2_stream_stop_test.dart stop_cancels_a_live_reclamation_pass`.

## Diagrams

```mermaid
sequenceDiagram
    participant Test
    participant Supervisor
    participant Sweep
    participant PostgreSQL
    Test->>Supervisor: Start without stream targets
    Supervisor->>Sweep: Run with pre-commit hook
    Sweep->>PostgreSQL: Advance cutoff and hold row lock
    Sweep-->>Test: Signal open transaction and await release
    Test->>PostgreSQL: Witness cutoff row locked (NOWAIT)
    Test->>Supervisor: Stop and await completion
    Supervisor->>PostgreSQL: Force-close maintenance connection
    Test->>PostgreSQL: Acquire cutoff row and verify rollback
    Test-->>Sweep: Release hook in finally
    Supervisor-->>Test: Revision pass ended
```

## State & Ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Cutoff row lock and uncommitted update | Maintenance transaction | Sweep through server-side rollback | Force-closing the maintenance connection ends the transaction | PostgreSQL |
| Hook entry, release and pass completion | Test and its registered callbacks, with one writer per event | One test | Release the hook in `finally` and join the pass | Completer futures |

## Failure & Visibility

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Sweep | Pass ends before pre-commit | Fail the readiness wait when the pass ends | No retry | Test runner |
| Stop | Leaves the maintenance connection open or allows the cutoff update to commit | Assert connection closure and verify the cutoff row before releasing the hook | No retry | Test runner |
| Test | Assertion throws with the hook held | Release the hook and join the pass in `finally`; keep teardown stop registered | No retry | Test runner |

## Resource Bounds

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Reclamation cancel test | One sweep, one observer, one cutoff row and zero HTTP connections | Hold one live sweep until the test releases its hook | Use the file's existing outer hang guard and fixture database timeouts. Do not use elapsed time as a correctness assertion. | The test does not scale with stream count or user data. |
| Unhooked sweep | Unchanged | Unchanged | Keep the existing one-second sweep budget and SQL bounds | Unchanged |

## Flow & State Gaps

- Register the dedicated supervisor's `afterRevisionPassForTest` callback and teardown before calling `start()`. Leave `startSupervisor` for tests with live consumers. Use `Future.any` to wait for hook entry or fail when the pass ends first. Release the hook and join that pass in `finally`.
- Require SQLSTATE `55P03` when the observer tries `FOR UPDATE NOWAIT` on the cutoff row while the hook is held. Call and await `stop()` without `_StopTimers`: there are no consumer futures to drain, and the check is lock release, not elapsed time. Assert the sweep transaction is no longer open. While the hook is still held, acquire the cutoff row and check that `cutoff::text` is `'-infinity'`. Setup resets it to that value, and an uncanceled sweep would advance it (`correlia_server/test/support/icinga2_pipeline.dart:36-45`, `correlia_server/schema/0018_pipeline_partitions.sql:1364-1369`). The unchanged cursor is not evidence of rollback.
- Keep `reclamation_stops_without_waiting_for_locks` as a check that an unhooked sweep installs the outer one-second timer and returns zero while the cutoff lock is held (`correlia_server/test/db/icinga2_stream_stop_test.dart:759-830`). This does not exercise the elapsed-budget branch. The new opt-out leaves that branch unchanged when neither hook is supplied.
- Run the changed test repeatedly without retries, including under CPU contention if the gaming check permits it. Report possible sibling races in the PR description without changing the sibling tests.

## Mechanism Ledger

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Empty target list and existing test hook | Yes | Removes unrelated HTTP work and prevents a sweep deadline from closing the transaction under test. | If a test needed to prove consumer shutdown, it would need its own HTTP readiness check. |
| Shared HTTP exception filtering | No | It would hide transport errors outside this test and would not remove the sweep deadline race. | A separate reproducible defect in the shared fixture would need a separate change. |

## Risks / Trade-offs

The no-target case does not cover consumer shutdown. `stop_while_reading` separately waits for a connected consumer and checks its disconnect (`correlia_server/test/db/icinga2_stream_stop_test.dart:347-355`).

## ADRs

- In force: ADR 0014. Run focused integration tests on Linux with the project's embedded PostgreSQL (`docs/adr/0014-linux-first-platform.md:25-37`).
- No new or superseding ADR.
