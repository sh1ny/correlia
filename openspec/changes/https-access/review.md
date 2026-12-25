# Review

## Metadata

- **Round:** 2 of 2, 2026-12-25
- **Prior round:** Round 1, REVISE on `02cd922f6a` against `754caf09`. One blocker, B1. Round 2 closed it.
- **Reviewer:** Claude Opus 5.6 in both rounds, independently commissioned by the coordinator.
- **Reviewed:** Round 2 covered `02cd922f6a..c2e44802fb`, the five spec files, the bundle and the affected tests and server code. The reviewer ran stock nginx against stand-in backends and rendered all five install choices with Compose 5.1.4. The reviewer did not run Correlia behind nginx, real mail, the second Docker pair, arm64 or a test suite.

## Findings

### Critical (blocking)

Round 1: B1. The early reply could leave the simulator and lab tests reading a missing or previously used code. The refused-send check could pass before the attempt. Round 2 confirmed that D5, task 2.2 and cases 59-62 cover both files and closed B1. No blockers remain.

### Moderate

None reported.

### Suggestions

Round 2 recommended keeping the guide's explicit command to stop the optional Alertmanager sender and dropping a test of Compose's own file precedence. The coordinator accepted both cuts.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. N1. In D5 and task 2.2, wait for the attempted send signalled by `beforeSend`, not a separate completion event.
2. N2. In D3, disable automatic restarts for nginx and limit its Docker log to two 5 MB files.
3. N3. In D3, set `create_host_path: false` on both nginx binds.
4. N4. In task 4.2, add the SMTP settings and origin to the existing `.env`.

CHANGES_APPLIED: yes

## Rebuttals

No rebuttals. The author applied N1-N4 at the locations above and both cuts in D3, the packaging spec, tasks 3.1, 3.2 and 4.2 and case 64. The round 2 report predates those edits. The reviewer then compared `c2e44802fb..2532de1d95` with that report on 2026-12-25 and confirmed all six items. This was a check of those items only, not a third round. The owner decides separately when to build.
