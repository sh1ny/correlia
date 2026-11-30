# Review

## Metadata

- **Round:** 2
- **Prior round:** 1
- **Scope:** I rechecked only the six Required Changes from round 1. I read `review.md` and `design.md`, plus these source ranges:
  - `correlia_server/lib/src/state/tombstone_sweep.dart:1-185`
  - `correlia_server/lib/src/ingest/icinga2/stream/supervisor.dart:82-329`
  - `correlia_server/lib/src/ingest/icinga2/stream/database.dart:60-110`
  - `correlia_server/test/db/icinga2_stream_stop_test.dart:1-200,420-521,755-834`
  - `correlia_server/test/support/icinga2_pipeline.dart:30-47`
  - `correlia_server/test/db/icinga2_stream_live_backpressure_test.dart:328-339`
  - the destination grammar in `openspec/schemas/specwright/schema.yaml:313`
- I wrote no files.

## Dispositions

**1. (M1) D2 says which deadline mechanisms the hook turns off: Satisfied, with a different mechanism that is stated in enough detail.**
- **What the design does:** when `beforeCommit` is set and there is no cutoff-lock hook, the sweep starts with the fixture owning the timing. It skips all three deadlines named in round 1:
  - the elapsed-time budget (`tombstone_sweep.dart:34-35`);
  - the per-statement `SET LOCAL` limits (`:44-48`);
  - the outer `work.timeout` (`:159-165`).
- **Why the dropped limits are safe:** round 1 worried that statements would fall back to the driver's hidden two-second default query timeout. The design closes that gap by opening the fixture's connection with `_blockedQueryTimeout`, which is 10 minutes (`icinga2_stream_stop_test.dart:29`). `StreamDatabaseEndpoint.open` accepts a `queryTimeout:` argument for this (`database.dart:61-69`).
- **Why the idle timeout is disabled:** `open` sets `idle_in_transaction_session_timeout='5s'` (`database.dart:78`), so turning it off on that one connection is needed and possible. The `SET LOCAL '5s'` inside `runStreamWrite` applies only to the prune transactions (`:107`), not to the sweep's transaction.
- **The predicate differs from round 1's text:** it is `beforeCommit != null && beforeCutoffLockForTest == null`, not `beforeCommit != null` alone. The design handles both other cases explicitly: when both hooks are set, the cutoff-lock behaviour is kept; when neither is set, all three deadlines stay. No caller passes both hooks.
- **No leak into production:** the only `TombstoneSweep` caller that passes `beforeCommit` is `supervisor.dart:231`. That value comes through the test-mode gate at `supervisor.dart:114`, and the only user is `stop_test:183`. The `beforeCommit` in the backpressure test belongs to a different class (the admission writer).

**2. (M2) Narrow the claim about the regression test: Satisfied.**
- The citation is now `icinga2_stream_stop_test.dart:759-830`, which I checked: the test starts at `:759`.
- The claim is narrowed to "installs the outer one-second timer and returns zero while the cutoff lock is held". That matches `:817-819`.
- The design says outright that the test does not exercise the elapsed-budget branch.
- It also says that branch is unchanged when neither hook is supplied. That is the right wording for the revised predicate.

**3. (M3) Fix the fixture shape: Satisfied, using a dedicated supervisor (the alternative M3 allowed).**
- **Callbacks before start:** `afterRevisionPassForTest` and teardown are registered before `start()`. That works because `start()` is the only thing that schedules a pass (`supervisor.dart:179-191`).
- **Readiness wait:** a `Future.any` of hook entry and pass end means a pass that ends before pre-commit fails the wait, so the test no longer hangs.
- **Empty targets:** with an empty target list and no HTTP fixture, the available-source query returns nothing, because `clearPipelineTables` truncates `ingest_source` (`icinga2_pipeline.dart:41`).
- **Joining the pass works:** after the `finally` releases the hook, the commit fails on the force-closed connection. `on Object` swallows that error while stopping (`supervisor.dart:244-245`). Then `whenComplete` fires `_afterRevisionPass` (`:187-190`), so the awaited pass-ended future resolves.

**4. (M4) Record the `_StopTimers` assumption: Satisfied, by taking the fallback that round 1 itself named.**
- The test now calls and awaits `stop()` directly, without `_StopTimers`. That removes the premise behind A1, so `## Assumptions: None.` is accurate.
- With no workers, `stop()` waits on `Future.wait([])` (`supervisor.dart:314-316`), so no captured timer can stall it.

**5. (M5) Carry the owner's constraints and the ordering rule forward: Satisfied.**
- C2 (no longer production timeouts, no retries) and C3 (check lock release and rollback while the hook is held) are both listed. Both name the `stop_cancels_a_live_reclamation_pass` destination.
- The author used `doc comment:` where round 1 asked for `test comment:`. That is correct: `schema.yaml:313` only allows the `doc comment:` destination type, so round 1's wording would not have been valid.
- C3 leaves out round 1's "released only in `finally`" clause. Flow & State Gaps (`design.md:104`) still states it, and "while the test still holds the hook" keeps the ordering rule that matters.

**6. (S-b) Name the rollback evidence: Satisfied.**
- The design asserts `cutoff::text = '-infinity'` while the hook is held.
- It cites `icinga2_pipeline.dart:36-45`, which covers the reset at `:44`.
- It says the unchanged cursor is not evidence of rollback.

## Notes for the tasks (not required changes)

- **The row check after stop must wait.** `stop()` does not await `_forceClose` (`supervisor.dart:313`), so the backend may still hold the row lock when `stop()` returns. After stop, take the cutoff row with a waiting `FOR UPDATE ... timeout: _blockedQueryTimeout`, as the old test did at `:513-516`, not with `NOWAIT`.
- **Set `runMode: 'test'` on the dedicated supervisor.** Without it, the hooks are silently nulled (`supervisor.dart:110-132`). The `Future.any` would then fail cleanly, but only with a vague message.
- **Guard the pass-ended completer** with `isCompleted`. The periodic timer (`supervisor.dart:181`) could otherwise complete it a second time if a pass runs before stop.
- **Optionally** add "the hook is released only in `finally`" to C3's text, so the comment it ends up in carries that rule too.

## Verdict

All six round-1 edits are in the design. The changes the author chose instead (a different timing predicate, a dedicated supervisor, and awaiting stop directly) hold up against the code.

VERDICT: APPROVE_WITH_CHANGES

CHANGES_APPLIED: yes