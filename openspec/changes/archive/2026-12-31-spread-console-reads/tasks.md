# Tasks

Item 782, 2026-12-31: "Correlia: approve the plan for the console reads and build it, with only Incidents waiting? -> Build it, only Incidents waits (recommended)"

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| operator-console → Spread live reads | SR1 Signals keep coming | `correlia_flutter/test/incident_feed_controller_test.dart` | `SR1 Signals keep coming` | green |
| operator-console → Spread live reads | SR2 Earlier work wins | `correlia_flutter/test/incident_feed_controller_test.dart` | `SR2 Earlier work wins` | green |
| operator-console → Spread live reads | SR3 A view ends or loses contact | `correlia_flutter/test/console_shell_test.dart`, `correlia_flutter/test/alert_feed_controller_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SR3 A view ends or loses contact` | green |
| operator-console → Spread live reads | SR4 Another choice | `correlia_flutter/test/incident_feed_controller_test.dart` | `SR4 Another choice` | green |
| operator-console → Spread live reads | SR5 Busy is not a new wake | `correlia_flutter/test/incident_feed_controller_test.dart` | `SR5 Busy is not a new wake` | green |

Maximum 1,000 ms, item 782, 2026-12-31: "Correlia: how long may a console wait, at most, before it reads after a change? -> Up to one second (recommended)" Use `console_fakes.dart:88-125`, existing fake APIs, one injected clock, scripted draws and completers. Assert order, calls and cursor values, never elapsed time. Run affected Flutter files serially through mise, one process at a time.

## 1. Spread incident reads

- [x] 1.1 Start SR1 to SR3 red in the incident controller tests. Drive zero and maximum, repeated wakes before and during a call, both completion orders, sustained signals, sign-in, Try now, and a safety tick. Exercise disconnect, recovery, disposal, sign-out, denial and stamp reset with pending timers and late replies.
- [x] 1.2 Start SR4 and SR5 red. Cover filter, sort, invalid address, A/B/A, offline edits during recheck, busy before and after a wake, repeated busy, member and refresh retries, ticks and invalidation. Check retry draws of 0 and 1,000 ms without a fixed delay. Extend UI33 and IQ15/17 rather than duplicating setup. For SR3 break the Alerts stream after a wake has queued another read, then complete the stale reply before recheck and assert no new call.
- [x] 1.3 Implement C1 under Spread live reads in `specs/operator-console/spec.md`. Keep the draw private to Incidents, one per wake deadline or busy retry. In Alerts only clear `_pullAgain` on stream loss. Preserve immediate Alerts reads and both normal drains. Pass the controller cases.
- [x] 1.4 Exercise SR3 through the shell. Adapt only incident wake drivers in `console_shell` and `incident_console` tests. Pick the wait by its registration, never by its duration, and let no result depend on the drawn value. Run these and both controller test files. Turn passing rows green.

## 2. Document and measure

- [x] 2.1 Add one line to `changes/0.2.0.md` about the random wait for an incident update and fewer simultaneous requests. No release or version edit.
- [x] 2.2 [evidence] After the gaming and memory checks, repeat the design comparison with the built scheduling on isolated synthetic data. Wake 100 open consoles together. Alerts reads at once on both main and the build. Compare main's fixed incident timing with the build's independent wake and retry draws. Put main and new commit-to-row p50, p95 and max, attempts, refusals, combined signals, oldest lists and missed answers side by side. Include the archived six-tick results separately, method, differences and cleanup. Start from correlia_server/test/load/team_scope_load_test.dart in its full size at 2,000 firing alerts. Raise the version of one visible incident and one visible alert in one transaction with their two activity rows. Drive the real controllers through the generated client if a plain test in correlia_flutter can do so, otherwise say in the evidence that the schedule is a copy. Run main and the build in the same session. Put the driver's scheduling code and the change statement into the evidence. No speed gate in CI → evidence/load.md
