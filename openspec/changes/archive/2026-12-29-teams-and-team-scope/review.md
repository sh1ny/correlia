# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1 on `7fd065d5`, APPROVE_WITH_CHANGES without a blocker. It asked for six corrections and proposed cuts of about 850 lines.
- **Reviewer:** Opus 5.6, independent reviews arranged by the coordinator, one worker per round. GPT Astra wrote the design.
- **Reviewed:** Round 1 covered the proposal, design, delta specs and tasks at `7fd065d5` against main `a07662be`, with the affected server code and tests. Round 2 covered the changes from `7fd065d5` to `27818b2a` and what they touch: the call list and its registry test, People and its locks, schema steps 27 and 28, the tests named in the test map, the bundle, the source archive, the operator guides, `changes/0.2.0.md` and the load work left by the earlier parts.

The owner approved the six-part teams plan on 2026-12-25: "Yes, approve the plan". On 2026-12-28 the owner answered two questions about this part: "Yes, the guide is enough" and "Yes, only report it". This review does not claim approval of this part's plan or its build.

## Findings

### Critical (blocking)

None open. Round 1 had none either.

### Moderate

None open.

- Round 1, closed: The label check passed too early after an upgrade. Design step 3 and task 4.4 now say that an empty result proves nothing until every source has sent new alerts. The query matches the `alerts` table.
- Round 1, closed: Creating a team left a gap in which only admins saw its alerts. The roster and invitations now come first, and all calls are sent together.
- Round 1, closed: The number of calls was wrong. It is 35 calls and one stream, 36 rows.
- Round 1, closed: An admin could not list teams. An empty prefix now gives the first 50.
- Round 1, closed: The example had to be edited for each change. It now takes one call per line and refuses `teams/setMember` without `role`.
- Round 1, closed: The advice for a mistyped key described only the bad case. It now starts with the usual one.

### Suggestions

- Round 1, closed: Both administration indexes and step 30 are gone. D3 says that the approved plan named them and gives the measurements.
- Round 1, closed: `create`, `rename` and the two reads no longer lock the caller or use a special read view. The admin check still comes before validation, lookup and writes. `setMember` keeps the ordered People lock.
- Round 1, closed: The load matrix, AC15, the public calls and the browser comparison are smaller. The remaining tests cover the removed cases, and the load work left by the earlier parts is still measured.
- Round 2, for task 4.1: Add `team` and `team_member` to the tables that `_effects` compares in `call_access_e2e_test.dart`. Otherwise a refused call could write a team or grant unnoticed.
- Round 2, for task 4.4: `to_json` does not escape letters that look alike. Add `octet_length(team_id) AS bytes` to the query.
- Round 2, for task 4.4: Give the script's path from the bundle folder, `../../../correlia_server/tool/team_session.py`. Do not put the query inside the guide's `psql -c '...'` form, because it contains single quotes.
- Round 2, for task 5.1: D4 covers catching up through the long hidden backlog. A missed goal for the held reads on every poll goes to the owner.

## Verdict

VERDICT: APPROVE

This verdict covers the design at `27818b2a`. The reviewer ran strict validation, but no tests, build, database or speed measurement in round 2.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
