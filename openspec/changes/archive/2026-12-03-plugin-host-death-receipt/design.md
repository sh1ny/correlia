# Host-death receipt design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The observer launches the Dart host and the host launches its watched Go child. `correlia_server/test/plugin/support/plugin_host_death_observer.dart:219-274` records both launches. |
| T2 State | No | The change adds no persistent state or cache. |
| T3 Concurrency | Yes | The observer waits for asynchronous receipts and native `poll` in another isolate. See `correlia_server/test/plugin/support/plugin_host_death_observer.dart:46-67,244-258,291-308`. |
| T4 Boundaries | Yes | Host JSON receipts, kernel pidfd and `/proc` evidence, and a Go-written marker cross process or kernel boundaries. See `correlia_server/test/plugin/support/plugin_host_death_observer.dart:249-287,295-307` and `correlia_server/test/plugin/fixtures/go/internal/fixture/runtime.go:105-121`. |
| T5 Volume | No | The death proof waits for two receipts, exit, and one marker. The change adds no per-event work. |
| T6 Risk | Yes | Accepting a wrong PID or an exit from another cause can hide an orphan; see `correlia_server/test/plugin/support/plugin_host_death_observer.dart:35-43,70-78,309-324`. |

TIER: FULL

## Context

The observer allocates a private attempt directory and acquires the child's pidfd before reading the ready receipt (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:195-202,260-279`). It currently budgets five seconds both to wait for exit and to finish reading the evidence after exit. The lifecycle test repeats that elapsed-time assertion, and the gate prints the same observation (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:13,291-320`, `correlia_server/test/plugin/plugin_lifecycle_test.dart:22-33`, `correlia_server/test/plugin/support/plugin_gate_report.dart:157-169`). The Go fixture exits with an error on a failed stdin read or marker write. It calls `os.Exit(0)` after the clean read and marker sync (`correlia_server/test/plugin/fixtures/go/internal/fixture/runtime.go:105-121`, `correlia_server/test/plugin/fixtures/go/internal/fixture/control.go:123-129`). Neither the watcher nor the ADRs specify an elapsed-time deadline for orphan exit (`docs/adr/0020-plugin-architecture.md:82-86`, `docs/adr/0023-native-openssl-plugin-probe.md:50-51`). Keep the separately bounded normal shutdown contract.

The live guide currently repeats the five-second pass condition (`docs/event-contract-tooling.md:259-261`). Update that description to name the exact pidfd exit and marker and distinguish the test hang guard. Keep the archived evidence link and normal shutdown text as written. The NATS integration's own requirement is outside the scope of #97 (`openspec/specs/integration-nats/spec.md:78`).

Manual branch gate: the pinned Specwright 0.39.1 binary reported interface 3. It refused the normal branch path because Orca had already created `bugfix/plugin-host-death-receipt`. The tree was clean at `baf2e2098f47c4e88731d5fc2b4a477b697344ac`, the freshly fetched `origin/main` tip, with no active or archived change by this name. Planning and code share this checkout. The authorized workaround kept the branch at that tip before scaffolding.

## Decisions

### D1: One budget for proof waits

- **Choice:** Give the observer one two-minute hang budget for the receipt reads and exit waits starting at the first receipt wait. Clamp the remaining budget to zero. A zero-timeout pidfd `poll` still reports whether the child has already exited. Judge it on its returned events. Raise a named hang error only if a receipt read, host exit, or pidfd wait does not complete within the armed wait. Never compare elapsed time after a wait returns. Await the native poll before closing its descriptor. Report `elapsed_ms` only as diagnostics; replace the misleading `bound_ms` evidence field with `hang_guard_ms`.
- Give each cleanup wait a fresh two-minute guard. A slow host reap must not spend the wait for a child just sent SIGKILL. This replaces the existing five-second waits for the host and decoy reaps and for the exact plugin or unreported-child pidfd polls (`correlia_server/test/plugin/support/plugin_host_death_observer.dart:397-436` at the branch base). The lifecycle test's runner timeout is ten minutes, leaving time for proof, launch and normal fixture cleanup. The two gate tests that invoke the observer use fifteen minutes to cover the rest of the gate.
- **Rejected:** A timeout around the entire asynchronous observer without bounding native `poll`. That timeout cannot cancel an in-flight poll safely before cleanup closes the pidfd. Raising every existing wait separately also keeps multiple proof budgets.
- **Reversal cost:** Low.
- **Important:** no. This is test-only wait and report plumbing. It sets no product deadline.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Watched-child exit requirement | Exact exit and EOF proof, no product elapsed-time deadline | Define and enforce a deadline after SIGKILL | Medium | yes | user |
| S2 | Current guide | Correct the five-second statement; keep archived evidence and normal shutdown text | Leave the current guide in conflict with the spec | Low | yes | user |
| D1 | Proof waits | Shared proof wait budget clamped to zero, fresh guard for each cleanup wait, longer runner limits | Non-cancelling outer timeout, independent proof budgets or shared cleanup budget | Low | no | agent |

## Assumptions

None.

## Carried constraints

