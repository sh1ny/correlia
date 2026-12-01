# Review

## Metadata

- **Round:** 6, Specwright FULL applied-design review.
- **Prior round:** Round 5 requested three repairs to D15, the bind-rollback amendment approved in item 224, event `e6254`.
- **Reviewer:** Codex, independent read-only review.
- **Reviewed:** `proposal.md`, `design.md`, `review.md`, `tasks.md`, and the `workspace-tooling` delta for `enrichment-demo`, compared with `HEAD`. This review covers the amendment and the round 5 repairs. Runtime qualification remains pending. No code ran and no services were contacted.
- **Receipt:** Codex CLI 0.172.0; OMP skipped as the current runtime; model and thinking left at CLI defaults (actual values not reported); process group `session`; no extra arguments or settings overlay.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

None.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

1. **Typed observer coverage confirmed.** A2, the startup and teardown protocol, and task 3.1 require an attempt-scoped typed observer from before startup through teardown. D15 stays disabled until the pinned Serverpod version qualifies the exact single selected-listener `EADDRINUSE` and the matching request-receiving task report. Qualification covers clean EOF, startup cancellation, and private postmaster and socket evidence before and after teardown. It also checks rejection of a different bind fault, unrelated errors on either side of the matching report, and incomplete observation, including attachment and flush failure.

2. **Identity and writer-stop proof confirmed.** The protocol matches the launch record, rollback candidate, and guard stop record to the locked run and `pgdata` identities, attempt token, and exact server PID and start ticks. The server receives stdin EOF directly. The guard uses the existing Linux subreaper mechanism and publishes its own stop record under the shared lock after reaping the server, adopted descendants, and log drain, even if the runner has died. The runner must verify these records and the disappearance of the witnessed database process and socket entries before publishing final proof. A surviving writer disqualifies rollback. The ordinary receipt still comes from the server after awaited shutdown returns successfully. Guard proof is additive, including when a later sweep uses that receipt.

3. **Positive and negative scenarios confirmed.** The dedicated real-process scenario requires the pinned cached rethrow and final rollback proof before a replacement starts in the same root. The negative scenario, test map, and task 3.3 require no replacement on observer failure, stale proof, PID reuse, missing before-state or live after-state database or socket evidence, a surviving writer, or failure after readiness. They also require a later sweep to preserve a candidate-only root after parent death. The accepted-socket ownership check remains in place, and the positive D15 test explicitly requires zero HTTP bytes at the foreign listener.