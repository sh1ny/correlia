# Review

## Metadata

- **Round:** 2 of 2, 2026-12-26
- **Prior round:** Round 1, REVISE on `4c3bac46ba` against `86145075`. Round 2 closed all three blockers.
- **Reviewer:** Opus 5.6 in both rounds, commissioned separately by the coordinator.
- **Reviewed:** `4c3bac46ba..910e15e82c` and the effects of those changes. The reviewer checked the workflow locally, exported a scratch context, resolved the locked packages and analyzed both server entry points. No product build or GitHub run.

## Findings

### Critical (blocking)

Round 1 findings, all closed in round 2:

1. A curated second source tree duplicates `git archive`. Use export exclusions, a root build context and a Dockerfile-specific allowlist.
2. The release workflow repeats GitHub's CI, approval, integrity and signing checks. Call CI directly, use the protected job and promote one draft.
3. The archive lacks Kyle Hubert's MIT notice for `gen_random_uuid_v7()`.

### Moderate

None reported.

### Suggestions

Round 2 confirmed the round 1 cuts. Task 2.1 now says to write the Flutter stage and its ignore entries before the arm64 proof and extend them in 2.2.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Describe the locally built image, not a candidate archive, in `specs/linux-image/spec.md`.
2. Give the missing `correlia:<tag>` lookup an explicit failure in D2 and update the fake Docker task.
3. Name every check that needs the Git checkout in D1 and task 1.3.
4. State the risk of doubling the test estimate and report the count after group 2.

CHANGES_APPLIED: yes

## Rebuttals

No rebuttals. The author applied all four edits at `ac1793583f`, and the reviewer confirmed them on 2026-12-26. The verdict assumes the owner accepts GitHub's release signature alone and drops the file-by-file comparison. Both decisions and build approval remain pending.
