# Review

## Metadata

- **Round:** tasks 6
- **Prior round:** tasks 5 (REVISE)
- **Reviewer:** cross-model CLI (omp, openai-codex/gpt-6.3-astra)
- **Reviewed:** `tasks.md`, approved design review round 25, FULL design, proposal, all five spec deltas, the existing output-delivery and plugin-supervision requirements, Specwright tasks schema and release settings, ADRs 0014/0018/0020/0025/0026, architecture index, M10 foundations roadmap, D33/D36, project testing and Dart rules, and the design's cited Dart, Go, Python, SQL, shell, mise and CI sources. Also reviewed the existing supervision, admission, status, protocol, demo and workspace tests. Tracking was checked against the worktree's Git index directly because `git ls-files` was unavailable.

## Findings

### Critical (blocking)

None.

### Moderate

**M1. Task 8.1 does not verify the full existing unsafe-executable scenario.**

The green `replaced_or_unsafe_executable` row covers four cases and requires restart backoff. Its named test at `plugin_supervision_test.dart:238-251` covers changed bytes only. Three separate tests at `:253-289` cover group-writable, missing and escaping-link executables. None of the four asserts backoff.

Task 8.1 reruns only the changed-bytes test. A regression that records `plugin_executable_rejected` but skips backoff would pass these assertions.

Keep the unchanged scenario green. Add all three companion tests to 8.1 and extend the regression coverage to assert the persisted backoff state for each refusal, without waiting for the backoff period to expire.

**M2. Task 8.3 needs a deterministic way to force shutdown.**

`stopped_after_a_failed_removal` must prove that the shutdown fence preserves `plugin_forced_stop`. The existing supervisor tests stop a child and use a 50 ms shutdown grace (`plugin_supervision_test.dart:423-432,498-504`). The host sends SIGKILL only after `process.exitCode.timeout(grace)` expires (`plugin_host.dart:534-539`).

Task 3.5 covers startup and health deadlines. The explicit conformance triggers introduced later do not control this supervisor shutdown path.

Specify an injected or explicitly fired shutdown-grace deadline for the new regression. Fire it after the child has reached the intended state, observe its exit, inject the removal-write failure and verify the final persisted identity, cleared PID and forced-stop reason. Otherwise the existing test pattern makes a real-time expiry part of the expected outcome.

**M3. Task 14.1 requires a configuration-check result before task 14.3 implements that check.**

The `oversized_request_frame` scenario requires the suite to report a profile error for an oversized `Configure` request and requires the configuration check not to misclassify it as a 64 KiB answer violation.

Task 14.1 requires that row to turn green. Task 14.3 introduces the configuration checks. A channel-level assertion in 14.1 can prove the frame direction but cannot prove the final configuration-check classification.

Keep the directional frame tests in 13.3. Move the acceptance row to 14.3, or explicitly implement and verify the configuration error-classification path in 14.1 before requiring that row to pass.

**M4. The `secret-event-id` fixture has no corresponding conformance regression.**

D9 requires scanning returned event IDs before validation or sanitisation. Task 13.5 adds the fixture modes, including `secret-event-id` through its reference to D9. Task 13.7 covers split chunks and overwritten fields. Neither 14.3 nor 14.4 requires a suite-level test of a secret returned as an event ID.

The production validator rejects unknown event IDs (`output_plugin_connection.dart:554-576`). A conformance implementation could therefore reject the answer as malformed without detecting the leaked secret. The fixture smoke test would still pass.

Add a supporting test in 14.4 that runs `secret-event-id`, asserts a secret finding identifying the result by position, and checks that the rendered report contains no canary bytes.

### Suggestions

**S1. Make the format 2 compatibility baseline independent of the new serializer.**

Task 7.1 should specify that `format_2_configuration_unchanged` records the pre-change snapshot bytes or expected snapshot ID and plugin definition digest. Publishing the same input twice through the current serializer only establishes repeatability.

The distinction matters because `bootstrap.dart:119-152,240-256` uses two different hashing inputs, and `queue_intents.dart:13-15` uses the definition digest to pin work. A serializer change could produce consistent new values while breaking compatibility with existing work.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

CHANGES_APPLIED: yes

## Rebuttals

- **Round 5 C1:** Accepted. Task 2.2 now maps subordinate UIDs in WSL and checks that the ACL's second UID is mapped before creating the ACL.
- **Round 5 M1:** Accepted. Task 2.1 keeps stdin open, drains both pipes and distinguishes a valid wrong-cookie exit from signal deaths and reserved launch-failure codes.
- **Round 5 M2:** Accepted. Task 7.1 adds the repository-level invalid-publication regression, including preservation of the active snapshot and routes.
- **Round 5 M3:** Accepted. Task 13.6 preserves the clustered helper's 90-second readiness default and includes it in recorded-argument and injected-deadline tests.
- **Round 5 M4:** Accepted. The group 13 timeout rule covers conformance and real-process infrastructure tests from their introduction. M2 above concerns a separate production-supervisor shutdown path.
- **Round 5 M5:** Accepted. Tasks 13.5 and 14.1 provide a combined live forwarded-output mode, await both payloads and check their classifications and payload-only counts.
- The test map contains one row for each of the 200 scenarios across the five deltas. The four green scenarios are unchanged and have existing named tests. M1 concerns the completeness of one such test.
- A1 through A7 have evidence tasks before their dependent implementation work. ADR 0045 is in the first group, with all eleven designated ADR constraints. All 61 retained carried constraints have named destinations in the task plan.
- The proposal correctly identifies the relevant milestone criterion as agent-verified. No owner-only task, database migration or release bump is required for this change.