# Spread live reads in the two controllers

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | Two existing controllers only. |
| T2 State | Yes | Waiting, reading and busy can overlap. |
| T3 Concurrency | Yes | A timer can outlive a choice. |
| T4 Boundaries | No | Same generated calls. |
| T5 Volume | No | One pending wake per list. |
| T6 Risk | Yes | Old work must stop on access loss. |

TIER: FULL

## Context

Scope in proposal.md. At `5815c190`, A and I mean `correlia_flutter/lib/src/alert_feed_controller.dart` and `incident_feed_controller.dart`. Differences from the brief:

- Not one signal per write. Both subscriptions use `alertConsole.wakeUps` (`console_api.dart:20-22,86-87` in the same folder). The server polls 500 ms after the preceding poll, wakes on watermark advance and can combine signals (`correlia_server/lib/src/feed/feed_watermark_subsystem.dart:18,90-99,123-135,224-254`). A:131-145 pulls immediately. I:128-129,277-290 waits a fixed 500 ms from the first wake.
- Busy retries after **500 ms**, not five seconds. A wake cancels the busy block and can let pending work run sooner (I:281-288,380-405). Equal reply times produce equal retry deadlines. Five seconds holds row movement after pointer activity (`incident_list_page.dart:139-149,173-180`). It never delays a request.
- The archived 100-console trial synchronized six scheduled pulls, not change notifications. It counted signals only and skipped occupied ticks (`correlia_server/test/load/team_scope_load_test.dart:605-640,707-727`). The search probe added 0 to 50 ms per attempt. Neither is the control below.

### Wait comparison, 31 December

Recommend zero to **1,000 ms**, pending the owner. An operator may wait about half a second extra for a quiet alert, but sees a busy incident list catch up sooner. A shorter wait helped Alerts at 30 consoles but left more collisions at 100. Two seconds cut refusals further but made both worst incident times longer.

One trial per cell on main, one API, embedded PostgreSQL 16.13, 25,000 incidents, 120,000 alerts, 2,000 firing, 100,196 placements, 100,000 activities and a viewer in 50 teams. Each generated client opened both real streams. After serial warm snapshots, start the ten-second clocks together. Commit one transaction per second for 45 seconds with 30 consoles, or one transaction with 100. Each updates one visible row and activity per list. Stop when all have caught up or at 60 seconds. No missing final versions.

Times in seconds from commit acknowledgement to the first decoded row at least that new. I gives median, p95 and maximum. A gives median and maximum. Gap is the longest time without a successful answer from warm start through cutoff, including quiet tails. Only Incidents got busy answers.

| Consoles | Max ms | I | A | Busy / attempts | Gap I / A |
|---|---:|---|---|---|---|
| 30 | main | 7.70 / 32.40 / 48.33 | 0.40 / 0.75 | 1545/1804 (85.6%) | 48.43 / 5.21 |
| 30 | 500 | 0.70 / 2.21 / 6.25 | 0.53 / 1.08 | 660/1705 (38.7%) | 6.61 / 1.54 |
| 30 | 1000 | 0.77 / 2.34 / 5.03 | 0.62 / 1.52 | 331/1346 (24.6%) | 5.51 / 2.02 |
| 30 | 2000 | 1.03 / 3.02 / 7.35 | 0.87 / 2.51 | 182/936 (19.4%) | 8.27 / 3.01 |
| 100 | main | 3.82 / 6.58 / 7.17 | 0.62 / 0.67 | 542/642 (84.4%) | 7.27 / 6.59 |
| 100 | 500 | 2.53 / 4.30 / 4.60 | 1.04 / 1.12 | 186/286 (65.0%) | 4.70 / 4.02 |
| 100 | 1000 | 1.79 / 3.39 / 4.44 | 0.94 / 1.38 | 88/188 (46.8%) | 4.54 / 4.03 |
| 100 | 2000 | 1.88 / 4.00 / 5.16 | 1.42 / 2.40 | 42/142 (29.6%) | 5.26 / 4.76 |

The disposable driver used the waits, busy handling, serialization, cursors and ticks below, seeds 4831 plus client index and another 200 for Alerts. No extra per-call delay, panels, user actions, faults or Flutter rendering. For an idle foreground list that paints on the next 60 Hz frame, add up to 17 ms to estimate first sight. These are updated rows, not measured insertions. Held moves, background throttling, blocked watermarks and repeated refusals have no finite worst case. Poll phase and machine load vary across trials.

