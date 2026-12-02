# Review

## Metadata

- **Round:** 2
- **Prior round:** Round 1 returned APPROVE_WITH_CHANGES with four Required Changes: the lifecycle state assertion (M1), failure cleanup using the pidfd result and keeping the proof failure message (M2), the Flow & State Gaps scope (M2), and a failure scenario for the exit-evidence rule (M3).
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5), read-only Claude route
- **Reviewed:** Re-check of the round 1 Required Changes only. Files: openspec/changes/fix-plugin-gate-dead-state/{design.md, specs/external-plugin-host/spec.md}; correlia_server/test/plugin/plugin_lifecycle_test.dart:22-33; correlia_server/test/plugin/support/plugin_host_death_observer.dart:250-419 (proof at :280-298, failure cleanup at :375-410). All cited paths are tracked, not ignored, and are not symlinks. Applicable rules: AGENTS.md Dart and Testing sections; skills dart-use-pattern-matching, dart-write-documentation, dart-run-static-analysis, dart-add-unit-test, serverpod-overview and serverpod-testing (each at `.claude/skills/<name>/SKILL.md`).

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

### Critical (blocking)

None.

### Moderate

None open. Round 1's M1, M2 and M3 are resolved; see Required Changes below.

### Suggestions

- **S1 (carried, optional):** C2 now says that if cleanup also fails, it must keep the proof failure message (`design.md:53`). That covers round 1's S1, so nothing more is needed.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

Re-check of round 1 items:

1. **Applied.** D1 → Choice (`design.md:24`) now updates the lifecycle caller's assertion to allow `absent`, `Z` or `X`. It cites `plugin_lifecycle_test.dart:26`, which still contains `anyOf('absent', 'Z')`.
   - This follows the owner's explicit directive to find and fix other assertions that make the same assumption.
   - It does not change the owner's choice (Chosen by: user), the five-second deadline (`plugin_host_death_observer.dart:13`, `:277-278`, `:290`), or any receipt or decoy check (`:252-258`, `:269-270`, `:287`, `:294`).

2. **Applied.** D2 → Choice (`design.md:32`) keeps the existing failure cleanup with these changes:
   - **Accepting `X`:** the child must have the same identity, and `POLLIN` must come from that child's own pidfd wait.
   - **Other snapshots:** cleanup keeps its prior treatment of absent, reused and `Z` snapshots (`plugin_host_death_observer.dart:377-380`, `:395-397`, `:403-405`).
   - **Error message:** a cleanup error must include any earlier proof failure's message. This is equivalent to the required "must not replace" wording.

   The D2 row in the Decision summary (`design.md:44`) matches the required text. C2 (`design.md:53`) was updated to match.

3. **Applied.** The fourth bullet of Flow & State Gaps (`design.md:116`):
   - Keeps `:68-73` and `:259-270` for pre-signal liveness, and adds the decoy check at `:287-294`.
   - Moves failure cleanup (`:375-409`) out of the "unchanged" list.
   - States that cleanup applies D2 after each child's own pidfd wait. This matches the code: the unreported children loop opens, signals and waits on its own pidfd at `:382-385`, and the watched child does the same at `:398-400`.
   - Keeps the distinction that proof still rejects a replaced entry.

4. **Applied.** `Scenario: Exit evidence does not confirm the exact child` (`spec.md:12-15`) follows `Host is killed`.
   - **Scope:** its WHEN covers rejected final evidence: no pidfd exit signal, a different identity, or a state other than `Z`/`X`. It does not cover earlier failures that happen before a final snapshot is taken, such as host exit past the deadline (`:277-278`) or a receipt failure. That is in scope for the C1 invariant, which governs only final evidence.
   - **THEN:** it requires reporting the poll result, state and identity, which `:296` already prints.
   - **AND:** it requires that no teardown signal is sent before the failure is detected, which matches the `finally` ordering at `:331-332`.

   This gives the D2 negative fake-snapshot tests a scenario to map to.

CHANGES_APPLIED: yes

## Rebuttals

- M1: fixed (`design.md:24`).
- M2: fixed (`design.md:32`, `design.md:44`, `design.md:53`, `design.md:116`).
- M3: fixed (`specs/external-plugin-host/spec.md:12-15`).