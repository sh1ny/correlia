# Review

## Metadata

- **Round:** 3
- **Prior rounds:**
  - Round 1: FULL design, `APPROVE_WITH_CHANGES`, six Required Changes.
  - Round 2: all six re-checked and marked applied (`CHANGES_APPLIED: yes`), still `APPROVE_WITH_CHANGES`.
- **Trigger:** KintsugiReview feedback on PR #102.
- **Reviewer:** cross-model Claude CLI through Specwright `review run`.
- **Scope of this round:** only the D1 revision:
  - a fresh two-minute guard for each cleanup wait, replacing the shared teardown budget;
  - runner limits of ten minutes for the lifecycle test and fifteen minutes for the gate tests;
  - the new zero-budget and named pidfd hang tests.

  Not re-opened: the single two-minute proof guard, the approved delta spec, and normal shutdown (C3, the 7 s assertion, bounded grace).
- **Reviewed:**
  - `openspec/changes/plugin-host-death-receipt/{design.md,review.md,proposal.md,tasks.md,specs/external-plugin-host/spec.md}`
  - `correlia_server/test/plugin/support/plugin_host_death_observer.dart`
  - `correlia_server/test/plugin/plugin_host_death_observer_test.dart`
  - `correlia_server/test/plugin/plugin_lifecycle_test.dart`
  - `correlia_server/test/plugin/plugin_gate_test.dart`
  - `correlia_server/test/plugin/support/plugin_gate_report.dart:128-198`
- **Limitation:** shell access was disabled, so I did not read the `git diff`. I judged the revision against round 2's description of the earlier text (`review.md:38-42`).

## Round 2 record

Round 2 found these changes applied:

- **RC1:** the proof budget is clamped to zero and judged on returned poll events.
- **RC2:** a shared two-minute teardown guard replaces the four five-second `_bound` waits.
- **RC3:** a five-minute lifecycle limit and ten-minute limits for gate tests `:55` and `:136`.
- **RC4:** the live guide is corrected under S2.
- **RC5:** ADR and marker citations are fixed.
- **RC6:** C3 is carried as a deliberate gap.

## KintsugiReview feedback (PR #102)

I don't have the PR comments themselves. These findings are reconstructed from `design.md:29`, `design.md:41` and `tasks.md:17`:

1. **Shared cleanup budget starves the child wait.** Under one shared budget, a slow host reap could use up the time left for the pidfd wait on a child that had just been sent SIGKILL. That would report a false cleanup failure, or leave the child unconfirmed.
2. **Runner limits too short.** Separate guards raise the worst-case teardown time, so the round-2 limits of 5 and 10 minutes no longer exceed observer guard time plus the rest of each test.
3. **Missing boundary tests.** Nothing tested that a zero proof budget still accepts an exit that has already happened, or that a poll with no events raises a named hang error instead of a generic proof failure.

## Findings

All three feedback points are addressed. I have no Critical or Moderate findings.

**Fresh guard for each cleanup wait: verified.**
- D1 (`design.md:29`) and the Fixture row in Resource Bounds (`design.md:118`) both say "a separate two-minute guard for each cleanup wait".
- The code matches: `_cleanupHangGuard` (`plugin_host_death_observer.dart:14`) is passed directly to each wait:
  - host reap at `:463-467`;
  - each unreported-child pidfd poll at `:477`;
  - the exact-plugin pidfd poll at `:490`;
  - decoy reap at `:501-505`.
- No shared stopwatch carries over into `finally`, so a slow host reap can no longer use up the wait for the plugin child.
- The proof path still uses one `_HangGuard(_proofHangGuard)` (`:304`) for both receipts, host exit and the pidfd poll (`:306`, `:351-356`). That is unchanged, as intended.

**Runner limits: verified, and the arithmetic holds.**
- Worst case for host death is 2 min of proof plus 2 min for the host reap, then one of the following, plus 2 min for the decoy reap:
  - the plugin pidfd wait (2 min), or
  - the unreported-child loop (2 min per child).

  These two are mutually exclusive. The loop only fills when `pluginIdentity` is still null after `spawned.json` is recovered (`:422-458`), and the plugin branch requires `pluginIdentity != null` (`:485`). The fixture host spawns one child, so the worst case is about 8 min.
- **Lifecycle test:** `plugin_lifecycle_test.dart:39` sets 10 min. That leaves about 2 min for credentials, `mktemp` and launch; the build runs in `setUpAll`.
- **Gate tests:** `plugin_gate_test.dart:55` and `:136` set 15 min. That covers host death plus handshake, TLS, delivery, `observePluginShutdown` (`plugin_gate_report.dart:121-183`) and, at `:136`, `observeDiagnosticSocketRefusal`.
- **Test `:82`:** it correctly stays at 2 min. With TLS failing and no plaintext, it never reaches host death (`plugin_gate_report.dart:133-135`).
- **Docs:** the Runner row (`design.md:119`) and the Test runner row in Failure & Visibility (`design.md:111`) match.

**Zero-budget test: verified.**
- `an expired guard still accepts an observed exit` (`plugin_host_death_observer_test.dart:59-67`) checks three things:
  - `remainingProofWait(2 min, 3 min)` returns `Duration.zero`, not a negative value (which native `poll` would treat as an unbounded wait; `:82-88`);
  - `requireWatchedPidfdObservation` accepts `POLLIN` at that zero budget;
  - `confirmsWatchedPluginExit` accepts it.
- This matches D1's "clamp to zero; judge on returned events" (`design.md:28`).

**Named pidfd hang test: verified.**
- `an empty pidfd poll reports an explicit hang` (`:69-78`) asserts a `TimeoutException` whose duration is the wait budget and whose message contains `pidfd exit`. That matches `requireWatchedPidfdObservation` (`plugin_host_death_observer.dart:97-110`) and D1's "named hang error".
- A poll with events but no `POLLIN` still goes through `confirmsWatchedPluginExit` and fails the proof with a `StateError`, as the spec's "Exit evidence does not confirm the exact child" scenario requires.

**Consistency checks.**
- **Summary row:** D1 in the summary table (`design.md:41`) now rejects a "shared cleanup budget". This agrees with the body.
- **Risks:** "Keep teardown separate so it can still finish when the proof budget is spent" (`design.md:135`) still holds.
- **Unchanged items:** `tasks.md:17` records the feedback round without changing the test map. The delta spec, proposal S1/S2 and C1–C3 are unchanged in substance.

### Suggestions (non-blocking)

1. **Record the arithmetic.** Add the worst-case sum (2 + 2 + 2 + 2 = 8 min, with the unreported-child loop costing 2 min per child) to the Runner row so the next limit change can be checked without reading the code.
2. **Remaining unbounded awaits.** `hostProcess.stdin.close()`, `decoyDrains`, `lines.cancel()` and `stderrDone` (`plugin_host_death_observer.dart:468,506-510`) have no observer guard; the runner limit is their only backstop. This round didn't change them and it is acceptable for test code. A sentence in Failure & Visibility would make it explicit.
3. **Zero-budget test uses no real poll.** The test exercises the pure helpers and never issues a real `poll(fd, 1, 0)` on an exited pidfd. That kernel behaviour is standard, so this is optional.
4. **Possibly stale line ranges (outside this round's scope).** Some observer line ranges in Triage and Context (`design.md:7-12,18`) don't match the current file; for example, pidfd acquisition is now at `:326`. Only `design.md:29` says its range refers to the branch base. Either re-point the ranges or label them "at the branch base".

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.