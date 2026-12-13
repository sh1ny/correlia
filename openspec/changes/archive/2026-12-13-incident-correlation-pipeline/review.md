# Review

## Metadata

- **Round:** 3 (owner-authorized after two consecutive REVISE rounds). This is the required-change recheck, not a new full round.
- **Prior round:** Round 2 was REVISE: C-1 subscribed accounting, and M-1 to M-5 on waits, reserves, regex, crossing retention and fanout. Round 3 was then APPROVE_WITH_CHANGES with three Required Changes outstanding.
- **Reviewer:** cross-model CLI (Claude, Opus 5.5)
- **Reviewed:**
  - **Change artifacts:** the round 3 `review.md`, `proposal.md` and `design.md`, plus the `durable-pipeline`, `correlation-rules` and `matcher-rules` deltas, all in full. I only searched the other deltas, for publisher, cutoff, wait, deadline and `batch_bound` wording.
  - **Current specs:** `durable-pipeline`, `correlation-rules` and `matcher-rules` in full. I searched the rest for publisher-version and fanout-bound wording.
  - **Sources, in part:** `pipeline.dart` (deadline, lock-wait classification, key reservation, retention and error recording) and `config_repository.dart` (publisher version). I also searched the publisher fences in the schema SQL, including `0023_incidents.sql`.
  - **Architecture and ADRs:** the retry section of ADR 0017, and retry and reserve lines in `openspec/architecture.md`.
  - **Limits:** this was a read-only recheck and nothing was executed. I did not repeat the full review. Its other conclusions carry over from round 3.

## Findings

### Critical (blocking)

None.

### Moderate

None open. All three round 3 findings are resolved.

**M-1. Deadline classification after a lock wait: resolved.**

- D15 and design section 5 charge a deadline expiry unless measured waits total at least one second (`design.md:140`, `design.md:413`).
- Section 5 also says why elapsed time minus waits cannot classify a wall-deadline abort. No text still uses that subtraction for this purpose.
- Lock acquisition timeouts stay free. This matches the current treatment of `55P03` and of cancellations at explicit lock calls (`pipeline.dart:247-257`, `1449-1456`).
- The delta covers both sides of the threshold, and a row that keeps exceeding the deadline now parks on the fifth charged attempt (`durable-pipeline` delta, lines 53-63).
- The owner's choice is recorded in D15, the decision summary and C25.

**M-2. Observation-key waits and lost enrichment: resolved.**

- Key reservation is now an explicit, measured lock boundary (`design.md:415`). It uses a savepoint probe, rolls back on `55P03` and times the repeat with the normal lock timeout. The cited source range is the blocking insert (`pipeline.dart:890-904`).
- The added 20 ms probe length and the rule to count the failed probe's wait once are consistent with the request.
- Section 2 rolls back and retries without charge if measured waits alone prevented optional work from starting (`design.md:355`). Subtracting waits is valid here because the check runs at a chosen point, not at a wall-deadline abort.
- D17 is limited to a missed start. An overrun after optional work begins still drops only the unfinished patch. This agrees with "A cutoff can remove a match" and with the retained `matcher-rules` cutoff scenario.
- The design says D15's one-second threshold does not apply to D17, so the two policies do not conflict.
- The required scenario is present (`durable-pipeline` delta, lines 100-102). It is reachable, because the current lock timeout is five seconds and the cutoff is two (`pipeline.dart:454`).
- The owner's choice is recorded in D17, the decision summary and C27.

**M-3. Contradicting specs: resolved.**

- The `correlation-rules` delta raises the floor to publisher version 6, updates the current-publisher scenario and adds the version-5 rejection. The other scenarios are unchanged. The code and schema are at version 5 today, which is the expected starting point (`config_repository.dart:14`, `0023_incidents.sql:6`).
- The `matcher-rules` delta keeps the full requirement and all nine scenarios. Only the fanout scenario changes. It now allows a `batch_bound` failure when mandatory incident copies exceed the combined limit, which agrees with D3, C15 and the `output-delivery` delta.
- Both capabilities are listed under "Modified Capabilities" (`proposal.md:25-26`).
- My search of the other current specs found no further publisher floor or fanout bound that would conflict.

