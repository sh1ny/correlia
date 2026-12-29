# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | yes | Test drives demo and Chrome |
| T2 State | yes | Waiting, stopping, done |
| T3 Concurrency | yes | Pipe, exit and browser events race |
| T4 Boundaries | yes | Child entry point, existing terminal protocol |
| T5 Volume | yes | Output until exit |
| T6 Risk | no | Disposable data, no new credentials |

TIER: FULL

## Context

See [proposal](proposal.md). Paths below are relative to `correlia_server/tool/demo/` unless rooted at a repo directory. B = `test/browser_enrichment_demo_test.dart`, E = `enrichment_demo.dart`. No discrepancy between the brief and `f24de8be`. The installed `gh` lacks `--allow-escape-sequences`; piping the same [job log](https://github.com/sh1ny/correlia/actions/runs/52218398837/job/161478320903) worked without it.

### What failed on 28 December (UTC)

- Review 1 compared 22 successful runs including the rerun. Setup took 1:04 to 1:31, versus 5:41 on the failed runner, about four times as long. Both tests together normally took 4:13 to 6:38. A similar slowdown could push the viewer alone past eight minutes. Setup speed does not prove test speed.
- Doctor took 98 s. The test command began at 03:44:44, hooks printed at 03:45:16. At 03:50:38 the first start had exhausted its 60 s without proving readiness. Stop verification also failed. Slow startup is likely, not proven. The log cannot distinguish compilation, server trouble or a stalled probe. It does not prove a surviving process.
- At 03:59:19 at least one initial match timed out. The cause was not found. The demo was most likely still running. Closed stdout would normally produce `The demo ended early`, though a descendant could hold the pipe open (B:229-250). All three waits subscribe together. No evidence of a lost line. The log names neither the missing match nor the last phase. This precedes Chrome and Enter (B:251-279), ruling out #183's moving sign-out button.

### Local experiments (temporary copies, no UI needed)

1. Stopped only the first target via its pidfd after `first-a1.start`, before it could listen. After 91 s the original limits reproduced both messages at `private_server.dart:137`. By the second checkout the pidfd reported exit and the first tree was gone.
2. In that same invocation, compressed only the second test's eight-minute wait to 25 s. It expired in `printed` after `Building the private broker, output plugin and console.` SIGINT produced `Stopping demo.` and a release. This reproduces the symptom, not the CI cause.
3. Pinned the viewer test and descendants to CPU 1 with `taskset`. Kept all original limits, traced both pipes and stopped after the three initial matches, before opening Chrome. It reached storage, inbox, resume, replay, the four firing rows and the prompt, then released its run. Total 3:49. The original eight-minute failure did not reproduce.

### Current waits and expiry

- CI allows 90 min including setup, then cancels (`.github/workflows/ci.yml:179-194`). Each test copies tracked inputs and runs offline pub get without a separate timer (`correlia_server/test/support/demo_checkout.dart:7-20`). Explicit runner timeouts of 10/12 min fail the test and invoke teardown (B:216,286; `correlia_server/test/support/output_process.dart:97-104`).
- First: native hooks via simulator help, reserve, Flutter build (5 min to exit or throw), inputs and mailbox, first start, admin sign-in (5 min or generic failure), Chrome viewer sign-in and snapshot. Blank the page, stop, occupy API, retry, post firing and recovery, check the new API, wake-up, clear and Live without reload or foreign traffic (B:19-100,103-149,153-215; `operator.dart:44-49,77-81`).
- Both start paths: 60 s per phase including port selection, launch, owned listeners, `/startupz` and asset. Check mode permits three attempts sharing that time, only after proved bind loss. Interactive uses 8080/8082/8081 once. Expiry throws or stops and verifies the attempt, preserving both errors (`private_server.dart:21-22,79-109,131-156,202-228`).
- Viewer: `dart run`, reserve, build broker, plugin and Flutter (5 min each including Flutter's 300 s lock wait), fixtures, broker ready line, stream setup, storage and inbox pressure, resume and replay, three simulations, live check, console URL, code path and Enter prompt (E:57-69,208-263,275-295,323-327,392-402,465-488,604-661). Then Chrome signs in and reads four rows. Enter sends recoveries. Await eight verified, clear, SIGINT, exit zero and code removal (E:490-521; B:254-286). Each match has 8 min. Broadcast drops unmatched lines, `Future.wait` waits for siblings on error, stderr joins at EOF and teardown awaits exit without a guard (B:220-250).
- E:23-24,455,541-555,567-578,875-920: 60 s for admin, snapshot, evidence polls, replay and each non-build command. Polls check every 25 ms (`evidence.dart:66-78`). Timeout fails the demo; timed-out commands get 5 s stop grace. Both tests poll browser/server observations every 25 ms for 90 s before failing. Each DevTools reply can throw after 15 s (B:332-345,420-429). Poll cadence is not proof.
- Shared limits outside #188: launcher handshake, line, verification, release and sweep operations throw at 60 s by default. EOF stop allows 30 s, then managed targets get TERM/6 s and KILL/1 s; one-shot guards get at least 6 s before KILL/5 s (`run_directory.dart:13-16,110,146,175-187,231-237,306-309,387-402,421-436,450-472`). Native guard escalates after 1 s and gives up without proof at 5 s. Catalog lock fails at 5 s and sweep retains unfinished runs at 30 s (`demo_os.py:25,361-362,445-454,694-701`).
- Real operation errors still count: owned HTTP closes at 5 s, readiness retries client errors; private SQL connect/query and proof allow 2 s, mailbox retries saved-code timeouts (`owned_http.dart:131,246,262-266`, `private_database.dart:13,109-134`, `operator.dart:176-188`). OTP expires at 10 min (`correlia_server/lib/src/people/sign_in_module.dart:24`). Demo query allows 2 s (`inputs.dart:254`); broker readiness/stop 10/15 s, managed stream 10 s, consume 30 s. Failures surface as missing evidence or command errors (`tool/natsdev/main.go:23-24,118-150,224,268`, `tool/natsdev/consume.go:20,48-65`).

## Decisions

### D1: Share the test guard

- **Choice:** Give each test one 25 min observation budget starting before checkout. Set explicit 35 min runner backstops. Cleanup can take additional time, so the 90 min job remains the final cap. Pass remaining time to `startupLimit` for first and retry and to admin sign-in. Await build exit, DevTools replies and observed predicates without their own cutoffs. Keep polling where no notification exists.
- For the viewer, start `test/support/enrichment_demo_driver.dart` with a new scenario that injects no fault and passes one optional test-only duration to `runEnrichmentDemo`. That duration is 20 min from the demo's start, 5 min less than the test guard. Every child stage, build, broker line, server start, admin sign-in, snapshot and evidence poll gets the time that remains. While the duration is set, also pass `--ready-limit` and `--stop-limit` to `natsdev serve`, `--setup-limit` to `natsdev stream`, and one longer HTTP limit through an optional `startReady` argument. The session uses it for both `OwnedHttpClient.timeout` and the generated client's `connectionTimeout`, which otherwise ends each RPC after 20 s (`private_server.dart:375-376`). The first test passes that argument too. Without the duration, every limit and command argument stays as it is today, with and without `--check`. Keep readiness and shutdown inside the runner timeout (`openspec/specs/workspace-tooling/spec.md:252-256`).
- The five minutes allow for setup and error reporting. They do not guarantee which guard fires first. Normally the demo reports the command (E:908-920). If checkout and `dart run` use up that allowance and the demo hangs, the test guard fires first. It names the pending observation and shows output so far, which may not identify the command (E:208-219). Do not compute a parent deadline for the driver.
- The checkout copies the driver and its faults depend on the scenario (`tool/lib/src/build_inputs.dart:35`, `correlia_server/test/support/enrichment_demo_driver.dart:8-14,47-67`). Leave `flock` alone: its lock is private to the checkout (E:235-241). The settings already exist (`tool/natsdev/main.go:57-58,224`, `owned_http.dart:128-134`, `private_server.dart:368-376`).
- **Rejected:** Passing only `startupLimit` in B misses all four E starts. Removing the default changes the command. No new environment setting or helper process is needed.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D2: Observe output and death throughout the test

- **Choice:** Use Dart streams, `Completer`, `Timer` and `Process.exitCode`. Read both pipes from launch through shutdown. Keep the lines in a list and show them only on failure, with the pending observation (phase, prompt field, row, recovery or exit). For the first test use phase names and safe build/start diagnostics (`private_server.dart:164-176`, `operator.dart:15-16`). Keep accessible names in browser diagnostics (B:614-617), except while a code is on screen. Never dump server logs, codes, session values, typed text or raw accessibility trees.
- **Rejected:** Runner timeout alone cannot name the step. A joined stderr stream hides errors until exit. A process library cannot identify the demo's markers or requested stop. No dependency or new progress protocol.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D3: Limits that stay

- **Choice:** Leave these for #154: 60 s per helper step and 30 s per server stop, already listed there; and, for the coordinator to add, 2 s for private database reads, 2 s for the demo's instant query, 5 s for the simulator's HTTP calls, 30 s for reading JetStream, 5 s for the catalog lock, 30 s for the sweep and 5 s for the native guard to reap.
- **Rejected:** Raising them here needs new parameters through several files, or changes what the normal command does.
- **Reversal cost:** low
- **Important:** yes
- **Chosen by:** user (2026-12-29). "The ones with a setting", described as "10 to 15 more lines, the rest go on issue 154".

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | #188 | Broader fixes | low | no | user |
| D1 | Waits | Shared guard | Raise one limit | low | no | agent |
| D2 | Failure | Live readers | Wait for EOF | low | no | agent |
| D3 | Limits | Existing settings, rest to #154 | Change shared limits | low | yes | user |

## Assumptions

None. Neither diagnosis depends on an estimate of CI speed.

## Carried constraints

- **C1:** Only tests override the demo's limits. Kind: invariant. Destination: doc comment: `correlia_server/tool/demo/enrichment_demo.dart` `runEnrichmentDemo`

## Diagrams (FULL)

```mermaid
graph LR
 Test --> Demo --> Server
 Test --> Chrome --> Server
```
```mermaid
stateDiagram-v2
 Waiting --> Stopping: success or first failure
 Stopping --> Done: exit and drains
```
```mermaid
sequenceDiagram
 Demo->>Test: progress or error
 Chrome->>Test: observation
 Test->>Demo: Enter only after four rows
 Demo->>Test: verification or exit
```
```mermaid
flowchart LR
 Pipes --> Transcript --> Failure
 Exit --> Failure
 Guard --> Failure
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Reset | Authority |
|---|---|---|---|---|
| Step, guard, first failure | Test | One case | Cancel on completion | Current wait |
| Output and markers | Pipe readers | Launch to EOF | Fresh per run | Demo streams |
| Stop request | Teardown | Once per child | Await exit | Process handle |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry | Visible to |
|---|---|---|---|---|
| Demo | `Demo failed:`, `Could not stop`, stream error or unexpected exit including zero | Fail immediately with reason or status, keep draining | No | CI |
| Chrome/server | Exit, socket error/close, missing observation | Fail pending work on loss or guard, show step | Only existing bind retry | CI |

## Resource Bounds (FULL)

| Work | Bound | At bound | Timeout | 10x / 100x |
|---|---|---|---|---|
| Transcript | All demo lines until exit, no byte cap | Print only on failure | D1 | Linear growth, a few dozen lines normally. The demo prints fixed stages and rows, not continuous child logs (E:465-478,515-522,865-872). |
| Pending work | One active step, four markers | Complete once, ignore duplicates | D1 | No queued polls |

## Flow & State Gaps (FULL)

Latch markers even in one chunk. Arm verification before writing Enter. Race the whole browser flow against first failure, not just output waits. Fail immediately on `Demo failed:`. Handle errors from losing futures without replacing the first failure. Stop polling and issuing actions, complete pending DevTools calls and disarm the guard. Disable exit watches before planned stops of each server, Chrome (including its socket) and the final Ctrl-C. Report unexpected exit without waiting for pipe closure. If stdout ends first, preserve missing marker names and keep watching exit and stderr. Treat warnings as output, not failure (E:63). Keep error detection active during requested shutdown and await both drains before success.

Register cleanup on acquisition. Interrupt the demo once, await exit, escalate only that process after two minutes if stuck and await its exit. Preserve the first error. Use `stopRequested` during direct startup, join any in-flight start and stop its result before release. Keep existing stop verification and reverse teardown. Each checkout owns its locks, tree and database; the outer test deletes even a kept private copy (`correlia_server/test/support/demo_checkout.dart:7-10`, `run_directory.dart:57-75`). Test one selects ephemeral ports, test two uses fixed ports (`private_server.dart:89-91,494-509`). No shared catalog or intended port collision. A stray process could cost CPU but there is no evidence it blocked test two.

## Mechanism Ledger (FULL)

| Mechanism | Build | Why | Reconsider if |
|---|---|---|---|
| Test guard and output capture | Yes | #188 lost the phase | Runner supplies equivalent context |
| Retry or new supervisor | No | Would mask failure or duplicate guards | Owned teardown demonstrably leaks |

## Proof

Override timers only during held port selection (`correlia_server/test/e2e/demo_run_process_test.dart:78-92`). Hold selection on a completer in the actual first start, fire timers due within the former minute, then release valid ports. Use real timers for the rest. Require real readiness and all browser assertions.

Advance past the old eight minutes, feed all initial markers in one chunk through a stream controller, then deliver verification after Enter. Separately fire the guard while pipes remain open. Assert the pending observation and both streams. Deliver an error without exit and an exit during a held browser action with the guard unfired. Check requested shutdown, late failure and one cleanup.

Run the same viewer driver with zero duration. Reject an exhausted budget at command entry, before spawning or passing a nonpositive flag. Require `Demo failed: build-nats: deadline expected command completed, got expired` and exit 1 (E:86-87,210,918-920; `evidence.dart:28`). No sleeps, elapsed assertions, prose fixtures or retries.

## Risks / Trade-offs

A slow machine can still trip D3, especially the 30 s stop across four server phases and the broker. The simulator creates its own HTTP client (`simulator_entry.dart:12-15`). The broker takes its stop flag at launch, but the outer stop grace still applies. `Process.run` exposes no child handle during checkout or initial simulator help (B:20-26, `correlia_server/test/support/demo_checkout.dart:10-15`). The coordinator runs the design review (at most two rounds). Owner approval precedes implementation.

## ADRs

- **In force:** 0002 and 0014 (private embedded PostgreSQL on Linux).
- **To record:** none. These choices affect only two tests.
