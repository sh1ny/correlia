# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The observer checks the direct host and watched child before signalling the host (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:251-274`). |
| T2 State | No | The observer samples Linux process state; it owns no process state machine or persistent state (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:280-282`). |
| T3 Concurrency | Yes | The observer waits for pidfd readiness in an isolate before taking the final snapshot (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:65-66`, `correlia_server/test/plugin/support/plugin_host_death_observer.dart:275-282`). |
| T4 Boundaries | Yes | The proof interprets Linux `/proc/<pid>/stat` and pidfd poll events (`correlia_server/test/plugin/support/plugin_process_listing.dart:34-52`, `correlia_server/test/plugin/support/plugin_host_death_observer.dart:45-59`). |
| T5 Volume | No | The proof reads one final snapshot and one marker for one watched child (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:280-286`). |
| T6 Risk | No | The change concerns test evidence, not the transport check or production behavior (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:302-311`). |

TIER: FULL

## Context

The host-death observer verifies the plugin identity when opening its pidfd (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:34-42`). It currently rejects any present snapshot except an exact-identity `Z`, even after `POLLIN` (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:280-297`). Criterion 4 reports this check alongside the independent shutdown proof (`correlia_server/test/plugin/support/plugin_gate_report.dart:157-191`). The lifecycle caller independently asserts `absent` or `Z` (`correlia_server/test/plugin/plugin_lifecycle_test.dart:22-31`). See [proposal.md](proposal.md) for the CI failure.

## Decisions

### D1: Exact exit evidence

- **Choice:** Require `POLLIN` on the captured pidfd and a single `/proc` result that is absent or has the exact identity in `Z` or `X`. Keep the actual state in the report and preserve all other proof checks. Update the lifecycle caller's state expectation to allow `absent`, `Z` or `X` (`correlia_server/test/plugin/plugin_lifecycle_test.dart:26`).
- **Rejected:** Retry `/proc` until it shows `Z` or disappears. The earlier `X` snapshot already proves the required terminal state with the exact pidfd receipt. Also reject using the pidfd alone, which would drop the snapshot identity and live-state checks.
- **Reversal cost:** Low.
- **Important:** yes, because this changes the evidence accepted by the specified scenario.
- **Chosen by:** user

### D2: Separate proof from cleanup

- **Choice:** Put the pidfd and snapshot decision in a pure helper in the observer file. Feed it fake snapshots in unit tests. Once the helper confirms exit, skip watched-child signalling and state checks in teardown; still close the pidfd and clean up all other resources. If confirmation failed or was never reached, keep the existing failure cleanup. Use its own exact pidfd poll result and one snapshot to accept `X` there as well, without changing how cleanup treats absent, reused or zombie entries. A cleanup error must include the earlier proof failure's message if there was one.
- **Rejected:** Fake the entire process and receipt pipeline, which would duplicate the real fixture, or repeat the `Z`-only test during teardown, which could reject the same `X` a second time.
- **Reversal cost:** Low.
- **Important:** no
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | M2 maintenance; keep deadline | Revise deadline here | Low | yes | user |
| D1 | Exit evidence | Exact pidfd and one terminal or absent snapshot | Retry or discard the snapshot | Low | yes | user |
| D2 | Testing and cleanup | Pure evidence check shared by proof and failure cleanup; skip signals once confirmed | Fake full pipeline or repeat the Z-only check | Low | no | agent |

## Assumptions

None.

## Carried constraints

- **C1:** `X` is accepted only with the exact identity and a pidfd exit signal, without resampling for acceptance. Kind: invariant. Destination: spec: specs/external-plugin-host/spec.md → Requirement: Child lifetime and shutdown.
- **C2:** A confirmed watched child needs no later signal or `/proc` cleanup check. Other cleanup stays independent of that result. If cleanup also fails, preserve the proof failure message. Kind: invariant. Destination: doc comment: correlia_server/test/plugin/support/plugin_host_death_observer.dart observePluginHostDeath.

## Diagrams (FULL)

### T1: Participants

