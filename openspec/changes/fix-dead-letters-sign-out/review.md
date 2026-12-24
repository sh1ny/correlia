# Review

## Metadata

- **Round:** 1
- **Prior round:** none
- **Reviewer:** cross-model CLI (OMP, GPT-6.3 Astra)
- **Reviewed:** `proposal.md`, `design.md`, `experiment.md` and `specs/evaluation-packaging/spec.md` under `openspec/changes/fix-dead-letters-sign-out/`; `tool/evaluation/bundle/dead-letters`; all cited source, test, workflow, schema and documentation ranges; ADRs 0044 and 0047; the requested `AGENTS.md` sections; `dart-add-unit-test/SKILL.md`; existing evaluation and M2 lab coverage; relevant main specs.

## Findings

**What would an experienced operator set up here?** Keep the existing `finally`, catch sign-out failures locally and reuse the existing validation message for EOF. Use the existing Dart test runner, a loopback `HttpServer` on an ephemeral port and Python's standard-library terminal support. No existing script setting redirects the fixed address. The test-only redirect meets the requirement without changing the shipped interface.

**What can we delete?** Delete the unsupported historical claims about previous Purpose edits and decision-table annotations. Neither determines the proposed edit. Keep the six test cases: they distinguish outcomes that matter. The change to Ctrl-C's exit status needs an explicit decision rather than being presented as one the owner already made.

### Critical (blocking)

**C1. The proposed tests can pass without attempting sign-out.** Breaks (a) and (b): the tests must check the behaviour they name.

In `experiment.md`, `_run` checks the authorization header only inside the sign-out request handler. Nothing requires that handler to run.

Replace D1's sign-out call with `signed_out = False`, leaving the warning and exit handling intact. All five sign-out tests receive their expected output and exit status. None drops, refuses or interrupts a sign-out request. The script would leave every session open.

The interrupt case has another false-positive path: its callback ignores the result of `script.kill(ProcessSignal.sigint)`. Without a delivered interrupt, the unanswered request can reach the script's 30-second timeout and produce the same expected warning and exit status.

Require the expected requests, including exactly one authenticated sign-out, in order. Require evidence that the interrupt was delivered rather than accepting the ordinary connection-failure outcome as proof.

**C2. An interrupted operation followed by a failed sign-out still exits 130.** Breaks (a): the proposed requirement says an unconfirmed sign-out exits with 1.

Press Ctrl-C while `run` awaits the replay response, then drop the sign-out connection. D1 catches the sign-out failure and prints the warning. Python then propagates the pending `KeyboardInterrupt` out of `finally`, skipping `if not signed_out: raise SystemExit(1)`. The outer handler at `dead-letters:94-95` exits with 130.

D1 explicitly preserves 130 for earlier interruptions, but the new requirement has no such exception. The failure table also promises 1. Settle the precedence and cover this combination. An earlier interruption followed by a **confirmed** sign-out should retain today's 130.

### Moderate

**M1. D1 attributes an important exit-code decision to the owner without evidence.**

The brief specifies the outcome of an unconfirmed sign-out. It does not explicitly settle Ctrl-C during sign-out or its precedence over an earlier interruption. D1 acknowledges that the planner supplied the interpretation but records the entire decision as `Chosen by: user`.

The distinction matters because an existing caller can distinguish interruption (130) from operational failure (1). Under the repository's important-decision rule, obtain the owner's decision on that change and record it accurately in D1 and the summary.

**M2. Test teardown does not confirm process exit on failure.**

`_start` registers `addTearDown(script.kill)`. On the normal path each test awaits exit, but an assertion failure or hang can reach teardown first. The callback then returns a Boolean, not confirmation that the child exited. The terminal case also has a `pty.spawn` wrapper responsible for another process.

Make cleanup await termination when needed, including the terminal child. Keep the single generous hang guard. No sleeps or retry loop are necessary.

**M3. The existing-coverage claim overlooks the M2 lab.**

`design.md` says only the Docker install runs this script. `docs/verification/m2-real-feeds/drive.py:149-150` invokes it. `correlia_server/test/e2e/m2_lab_dead_list_e2e_test.dart` runs a copy with the fixed port replaced and checks that successful listing and viewer refusal both end their sessions.

The distinction matters when deciding which existing tests protect confirmed sign-out. Cite that coverage and distinguish it from executing the unchanged file. It does not replace the proposed failure tests.

**M4. The carried constraints omit the interruption contract.**

C1 and C2 each have one destination. Neither records the exit-code precedence that D1 changes or preserves. A future simplification of the exception handlers could silently reverse that decision. Once settled, carry it to the new evaluation-packaging requirement.

### Suggestions

- The warning says the session *stays* valid, although the design correctly describes a lost reply after successful sign-out. “The session may still be valid until it expires” would be more accurate. This is existing wording, not a blocker for this change.
- The separate stdout and stderr assertions establish warning-before-earlier-error order, but not relative order across streams. PK36 and PK37 do not specify that relative order. Avoid claiming the tests establish it.
- The proposed documentation corrections agree with ADR 0047, the incident snapshot fields and the schema's direct-Purpose-edit rule. No additional documentation cleanup is needed.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Amend D1 and its summary after obtaining the owner's decision on Ctrl-C exit semantics. Make the requirement, failure table and implementation sketch agree. Cover an interrupted operation followed by both confirmed and unconfirmed sign-out.
2. Amend `_run` in `experiment.md` to assert the exact request sequence and one authenticated sign-out. Require evidence of interrupt delivery in PK37. Add experiment mutations that omit sign-out and omit the interrupt; the corresponding tests must fail.
3. Replace kill-only teardown with cleanup that confirms process exit, including the terminal child on failure.
4. Correct the existing-coverage paragraph using the M2 lab references. Remove the unsupported historical claims in D3 and D4.
5. Record the settled interruption precedence as a carried constraint with one destination in the evaluation-packaging requirement.

CHANGES_APPLIED: no

## Rebuttals

None.