# Review

## Metadata

- **Round:** 9
- **Prior round:** REVISE, with one Critical and four Moderate findings.
- **Reviewer:** cross-model CLI (OMP)
- **Reviewed:** The FULL-tier proposal, design, three spec deltas and their main specs; ADRs 0016, 0017, 0024 and 0037; architecture; COR-1 through COR-9 and ID-1; decisions D4, D6, D8, D28, D30 and D37; the archived predecessor design; project rules and the four requested skills. Checked the design’s cited ranges against the files the author verified as tracked and not symlinks. No referenced store or scenario-to-task map was declared. This was a read-only review; no tests ran.

## Findings

### Critical (blocking)

1. **The two admitting-destination fixtures cannot reach their required state.** In `specs/incident-lifecycle/spec.md:77–79` and `:229–231`, X clears from A while Y keeps A open and admitting. The fixtures then use a rule edit to move X into B under the same rule ID. D14 and the requirement at `:201–203` instead send X straight back to A: its latest membership is in A, and the changed key does not override that. In the first fixture B therefore cannot close with X attached; in the second B cannot become X’s latest resolved membership. The owner’s batch-7 decision is not the defect. To exercise it, let A resolve before X fires into B, then have Y reopen A after the original key is restored and before X’s final firing. Keep the final assertions on X’s original row, A’s admission marker, the `closed` link and the absence of a successor. In the second fixture, let B resolve and keep the first- and last-join-time assertions.

### Moderate

1. **D9 promises a destination even when the rule no longer selects the alert.** The post-close requirement at `specs/incident-lifecycle/spec.md:61–63` unconditionally promises a landing incident and link. D5 runs selection only for candidate rules. If a rule is removed after X clears from its closed incident, X’s next firing creates no incident under that rule. If the rule later returns, D9’s latest-membership lookup still sees `left_after_close` and can add the link on a later repeat. Specify whether the link is owed on that later eligible observation, and test the removal-and-return sequence. This is an edge of the owner-chosen D9 policy; do not silently decide it.

2. **The second-rule repeat fixture does not require opening an incident.** The assertion at `specs/incident-lifecycle/spec.md:185–187` is now correctly scoped to R1. But the new fixture at `:193–195` only says X has no R2 membership; an R2 incident may already exist. That lets the test pass without proving an applied repeat can open an incident for a newly matching rule. Start with no R2 incident and assert that the repeat opens one with X as its first member while leaving X in R1.

3. **The final clear has no exact ledger contract.** The recovery requirement at `specs/incident-lifecycle/spec.md:283` both deactivates the last member and resolves the incident. D4 and `:375–387` do not say whether this writes `member_left` followed by `resolved`, or folds the leave into `resolved`. Clients would see different event sequences and version increments for the same recovery. Make the sequence explicit under the owner’s D4 folding decision and assert the exact kinds and versions on a final clear.

4. **The persisted lock-key encoding is missing from Carried constraints.** D6 stores the derived key on incidents, while D3 also requires callers to derive keys for candidate groups. If a later change alters the encoding, a new alert and an operator can lock different integers for the same group, or the new alert can keep retrying without discovering the stored key. Carry the requirement that derived and persisted keys agree for a group address to ADR 0039, including the encoding and the need for a coordinated migration if it changes. D6’s revised two-`int4` comparison is correct; cite the existing one-key convention with `correlia_server/schema/0020_correlation_publisher.sql:1` and `correlia_server/lib/src/schema/schema_steps.dart:148–209`.

5. **The duplicate-path citation is too broad for its claim.** `design.md:25` presents the persisted-key lookup in `pipeline.dart:905–920` as the only path by which a duplicate reaches the alert writer. The same-batch reconcile branch at `:873–882` also queues duplicate `StateInput`s without that lookup. Limit the ready-original claim to the persisted-key conflict path and describe the same-batch path separately. Keep the narrower incident-writer invariant: neither duplicate path contributes.

### Suggestions

None.

## Verdict

The candidate qualification fixes the removed-rule rejoin requirement, the repeat assertion now scopes membership stability to R1, and D6 no longer claims a collision advantage over an equally sized lock key. The owner’s batch-7 cap exemption is recorded consistently in D9 and the lifecycle requirement, but the two fixtures intended to prove it still depend on a transition D14 forbids. Escalate the blocking finding and the unresolved D9 edge to the owner before implementation.

VERDICT: USER_OVERRIDE

## Required Changes

CHANGES_APPLIED: n/a

Round 9 returned REVISE. The author fixed the Critical finding and Moderate 2, 4 and 5. Moderate 1 and 3 went to the owner, who answered on 2026-12-08: "Q1 closed link after rule removed and restored: yes, still owed. Q2 last member clears: one resolved entry. Q3: design approved, start the build." Both answers are now in the spec and in D4 and D9. These fixes were not re-reviewed; the pre-ship review covers the built change.

## Rebuttals

None.