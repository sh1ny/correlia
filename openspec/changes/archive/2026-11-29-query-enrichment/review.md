# Review

## Metadata

- **Round:** 4
- **Prior round:** Round 3 required a controlled clock in the simulator query expiry scenario and accepted the other corrections.
- **Reviewer:** Read-only Codex architecture reviewer.
- **Reviewed:** The round 3 review and the simulator expiry scenario for Correlia M2 change 7, `query-enrichment`. The change covers the instant query matcher, simulator, leased processing, and credential boundaries, excluding demo change 9. This recheck covered only the outstanding scenario edit. `openspec/changes/query-enrichment/review.md`, `openspec/changes/query-enrichment/specs/rule-simulator/spec.md:21`

## Findings

### Critical (blocking)

None.

### Moderate

None outstanding.

### Suggestions

- Optional. Add a target-only publication test that publishes a registry with no rules, verifies that the simulator can use it with a draft, and checks that an unguarded registry edit is rejected. `correlia_server/lib/src/ingest/config_repository.dart:177`, `correlia_server/lib/src/ingest/config_repository.dart:259`

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Applied and verified in the spec. The scenario advances a controlled clock to the four-second query-phase deadline while time remains before the eight-second matcher cutoff. The expected outcome is unchanged. Affected queries report a fixed failure, apply no patch, and start no further requests. A later local rule still runs and applies its patch within the remaining matcher budget. `openspec/changes/query-enrichment/specs/rule-simulator/spec.md:21`

CHANGES_APPLIED: yes

## Rebuttals

- The reviewer accepts the controlled-clock edit. The round 3 dispositions for the query timestamp and simulator budget stand. `openspec/changes/query-enrichment/specs/rule-simulator/spec.md:22`, `openspec/changes/query-enrichment/review.md`