```mermaid
flowchart LR
    Observer -->|launches| Host
    Host -->|parents and supplies stdin| Plugin[Watched plugin]
    Observer -->|launches and checks liveness| Decoy
    Plugin -->|writes stdin-EOF marker| Observer
```

### T3: Order of observations

```mermaid
sequenceDiagram
    participant O as Observer
    participant H as Direct host
    participant K as Linux
    H-->>O: Child ready receipt
    O->>H: SIGKILL after identity and parent checks
    H-->>O: Host exit
    K-->>O: Exact child pidfd poll result
    O->>K: Read one final proc snapshot
    O->>O: Check exit evidence, marker and decoy before teardown
```

### T4: Linux evidence

```mermaid
flowchart LR
    Poll[pidfd poll flags] --> Proof[Exact watched-child exit check]
    Proc[Proc snapshot or absent] --> Proof
    Expected[Expected PID and start tick] --> Proof
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Child identity, pidfd events and process snapshot | Linux | One attempt; the pidfd refers to the original process until closed | Reuse can change `/proc` identity, not which process the pidfd refers to | Kernel |
| Exact-exit confirmation | Observer | One attempt | Starts false and is assigned once from the observed evidence | Observer local |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Observer | No `POLLIN`, present live state, different identity, bad marker, failed decoy, or deadline exceeded | Report the captured facts; run teardown without losing the proof error | No assertion retry | Lifecycle test or criterion 4 in the gate report |
| Watched plugin | Exits and `/proc` changes while the observer runs | Use the one snapshot against the pidfd receipt; no signal after confirmed exit | Not needed | Gate report records `Z`, `X`, or `absent` |

## Resource Bounds (FULL)

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Exit proof per attempt | One pinned pidfd and one final snapshot | Reject evidence that does not confirm exit | Keep the existing five-second proof (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:13`, `correlia_server/test/plugin/support/plugin_host_death_observer.dart:271-297`) | Constant per attempt |

## Flow & State Gaps (FULL)

- A PID reused before the final read reports a different start tick. Reject that snapshot even if it is terminal. A missing entry is acceptable only after `POLLIN`.
- The shutdown observer's `reaped` check follows `child.exitCode` and checks whether the captured identity still occupies the PID; it proves reaping, not just termination (`correlia_server/test/plugin/support/plugin_shutdown_observer.dart:252-273`). Its live snapshots are not exit proofs (`correlia_server/test/plugin/support/plugin_shutdown_observer.dart:225-233`, `correlia_server/test/plugin/support/plugin_shutdown_observer.dart:257-263`).
- The interrupted-run e2e helper already treats `Z` and `X` as not running (`correlia_server/test/e2e/interrupted_run_e2e_test.dart:74-80`). The NATS marker observer uses `isZombie` only to decide whether to signal on cleanup; its exit wait uses the pidfd (`correlia_server/test/support/nats_marker_observer.dart:83-113`).
- The host-death observer's pre-signal liveness and decoy checks stay unchanged (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:68-73`, `correlia_server/test/plugin/support/plugin_host_death_observer.dart:259-270`, `correlia_server/test/plugin/support/plugin_host_death_observer.dart:287-294`). Failure cleanup applies D2 to the watched child and unreported children after their own pidfd waits (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:375-409`). Cleanup keeps treating absent and replaced entries as no longer owned, but proof still rejects a replaced entry.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Pure pidfd and snapshot check | Yes | A real run cannot select the transient `X` state. Fake snapshots cover the reported false rejection without process scheduling. | None for this change. |
| Polling for a preferred `/proc` state | No | It would make success depend on process reaping and observer scheduling. | None for an exact exit confirmed by pidfd. |

## Risks / Trade-offs

The existing elapsed-time assertion can still fail on a slow runner. The owner kept the deadline unchanged here. [Issue #97](https://github.com/sh1ny/correlia/issues/97) tracks replacing that assertion with event-based proof and a hang guard.

## ADRs

- **In force, constraining this change:** ADR 0014 keeps the proof Linux-only. ADRs 0020 and 0023 keep the watcher-based host-death criterion independent of the other gate criteria.
- **To record during apply:** None.
