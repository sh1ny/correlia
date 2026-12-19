# Review

## Metadata

- **Round:** 26
- **Prior round:** 25 (APPROVE_WITH_CHANGES, changes re-checked `yes`). This full review follows the owner's test-only deadline amendment to D9, D12 and task 3.12.
- **Reviewer:** cross-model CLI (Claude, claude-opus-5-5)
- **Reviewed:** `proposal.md`, the full `design.md` (Triage through ADRs, with Assumptions and Carried constraints), the five spec deltas, `tasks.md` (groups 1–16, with 3.5 and 3.12 read closely), the prior `review.md` and `openspec/architecture.md`. I re-read these cited sources for the amendment: `correlia_server/test/plugin/plugin_supervision_test.dart:320-510` and `:852-865`; `correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:35-170`; `correlia_server/lib/src/plugin/plugin_host.dart:195-555`; `correlia_server/lib/src/plugin/output_plugin_connection.dart:225-465`; `correlia_server/lib/src/plugin/plugin_supervisor.dart:40-99` and `:320-430`; `correlia_server/lib/src/plugin/supervision_policy.dart`; `mise.toml:50-84`. All are tracked regular files.
- **Re-check of round 26 fixes:** I read `design.md` D9, D12 (`:1109-1267`), the Decision summary (`:1284-1309`) and C63 (`:1375-1380`), and `tasks.md` 3.5 (`:249`) and 3.12 (`:256`). This re-check covers only the round 26 Required Changes and Suggestions. It is not a new review.

## Findings

### Critical (blocking)

None.

### Moderate

**M1: The four stalled supervision tests can still end on the 10-second connection cap or the supervisor's own budget, not on the new trigger.**

D12's "Supervisor test deadlines" paragraph and task 3.12 replace the shared three-second `startTimeout` (`plugin_supervision_test.dart:423-426`) with explicit handshake and `Configure` triggers. They do not say what start budget these four cases run under. Two time limits stay active:

- **The connection cap.** `OutputPluginConnection.start` caps its deadline at 10 seconds whatever the caller passes (`output_plugin_connection.dart:235-237`). It applies that deadline to the outer wait (`:265`) and to the `Configure` call (`:299`).
- **The supervisor's budget.** The supervisor checks `durations.startTimeout` again after the connection starts (`plugin_supervisor.dart:368-371`), and `SupervisionDurations` defaults to 10 seconds (`supervision_policy.dart:10`).

`connectionDeadlinesForTest` would lift the connection cap. But task 3.5 applies it only to "every new positive launch test", and D12 lists only the positive cases. These four cases are existing negative ones.

The new precondition is slow. The test waits for the PID marker, then for `waitForStoppedThreads`, which is a busy loop of up to 15 seconds (`plugin_supervision_test.dart:852-865`). On a slow runner that wait can outlast the 10-second cap. The start then fails on the cap before the trigger fires. That is the timing-dependent outcome the amendment exists to remove. It also breaks D12's own rule: "A timeout outcome in any test is reached through an explicit trigger, never by waiting for a cap". It can also skip the `Configure` stall entirely, so the marker never appears.

**Fixed.** `design.md:1233-1237` now has the four cases set `startTimeout` and both `connectionDeadlinesForTest` values to two minutes. It names the supervisor's start budget (`plugin_supervisor.dart:368-371`) and the connection cap (`output_plugin_connection.dart:235-237`) as hang guards only, says a guard firing fails the test, and requires the tests to verify that the trigger caused the failure. `tasks.md:249` (3.5) extends the generous guards to "the four stalls in 3.12". `tasks.md:256` (3.12) sets the two-minute values and asserts "that the trigger, never a cap, caused each `plugin_start_timeout`". The wording differs from the text required in round 26, but the meaning is the same.

**M2: The test-only supervisor deadline controls have no carried constraint.**

D12 adds two test-only controls: `connectionDeadlinesForTest` and a startup trigger that ends the core's handshake read, its outer wait or the pending `Configure` call. Production must ignore both and keep the 10-second start and 2-second health caps (`output_plugin_connection.dart:235-237`, `:453-455`). D12 also sets a test rule: timeout outcomes come from a trigger fired after the fixture reached the stalled stage.

C31 covers only conformance negative tests (destination `ConformanceTriggers`), and C6 covers only conformance deadlines. Two future changes could break this without any doc comment warning against it:

- honouring either control outside test mode, which removes the production caps;
- going back to a wall-clock `startTimeout` in a supervision test.

**Fixed.** `design.md:1375-1380` adds C63 with this content: test mode only, production keeps the 10-second and 2-second caps, the trigger fires after the PID marker and stopped threads are observed, and the test never relies on a cap or wall-clock `startTimeout`. Kind: invariant. Destination: `PluginSupervisor.connectionDeadlinesForTest`. D12 cites it at `design.md:1240`. `tasks.md:249` (3.5) adds "Write C63 as the doc comment of `connectionDeadlinesForTest`" before "Verify:". One small point, which does not block: C63 comes before C1 in `## Carried constraints` instead of after the highest existing number.

