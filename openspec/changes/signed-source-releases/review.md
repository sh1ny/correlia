# Review

## Metadata

- **Round:** 1 of 2, 2026-12-26
- **Prior round:** None.
- **Reviewer:** Opus 5.6, commissioned separately by the coordinator.
- **Reviewed:** Planning commit `4c3bac46ba` against `86145075`.

## Findings

### Critical (blocking)

1. A curated second source tree duplicates `git archive`. Use export exclusions, a root build context and a Dockerfile-specific allowlist.
2. The release workflow repeats GitHub's CI, approval, integrity and signing checks. Call CI directly, use the protected job and promote one draft.
3. The archive lacks Kyle Hubert's MIT notice for `gen_random_uuid_v7()`.

### Moderate

None reported.

### Suggestions

Cut the extra toolchain manifests, staged image comparison, duplicate transfer checks, fake release commands and automated restore drill. Name the arm64 proof runner and show the operator how to verify and transfer the release.

## Verdict

VERDICT: REVISE

## Required Changes

The author revised D1 and SR1/SR2 for the archive and notices, D2 and LI2/LI3 for the local build, D3/D4 and group 4 for publication, and D5 for transfer and recovery. The owner has not yet approved relying on the release signature alone or dropping the staged comparison. Round 2 belongs to the coordinator and checks only the revisions and their effects.

CHANGES_APPLIED: n/a

## Rebuttals

No blocker disputed. Keep `openspec/` because 35 relative links depend on it. Exclude the frozen compatibility descriptor because it embeds third-party definitions. Compose lists dependencies and repeats the shared image, so select one Correlia tag. The release query paginates instead of stopping at 100. The verifier reads attestations. SR11 keeps two negative cases for lock drift and altered plugin bytes.
