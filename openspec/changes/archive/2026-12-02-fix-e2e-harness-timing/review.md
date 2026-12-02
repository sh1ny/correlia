# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2: APPROVE_WITH_CHANGES with no Critical findings. Required Changes 1-4 (M1-M4) were confirmed as applied. Required Change 5 (M5) was new and open: add citations and the exact exit code to D2's S-b sentence. CHANGES_APPLIED: no.
- **Reviewer:** Claude route (claude-opus-5-5), fresh context. This re-check covers item 5 only. The review was printed only; it was not written through `sw review run`, and review.md was not changed.
- **Reviewed:** `openspec/changes/fix-e2e-harness-timing/{review.md, design.md}`; `openspec/schemas/specwright/templates/review.md`; `correlia_server/lib/server.dart:165-241`; `correlia_server/lib/src/runtime/role_runtime.dart:118-147`; `correlia_server/lib/src/runtime/serverpod_adapter.dart:45-59`. Applicable skills named in the prior review: `dart-use-pattern-matching`, `dart-write-documentation`, `dart-run-static-analysis`, `dart-add-unit-test`, `serverpod-testing`, `serverpod-overview`. Tracking was not re-run with `git ls-files` in this session. Every source path opened was already cited in rounds 1-2.

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

This run re-checks Required Change 5 only. Round 2 confirmed that Required Changes 1-4 were applied, and they were not re-checked here.

The D2 sentence "The subsystem gate runs after the ports bind, so releasing it does not introduce a lost-port failure." is gone. Its replacement matches Required Change 5 word for word (design.md D2). The other D2 fields match what round 2 recorded:
- Rejected
- Reversal cost
- Important reason
- Chosen by
- `addTearDown` order

The decision summary row is also unchanged. Context still says "A reproduced descriptor-close race", which shows the optional S-e wording was not applied. No other edits were seen in the sections reviewed. No diff was run in this session.

The citations in the new sentence check out against the source:
- **`server.dart:172`:** `if (subsystemGate != null) _TestStartGate(subsystemGate)` is in the subsystem list.
- **`role_runtime.dart:125`:** `await port.start();` runs before the subsystem loop.
- **`role_runtime.dart:134-136`:** the subsystem loop is `for (final subsystem in subsystems) { try { await subsystem.start();`.
- **`serverpod_adapter.dart:53-54`:** `port.start()` waits on the separate optional port gate, then binds through `await pod.start(...)`. The sentence cites these lines only for the binding, which is correct.
- **`role_runtime.dart:142`:** after each subsystem starts, `if (stopRequested?.call() == true) return const StartCancelled();`.
- **`server.dart:193`:** `var status = 0;`.
- **`server.dart:201-202`:** `case StartCancelled(): break;` leaves `status` unchanged.
- **`server.dart:216-240`:** `pod.shutdown(exitProcess: false)` is followed by `exit(status)`. Status changes only if shutdown fails.

The ports are bound before the gate subsystem can block. After the gate is released, the only exit path ends in `exit(0)`, unless shutdown itself fails. So "the test requires exit code 0 and no lost-port exit can occur" is supported. The exit check is now exact, not just "the real exit".

### Critical (blocking)

None.

### Moderate

**M1 (round 1): fixed.** Confirmed in round 2 and not re-checked.

**M2 (round 1): fixed.** Confirmed in round 2 and not re-checked.

**M3 (round 1): fixed.** Confirmed in round 2 and not re-checked.

**M4 (round 1): fixed.** Confirmed in round 2 and not re-checked.

**M5 (round 2): fixed.** D2 now cites the gate order and the cancelled-start exit path, and it requires exit code 0. All cited lines confirm the claim (see above).

### Suggestions

- **S-c (carried, still open):** first extract the per-entry reader with today's all-or-nothing behaviour. Write the `/proc` test so it fails by returning `false`, then apply D1. This belongs in tasks.md; no design edit is needed.
- **S-e (carried, still open):** in Context, consider "a reproducible descriptor-close race" in place of "A reproduced descriptor-close race". Optional.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **(M1) Applied.** Confirmed in round 2.
2. **(M2) Applied.** Confirmed in round 2.
3. **(M3) Applied.** Confirmed in round 2.
4. **(M4) Applied.** Confirmed in round 2.
5. **(M5) Applied.** Re-checked in round 3. The D2 sentence matches the required text word for word. The citations `server.dart:172,193,201-202,216-240`, `role_runtime.dart:125,134-136,142` and `serverpod_adapter.dart:53-54` were confirmed against the source. The exit code 0 requirement is present.

CHANGES_APPLIED: yes

## Rebuttals

None recorded by the author.