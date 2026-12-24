# Review

## Metadata

- **Round:** 2, re-check of the two Required Changes
- **Prior round:** round 2, APPROVE_WITH_CHANGES
- **Reviewer:** cross-model CLI (OMP, GPT-6.3 Astra)
- **Reviewed:** `review.md` and `specs/evaluation-packaging/spec.md` under `openspec/changes/fix-dead-letters-sign-out/`.

## Findings

**What would an experienced operator set up here?** Keep the existing `finally`, catch sign-out failures locally and preserve the original exception. The standard-library fake server, connection redirect and terminal support remain appropriate. The revisions need no additional machinery.

**What can we delete?** Nothing further. The unsupported historical claims are gone. The additional interrupt cases distinguish outcomes the owner explicitly chose. No new work outside the brief remains.

### Critical (blocking)

**C1 — Fixed.** `_run` now requires the exact four requests in order, including exactly one sign-out authenticated with `Bearer session`. The interrupt handler prints `^C` before raising `KeyboardInterrupt`, and all four interrupt tests require that marker.

The reported mutations establish both distinctions: omitting sign-out fails all eight authenticated tests, and omitting the interrupt fails all four interrupt tests. An ordinary connection timeout no longer satisfies an interrupt test.

**C2 — Partly fixed. The two requirements still prescribe different exit codes for the same run.** Breaks (a): the spec must express the owner's chosen outcome consistently.

Press Ctrl-C while awaiting the replay, then drop the sign-out connection. D5, D6, the failure table, carried constraint C2 and the revised experiment agree: the script warns and exits with 130.

But *Say how a maintenance run ended* still requires every unconfirmed sign-out to exit with 1, without an exception. *End an interrupted maintenance run* requires 130 for that same case. A builder following the first requirement could reverse the precedence the owner just settled.

PK39 also says the run “signs out” even when sign-out is unconfirmed. The observable guarantee is that it asks to sign out, not that the server closes the session.

The implementation sketch and four interrupt tests are correct. Only the specification needs correction.

**Re-check: C2 is now fixed.** Both required replacements match exactly, and PK39 retains its warning assertion.

### Moderate

**M1 — Fixed.** D1 records the outcome the owner requested, D5 records the implementation chosen by the agent, and D6 quotes the owner's interrupt decision. The decision summary and the S2/S3 split preserve those distinctions.

**M2 — Fixed.** Dart teardown now returns `script.exitCode` after requesting termination. The terminal wrapper closes the terminal and waits for its child before exiting. The experiment also records cleanup after a forced failure before entering a code. No sleep or additional timeout was introduced.

**M3 — Fixed.** The coverage paragraph correctly distinguishes the unchanged Docker recipe from the M2 lab's port-rewritten copy. The cited assertions establish session cleanup after both listing and viewer refusal. The verification driver is identified, and the unsupported historical claims are gone.

**M4 — Fixed.** Carried constraint C2 records the exit-code precedence and names exactly one destination, *End an interrupted maintenance run*. The remaining conflict is in the other requirement, as described under C2 above.

### Suggestions

None from the revised material.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In `specs/evaluation-packaging/spec.md`, replace the first sentence of *Say how a maintenance run ended* with: “When the maintenance recipe cannot confirm that it signed out, it SHALL warn that the session stays valid until it expires and exit with 1, except that an earlier interruption of the listing or replay SHALL retain exit code 130.”

   **Applied:** Yes. The first sentence matches exactly.

2. In PK39, replace “the run signs out and exits with 130” with “the run requests sign-out and exits with 130 whether or not sign-out is confirmed”. Keep the warning assertion.

   **Applied:** Yes. The THEN line matches exactly, and the AND warning assertion is intact.

CHANGES_APPLIED: yes

## Rebuttals

None.