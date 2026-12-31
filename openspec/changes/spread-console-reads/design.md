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

The owner chose **1,000 ms** on item 782, 2026-12-31: "Correlia: how long may a console wait, at most, before it reads after a change? -> Up to one second (recommended)" On a quiet server the incident wait still averages 500 ms. One run per case cannot rank 500, 1,000 and 2,000 ms for Incidents. The owner has not chosen whether Alerts waits.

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

The table used 500 ms plus a draw for the retry. The build uses the draw alone, because a refused first load or opened incident would otherwise wait up to 1,500 ms instead of 500. Task 2.2 measures this version.

## Decisions

### D1: Each list owns its wait

- **Choice:** Reuse `TimerFactory`, the injected clocks and I's `_wake ??=` pattern (A:10-28, I:110-131,285-288). Add one nullable timer to Alerts. Share only the draw calculation beside `TimerFactory`, which I already imports at line 7. Inject `nextInt` per controller. Default to Dart `Random().nextInt` bound once. Draw `nextInt(maxMs + 1)` once per deadline, even for zero. No new package.
- **Rejected:** A common timer would couple unrelated arrivals, edits and recovery. Debouncing from the last signal could starve a list. A delayed future cannot cancel its callback. The SDK covers the job. See [cancel](https://api.dart.dev/dart-async/Timer/cancel.html), [nextInt](https://api.dart.dev/dart-math/Random/nextInt.html) and Flutter's [fake time](https://api.flutter.dev/flutter/flutter_test/WidgetTester/pump.html). No scheduling package in `correlia_flutter/pubspec.yaml:28-51`.
- **Reversal cost:** low
- **Important:** no, local ownership only.
- **Chosen by:** agent

The following is the reviewer's original recommendation, before the paired trials. The measurements below supersede its rationale. The choice remains open.

### D2: Alerts waits too

- **Choice:** Open, with the owner. Recommended: yes, as issue #190 suggests.
- **Rejected:** Incidents only. The server never refused an alert read, and alerts would stay as fast as today. About a third less code and tests. Incident reads would then overlap the alert burst, which was not measured.
- **Reversal cost:** low
- **Important:** yes, new alerts appear up to the maximum later.
- **Chosen by:** open

#### Paired trials after review

Recommend **B, only Incidents waits**. A waits on both lists. B made alerts available sooner in every run. The slowest incident updates and longest incident gaps overlap at both loads. At 30, A had slightly earlier median incidents and fewer refusals in both pairs. At 100 the incident ranges overlap, including refusals. The runs do not establish an incident tail advantage for either option.

Same fixture and cutoff as above, fresh private cluster, one process and viewer, ten-second checks aligned. Run A then B three times at 100 consoles and twice at 30, with paired seeds 4831, 4932 and 5033 as applicable. Both variants draw 0 to 1,000 ms for each incident wake and independently for each retry, no fixed part. No missing final versions. The 100-console runs ended before the first check. Aligned checks add collisions at 30. These runs compare Alerts timing, not the retry alone.

Each cell gives the median across runs and the low to high range. Times are milliseconds to decoded rows. Gap includes the quiet tail through cutoff. Busy is the percentage refused per run.

| Consoles | Option | List | Median | p95 | Slowest | Gap | Busy % |
|---|---|---|---|---|---|---|---|
| 100 | A | Incidents | 2039 (1869–2497) | 3295 (3170–3906) | 4041 (3423–4596) | 4144 (3523–4697) | 68.5 (62.4–72.8) |
| 100 | B | Incidents | 1856 (1306–1966) | 3139 (2535–3379) | 3586 (3049–4055) | 3687 (3149–4156) | 59.3 (58.0–67.7) |
| 100 | A | Alerts | 984 (883–1012) | 1409 (1142–1453) | 1446 (1181–1465) | 3888 (2961–4184) | 0.0 (0.0–0.0) |
| 100 | B | Alerts | 620 (211–717) | 623 (261–720) | 625 (274–729) | 2979 (2892–3610) | 0.0 (0.0–0.0) |
| 30 | A | Incidents | 715 (706–724) | 1799 (1759–1839) | 4285 (3473–5097) | 4877 (4135–5619) | 28.5 (28.0–28.9) |
| 30 | B | Incidents | 757 (740–775) | 1971 (1835–2107) | 4352 (4177–4526) | 4816 (4590–5042) | 34.0 (30.1–37.9) |
| 30 | A | Alerts | 636 (635–637) | 1259 (1247–1272) | 1538 (1534–1541) | 2028 (2021–2035) | 0.0 (0.0–0.0) |
| 30 | B | Alerts | 364 (339–389) | 595 (570–620) | 665 (613–717) | 1420 (1112–1727) | 0.0 (0.0–0.0) |

D1 and the delta describe A until the owner decides. For B, keep the draw private to Incidents. Omit the Alerts timer, the Live alert list modification and Alerts wake-wait tests. Keep the Alerts offline fix and SR3 in both options. Only the incident sites in `console_shell` and `incident_console` need widget timing changes for B.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Order | Before search | After | low | yes | user |
| S2 | Maximum | 1,000 ms | 500 or 2,000 ms | low | yes | user |
| D1 | Timer owner | Each list | Shared timer | low | no | agent |
| D2 | Wait on Alerts | Open | Open | low | yes | open |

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
- On a busy list, member or refresh, keep the requeued work (I:530-536,696-703,872-879). Convert any pending wake to `_due`, cancel it and arm the one busy retry for a fresh draw from the same range, without a fixed part. While busy, a wake sets `_due` only. Resume `_pump`, preserving detail turns. Do not add a list read for a member refusal alone.
- On a changed incident choice, including Back, sort or invalid input, cancel wake and only the busy form of `_retry`, clear busy and use `show` and `_forget` (I:222-252). Ignore unchanged choices. Read the newest valid query behind any active call. While offline or checking identity, update the choice but keep the connection retry and wait for confirmation. Local Alerts filtering makes no request and leaves its timer alone (`alert_list_page.dart:61-69`).
- On disconnect cancel the wake and preserve normal backoff. In Alerts also clear _pullAgain in _lostStream, so that an old reply cannot start a read while offline (A:165-170,250-253). Recovery pulls anyway. Recovery pulls directly after any required identity check. Incidents takes a snapshot, Alerts resumes unless replacement is due (I:316-348, A:161-201,256-280). Reject old epochs and edits. On sign-out, denial, stamp replacement or disposal cancel both lists' waits and retries synchronously. Keep enabled and generation checks through completion (A:219-250,341-356, I:425-434,890-925, `console_session.dart:192-210,235-241`, `correlia_flutter/lib/main.dart:401-463`). Reload starts a new pair.

### Later search integration

At `5553fde6`, `incident-search-and-times/tasks.md` 2.1 to 2.3 touch the shell tests, incident tests and answer checks in I. Keep the new cancellation on applied text or time changes, never on a draft. Preserve revision, stamp and mixed-version checks, SG10/11 safety reads and SG18 recovery and Try now. Its design's fixed 500 ms retry or wake and capacity example will be stale. Task 5.2 must compare equal controls with the then-current schedule, separately from its old 0 to 50 ms probe. No planned Alerts controller edit there. The checked-in design calls itself a draft despite the brief's approval label. No search files change here.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason | Reconsider if |
|---|---|---|---|
| Random first deadline and cancellation | Yes | Fixed deadlines collide and survive edits | Calls no longer follow broadcasts |
| Busy spread with same draw | Yes | Fixed retries repeat collisions | Server supplies retry timing |
| New scheduler, queue or retry policy | No | Existing drains serialize work | Admission contract changes |

## Risks / Trade-offs

The owner decides D2 with plan approval. The coordinator's first review found no blockers. A first load, Try now or an opened incident can still encounter busy. A retry now averages 500 ms but can take up to 500 ms longer than today's fixed wait per refusal. No build approval yet.

One PR, six tasks in two groups, one changed spec, one change note and zero generated lines. Estimate additions plus deletions from 1,284 controller lines, 1,353 controller test lines and 22 widget wake sites, eight for Incidents. A needs about 105 controller lines and 340 test lines (250 controller, 90 widget and helper). B needs 75 and 225 (180 controller, 45 widget and helper). Allow about 320 planning lines for A or 295 for B, plus 120 evidence lines including the driver. At 31 to 35 bytes per source line plus Markdown, context and headers, allow 65 kB and 25,000 review tokens for A, 55 kB and 22,000 for B.

## ADRs

- **In force, constraining this change:** 0003, 0017, 0048 and 0058. Preserve streams, cursors, access and regular replacements.
- **To record during apply:** none. Scheduling stays inside the console.
