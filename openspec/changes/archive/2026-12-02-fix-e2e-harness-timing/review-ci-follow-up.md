# Review

## Metadata

- **Round:** 2 of the CI follow-up review. This round re-checks only the two Required Changes from round 1.
- **Prior round:** 1 (`VERDICT: APPROVE_WITH_CHANGES`, `CHANGES_APPLIED: no`). Its only finding was M1: the forced demo collision added a real 60 s startup gate on the first launch.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - `openspec/changes/archive/2026-12-02-fix-e2e-harness-timing/review-ci-follow-up.md`
  - `correlia_server/test/e2e/enrichment_demo_evidence_e2e_test.dart:34-72,166`
  - `openspec/changes/archive/2026-12-02-fix-e2e-harness-timing/design.md:41-43`
  - `correlia_server/test/support/child_server.dart:30-158,160-238,266-290,420-452`
  - Every `readyClock` use under `correlia_server/test/`
- **Applicable skills (same as round 1):** `dart-use-pattern-matching`, `dart-add-unit-test`, `dart-run-static-analysis`, `serverpod-overview`, `serverpod-testing`, `serverpod-database`.
- **Scope limits:**
  - I did not run the test or static analysis. I reviewed the current file contents.
  - `child_server.dart` does not appear in the git status, so it is unchanged from `HEAD`.

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

### Critical (blocking)

None.

### Moderate

None. M1 is resolved.

### Suggestions

None.

**Checks that passed (not findings):**

**Required Change 1: frozen readiness clock (`enrichment_demo_evidence_e2e_test.dart`)**

- **Applied exactly as specified.**
  - The comment and `final readyAt = DateTime.now();` are at `:40-42`, just before `var firstPick = true;` (`:43`).
  - `readyClock: () => readyAt,` follows `database: db,` at `:46-47`.
- **The real startup budget is gone for this test.**
  - The deadline is fixed when the child is constructed: `readyAt + 60 s` (`child_server.dart:46`).
  - `_hasStartupBudget` checks `_readyClock().isBefore(_deadline)` (`:290`). With the clock frozen, that is always `readyAt < readyAt + 60 s`, which is true.
  - So neither the port-pick gate (`:164`) nor the retry condition (`:217`) can expire because of wall time.
- **Nothing can shorten the frozen deadline.**
  - Only `waitUntilReady([timeout])` moves the deadline earlier (`:427-429`).
  - This test calls only `waitForReadyEvent()` (`:69`), which waits on output with `timeout: null` (`:452`) and never touches `_deadline`.
- **The retry cap survives.**
  - `_onExit` still requires `_attempts < 3` together with `!_ready`, `!_stopping` and `isBindFailure(output)` (`child_server.dart:214-218`).
  - `attempts` is still documented as "at most three" (`:298`).
  - The frozen clock removes only the time-based condition. A third bind failure still ends the logical child.
- **The hang guard is still in place.** The test keeps its 4-minute timeout (`:166`), and the RPC waits still use the 45 s `_hangGuard` (`:15,105`).
- **No other test is affected.**
  - `readyClock` keeps its default of `DateTime.now` (`child_server.dart:105,132`).
  - The only other caller that injects a clock is the existing harness test (`child_server_harness_e2e_test.dart:87`).
  - All other `startOnSharedCluster` and `start` callers keep the real budget, and `start` does not accept a clock at all.
- **No forbidden workaround was added.** The test adds no `readyTimeout` increase, no RPC retry and no product code change. The assertions `attempts > 1` and `apiPort != occupiedApi.port` (`:70-71`) still require that the retry really happened.

**Required Change 2: D3 explanation (`design.md`)**

- **Applied verbatim.** `design.md:43` ends the D3 `Choice` with the exact required sentence: "The forced collision adds a launch, so the test freezes the harness readiness clock rather than spending a real startup budget on the first attempt's bind failure; `ChildServer`'s three-attempt cap and the test timeout bound it."
- **The rest of D3 is unchanged.** The D3 summary row (`:65`) is also unchanged and still consistent.
- **The design edit does not void the verdict.** It is exactly the edit Required Change 2 asked for.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **`correlia_server/test/e2e/enrichment_demo_evidence_e2e_test.dart`:** just before `var firstPick = true;`, add:
   ```dart
   // The forced collision must not depend on how fast the first VM reaches
   // bind; the test timeout is the hang guard.
   final readyAt = DateTime.now();
   ```
   In the `ChildServer.startOnSharedCluster(...)` call, add the argument `readyClock: () => readyAt,` after `database: db,`. **Applied and re-checked.**
2. **`openspec/changes/archive/2026-12-02-fix-e2e-harness-timing/design.md` D3 `Choice`:** append this sentence:

   > The forced collision adds a launch, so the test freezes the harness readiness clock rather than spending a real startup budget on the first attempt's bind failure; `ChildServer`'s three-attempt cap and the test timeout bound it.

   **Applied and re-checked.**

<!-- yes (applied, and re-checked by the reviewer - only the reviewer sets it) | no (outstanding) | n/a (any other verdict) -->
CHANGES_APPLIED: yes

## Rebuttals

None.