### Suggestions

These carry over from round 3. They were not Required Changes and do not block.

- **S-a. Probe alert rows with `SKIP LOCKED`.** Section 5 still uses `NOWAIT` in a recoverable subtransaction. One per alert could create up to 1,000 subtransactions, well past PostgreSQL's 64-entry per-backend cache. Either use `SKIP LOCKED` or probe by page.
- **S-b. Take the `events` relation lock at one fixed point.** Its order relative to the group locks still depends on whether the row has quarantine work.
- **S-c. Say that the COR-6 producer resends refused requests.** The design now records refusals by status, but does not say how the run still reaches 10,000 members after a 429.
- **S-d. Name `openspec/architecture.md:232` in the ADR 0040 update list.** That row still says retries stop at five and the batch is then split.

## Verdict

All three Required Changes are applied and verified in the current artifacts. The edits match the owner's two retry-policy choices, and I found no new contradiction in the rechecked areas.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **Fix the D15 classification (M-1): verified.**
   - D15 and design section 5 use the rule "Retry a deadline expiry without charge only if measured waits total at least one second. Otherwise charge it."
   - Section 5 explains why elapsed time minus waits cannot classify the failure, and lock acquisition timeouts stay free.
   - The `durable-pipeline` delta has the revised "A successful wait consumes the deadline", the new "A brief wait does not excuse excess work" and the revised "Persistent incident work exceeds the processing deadline".
2. **Measure key-reservation waits and protect enrichment from them (M-2): verified.**
   - Section 5 includes observation-key reservation with the savepoint probe and timed repeat.
   - Section 2 has the uncharged rollback for a missed optional start, limited to rows that can change incidents and have optional work.
   - The `durable-pipeline` delta has "A key wait does not discard enrichment".
3. **Add the two missing spec deltas (M-3): verified.**
   - `specs/correlation-rules/spec.md` has the full requirement at version 6 and the version-5 rejection scenario.
   - `specs/matcher-rules/spec.md` has the full requirement and the revised fanout scenario.
   - `proposal.md` lists both capabilities.

Outstanding: none.

CHANGES_APPLIED: yes

## Rebuttals

None submitted. M-1, M-2 and M-3 were fixed as cited above.

## PR #110 scheduling amendment (D18 and D19)

Claude Opus 5.5 reviewed the first turn design and implementation and requested revision.
It found no lock inversion or persistent holder after worker death. It found one critical
fairness problem and five moderate issues:

- C-1: record the gap at durable failure, parking and deferral as well as success. After
  rollback the recorder skips a new holder rather than waiting on it.
- M-1 and M-2: bound busy jitter at 0.5–1 second, keep it separate from failure backoff and
  ignore a gap more than one second in the future.
- M-3 and M-4: alternating wide sources and 416-group rows both missed the measurement bar.
  The owner's source-only trial missed with two workers. The expanded turn also counts
  membership work and compares the first eligible receipts from all sources during the gap.
- M-5: use production clocks for all four load cases and cover the query lease separately
  with a controlled clock.

`evidence/independent-progress.json` records each experiment. The comparison covers one
machine and one run per case. The first turn trial used an injected clock, the final
comparison did not. The guide covers repeated queries and the shared admission cutoff.
Claude Opus 5.5 rechecked the amendment on 2026-12-13 (APPROVE_WITH_CHANGES).
It verified C-1 and M-1 to M-5, found no critical issue, and recomputed all four passing
runs. Its three remaining findings concerned the comparison and limits of the measurements.
The evidence and ADR distinguish the slower baseline from the earlier trial. The design and
operator guide now describe contention among small sources and the cost of the thresholds.

### PR feedback round 3: D20, 2026-12-13

Claude approved the deferred receipt hold with no critical or moderate findings. It checked
the raw lock, leases, rollback, every release path and the four recorded workloads. The reviewer
read the working files without a shell and did not run tests. The design now gives the cost to
later clears, the throughput figures and the difference between wall and monotonic timestamps.
The remaining suggestions concern recording near the deadline, documenting the marker in the
architecture and measuring the claim plan with a large backlog.