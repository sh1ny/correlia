# Review

## Metadata

- **Round:** 1 (re-check of its Required Changes only)
- **Prior round:** Round 1 full review: APPROVE_WITH_CHANGES, no Critical findings, seven Moderate findings and eight Required Changes.
- **Reviewer:** cross-model CLI (Claude, claude-opus-5-5)
- **Reviewed:**
  - Change artifacts: updated `proposal.md` and `design.md`, both delta specs, `evidence/baseline.md`, the previous `review.md`, the schema and the review template. The deltas were compared with the requirements they modify in the main specs.
  - Code: `ingress.dart`, `admission.dart`, `rate_limiter.dart`, the cited status query in `queue_operations.dart`, and the cited lines of `sender.dart`.
  - Tests and docs: the affected parts of the pressure, generic ingress and hot-group tests, the Icinga 2 delivery limits in `docs/ingest-pipeline.md`, and a search for `429` and `Retry-After` across docs, specs, tools and server code.
  - Not opened: the external Alertmanager GitHub links. The design now lists those claims as assumptions.
  - Not run: this was a read-only re-check. No tests, Docker stack or `openspec validate`.

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

The central design still holds against the code:

- A refusal at reservation or storage settlement rolls back to the savepoint, so it leaves no raw row or receipt (`admission.dart:149-159,230-243,265-268`).
- The live receipt is checked before capacity, so a retry after a lost `202` still returns the committed result (`admission.dart:203-215`).
- The source kind is checked before either bucket is spent, so the Alertmanager-only mapping is safe for bearer, path-token and HMAC requests (`ingress.dart:321-325,355-358,398-401`).

### Critical (blocking)

None.

### Moderate

All seven findings are fixed. None remains open.

- **M1. The real Alertmanager proof had no scenario and no plan. Fixed.** The source-ingress delta has a success and a failure scenario (`specs/source-ingress/spec.md:85-95`). `design.md:154-160` plans the real run, including several groups refused together.
- **M2. The external evidence was neither checkable nor listed as an assumption. Fixed.** A1 to A3 record the claims, why they were not checked and what depends on them (`design.md:49-53`). `evidence/baseline.md` holds the three runs.
- **M3. An Alertmanager rate refusal lost its only diagnostic. Fixed.** D2 logs `reason=rate_limit`, and a scenario requires it (`design.md:34`, `specs/source-ingress/spec.md:40-42`).
- **M4. The new counters had no production reader. Fixed.** Inbox and storage refusal logs now include the updated count for that reason. The design says the counts are process-local and that no metrics API reads the snapshot (`design.md:34,120,145`).
- **M5. Two citations did not show their claims. Fixed.** The corrected ranges show the outcome logging and the request slots (`design.md:9,20,129,131`).
- **M6. Carried constraints omitted facts a later change could break. Fixed.** C4 to C6 record them, each with ADR 0041 as its only destination (`design.md:60-62`).
- **M7. The documents and tests that state the old contract were not listed. Fixed.** `design.md:162` names them.

### Suggestions

- **G1. Keep the `outcome=<status>` log prefix.** Applied: D2 appends `reason=` after it.
- **G2. Say that C3's requirement is already in the main spec.** Applied (`design.md:59`).
- **G3. Remove the branch-gate paragraph from Context.** Applied in the design. The text now sits in the proposal's Impact section, where no design decision depends on it.
- **G4. Leave the dated M2 real-feeds report unchanged.** Applied (`design.md:162`).
- **G5 (new, not blocking). Say which refusal the failure run covers.** "Pressure outlasts an Alertmanager flush" applies to inbox and source-rate refusals, but the plan holds only an inbox seed past the deadline. Either state that this case represents both, because the two share the same no-commit result, or map the persistent rate case to an ingress test in `tasks.md`.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

The requirement for `CHANGES_APPLIED: yes` is met: all eight items are applied. None reverses S1 or S2.

1. **(M1) Add the retry scenarios: applied.**
   - The success scenario covers inbox and source-budget refusals. It requires a retry in the same flush, `202`, one firing observation and one incident.
   - The failure scenario requires no work or receipt and a logged reason for every refused attempt.
2. **(M1) Add a verification plan: applied.**
   - **Stack:** it pins the image tag and digest, and describes a private stack with a separate API and worker, plus teardown.
   - **Flush proof:** success runs use a 1-minute group interval and require exactly one flush before the `202`.
   - **Pressure:** count, age and rate pressure are each caused and cleared without writing to the queue.
   - **Results:** several groups are refused together, stored payloads and incidents are counted, and results go to `evidence/alertmanager-retry.md`.
3. **(M2) Replace "None" in Assumptions: applied.**
   - A1 to A3 cover the baseline, the `429` and `5xx` classification, the ignored `Retry-After`, and the backoff and deadline.
   - A1 separates this check's 0.35.1 from the 0.35.0 pin, and `docs/verification/m2-real-feeds/compose.yaml:32` confirms the pin.
   - The baseline supports the claim: each probe shows one `429`, no retry and no stored firing row after the next flush.
   - The evidence file is in place but not yet committed, because the whole change directory is untracked. It must go into the same commit as the other planning files.
4. **(M3) List the full reason set: applied.** D2 lists `inbox`, `storage`, `output` and `rate_limit`, and says other `503` responses keep their existing logging. The new scenario also requires that a rate refusal increases neither the inbox nor the storage counter.
5. **(M4) Correct the failure table and mechanism ledger: applied.** The author kept the counters and gave them a reader in the refusal logs. The scenario at `specs/source-ingress/spec.md:36-38` requires that output, so the counters are no longer visible only to tests.
6. **(M5) Fix the citations: applied.** `ingress.dart:155-161,225-228` shows the outcome logging, and `ingress.dart:178-196` shows the 16-slot and HMAC 8/2 limits.
7. **(M6) Add the carried constraints: applied.** C4 covers the rejected `429` and its reason, C5 the ignored `Retry-After`, and C6 the absence of a retry scheduler or fairness policy.
8. **(M7) List the affected documents and tests: applied.**
   - The design names the architecture, plans, pipeline doc, runbooks and the three status tests.
   - It adds the Alertmanager HMAC rate case and narrows `incident_hot_group_test.dart:171` to `503`.
   - It requires the Icinga 2 delivery limits to name shared pressure as a cause of loss in both credential modes.
   - `generic_ingress_test.dart:191` correctly stays on `429`, because it checks a generic source's rate limit.

CHANGES_APPLIED: yes

## Rebuttals

None. The author fixed every Moderate finding and rebutted none.