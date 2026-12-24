# Review

## Owner approval

On 2026-12-24 the owner answered both questions on the plan page for PR 4:

- "Approve the plan for PR 4, and build it?" Answer: "Approve and build"
- "Is the new wording for PR 4 fine?" Answer: "Yes, use it"

The second answer covers the seven rows of the "Wording for approval" table on that page. The owner has not yet accepted how the undrawn states look, or any visible difference from the drawings or from today's screens. Task 6.4 stays open for that.

## Metadata

- **Round:** 2 (final design round)
- **Prior round:** Round 1, APPROVE_WITH_CHANGES. A server restart could lock signed-in readers out, because the console read the "still starting" refusal as a local denial. Four edits were required. Edits 1, 2 and 4 are applied, and edit 3 is placed in the tasks instead of the spec.
- **Reviewer:** cross-model (Claude Opus 5.6; OpenAI wrote the plan)
- **Reviewed:** the supplied round 1 to round 2 diff of `design.md`, `coverage.md` and the draft `tasks.md`; the quoted `openspec/specs/operator-console/spec.md:62-66`; and the round 1 finding with its source citations. Source files were not reopened this round, and nothing was run.

## Findings

**What would an experienced operator set up here?** They would have the server refuse work until it is ready, using a reply clients recognise as temporary, and have clients retry with backoff. In plain HTTP that is a 503 plus retry. The correction does the same with the existing exception, its `message` value and the console's existing backoff.

Holding traffic at the relay until `/startupz` passes is also standard, but it is not simpler here. It would change the relay, AC4 would still need the server's own refusal, and the browser would still need to retry. There is no simpler standard solution that blocks this plan.

### Critical (blocking)

None open.

**Round 1, Critical 1 (categories (c) and (a)): resolved.** The original harm was: the server restarts, an early retry gets the not-ready refusal, the console treats it as a local denial, the lists clear and retries stop. The correction breaks that sequence as follows:

- **Server:** D2 gives only the not-ready branch the fixed message `server_starting`, and only after locality passes. A disallowed peer still gets the ordinary local denial. AC4 still holds, because a starting server refuses access.
- **Console:** D4 classifies that reply before local denial, whether it comes from `me.get`, a list or panel read, or a stream. Rows and identity stay, the connection is marked interrupted, and the existing backoff continues without reader action.
- **First entry:** the reader sees the unanswered-check notice, not the access heading.
- **Real refusals:** a 401 or local refusal is explicitly excluded from this retry, so UI27 and session-loss clearing are unchanged.
- **Proof:** the UI25 row is now red with a named test. Task 4.1 injects the reply separately from each source and then succeeds. Task 2.2 checks that the message is not given to disallowed peers.

### Moderate

None.

### Suggestions

None that need action.

**What can be deleted from this correction?** Nothing has to go. It adds no table, job, lock, process, cache, config flag or wire type. If the builder wants less text, the UI25 recovery wording in task 4.2 repeats D4 and task 4.1 and can be shortened to a reference. The separate test cases in 4.1 should stay.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

This verdict covers the round 2 design and the draft task text shown in the diff. Owner approval is separate.

## Required Changes

These are the round 1 edits, re-checked. There are no new ones.

1. **`design.md`, D2, distinguishable not-ready refusal:** applied.
2. **`design.md`, D4 and diagram T2, temporary refusal is retried:** applied.
3. **UI25 restart criterion:** equivalent placement accepted. The full criterion is in task 4.1 and mapped to UI25. The existing Server restart scenario already requires the console to reconnect and resume after a restart, so no normative requirement is missing. The spec's rule that access denial does not follow transport recovery still applies to real denials. D4 correctly treats the startup reply as part of restart recovery.
4. **`tasks.md`, red UI25 row, named test, and tasks 4.1 and 4.2:** applied in the draft. The final `tasks.md` must carry this text unchanged in substance.

CHANGES_APPLIED: yes

## Rebuttals

- **Critical 1, edits 1, 2 and 4:** fixed in D2, D4, diagram T2 and the draft tasks. Accepted by reviewer.
- **Critical 1, edit 3:** the author placed the criterion in task 4.1 instead of the spec, because the existing scenario already requires the behaviour and the owner reserved spec changes. Accepted by reviewer.