# Review

## Metadata

- **Round:** 1 of at most 2
- **Prior round:** none
- **Reviewer:** Opus 5.6, an independent review arranged by the coordinator. GPT Astra wrote the design.
- **Reviewed:** The proposal, design, `teams` delta spec and tasks at `7d4c2b4d` against main `641d60ec`. Also the teams endpoint, People and its locks, the generated dispatch and client, `team_session.py`, every test that sets a team role, both access lists, the `teams` and `call-access` specs, ADR 0060, the sign-in and bundle guides, `changes/0.2.0.md`, issue #193 and the Serverpod 4.1.0 dispatch source.

On 2026-12-29 the owner decided that a `setMember` call without a valid role is refused before 0.2.0, without compatibility for the old form. The same day the owner approved this plan and its build: "Do you approve the plan for the team member role fix and its build? → Yes, build it with the role "remove"".

After round 1, the reviewer checked only the lines changed between `4e349016` and `33a1851c`. They record the owner's choice and approval and mark TM6 and TM7 red. Nothing else changed.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

- Task 1.1: ADR 0061 should say that the admin check comes after Serverpod has read the parameters. ADR 0060 says "before anything else is looked at", which is too broad for a missing parameter.
- Task 1.3: Also update the comments that describe null at `teams_endpoint.dart:50-51` and `people.dart:174-175`, and the class comment at `teams_endpoint.dart:10-12`.
- Task 1.4: "Who may do what" in `docs/sign-in.md` says that `teams` answers everyone but an admin with `notAdmin`. A request without a required parameter is the same small exception there.
- Test map: TM6 and TM7 send `remove` after this change, so today's code fails them. Fixed in `33a1851c`, which marks them red.

## Verdict

VERDICT: APPROVE

This verdict covers the plan at `33a1851c`: the full review at `7d4c2b4d` and the short check of the lines changed since. The reviewer ran strict validation, but no tests, build or database.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
