# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The test process reads the child process's output and checks kernel socket ownership. |
| T2 State | No | No new persistent state or lifecycle states. |
| T3 Concurrency | Yes | A descriptor can close during inspection. EOF and startup completion are independent events. |
| T4 Boundaries | Yes | Linux `/proc`, child logs and stdin; the harness gains a test-only clock input. |
| T5 Volume | No | No new growing collection or queue. |
| T6 Risk | No | Test code and private test resources only. |

TIER: FULL

## Context

- `waitForReadyEvent` waits for `Ready to serve`, then checks `/startupz`, the attempt identity and listener ownership once (`correlia_server/test/support/child_server.dart:429-450`). Correlia sets its startup indicator's state before logging that line (`correlia_server/lib/src/runtime/role_runtime.dart:141-146`; `correlia_server/lib/src/runtime/startup_state.dart:32-39`). The ingress test has not probed this attempt before calling the readiness wait (`correlia_server/test/e2e/ingress_pressure_e2e_test.dart:130-142`).
- Ownership currently enumerates `/proc/<pid>/fd` and resolves every link in one operation. Any `FileSystemException` makes it return false (`correlia_server/test/support/child_server.dart:381-396`). A reproduced descriptor-close race can produce this error even with HTTP 200. The job log from run `46918044270` does not identify which predicate failed.
- `ChildServer` launches `/bin/sh`, which execs the Dart source entry point for the usual test launch (`correlia_server/test/support/child_server.dart:165-189`). The never-ready test gives the harness 1 ms from construction, then starts normal teardown as soon as the readiness assertion returns (`correlia_server/test/e2e/child_server_harness_e2e_test.dart:54-72`; `correlia_server/test/support/child_server.dart:40-44`). Teardown starts its 30-second exit guard after closing stdin, not after the child sees EOF (`correlia_server/test/support/child_server.dart:464-484,566-578`).
- Correlia logs its run mode and installs its EOF listener only after entering the Dart entry point (`correlia_server/lib/server.dart:37-55,57-89`). Once EOF is recorded, Correlia still finishes the startup operation already in flight before checking for cancellation and shutting down (`correlia_server/lib/src/runtime/role_runtime.dart:123-142`; `correlia_server/lib/server.dart:193-218`). The [CI failure](https://github.com/sh1ny/correlia/actions/runs/46918044270/job/143591634437) had no child output when the guard fired. The first lost-port child in the next test took about 40 seconds to report the bind error. Closing the pipe is not a startup barrier and does not interrupt compilation.

## Decisions

### D1: Read each descriptor independently

- **Choice:** Skip only an individual descriptor that has gone missing. Require a matching inode from one of the remaining entries and a listening row for the API port. Keep the one-shot HTTP receipt and attempt checks. If the receipt fails, report each failed check: HTTP status, replaced attempt, exit, stop, and ownership. Report listed, vanished and matched counts for the ownership check; the match count is zero or one because the scan stops at the first positive match in the TCP tables. Say when the attempt is no longer active and ownership was not inspected.
- **Rejected:** Retry the HTTP receipt or accept the startup log without checking ownership. A retry leaves the failing scan in place; a log does not prove which process owns the listener.
- **Reversal cost:** Low. One Linux test helper.
- **Important:** no. The harness keeps the same ownership contract.
- **Chosen by:** agent.

### D2: Drive timeout after the real child reaches the startup gate

- **Choice:** Inject the harness's readiness clock through `startOnSharedCluster` for the regression test. The test holds the existing subsystem-start lock, waits for the child's waiting line, advances the clock to the deadline and checks the error. It closes stdin without an inner shutdown deadline, witnesses the child's EOF acknowledgement, releases the gate and checks the real exit. The subsystem gate is a subsystem that starts only after `port.start()` has bound the ports (`correlia_server/lib/server.dart:172`; `correlia_server/lib/src/runtime/role_runtime.dart:125,134-136`; `correlia_server/lib/src/runtime/serverpod_adapter.dart:53-54`). After release with stop already requested, startup is cancelled and the child shuts down with status 0 (`correlia_server/lib/src/runtime/role_runtime.dart:142`; `correlia_server/lib/server.dart:193,201-202,216-240`), so the test requires exit code 0 and no lost-port exit can occur. Register database drop, child teardown, then gate release with `addTearDown`; the LIFO callbacks release the gate before stopping and awaiting any remaining child, and drop the database last. These callbacks also run if the whole-test guard fires.
- **Rejected:** Lengthen the short shutdown budget or replace the real child with a process double. Neither proves that the child received EOF and stopped without reporting ready.
- **Reversal cost:** Low. The clock input and gate coordination are confined to tests.
- **Important:** no. An optional testing clock does not change the default or require any caller to pass it.
- **Chosen by:** agent.

### D3: Build the demo RPC client after the bind retry settles

- **Choice:** Wait for the owned readiness receipt before making the client. Hold an API listener that answers 503 on the first selected port. Verify the child replaces that attempt, then run the existing generated RPC checks against the replacement. The forced collision adds a launch, so the test freezes the harness readiness clock rather than spending a real startup budget on the first attempt's bind failure; `ChildServer`'s three-attempt cap and the test timeout bound it.
- **Rejected:** Retry the RPC or patch the generated client. Neither is needed once the fixture uses the final port.
- **Reversal cost:** Low.
- **Important:** no. This is a local test correction, with no change to the client or retry policy.
- **Chosen by:** agent.

### D4: Keep partition completion order independent of SQL deadlines

- **Choice:** Run the two completion-order cases through Serverpod's database interceptor. Only the participating repository sessions replace the `SET LOCAL` timeouts with zero and omit per-statement client overrides. Keep real SQL and PostgreSQL transactions, and retain the driver's default hang guard. Use an event trigger scoped to the older target partition to raise PostgreSQL's cancellation code `57014` if either native deadline is still armed. Keep actual timeout-policy cases on unmodified sessions.
- **Rejected:** Raise SQL deadlines or accept `events_default`. The first ties correctness to provider speed; the second no longer proves the older attach committed.
- **Reversal cost:** Low. The interceptor and trigger live in the test file and are scoped to one pair of cases.
- **Important:** no. This preserves application behavior and runs the same DDL and outcome writes in the ordering tests.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Fix the two, list the rest | Migrate all remaining callers | Low | yes | user |
| D1 | Listener ownership | Ignore only vanished descriptors | Retry or trust the log alone | Low | no | agent |
| D2 | Readiness deadline evidence | Manual clock, real startup and EOF barriers | More seconds or a process double | Low | no | agent |
| S2 | CI follow-up scope | Fix stale demo port and partition ordering | Rerun or migrate other callers | Low | yes | user |
| D3 | Demo client | Capture the API port after owned readiness | Retry RPC or change generated client | Low | no | agent |
| D4 | Partition ordering | Remove real SQL deadlines from ordering actors only | Extend deadlines or accept default routing | Low | no | agent |

## Assumptions

- **A1:** Attribution of run `46918044270` is unproven because the old error did not say which predicate failed. The new `/proc` test verifies the descriptor-close race on Linux; the fix and tests do not depend on the CI run having hit that particular race. Depends on it: none.
- **A2:** The original September failure logged only the resulting partition, not the retry row or the SQL cancellation reason. The controlled `57014` rollback reproduced the exact routing failure with `statement_timeout` in the retry row. The CI log cannot distinguish that path from another attach rejection. Depends on it: none.

## Carried constraints

- **C1:** A disappearing descriptor does not disprove ownership if another descriptor positively identifies the expected listener. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: A child's exit and readiness describe the child the test owns.
- **C2:** The never-ready regression drives the deadline after the child reaches startup and observes EOF and process exit before declaring teardown complete. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Child server tests budget their own deadlines.
- **C3:** Every readiness-deadline construction, shortening, check and retry decision in `ChildServer` reads the injected clock; log naming may use wall time. Kind: invariant. Destination: doc comment: `correlia_server/test/support/child_server.dart` `ChildServer.startOnSharedCluster` (clock parameter).

## Diagrams

T1, child, harness and Linux kernel:

```mermaid
sequenceDiagram
    participant H as Test harness
    participant C as Server child
    participant K as Linux kernel
    C-->>H: Ready log line
    H->>C: GET /startupz
    C-->>H: HTTP 200
    H->>K: Enumerate child descriptors
    C->>K: Close an unrelated descriptor
    H->>K: Read the listed links
    K-->>H: Missing link and live listener inode
    Note over H: Match the listener, not the missing link
```

T3, readiness deadline and startup order:

```mermaid
sequenceDiagram
    participant T as E2E test
    participant H as ChildServer
    participant C as Server child
    C-->>T: Waiting at the subsystem-start gate
    T->>H: Advance clock and check readiness
    H-->>T: Readiness error with gate output
    T->>H: Close stdin
    H->>C: Pipe EOF
    C-->>T: Recorded stdin EOF
    T->>C: Release startup gate
    C-->>H: Process exits without readiness
    H-->>T: Final exit code
```

T4, ownership inputs and evidence:

```mermaid
flowchart LR
    F[Child descriptor links] --> R[Read each link, skip missing links]
    R --> M[Match socket inode]
    P[Linux TCP and TCP6 tables] --> M
    M --> L[Listener on child API port]
    S[Same attempt and HTTP startup success] --> D[Readiness receipt]
    L --> D
```

## State & Ownership

| State | Owner | Lifetime and invalidation | Authoritative copy |
|---|---|---|---|
| Readiness clock and deadline | The clock is advanced by the regression test; `ChildServer` stores the deadline used by its waits and bind-retry check | Per logical child; retries keep the original deadline | The harness's deadline compared with the same clock that set it |
| Descriptor targets and listener rows | Linux kernel | One inspection per attempt; a link can disappear between listing and resolution | A matched listening inode, not the presence of a descriptor number |
| Startup gate | Regression test holds the file lock; child waits on the existing hook | Held from before spawn until EOF acknowledgement, or released during cleanup on failure | OS file lock |
| EOF and exit | The harness closes the pipe. The child records EOF. The OS reports exit. | Per attempt; cleanup observes final exit | Ack in child log and child exit future |

## Failure & Visibility

| Component | Failure | Recovery and visibility |
|---|---|---|
| `/proc` descriptor scan | One enumerated link disappears | Ignore that entry only. Without a positive match readiness still fails. Other I/O errors must not be interpreted as evidence of ownership. |
| Child readiness receipt | Process is replaced, exited, stopping, HTTP does not report success, or ownership does not match | Report each failed check. Include HTTP status and ownership counts from the attempted scan, or say why ownership was not inspected. No retry is added. |
| Gated deadline test | The child exits before a gate or EOF acknowledgement, or the whole-test guard fires | The log waiter reports premature exit with output. The registered `addTearDown` actions release the gate, kill and await a leftover child on failure, then drop the database; these actions do not rely on the blocked test body unwinding. |

## Resource Bounds

| Work | Bound | When slow or at the bound |
|---|---|---|
| Listener inspection | One descriptor listing and one lookup per entry, plus the same two TCP tables | Keep any live matches, with no reread or extra HTTP request. Work remains linear in inputs. |
| Deadline regression | One child, one lock and the existing per-test timeout | The test does not spend a real startup or shutdown budget to produce the expected result. The enclosing timeout is a hang guard. |

## Flow & State Gaps

- The `/proc` regression binds a real listener and opens a scratch file. It enumerates `/proc/self/fd`, then closes the scratch file before resolving the listed links. The shared reader must still recognize the listener in the real TCP tables. Reuse the captured table rows after closing the listener and check that no remaining fd establishes ownership.
- The gated test waits for the child's waiting line before advancing the clock. It closes stdin before releasing the lock, checks that the gate is still closed when EOF is acknowledged, then releases the lock and awaits exit. The test does not close stdin during VM launch or require an in-flight startup step to finish within a second real-time budget.
- Constructing, shortening, checking and reusing a readiness deadline must use the same clock, including the lost-port retry check. A deadline still belongs to the logical child, not to an attempt. The never-ready case does not change the default budget or disable an assertion in another test.
- If the receipt fails again and names a non-ownership check, that is new evidence outside this change.

## Mechanism Ledger

| Mechanism | Built? | Reason |
|---|---|---|
| Per-link missing-file handling | Yes | One unrelated close must not invalidate positive ownership evidence. |
| Receipt diagnostics | Yes | The CI error did not distinguish HTTP, process identity, lifecycle and ownership failures. |
| Test clock input and existing startup gate | Yes | Separates expiry and graceful teardown from VM launch time while keeping real file locks and EOF. |
| HTTP retry, fewer concurrency slots, larger per-step timeout | No | None gives evidence of readiness or graceful exit. |
| New product hook or child fixture process | No | The real entry point already has the required test-mode gate and EOF acknowledgement. |

## CI follow-up evidence

- In [PR #101's first run](https://github.com/sh1ny/correlia/actions/runs/46938393986/job/143665984479), the harness logged a lost-port retry with both API and web set to `43853`. The demo called `/deadLetter/list` on that same port after readiness because it built `operatorClient` first. The client stores a URL derived from the attempt's current port (`correlia_server/test/support/queue_operator.dart:30-33`; `correlia_server/test/support/child_server.dart:292-296`). The controlled first-attempt collision reproduced this as HTTP 503 from the held socket.
- In [PR #99's rerun](https://github.com/sh1ny/correlia/actions/runs/46918044270/job/143650283400), the September insert returned `events_default`. The ordering barriers do not overlap the older and newer DDL; they run the older attach after the newer outcome. `prepareOne` applies a 500 ms lock timeout and a one-second statement timeout around that DDL and records cancellation after rollback, so awaiting it is not proof of an attach (`correlia_server/lib/src/pipeline/maintenance.dart:127-133,166-171,342-375`). The test now includes the retry row in the routing assertion's failure diagnostics.
- Each demo collision uses one held HTTP socket until teardown. Each partition case installs one trigger in its private test database, releases and joins the older actor before teardown removes the trigger, and leaves other sessions on their original timeout path. Neither case retries a failed assertion or changes the application timeout.

## Risks / Trade-offs

Other timing-dependent paths remain outside the approved fix:

- `waitUntilReady` still polls with a real startup budget by default (`correlia_server/test/support/child_server.dart:399-426`). Callers include `health_e2e_test.dart`, `roles_e2e_test.dart`, `ingress_e2e_test.dart`, `secret_store_e2e_test.dart`, `root_handoff_e2e_test.dart`, `icinga2_upgrade_e2e_test.dart`, and the NATS and output helpers. The lost-port cases set a 120-second startup budget, and `stolen_api_port_answering_200_is_not_ready` also expects the poll to hit the foreign listener before the retry changes ports (`correlia_server/test/e2e/child_server_harness_e2e_test.dart:177-199`).
- Routine `closeStdin`, `stop` and `tearDownChildren` calls keep their 30-second guard (`correlia_server/test/support/child_server.dart:464-492,566-578`). A caller that tears down a child before it reaches its entry point still shares this budget with launch. `root_handoff_e2e_test.dart` also budgets a held shutdown gate across two other launches and uses a real one-second lock deadline (`correlia_server/test/e2e/root_handoff_e2e_test.dart:36-55`).
- `fetch` and `statusOf` still have short connection and response limits by default; `fetch` maps I/O failure to `null` (`correlia_server/test/support/child_server.dart:348-378`). `waitForOutput` defaults to a real output deadline (`correlia_server/test/support/child_server.dart:317-345`). `icinga2_sender_e2e_test.dart:338`, `pipeline_maintenance_e2e_test.dart:58-61` and `root_handoff_e2e_test.dart:41,75` are examples of callers using that default.
- The one-shot receipt still rejects a non-200. This change does not add an earlier `/startupz` probe to that path or change Serverpod health caching. The existing polling path and HTTP health assertions are unchanged.

## ADRs

- **In force, constraining this change:** ADR 0014. Test logic runs on Linux and uses only the test-owned embedded Postgres cluster.
- **To record during apply:** None.