### Suggestions

**S1: Make the triggered failure class deterministic.**

`startup_failure_before_shutdown_preserves_status_class` accepts `anyOf('plugin_start_timeout', 'plugin_handshake_error')` (`plugin_supervision_test.dart:483-487`). Today's outcome depends on which wait expires first:

- the outer `starting.timeout` gives a `TimeoutException`, classified `plugin_start_timeout`;
- the core's handshake read gives a `PluginStartupException`, classified `plugin_handshake_error` (`output_plugin_connection.dart:416-423`).

The new trigger ends both. D12 could say which one it ends first, and 3.12 could then assert that single class. Otherwise the race survives the deterministic trigger.

**Fixed.** `design.md:1238-1240` now says that for a stalled handshake the trigger ends the outer wait first with `plugin_start_timeout` and then releases the handshake read. For a stalled `Configure` it ends the pending call with `plugin_start_timeout`. `tasks.md:256` asserts `plugin_start_timeout` for each case.

**S2: Lengthen the stopped-thread wait to the hang guard.**

`waitForStoppedThreads` has a fixed 15-second wall-clock limit and spins without yielding. After this amendment, all four cases block on it before firing the trigger. Setting it to the two-minute hang guard used elsewhere (D10), with a short delay per poll, would make it a pure hang guard, as task 3.12 says real time should be.

**Fixed.** `design.md:1237-1238` has the tests "poll for stopped threads with a yield and the same generous guard, instead of the 15-second limit". `tasks.md:256` adds "Yield between stopped-thread checks and use a two-minute hang guard". The D12 row of the Decision summary (`design.md:1308`) reflects the two-minute hang guards.

## Verdict

The amendment's citations check out. The four launching modes share the three-second limit (`:358-361`, `:423-426`). `startup-status` waits for backoff and never checks for stopped threads (`:473-492`). The fixture writes its PID marker and stops itself in `Configure` (`main.go:48-53`) or before its handshake (`main.go:155-163`). `stopWithGrace` is serialized behind `start` (`plugin_host.dart:234-238`, `:493`). That supports the claim that ending only the outer wait leaves cleanup waiting for the serialized start (`:241-252`, `:385-387`, `:448-475`; `output_plugin_connection.dart:391-422`). The rest of the design is unchanged since round 25, and I found no new contradiction with the specs or the in-force ADRs. The two Moderate findings above are gaps in the amendment's own budget and constraint wording.

Re-check: all three Required Changes and both Suggestions are applied (see the citations under each finding). D9 has no text that conflicts with the changes.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In `design.md` D12, in the "Supervisor test deadlines" paragraph, insert this sentence after "Only then does the test fire the deadline.": "These four cases set a two-minute `startTimeout` and pass two-minute `connectionDeadlinesForTest` values, so neither the supervisor's start budget (`plugin_supervisor.dart:368-371`) nor the connection's 10-second cap (`output_plugin_connection.dart:235-237`) can end the start before the trigger fires; the trigger is the only way their start fails." — **Applied** (reworded with the same meaning), `design.md:1233-1237`.
2. In `tasks.md` task 3.12, after "replace the shared three-second timeout with D12's explicit handshake and `Configure` triggers", add: ", run the four cases with a two-minute `startTimeout` and 3.5's `connectionDeadlinesForTest` set to two minutes, and assert that each recorded failure came from the trigger, not from a cap". — **Applied** (reworded with the same meaning), `tasks.md:256`.
3. In `design.md` `## Carried constraints`, add: "**C63:** The supervisor's `connectionDeadlinesForTest` and its startup-deadline trigger act only in test mode; production keeps the 10-second start and 2-second health caps of `OutputPluginConnection`. A supervision test reaches a start-timeout outcome only by firing the trigger after it has observed the fixture's stalled stage (PID marker and stopped threads), never by waiting for a cap or a wall-clock `startTimeout`. Kind: invariant. Destination: doc comment: `correlia_server/lib/src/plugin/plugin_supervisor.dart` `PluginSupervisor.connectionDeadlinesForTest`". In `tasks.md` task 3.5, add "write C63 as the doc comment of `connectionDeadlinesForTest`" before "Verify:". — **Applied**, `design.md:1375-1380` and `tasks.md:249`.

CHANGES_APPLIED: yes

## Rebuttals

- **M1:** fixed (`design.md:1233-1237`; `tasks.md:249`, `:256`).
- **M2:** fixed (`design.md:1375-1380`, `:1240`; `tasks.md:249`).
- **S1:** fixed (`design.md:1238-1240`; `tasks.md:256`).
- **S2:** fixed (`design.md:1237-1238`; `tasks.md:256`).