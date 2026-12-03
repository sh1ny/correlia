# Review

## Metadata

- **Round:** 2
- **Prior round:** 1 (FULL design, `APPROVE_WITH_CHANGES`, six Required Changes)
- **Reviewer:** cross-model Claude CLI via Specwright `review run`
- **Scope of this round:** I re-checked only the six Required Changes from round 1. I did not look for new findings.
- **Reviewed:** `openspec/changes/plugin-host-death-receipt/{proposal.md,design.md,specs/external-plugin-host/spec.md}`; `correlia_server/test/plugin/support/plugin_host_death_observer.dart:390-453`; `correlia_server/test/plugin/plugin_lifecycle_test.dart:1-53`; `correlia_server/test/plugin/plugin_gate_test.dart:18-137`; `correlia_server/test/plugin/support/plugin_gate_report.dart:161`; `correlia_server/test/plugin/fixtures/go/internal/fixture/control.go:118-130`; `docs/event-contract-tooling.md:255-281`.
- **Scope gate:** The owner allows the correction to the live guide (S2). It does not allow production code changes or normal shutdown changes. Nothing in the revised artifacts changes production code or normal shutdown grace.

## Findings

Round 1 findings and their dispositions are unchanged:

- **Critical 1** (a hang guard nested inside the 30 s default test timeout): addressed by Required Changes 2 and 3.
- **Moderate 1** (an exhausted budget rejects a valid exit): addressed by Required Change 1.
- **Moderate 2** (the cleanup bound has no name): addressed by Required Change 2.
- **Moderate 3** (the live guide contradicts the new requirement): addressed by Required Change 4.
- **Moderate 4** (ADR citation and missing citations): addressed by Required Change 5.
- **Moderate 5** (the 7 s shutdown assertion is not carried as a constraint): addressed by Required Change 6.
- **Suggestions 1–4:** optional, not re-checked. Design.md:20 now covers Suggestion 3 by declaring `openspec/specs/integration-nats/spec.md:78` out of scope.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **Exhausted budget: applied.** D1 (design.md:28) now does all of the following:
   - clamps the remaining budget to zero;
   - treats a zero-timeout pidfd `poll` as a valid observation, judged on the events it returns;
   - raises a named hang error only when a receipt read, host exit or pidfd wait does not complete within its armed wait;
   - never compares elapsed time after a wait returns.

   The Proof row in Resource Bounds (design.md:117) and the D1 summary row (design.md:41) match.

2. **Cleanup guard: applied.** D1 (design.md:29) adds a separate shared two-minute teardown guard, starting when `finally` is entered. It replaces the five-second waits at `plugin_host_death_observer.dart:397-436`, a range that covers all four `_bound` uses (lines 401, 411, 424, 435). The Fixture processes row (design.md:118) names this guard instead of "retains its own safety bounds".

3. **Test-timeout ordering: applied.**
   - **Lifecycle test:** gets a five-minute runner timeout. That exceeds the 2 min proof guard plus the 2 min cleanup guard plus 1 min for launch and teardown.
   - **Gate tests:** the tests at `plugin_gate_test.dart:55` and `:136` move to ten minutes. These are the only gate tests that reach host death, because the 2-minute test at `:82` leaves criteria 2 and 3 `notRun`.
   - **New rows:** a Runner row in Resource Bounds (design.md:119) and a Test runner row in Failure & Visibility (design.md:111) record the risk that `tearDownAll` deletes the scratch root while processes are still alive.

4. **Live guide: applied.**
   - **Proposal:** What Changes (proposal.md:12) and S2 name `docs/event-contract-tooling.md`, and Impact (proposal.md:26) lists "the current guide to the spike".
   - **Design:** design.md:20 cites `docs/event-contract-tooling.md:259-261`. It says the guide will describe the exact pidfd exit, the marker and a test hang guard instead of the five-second condition, and that the archived evidence link and the normal shutdown text stay as written.
   - **Scope gate:** this correction is within what the owner allowed.

5. **Citations: applied.**
   - **ADRs line:** design.md:139 now reads "ADR 0023 (supersedes ADR 0022)".
   - **No-deadline claim:** Context (design.md:18) cites `docs/adr/0020-plugin-architecture.md:82-86` and `docs/adr/0023-native-openssl-plugin-probe.md:50-51`.
   - **Synced marker:** Context cites `control.go:123-129`. I checked that those lines write `stdin-eof\n` and then call `file.Sync()`.

6. **C3 carried constraint: applied.** C3 (design.md:51) keeps two things outside #97: the uncooperative test's separate seven-second assertion (`plugin_lifecycle_test.dart:47-50`) and normal stop's bounded grace.
   - **Kind:** deliberate gap.
   - **Destination:** a comment above the uncooperative assertion in `plugin_lifecycle_test.dart`.
   - **Owner basis:** this comes from S1 ("keep normal shutdown grace"). C3 does not repeat the words "owner-retained", but nothing is missing in substance.

CHANGES_APPLIED: yes

## Rebuttals

None.