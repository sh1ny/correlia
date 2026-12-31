# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| operator-console → Live alert list | New alert appears live | `correlia_flutter/test/alert_list_page_test.dart` | `new_alert_appears_live` | green |
| operator-console → Live alert list | Resolved alert leaves the list | `correlia_flutter/test/alert_list_page_test.dart` | `resolved_alert_leaves_the_list` | green |
| operator-console → Live alert list | Wake-up stream silent | `correlia_flutter/test/alert_feed_controller_test.dart` | `wake_up_stream_silent` | green |
| operator-console → Spread live reads | SR1 Signals keep coming | `correlia_flutter/test/alert_feed_controller_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SR1 Signals keep coming` | red |
| operator-console → Spread live reads | SR2 Earlier work wins | `correlia_flutter/test/alert_feed_controller_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SR2 Earlier work wins` | red |
| operator-console → Spread live reads | SR3 A view ends or loses contact | `correlia_flutter/test/console_shell_test.dart`, `correlia_flutter/test/alert_feed_controller_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SR3 A view ends or loses contact` | red |
| operator-console → Spread live reads | SR4 Another choice | `correlia_flutter/test/incident_feed_controller_test.dart` | `SR4 Another choice` | red |
| operator-console → Spread live reads | SR5 Busy is not a new wake | `correlia_flutter/test/incident_feed_controller_test.dart` | `SR5 Busy is not a new wake` | red |

Maximum 1,000 ms, item 782, 2026-12-31: "Correlia: how long may a console wait, at most, before it reads after a change? -> Up to one second (recommended)" This map assumes D2 option A. Settle D2 and update the map before plan and build approval. Use `console_fakes.dart:88-125`, existing fake APIs, one injected clock, scripted draws and completers. Assert order, calls and cursor values, never elapsed time. Run affected Flutter files serially through mise, one process at a time.

## 1. Spread both lists

- [ ] 1.1 Start SR1 to SR3 red in both controllers. Drive zero and maximum, repeated wakes before and during a call, both completion orders, sustained signals, sign-in, Try now, a safety tick and due replacements. Exercise disconnect, recovery, disposal, sign-out, denial and stamp reset with pending timers and late replies.
- [ ] 1.2 Start SR4 and SR5 red. Cover filter, sort, invalid address, A/B/A, offline edits during recheck, busy before and after a wake, repeated busy, member and refresh retries, ticks and invalidation. Check retry draws of 0 and 1,000 ms without a fixed delay. Extend UI33 and IQ15/17 rather than duplicating setup. For SR3 break the Alerts stream after a wake has queued another read, then complete the stale reply before recheck and assert no new call.
- [ ] 1.3 Implement C1 in both controllers and record it in `specs/operator-console/spec.md` under Spread live reads. Keep one draw per wait, the normal drains and all direct paths in design.md. Pass the controller cases.
- [ ] 1.4 Exercise SR3 through the shell. Adapt only affected wake drivers in `alert_list_page`, `console_shell`, `console_source_display`, `incident_console` and `incident_namespace` tests. Pick the wait by its registration, never by its duration, and let no result depend on the drawn value. Run these and both controller files, including all carried cases. Turn passing rows green.

## 2. Document and measure

- [ ] 2.1 Add one line to `changes/0.2.0.md` about the possible wait for a live update and fewer simultaneous requests. No release or version edit.
- [ ] 2.2 [evidence] After the gaming and memory checks, repeat the design comparison with the built scheduling on isolated synthetic data. Wake 100 open consoles together. Put main and new commit-to-row p50, p95 and max, attempts, refusals, combined signals, oldest lists and missed answers side by side. Include the archived six-tick results separately, method, differences and cleanup. Start from correlia_server/test/load/team_scope_load_test.dart in its full size at 2,000 firing alerts. Raise the version of one visible incident and one visible alert in one transaction with their two activity rows. Drive the real controllers through the generated client if a plain test in correlia_flutter can do so, otherwise say in the evidence that the schedule is a copy. Run main and the build in the same session. Put the driver's scheduling code and the change statement into the evidence. No speed gate in CI → evidence/load.md
