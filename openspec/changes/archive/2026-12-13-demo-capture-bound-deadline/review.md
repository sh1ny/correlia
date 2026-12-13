# Review

## Metadata

- **Round:** 3 (full re-review, because the rewritten spec delta voided the round 2 verdict)
- **Prior round:** Round 2, `APPROVE_WITH_CHANGES`, `CHANGES_APPLIED: yes`, no open Critical or Moderate finding. OpenSpec then rejected the delta for dropping an existing scenario heading.
- **Reviewer:** Claude (`claude-opus-5-5`), printed for the caller to record
- **Reviewed:**
  - **Change artifacts:** `proposal.md`, `design.md`, `review.md` (round 2), `tasks.md` and the `workspace-tooling` delta, compared with the requirement in `openspec/specs/workspace-tooling/spec.md:382-401`.
  - **Rules and decisions:** `AGENTS.md`, `schema.yaml`, the review template and archived decision D9. ADRs 0032, 0034 and 0036 were checked by targeted search only. Five named skills were read in full, and `serverpod-testing` by outline.
  - **Matcher, event, pipeline and simulator source:** `matcher_evaluation.dart`, `matcher_staging.dart`, `matcher_regex_worker.dart` and `rule_simulation.dart`, plus the relevant parts of `matcher_document.dart`, `pipeline.dart`, `query_lease.dart`, `canonical_event.dart` and `event_bounds.dart`.
  - **Demo and tests:** `inputs.dart`, `evidence.dart`, `actions_test.dart`, `enrichment_demo_evidence_test.dart`, and parts of `observations.dart`, `enrichment_demo.dart`, `rule_simulation_test.dart`, `enrichment_demo_e2e_test.dart` and `enrichment_demo_process.py`.
- **Limits:**
  - This was a read-only review. No tests, analyzer or `openspec validate` ran.
  - The working tree already contains most of the implementation, and I could not read the committed baseline or a diff. The design's citations into the edited files describe the code before the change, so for those I rely on round 2's check. For example, `_worker` has moved from `actions_test.dart:251-252` to `296-297`.
  - The citations I re-read in unedited source files still support their claims. Those in `matcher_regex_worker.dart` do too, because the temporary edit sits below them.

## Findings

### Critical (blocking)

None.

### Moderate

- **M1. The working tree still changes production behavior.** `correlia_server/lib/src/matcher/matcher_regex_worker.dart:250-254` holds the temporary 35 ms fault. It delays the reply for any production rule using `(x+)`, group 1, on a 1,025-character input, which would normally end in `regex_timeout`.
  - This does not contradict the design. A1, Risks and open task 1.3 all describe the fault as temporary and require its removal.
  - No design or spec edit is needed. Before task 1.3 is ticked or the code is committed, this file must have no diff against `main`, and the affected tests must be re-run without the fault.

### Suggestions

- **S1. Name C1 to C3 in `tasks.md`.** The schema asks for a task naming each carried constraint, and no task does. All three facts are already at their destinations: `inputs.dart:199`, the delta spec and `actions_test.dart:293-295`. Adding the ids to task 1.2 is enough, and editing `tasks.md` does not void this verdict.
- **S2. Unit-test the verifier's failed-rule branch (carried from round 2).** `enrichment_demo_evidence_test.dart:139-217` still uses only the generic source, where `demo-link-bound` is `not matched`. No unit test shows that the verifier rejects a leaked `demo.partial` label, a leaked dashboard link or a failure on the wrong action. The checks at `evidence.dart:357-395,533-573` do look exact on reading.
- **S3. Cite the evaluation-phase cutoff (carried from round 2).** `matcher_staging.dart:76,116-123` and `matcher_evaluation.dart:627-636` show how exceeding the 5 s budget is recorded. The design's claim is already correct.

Round 2's naming suggestion is resolved. The rule is now `demo-link-bound`, the flag is `linkBoundFailed`, and my search of the tool, test-support, e2e and docs paths found no old names.

### Checked and sound

**Does the rewritten delta preserve the approved behavior?** Yes.
- The requirement text and all four original scenario headings are present. The three scenarios this change does not target match the main spec.
- The link-count scenario keeps the demo-level proof in both JetStream and the simulator CLI.
- The capture scenario moves from the demo to the matcher and simulator, as D1 and C3 describe. The demo no longer shows an over-limit capture, which the owner accepted in item 404. The delta adds no decision beyond D1.

**Does the delta match the tests?**

| Delta outcome | Evidence |
|---|---|
| Direct and staged matching report `too_long`, drop the failed rule's label and route, and keep the later rule's patch | `actions_test.dart:110-191` checks the exact stage, code and rule, the absent labels, the empty routes and the later `team` label |
| The simulator reports `too_long` on the capture action and applies none of the rule's actions | `rule_simulation_test.dart:715-744` |
| The delivered event has `invalid_count`, no label or links from the failed rule, and the other rules' changes | `evidence.dart:357-395` checks exact labels, origins, the single runbook link and the single error |
| The CLI blames the crossing link and applies nothing | `evidence.dart:521-573`, run for the Alertmanager event through `enrichment_demo.dart:384-391` |

The test map names the matching tests for both changed scenarios. Its rows remain `red` while task 1.2 is open.

**Do the tests still prove what they proved before?** Yes, apart from the accepted demo gap.
- The matcher tests keep the real isolate and the exact 1,024/1,025 boundary. They also cover the staged path, which the query-bearing demo uses.
- The simulator unit test injects its capture result. It proves validation and trace reporting, not isolate behavior.
- The concurrency test still runs two independent stacks and checks their cleanup.

**Is the link failure correct?** Yes. The runbook link plus 16 dashboard links makes 17 against a limit of 16. `matcher_evaluation.dart:453-456` therefore blames the last action, which is the one the verifier expects.

**What still depends on machine speed?**
- **Demo rollback:** it no longer depends on the 20 ms regex deadline, because the demo rules make no regex call. The 5 s evaluation, staged-commit and 8 s simulator budgets remain, and the design states and accepts them.
- **Matcher tests:** the worker clock is fixed, its deadline timer is disabled and the remaining budget is constant. Only the test runner's own timeout is left.
- **Query and webhook replies:** these remain time-sensitive and are tracked in #115.
- **End-to-end tests:** these keep their overall process timeouts of several minutes.

**Is production behavior unchanged?** By design, yes: S2 keeps the deadlines, clocks and failure policy. The current checkout does not meet that until the fault in M1 is removed.

## Verdict

The design and the rewritten delta are approved as written. This does not certify the unfinished implementation: tasks 1.2 and 1.3 are open, and the fault in M1 must be removed.

VERDICT: APPROVE

## Required Changes

None to the proposal, design or spec. M1 is covered by existing task 1.3.

CHANGES_APPLIED: n/a

## Rebuttals

None.