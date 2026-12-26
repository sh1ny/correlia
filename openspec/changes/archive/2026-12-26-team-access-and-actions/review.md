# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1 on `f13c1858`, APPROVE_WITH_CHANGES with no blockers. It asked for shorter timeout text and four small fixes, and it put one choice to the owner.
- **Reviewer:** Opus 5.6, independent review arranged by the coordinator. GPT Astra wrote the design.
- **Reviewed:** Round 1 covered the proposal, design, delta specs and tasks at `f13c1858` against main `a3e81e36`, the affected server code and tests, and the Serverpod 4.1.0 source. Round 2 covered the changes from `f13c1858` to `b35379c0`, what they touch, and every existing test that expects one of the changed error replies.

The owner answered two questions on 2026-12-26:

- "Which error order should incident actions use?" Answer: "One order for everyone".
- "Do you approve the plan for part 2, and may the build start once the corrections are checked?" Answer: "Yes, approve and build".

## Findings

### Critical (blocking)

None in either round.

### Moderate

- Round 1, closed: The design gave step 27 a one-hour timeout for foreign-key validation. PostgreSQL does not check existing rows when it adds a nullable column with no default. The design now keeps the standard timeouts.
- Round 1, closed: `people_test.dart` deletes every person before each test, which the new foreign key would refuse once a membership remains. Task 2.1 now deletes `team_member` rows first.

### Suggestions

- Round 1, closed: The design kept a separate error order for installations without teams. The owner chose one order. The design, specs, tasks and test map now agree on it, and I12 is gone.
- Round 1, closed: Task 5.3 now adds the new tables and column to the repair list.
- Round 1, closed: The `team-access` spec now says that the decision covers only the eight `incidentOperator` calls in this release.
- Round 1, closed: `tasks.md` now says that AC1 and P11 can pass before the feature exists.
- Round 2, for task 5.3: `docs/ingest-pipeline.md` says "The storage check runs before incident lookup and version checks for a new key." Replace it with "For a new key, the storage check runs after the access check and before version checks. A missing or hidden incident gives `not_found` even when storage is full."
- Round 2, no edit needed: The shortened `team-access` paragraph no longer says that one snapshot covers every named incident. D4 step 4 says so, and TA2 tests it.

## Verdict

VERDICT: APPROVE

The single order gives hidden and missing incidents the same answer for every kind of caller. This verdict covers the design at `b35379c0`. The reviewer ran strict validation and one isolated PostgreSQL probe, but none of the repository's tests.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
