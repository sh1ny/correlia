# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2, a re-check of the round 1 Required Changes. RC2 and RC3 were applied. The inline `jq` receipt verifier and the Bash gate script, both tested directly, were accepted as an equivalent to the proposed Dart subcommand. RC1 was partially applied: the contract test did not assert an all-success exit 0, that the gate's `needs` covers every other job, or that its `if` is `always()`. Verdict: APPROVE_WITH_CHANGES. CHANGES_APPLIED: no.
- **Reviewer:** cross-model CLI (Claude CLI via Specwright `review run`)
- **Reviewed:** This round re-checks only the remaining part of RC1, against D2 `Choice` in `openspec/changes/ci-parallel-verification/design.md` (lines 34-36). Nothing else was re-reviewed. The findings and dispositions from rounds 1 and 2 still stand.

### Required Change re-check

| RC | Required | Now in the artifacts | Status |
|---|---|---|---|
| 1 (remainder) | `tool/test/ci_workflow_test.dart` asserts that the all-success gate run exits 0, that the gate's `needs` equals every other job ID in the workflow, and that its `if` is `always()` | design.md:36 says: "The contract test asserts that the all-success gate exits 0, the gate's `needs` equals every other job ID in the workflow, and its `if` is `always()`." In context, "the contract test" is the `tool/test/ci_workflow_test.dart` named on line 35. All three missing clauses are now there, so `needs` coverage and `always()` scheduling are tested, not just configured in D1. | **Applied** |

## Earlier dispositions (preserved)

- **RC2, `Pinned tools only` and doctor on every runner:** Applied in round 2 (spec.md:25-27; design.md:45). No further change needed.
- **RC3, exact fast-lane command, ADR 0014 reconciliation and `load` exclusion:** Applied in round 2 (design.md:45, :152; C2 at :67). No further change needed.
- **Inline `jq` receipt verifier and Bash gate:** Accepted in round 2 as equivalent to the Dart subcommand, because the step under test is the step CI runs.
- **Moderate 1, false-green evidence:** Was "mostly fixed" in round 2. Now **fixed**, now that the RC1 remainder is applied.
- **Moderate 2 and 3:** Fixed in round 2 by RC2 and RC3.
- **Suggestions 1, 2 and 5 (gate wording, Chrome AppArmor setting, gate timeout):** Addressed in round 2.
- **Suggestion 3, completeness of `needs`:** Was open in round 2 and folded into RC1. Now **addressed** (design.md:36).
- **Suggestion 4, YAML merge keys:** Was open in round 2. Now **addressed**: design.md:36 says "Reuse whole step mappings with aliases, never YAML merge keys."
- **Suggestion 6, unpinned `jq` in local runs:** Was open in round 2. Now **addressed by the alternative offered**: design.md:36 says a missing `jq` fails the receipt step with an explicit prerequisite error. `jq` is still not pinned in `mise.toml`, which is acceptable.

## Findings

### Critical (blocking)

None.

### Moderate

None open.

### Suggestions

None new.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

None remaining. RC1, RC2 and RC3 from round 1 are all applied.

CHANGES_APPLIED: yes

## Rebuttals

None.