- **C1:** Verify exit on the captured child's pidfd and require the flushed EOF marker before the observer can signal that child in teardown. Kind: invariant. Destination: spec: specs/external-plugin-host/spec.md → Requirement: Child lifetime and shutdown.
- **C2:** Never compare elapsed time when deciding whether a returned exit receipt is valid. Kind: invariant. Destination: doc comment: `correlia_server/test/plugin/support/plugin_host_death_observer.dart` `observePluginHostDeath`.
- **C3:** #97 does not change the uncooperative shutdown test's separate seven-second assertion or normal stop's bounded grace. Kind: deliberate gap. Destination: comment above the uncooperative assertion in `correlia_server/test/plugin/plugin_lifecycle_test.dart`.

## Diagrams (FULL)

T1, process ownership:

```mermaid
flowchart LR
  Observer -->|launches| Host
  Host -->|owns stdin writer| Child
  Observer -->|launches| Decoy
  Observer -->|opens| Pidfd
  Pidfd -->|refers to| Child
```

T3, ordering:

```mermaid
sequenceDiagram
  participant O as Observer
  participant H as Dart host
  participant G as Watched plugin
  O->>H: Launch
  H->>G: Spawn
  H-->>O: Spawned receipt
  O->>O: Pin child pidfd
  H-->>O: Ready receipt
  O->>O: Check parent, identities, and decoy
  O->>H: SIGKILL exact host
  H-->>G: Stdin closes on host exit
  G->>G: Sync marker, then exit
  O->>O: Await host exit and pidfd, read marker and snapshot
  O->>O: Decide proof before teardown
```

T4, evidence boundaries:

```mermaid
flowchart LR
  Host -->|stdout JSON| Observer
  Kernel -->|pidfd and proc snapshot| Observer
  Child -->|sync EOF marker| File
  File -->|read after pidfd exit| Observer
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Peer identity, parent, exit | Linux kernel | Process lifetime and, for exit, the captured pidfd | New attempt opens a new pidfd; a reused PID cannot satisfy the snapshot check | pidfd and `/proc` |
| EOF cause | Watched Go child | Private attempt directory | New attempt has a fresh directory, so no previous marker can satisfy it | Synced marker |
| Proof wait budget and observation | Dart observer | From waiting for the first receipt through proof | Start a new budget on a new attempt; no retries | Observer memory |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Host | Ends before a valid launch or ready receipt, or fails to exit after SIGKILL | Existing exact-identity cleanup runs; the missing receipt or hang is an error | No automatic retry | Plugin test or gate caller |
| Child | No pidfd exit, wrong final identity or state, or no valid marker | Reject proof before teardown. Clean up only the exact owned survivor | No automatic retry | Plugin test or gate caller sees evidence or a named hang |
| Observer | Proof and cleanup both fail | Preserve the proof failure and include the cleanup error | No automatic retry | Plugin test or gate caller |
| Test runner | An outer timeout before the proof and cleanup guards would let `tearDownAll` delete the scratch root while children may still be alive (`correlia_server/test/plugin/plugin_lifecycle_test.dart:16-23`, `correlia_server/test/plugin/support/plugin_fixture_suite.dart:209-217`) | Set explicit outer limits beyond the observer guards and the rest of each test. | No automatic retry | Plugin test caller |

## Resource Bounds (FULL)

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Proof | Two receipts, one host exit, one pidfd poll, one marker | Name the wait that hung. At zero remaining time native `poll` can still report an already-exited child. | Shared two-minute budget, clamped to zero, not an exit latency assertion | No extra samples or retries under load |
| Fixture processes and files | One host, watched child, decoy, and private attempt directory on the normal path | Cleanup waits for owned process exit before deleting files. | Separate two-minute guard for each cleanup wait | Each invocation uses separate identities, descriptors, and paths |
| Runner | One lifecycle proof or one gate report | Outer runner limit leaves time for named proof and cleanup failures first. | Ten minutes for host death; fifteen minutes for gate tests that also run host death | No retries |

## Flow & State Gaps (FULL)

Only signal the exact host after the spawn and ready receipts and the preflight checks. The child can exit before the observer starts polling; a readable pidfd still proves that exit. Read `/proc` once after the poll. If Linux already dropped the PID, the pidfd still identifies the original child. If `/proc` returns a different process, fail the proof. Mark the child as already exited before checking its EOF cause so a missing marker does not make cleanup signal an exited child. Check proof before teardown even on failure. Keep the host SIGKILL exit code, pre-signal parent and decoy checks, post-exit decoy check, and current transport checks.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Shared proof wait budget | Yes | A stalled process or pipe must fail the test and let cleanup run. | None for this real-process test. |
| Injectable product deadline | No | The Go watcher has no timer and the owner did not set a latency contract. | Owner adopts a product deadline and names its enforcer. |
| New fixture or process supervision code | No | The existing watcher and pidfd already supply independent cause and exit evidence. | A missing observable cause or legitimate survivor the current protocol cannot distinguish. |

## Risks / Trade-offs

A hung proof can take longer to report than before. The guard stops missing receipts without rejecting evidence based on post-wait scheduling. Keep teardown separate so it can still finish when the proof budget is spent.

## ADRs

- **In force, constraining this change:** ADR 0014 for Linux, ADR 0020 for criterion 4, and ADR 0023 (supersedes ADR 0022) for independent spike evidence and transport mode.
- **To record during apply:** None.
