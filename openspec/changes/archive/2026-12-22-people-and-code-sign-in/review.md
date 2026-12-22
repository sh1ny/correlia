# Review

## Metadata

- **Round:** 3, amendment only
- **Prior round:** Round 1 identified two blockers. Round 2 approved both fixes and recorded `APPROVE_WITH_CHANGES`, applied.
- **Reviewer:** Cross-model review, OpenAI Codex.
- **Reviewed:** Owner answer 4, D3, D5, C10, the affected transaction steps and state descriptions, P8 and P9, tasks 4.1 and 4.2, roadmap entries 1a to 1d, the supplied amendment diff, prior review and installed `serverpod-database` skill.
- **Limits:** Read-only design review. No tests ran. The proposed database tests have not been implemented.

## Findings

### Critical (blocking)

**C-3. A signed-in viewer can exhaust the connection pool while an admin signs in. Blocking reason (b).**

D5 introduces a waiting lock on every active admin before checking the caller's authority. This brings back the connection dependency identified in round 1 through a different entry point.

Concrete sequence:

1. An admin starts code verification and locks their person row.
2. Before verification obtains its second connection, a signed-in viewer submits nine concurrent people changes. They can name different targets.
3. Under `design.md:61,178`, each transaction takes a connection and waits for the admin row before discovering that the viewer lacks authority.
4. The default ten connections are occupied. Verification needs another connection to record its attempt, as documented at `design.md:208`. The waiting transactions need verification to release the admin row.

PostgreSQL cannot resolve this as a row-lock deadlock because one dependency is in the application connection pool. Alert intake can stall until an operation times out.

The viewer needs neither admin privileges nor an unusually large request volume. Task 5.3 exercises code callers, not these new waiting callers.

The ordered locks themselves are correct. The problem is admitting unauthorized callers to their waiting queue.

### Moderate

None.

### Suggestions

**S-1. Keep the ordered lock and distinguish its two refusal paths.** Under PostgreSQL READ COMMITTED, a waiting `SELECT … FOR UPDATE` rechecks an updated row against its predicate. The transaction must inspect the returned role and active flag, including for a target that still matches by ID or email.

For mutual departures, the second caller has lost admin authority. For simultaneous self-departures, the second caller is still authorized but would remove the last admin. Both preserve the invariant. A newly promoted admin missing from the statement snapshot can cause a conservative refusal, never an unsafe approval.

Stable ID ordering prevents a row-lock cycle between people changes, including reinvitation. Ordinary sign-in locks one person with `noWait` and does not subsequently acquire another person row. No additional row lock or counter is needed.

**S-2. Clarify the three-admin control in task 4.1.** Both changes can succeed when two of three admins remove or demote themselves. They cannot both succeed when they remove or demote each other because the first change takes away the second caller's authority. Specify self-departures for that control.

P8 and P9 otherwise cover the required rule at the right test layer. For P9, assert the losing transaction's expected refusal rather than counting any exception as a loss. A deadlock victim must not make the test pass. Include one mixed removal and demotion race.

**S-3. Delete repeated history.** Remove “as the first version of this plan did” from D5 and “This replaced the first version of this plan, which allowed it” from Owner answer 4. The rejected alternative already records the decision. Step 5's “Both apply the D5 check first” also repeats step 3.

No current requirement, proposal statement or roadmap entry still permits the last admin to leave. The amendment adds no unnecessary persistent state or background work.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **C-3:** In D5 and Proposed calls step 3, reject callers who are not current active admins with a nonlocking current-person check before entering the ordered waiting lock. Retain the authoritative recheck on the locked rows. Use the existing transaction and role lookup, without another lock, pool or retry scheme.
2. Extend task 4.1 to hold an admin's person row behind a barrier and issue more concurrent unauthorized people changes than pool slots. Require authorization refusals and successful alert intake before releasing the barrier. Retain P8 and P9 unchanged.

CHANGES_APPLIED: yes

## Author's note after the review

The author applied these changes after this one check. **No reviewer has checked them again.** The coordinator approved them on 2026-12-22 and asked that the first code review check the C-3 fix by name. This was the coordinator's decision, not the owner's.

- **C-3:** fixed in D5, Proposed calls step 3 and Resource Bounds. A plain read refuses anyone who is not a current active admin before the waiting lock. The check on the locked rows stays.
- **Task 4.1:** now holds an admin's row, sends more viewer changes than pool slots, and requires refusals and a successful alert intake before the row is released.
- **S-1 and S-2:** task 4.1 uses self-departures for the three-admin control, adds a mixed race and asserts the expected refusal. Flow & State Gaps names both refusal paths.
- **S-3:** the repeated history is gone.

**Non-blocking note.** A real admin who sends nine or more people changes at once while an admin signs in can still fill the pool until a timeout. That person is not on the list this change defends against, so nothing is built for it.
