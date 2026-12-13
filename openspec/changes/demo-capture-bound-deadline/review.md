# Review

## Metadata

- **Round:** 2
- **Prior round:** Round 1, `APPROVE_WITH_CHANGES`, five Required Changes outstanding. This run re-checks them and reviews the current artifacts in full, because `design.md` also has edits beyond those five.
- **Reviewer:** Claude (`claude-opus-5-5`), fresh-context review, printed for the caller to record
- **Reviewed:**
  - **Change artifacts:** `review.md` (round 1), `design.md`, `proposal.md`, `specs/workspace-tooling/spec.md`.
  - **Rules and decisions:** `AGENTS.md`, `schema.yaml`, the review template, ADRs 0032, 0034 and 0036, the in-force `workspace-tooling` requirement, archived decision D9, and the six named `SKILL.md` files.
  - **Matcher, event and pipeline source:** `matcher_evaluation.dart`, `matcher_staging.dart`, `matcher_regex_worker.dart`, `query_lease.dart`, and parts of `matcher_document.dart`, `pipeline.dart`, `canonical_event.dart`, `event_bounds.dart` and `validation.dart`.
  - **Simulator and demo source:** parts of `rule_simulation.dart`, and of `inputs.dart`, `evidence.dart`, `observations.dart` and `enrichment_demo.dart`.
  - **Tests:** `actions_test.dart`, `enrichment_demo_evidence_test.dart`, and parts of `rule_simulation_test.dart`, `query_simulation_test.dart` and `enrichment_demo_process.py`.
- **Limits:**
  - This was a read-only review. No tests ran, and the 35 ms fault was not replayed.
  - Issues #114 and #115 were not opened.
  - The owner's item 404 answer was checked only as quoted in D1 and confirmed in the review request. The options shown to the owner are not in the artifacts.
  - `git ls-files` could not be run. Tracking was inferred from the supplied git status, which lists only this change's directory as untracked.

## Findings

### Critical (blocking)

None.

### Moderate

None open. The round 1 findings are resolved:

| Finding | Status | Evidence |
|---|---|---|
| M1 Staged capture path | Fixed | D1's Capture proof runs 1,024 and 1,025 through both the direct `MatcherBatch` and `MatcherStaging` with `MatcherBatch.staged`. It includes the required assertions, and the summary row matches. |
| M2 Owner decision | Fixed | D1 is `Important: Yes`, `Chosen by: user`, and quotes item 404. It cites D9 at `design.md:92-98` of the archived change, which is the correct range. The summary row matches. |
| M3 Machine speed | Fixed | Flow & State Gaps names the 5 s, staged-commit and 8 s simulator budgets, what happens when one is exceeded, and that the margin is accepted. |
| M4 Citations | Fixed | T1, D1, the Mechanism Ledger and Flow & State Gaps have the corrected citations, and each range supports its claim. A1 records the 35 ms fault, why it was not checked and what depends on it. |
| M5 Coverage gap | Fixed | C3 records the real isolate, injected clock, exact boundary and both paths, with one destination. `_worker` exists at `correlia_server/test/unit/matcher/actions_test.dart:251-252`. |

### Suggestions

- **S1. Cite the evaluation-phase cutoff too.** The matcher lines cited for "Exceeding one can report `matcher_cutoff` or leave the rule unattempted" show the commit side. For the 5 s evaluation budget, the outcome is recorded at `correlia_server/lib/src/matcher/matcher_staging.dart:76,116-123` and read back at `correlia_server/lib/src/matcher/matcher_evaluation.dart:627-636`. The claim is correct, so this only helps the next reader.
- **S2. Unit-test the failed-rule branch of the verifier (carried from round 1).** `enrichment_demo_evidence_test.dart:72-228` uses only the generic source, where the failing rule is `not matched`. No unit test shows that the rewritten checks reject a leaked label, a leaked link or a failure on the wrong action. The rewrite must also replace the hard-coded `index == 1` and `too_long` (`correlia_server/tool/demo/evidence.dart:542-565`).
- **S3. Rename the old identifiers with the rule (carried from round 1).** `demo-capture-bound` and `captureFailed` would mislead once the rule fails on links. They appear in `inputs.dart:245`, in `evidence.dart` and in `enrichment_demo_evidence_test.dart:155`.

### Checked and sound

**Do the tests still prove what they proved before?** Yes, if D1 is implemented as written.
- **Rollback in the real demo:** exact label, origin, link and failure checks still cover the retained event and the simulator result (`evidence.dart:357-395,495-571`).
- **Capture boundary:** this proof moves to the matcher layer. It keeps the real isolate and covers the staged path that the query-bearing demo uses today (`correlia_server/lib/src/pipeline/pipeline.dart:832-845,1140-1152`).
- **Simulator:** the existing rollback test only requires a non-null code other than `matcher_cutoff` (`rule_simulation_test.dart:736-737`). D1 tightens that to exactly `too_long`.
- **What is given up:** no test will show an over-limit capture travelling through JetStream and the CLI. Risks and C3 state this, and the owner chose it.

**What still depends on machine speed?**
- **Demo rollback:** it no longer depends on the 20 ms regex deadline. Demo conditions use only `equals`, and label and link actions never call the regex worker (`inputs.dart:199-206`, `matcher_evaluation.dart:206-207`). The remaining budgets are measured in seconds and are now stated.
- **Matcher test:** the injected worker clock never advances and no timer is armed (`actions_test.dart:251-252`). The batch budget is also a constant (`actions_test.dart:267`). The staged case needs the same constant for its staging budget, as `query_simulation_test.dart:300-313` already does.
- **Query and webhook replies:** these still depend on machine speed and are left to #115.

**Is production behaviour unchanged?** Yes. The design plans no production edit, and S2 in the proposal keeps the deadlines, clocks and failure policy. The temporary fault must be removed, as Risks says.

**Is the new rule feasible?**
- `dashboard` is an allowed link relation (`matcher_document.dart:623-626`).
- The parser has no per-rule action limit, and 17 small actions fit well within the 1,024-node limit (`matcher_document.dart:161,210-241,368`).
- One runbook link plus 16 more makes 17 against a limit of 16. The trace blames the last action (`matcher_evaluation.dart:453-456`).

**Decisions and spec:** the design is consistent with ADRs 0032, 0034 and 0036. The delta keeps the requirement text and the other scenarios, and its replacement scenario has assertable outcomes.

## Verdict

This verdict covers the current contents, including the edits made beyond the five Required Changes. Those are the kept long description and the exact simulator code assertion.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

These are round 1's items, each re-checked independently. This round adds none.

1. **D1, staged proof (M1):** applied.
2. **D1, owner decision (M2):** applied. The owner confirmed the link-count failure, so round 1's condition on this verdict is met.
3. **Flow & State Gaps, remaining time budgets (M3):** applied.
4. **Citations and A1 (M4):** applied. A1's wording differs from the text requested, but it keeps the claim, the reason and the dependency, and it adds the replay that settles it.
5. **Carried constraint C3 (M5):** applied.

CHANGES_APPLIED: yes

## Rebuttals

None. All five items were fixed, not rebutted.