**Combining versus spreading.** At 100, no signals combined. Every list succeeded once. At 30, of 1,350 signals per list, the 500/1000/2000 ms waits absorbed 0/56/340 incident and 0/76/457 alert signals before expiry. Another 372/339/270 incident signals joined busy retries. Safety checks consumed 0/37/61 incident and 0/52/63 alert waits early. Alert calls fell from 1,470 to 1,470/1,342/950. Incident successes rose from 259 to 1,045/1,015/754. Fewer attempts do not mean fewer fresh lists.

**Capacity.** For mean slot occupancy t seconds, two slots can sustain at most 2/t reads per second. At one change per second, 30 independent reads already need t below 67 ms, 100 below 20 ms, before checks or members. HTTP times include work outside slots. At the recommended wait the run delivered 1,015 incident answers in 46.2 seconds, about 22/s against demand for 30/s before combining. Even 30 consoles saw five-second gaps. A simultaneous hundred still took over four seconds. This is observed throughput, not an admission threshold.

## Decisions

### D1: Each list owns its wait

- **Choice:** Reuse `TimerFactory`, the injected clocks and I's `_wake ??=` pattern (A:10-28, I:110-131,285-288). Add one nullable timer to Alerts. Share only the draw calculation beside `TimerFactory`, which I already imports at line 7. Inject `nextInt` per controller. Default to Dart `Random().nextInt` bound once. Draw `nextInt(maxMs + 1)` once per deadline, even for zero. No new package.
- **Rejected:** A common timer would couple unrelated arrivals, edits and recovery. Debouncing from the last signal could starve a list. A delayed future cannot cancel its callback. The SDK covers the job. See [cancel](https://api.dart.dev/dart-async/Timer/cancel.html), [nextInt](https://api.dart.dev/dart-math/Random/nextInt.html) and Flutter's [fake time](https://api.flutter.dev/flutter/flutter_test/WidgetTester/pump.html). No scheduling package in `correlia_flutter/pubspec.yaml:28-51`.
- **Reversal cost:** low
- **Important:** no, local ownership only.
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Order | Before search | After | low | yes | user |
| D1 | Timer owner | Each list | Shared timer | low | no | agent |

## Assumptions

None. The comparison below measures decoded answers, not browser paint.

## Carried constraints

- **C1:** Signals cannot move a pending deadline or start obsolete work. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Spread live reads

## Diagrams (FULL)

```mermaid
stateDiagram-v2
  Idle --> Waiting: first wake
  Waiting --> Waiting: keep deadline
  Waiting --> Due: expiry or earlier pull
  Due --> Idle: drain takes work
  Due --> Busy: refusal
  Busy --> Due: retry
  Waiting --> Idle: invalidate
  Busy --> Idle: invalidate
```

```mermaid
sequenceDiagram
  participant S as Stream
  participant C as Controller
  participant R as Reader
  C->>R: Current read
  S->>C: Wake during read
  C->>C: Deadline expires, mark due
  R-->>C: Current answer
  C->>R: One follow-up from new cursor
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Wake deadline | Each controller | First signal to expiry | Earlier pull, disconnect, stop or incident edit | Its timer |
| Due work | Each drain | Until consumed | View reset | A `_pullAgain`, I `_due` |
| Busy retry | I | Refusal to retry | Disconnect, stop or edit | `_busy` and `_retry` |

## Failure & Visibility (FULL)

| Failure | Effect | Recovery | Retry safe? | Reader sees |
|---|---|---|---|---|
| Busy | Keep current work | Same pump after spread | Read only | Previous rows or loading |
| Transport | Cancel wake and busy | Existing backoff and check | Yes | Offline then recovery |
| Access ends | Stop both | New authorized pair only | No old retry | Existing session or access view |
| Other failure | No invented success | Existing safety tick or Try now | Yes | Existing Error or stale time |

Keep the 30-second delayed indicator tied to success, not signals (A:202-217, I:364-378). A first incident read without a window cannot show Delayed.

## Resource Bounds (FULL)

| Work | Bound | At limit | Timeout | At 10 or 100 times the load |
|---|---|---|---|---|
| Per list | One wake, one due bit, one running read | Merge work | Chosen wait, no new read timeout | Same state, more skipped intermediate versions |
| Per API | Two incident reads including members | Busy, no queue | Two seconds, slot through cleanup | Longer gaps, no fairness guarantee |

See `correlia_server/lib/src/console/incident_read_budget.dart:7-35,70-88` and `endpoints/incident_console_endpoint.dart:12-78` under the same source root.

## Flow & State Gaps (FULL)

- On a current wake confirm transport immediately. Ignore offline or invalid queries. While waiting ignore further signals. During a call start the same wait. If it expires first, mark work due once. If the answer wins, keep the deadline. Feed continuation, replacement and rejected cursor recovery still run directly (A:243-313, I:392-423,449-469,521-546). Clear a timer before calling `pull`. Never capture the old query.
- Sign-in and first load have no wait. Try now calls `pull` directly (`alert_list_page.dart:250-251`, `incident_list_page.dart:802-803`). An explicit pull or the ten-second tick consumes a pending wake. Do not shift ticks, off-tab checks, panel refresh, partial refills or every third Alerts snapshot (A:108-130, I:254-272,351-363). A tick marks work due even under busy, without opening another slot.
- On a busy list, member or refresh, keep the requeued work (I:530-536,696-703,872-879). Convert any pending wake to `_due`, cancel it and arm the one busy retry for 500 ms plus a fresh draw. While busy, a wake sets `_due` only. Resume `_pump`, preserving detail turns. Do not add a list read for a member refusal alone.
- On a changed incident choice, including Back, sort or invalid input, cancel wake and only the busy form of `_retry`, clear busy and use `show` and `_forget` (I:222-252). Ignore unchanged choices. Read the newest valid query behind any active call. While offline or checking identity, update the choice but keep the connection retry and wait for confirmation. Local Alerts filtering makes no request and leaves its timer alone (`alert_list_page.dart:61-69`).
- On disconnect cancel the wake and preserve normal backoff. Recovery pulls directly after any required identity check. Incidents takes a snapshot, Alerts resumes unless replacement is due (I:316-348, A:161-201,256-280). Reject old epochs and edits. On sign-out, denial, stamp replacement or disposal cancel both lists' waits and retries synchronously. Keep enabled and generation checks through completion (A:219-250,341-356, I:425-434,890-925, `console_session.dart:192-210,235-241`, `correlia_flutter/lib/main.dart:401-463`). Reload starts a new pair.

### Later search integration

At `5553fde6`, `incident-search-and-times/tasks.md` 2.1 to 2.3 touch the shell tests, incident tests and answer checks in I. Keep the new cancellation on applied text or time changes, never on a draft. Preserve revision, stamp and mixed-version checks, SG10/11 safety reads and SG18 recovery and Try now. Its design's fixed 500 ms retry or wake and capacity example will be stale. Task 5.2 must compare equal controls with the then-current schedule, separately from its old 0 to 50 ms probe. No planned Alerts controller edit there. The checked-in design calls itself a draft despite the brief's approval label. No search files change here.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason | Reconsider if |
|---|---|---|---|
| Random first deadline and cancellation | Yes | Fixed deadlines collide and survive edits | Calls no longer follow broadcasts |
| Busy spread with same draw | Yes | Fixed retries repeat collisions | Server supplies retry timing |
| New scheduler, queue or retry policy | No | Existing drains serialize work | Admission contract changes |

## Risks / Trade-offs

The owner chooses the maximum before build. Record the chosen value in the delta and test both endpoints. The coordinator runs the independent design review, at most two rounds. No review verdict or approval is implied here.

One PR, six tasks in two groups, one changed spec, no new capability. Estimate additions plus deletions from 1,284 controller lines, 1,353 controller test lines and 22 wake sites in five widget files. Allow 100 controller lines, 230 controller test lines, 90 widget and helper lines, one change note and zero generated lines. About 270 planning lines plus 30 evidence lines. At 31 to 35 bytes per source line plus Markdown, context and headers, budget 50 kB of diff and 20,000 review tokens including the plan.

## ADRs

- **In force, constraining this change:** 0003, 0017, 0048 and 0058. Preserve streams, cursors, access and regular replacements.
- **To record during apply:** none. Scheduling stays inside the console.
