# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Connect the raw processor, alert service, incident writer and two transports. |
| T2 State | Yes | Persist crossing work, delivery identity and incident pin counts. |
| T3 Concurrency | Yes | Workers can discover different memberships before either locks an alert. |
| T4 Boundaries | Yes | Add a snapshot field, a CloudEvent type and an offline schema step. |
| T5 Volume | Yes | One firing can accumulate active memberships across publications. |
| T6 Risk | Yes | A partial commit can lose a recovery. A group value can contain a secret. |

TIER: FULL

## Context

Scope and owner choices: proposal.md, S1 to S8. Review real callers. In-process callers follow the documented writer order. Extra guards against hypothetical misuse are notes, not blockers. External alerts, rules, labels, hosts, webhooks and real races are in scope.

The processor currently calls the alert service before accounting for the retained events and applying matcher patches (`correlia_server/lib/src/pipeline/pipeline.dart:937-945`, `correlia_server/lib/src/pipeline/pipeline.dart:1017-1079`). The alert service creates or locks rows, including a retry if a conflicting row disappeared, and orders duplicates last (`correlia_server/lib/src/state/alert_state_service.dart:89-105`, `correlia_server/lib/src/state/alert_state_service.dart:110-155`). The pipeline needs the **final** event to find groups **before** those locks. The writer discovers groups with an optional alert ID and repeats the membership lookup under lock (`correlia_server/lib/src/incident/incident_writer.dart:250-284`, `correlia_server/lib/src/incident/incident_writer.dart:345-399`).

Two processing paths converge on the same commit: local rules and leased query staging (`correlia_server/lib/src/pipeline/pipeline.dart:690-712`, `correlia_server/lib/src/pipeline/pipeline.dart:735-761`). The lease fence locks the raw row (`correlia_server/lib/src/pipeline/query_lease.dart:109-119`). The new work belongs inside that commit, not in staging or a later job.

## Decisions

### D1: Select and contribute from the retained event

- **Choice:** Use the accepted enriched event for selection, host and incident severity. Advance the alert from source evidence.
- **Rejected:** Correlate on normalized input before the matcher because consumers would see a different group or severity from the event they received.
- **Reversal cost:** high, stored contributions survive rule edits.
- **Important:** yes, changes what users see.
- **Chosen by:** user, item 388, second set Q1 A.

### D2: Require one JetStream destination

- **Choice:** An opted-in NATS destination must cover both the event family and `correlia.v1.incident.>` on the configured stream. Event-only destinations keep their contract.
- **Rejected:** Discover a second stream for incidents because the destination would no longer identify which stream must acknowledge the work.
- **Reversal cost:** high, operator provisioning and consumer contract.
- **Important:** yes, binds external configuration.
- **Chosen by:** user, item 388, second set Q2 A.

### D3: Charge all requested copies together

- **Choice:** Apply the combined byte, per-output count and blocking minima in `Account for incident and alert intents together`. A bound failure parks the row for replay with `batch_bound`.
- **Rejected:** An independent incident allowance because it could exceed the completion reserve for accepted work. Truncation would hide effects from subscribers.
- **Reversal cost:** high, governs admission and on-disk accounting.
- **Important:** yes, changes operator limits.
- **Chosen by:** user, item 388, second set Q3 A.

### D4: Give required correlation its own allowance

- **Choice:** Apply `Complete selection or roll back` in processing and use the same allowance in preview. An incomplete required selection spends an internal attempt under S8.
- **Rejected:** Reuse the optional matcher budget, or give correlation only 100 ms. A busy server or a large regex-heavy batch could repeatedly park valid alerts.
- **Reversal cost:** medium, affects replay frequency.
- **Important:** yes, changes failure and preview semantics.
- **Chosen by:** user, item 388, second set Q4 B.

### D5: Forecast, then verify under locks

- **Choice:** Run the same pure ordered alert fold twice. Enrich and select once between the folds. Compare only decisions that determine retention, routing or writer input. Roll back on a consequential difference.
- **Rejected:** Lock alerts before selection because an intersecting writer could hold a group and wait for an alert this transaction holds. Selecting every possible patch combination would grow exponentially.
- **Reversal cost:** medium, local to the processor and alert service.
- **Important:** no, internal sequencing under the prescribed lock order.
- **Chosen by:** agent.

### D6: Capture effects at the ledger write

- **Choice:** Have the incident writer pass each pipeline entry and its post-effect projection to a transaction-local collector. Insert crossing work from that same entry, even with no subscribers. Skip the projection and encoding when no subscriber needs it.
- **Rejected:** Fetch the incident by ID at the end of the batch because every earlier version would then describe the final state.
- **Reversal cost:** medium, internal writer projection.
- **Important:** no, implements S6 and S7.
- **Chosen by:** agent.

### D7: Keep transport identity separate from cause evidence

- **Choice:** Add a nullable message UUID to the partitioned outbox. Preserve the existing event tuple as the canonical cause. Use the message UUID where present at claim time.
- **Rejected:** Create synthetic canonical events for incident messages because the simulator and retention would treat them as decoded alerts.
- **Reversal cost:** medium, additive SQL and one claim projection.
- **Important:** no, internal mapping of S7 onto the queue.
- **Chosen by:** agent, implementation delegated in the dispatch.

### D8: Track pin reachability on the capacity row

- **Choice:** Count pending incident pins separately within each output's total pins. Validate under the capacity lock at publication and pin adjustment. Distinguish opted-in NATS definitions by storing the derived subscription in their canonical plugin configuration.
- **Rejected:** Scan pending work on publication because backlog size would dictate lock duration. Sharing a running event-only instance could skip the stream check.
- **Reversal cost:** medium, forward SQL step and plugin definition derivation.
- **Important:** no, internal enforcement of S5, D2 and D3.
- **Chosen by:** agent, implementation delegated in the dispatch.

### D9: Bound advisory locks across all writers

- **Choice:** Map every signed group key monotonically to one of 1,024 ordered advisory lock buckets. Store and check exact keys, including both COR-9 probes. Supersede the advisory mapping in ADRs 0017 and 0039.
- **Rejected:** One guard row per group requires durable state and reclamation. Rejecting rows above a key cap could strand a recovery. One advisory lock per key risks exhausting shared PostgreSQL memory for unrelated sessions.
- **Reversal cost:** high, every writer must switch together.
- **Important:** yes, binds future writers.
- **Chosen by:** user, item 388, design review Q1 A, 2026-12-12.

### D10: Batch the work, not the transaction

- **Choice:** Keep the input limits and ten-second processing deadline. Use set-based reads and writes around the ordered state fold. Prove a maximum-width first-firing batch on embedded PostgreSQL.
- **Rejected:** Extending the transaction could stall the activity watermark and shutdown. A smaller input cap would reject previously accepted deliveries.
- **Reversal cost:** high, binds input and processing guarantees.
- **Important:** yes, changes the handling of storm traffic.
- **Chosen by:** user, item 388, design review Q2 A, 2026-12-12.

### D11: Fence processing transactions at the raw row

- **Choice:** Require a transaction-local processor marker for updates and deletes of pending rows. Set it in current worker transactions, including errors and deferrals.
- **Rejected:** A startup warning cannot stop an old worker from committing a clear without closing its memberships. An alert trigger alone misses eventless raw completion.
- **Reversal cost:** medium, internal schema step and worker marker.
- **Important:** no, enforces the offline upgrade contract.
- **Chosen by:** agent.

### D12: Desynchronize transient retries

- **Choice:** Jitter the existing backoff with an injectable random source. Treat PostgreSQL `53200` as transient resource pressure and count it separately.
- **Rejected:** A fixed retry schedule can line up all workers after a lock timeout. Charging shared memory pressure would park unrelated work.
- **Reversal cost:** low, a scheduling function and error classification.
- **Important:** no, implements ADR 0017 and S8.
- **Chosen by:** agent.

### D13: Protect required work from optional enrichment

- **Choice:** Reserve eight seconds for required work on rows that can change incidents. Keep the existing cutoff elsewhere. A lost patch can cause a dependent match to disappear. Explain preview differences.
- **Rejected:** A five-second reserve or leaving only two seconds for wide rows risks parking the entire row when the matcher runs late.
- **Reversal cost:** medium, affects which labels and groups appear.
- **Important:** yes, user-visible selection.
- **Chosen by:** user, item 388, round 2 Q2 A.

### D14: Account for the batch, not each copy

- **Choice:** Aggregate insert accounting by output, commitment, child and cause. Prove the full subscribed limit with the production deadline, in addition to the wide-row proof. Do not reduce the approved limits if a proof fails.
- **Rejected:** Repeated updates to one capacity row and repeated parsing of the same snapshot can dominate the deadline even with one bulk insert. A lower delivery cap would reject accepted work.
- **Reversal cost:** medium, touches partition accounting.
- **Important:** yes, protects accepted input and delivery limits.
- **Chosen by:** user, item 388, round 2 Q1 A. The owner authorized revision and a third Claude review, not a waiver.

### D15: Count successful contention separately

- **Choice:** Track measured waits per attempt. Retry a deadline expiry without charge only if measured waits total at least one second. Otherwise charge it. One second is a chosen policy threshold, not a measured cost. Lock acquisition timeouts, deadlocks, serialization conflicts and changed lock sets remain free.
- **Rejected:** Excusing any successful wait can prevent a slow row from ever parking. Extending the deadline would hold back the feed.
- **Reversal cost:** medium, governs which failures reach replay.
- **Important:** yes, user-visible retry policy.
- **Chosen by:** user, item 388, round 3 Q1 A.

### D16: Reuse completed regex checks within one row

- **Choice:** Cache successful boolean evaluations by exact pattern and value for correlation. Reuse compiled expressions in the regex isolate. Bound both caches and keep the independent time limits.
- **Rejected:** A process-wide result cache retains sender values across rows. Evaluating every repeated pair in another isolate call makes common predicates expensive.
- **Reversal cost:** low, private evaluator optimization.
- **Important:** no, same predicates and budgets.
- **Chosen by:** agent.

### D17: Retry when key contention prevents enrichment from starting

- **Choice:** Retry without charge when key contention alone prevents an incident-capable row from starting optional work before the cutoff. Once optional matching starts, an overrun still drops the unfinished patch.
- **Rejected:** Dropping all patches after waiting for a duplicate key can leave an unrelated new firing outside its enriched group for its lifetime.
- **Reversal cost:** medium, affects membership and retry behavior.
- **Important:** yes, changes the handling of overlapping deliveries.
- **Chosen by:** user, item 388, round 3 Q2 A.

### D18: Give unrelated sources a turn after wide batches

- **Choice:** Require independent progress under repeated wide batches. Measure every small row from storage acknowledgement to commit acknowledgement, including queueing and retries. The owner set a ten-second bar for four workloads on production clocks, not a CI timer or a new processing deadline. Use a one-second turn gap for batches spanning at least 512 buckets or planning at least 16,384 membership operations.
- **Evidence:** The first bucket-only trial passed with a single wide source but missed with alternating sources and with 416 groups. A second trial favored sources by recent worker time. One small receipt took 13.752404 seconds with two workers because it encountered two lock waits. Remove that scheduler. With the expanded turn the maxima were 3.853400 and 4.963632 seconds with one and two workers, 3.483677 with competing sources and 1.624060 with 416 groups. Both competing sources committed throughout the run. One run per case on one machine, with all attempts and throughput in `evidence/independent-progress.json`.
- **Rejected:** Lowering the input limits can strand recoveries. A worker reserved for small rows would require knowing the exact groups before discovery. Lock timeouts alone cannot help a small row that has not been claimed.
- **Reversal cost:** medium, affects scheduling and wide throughput.
- **Important:** yes, trades wide throughput for other sources' progress.
- **Chosen by:** user, item 388, 2026-12-12 and 2026-12-13. Try source scheduling first, then the expanded turn on a miss. Keep the input limits and retry budget.

### D19: Schedule the gap on PostgreSQL

- **Choice:** Count the union of active and candidate rules for each observation at discovery. This estimates work before locking. It does not decide membership or replace COR-9. A wide batch locks `pipeline_wide_turn` with `FOR UPDATE SKIP LOCKED` before any bucket. `wide_busy` retries free with 0.5–1 second of jitter, without extending the gap or increasing the ordinary backoff.
- **Outcomes:** Track acquisition through the ordinary or leased commit. After a durable success, park, deferral or retry, set the opening one second ahead on PostgreSQL time. Rollback releases the lock. A retry or deferral recorder skips the write if another transaction now owns the turn, avoiding a pending-counter deadlock. A dead worker leaves no durable holder. A lost connection can hold locks until PostgreSQL detects it. Treat only a timestamp in the next second as a gap, so moving the clock back cannot freeze the queue.
- **Priority:** During the gap rank sources by the byte length of their first eligible receipt for pinning and claiming. This favors a small receipt over large backlogs without keeping a history. Keep the order among eligible rows within each source. Outside the gap restore the original order among eligible rows, so an older due wide row can advance even with new narrow arrivals. D20 defines the exception to claim eligibility.
- **Rejected:** An in-memory pause fails across workers. Delaying only lock acquisition leaves a small receipt behind every unpinned wide row. A fixed queue sort on every claim penalizes normal traffic.
- **Reversal cost:** low, scheduling metadata only.
- **Important:** no, implements D18.
- **Chosen by:** agent.

### D20: Hold later claims behind a deferred wide row

- **Choice:** On `wide_busy`, roll back only the work savepoint and publish the retry time and `raw_inbox.wide_deferred` while still holding the raw lock. Exclude later `(observed_at, raw_id)` pairs from that source when claiming, not pinning. Apply this predicate to both source ranking and selection. A partial index covers only deferred pending rows.
- **Lifetime:** The marker stays visible during the retry, including a live query lease. Keep it on another `wide_busy`. Clear it on success, park, output deferral or any other recorded retry. An expired lease no longer blocks the source, and reclaiming it clears the old marker. Ordinary transaction loss leaves the deferred row due for another worker with no separate lock to repair.
- **Limit:** The new due time moves the retry behind older eligible work from other sources outside the gap. Later clears from its source share this delay. A claim already in flight can still pass the deferred row. A clear that advances the alert fence before its firing can leave that firing stale, without an incident or threshold notification. No new ordering applies to ordinary claims or unrelated retries.
- **Rejected:** Serializing all claims per source would hold back ordinary work and query evaluation. Leaving eligibility unchanged lost a threshold crossing in the controlled regression on `ba986ecbee`.
- **Repeat evidence:** In `independent-progress.json` the four ordered runs on the production clock completed 205 small receipts. The slowest took 4.968 seconds. One required a lock retry. The two competing sources committed six and five batches. First-ten wide batches per minute before and after the hold were 13.7 to 11.1 (one worker), 12.2 to 10.8 (two workers), 13.9 to 10.0 (competing sources) and 23.2 to 18.0 (416 groups). One run per case on one machine establishes neither a cause nor a latency bound. `due_us` uses wall time. A monotonic claim timestamp can appear earlier than this value because the clocks can diverge.
- **Reversal cost:** medium, affects which accepted observations can reach correlation.
- **Important:** yes, affects incident history and notifications.
- **Chosen by:** user, item 388, 2026-12-13, feedback round 3.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Automatic pipeline and delivery | Operator API, UI, packaging, sending notifications | Medium | yes | user |
| S2 | Membership | All matching rules, stored keys | First match, regroup | High | yes | user |
| S3 | Lifetime | Last clear, admission cap only, cumulative observations | Quiet timer, reset, lower reopen bound | High | yes | user |
| S4 | Operator history | Close final, ownership only, one entry per effect | Reopen closed, suppress, split entries | High | yes | user |
| S5 | Subscribers | Explicit pinned list | Alert routes | High | yes | user |
| S6 | Publication | Every pipeline entry | Crossed only | High | yes | user |
| S7 | Payload | Bounded versioned snapshot | Raw display fields | High | yes | user |
| S8 | Recovery | Whole row, transient retries free, five charged attempts | Split or charge contention | High | yes | user |
| D1 | Selection | Final event, source alert | Pre-matcher selection | High | yes | user |
| D2 | Stream | Same configured stream | Second stream | High | yes | user |
| D3 | Capacity | Combined limits | Separate allowances, truncation | High | yes | user |
| D4 | Regex | Independent required budget | Shared or 100 ms | Medium | yes | user |
| D5 | Lock planning | Forecast and validate | Alert first, enumerate patches | Medium | no | agent |
| D6 | Capture | At each entry | Read final state | Medium | no | agent |
| D7 | Identity | Optional message UUID | Synthetic events | Medium | no | agent |
| D8 | Pin accounting | Per-output counts and distinct NATS definition | Scan or share unchecked instance | Medium | no | agent |
| D9 | Group locks | 1,024 ordered buckets, full-key checks | Guard rows, key cap, unbounded advisory locks | High | yes | user |
| D10 | Storm input | Batched SQL, unchanged deadline and input | Longer transactions, smaller rows | High | yes | user |
| D11 | Cutover fence | Pending-row trigger | Warning or alert trigger alone | Medium | no | agent |
| D12 | Retry scheduling | Jitter and transient memory pressure | Fixed delay or charging shared exhaustion | Low | no | agent |
| D13 | Optional work | Eight seconds reserved when incidents can change | Two or five seconds for wide rows | Medium | yes | user |
| D14 | Accounting | Group insert deltas and prove full subscription | Row updates or lower cap | Medium | yes | user |
| D15 | Successful waits | Deadline free at one second of measured waits | Excuse every wait or extend | Medium | yes | user |
| D16 | Regex reuse | Row-local results, bounded compiled patterns | Shared results or repeated calls | Low | no | agent |
| D17 | Key contention | Retry if waits alone prevent optional work starting | Lose all dependent matches | Medium | yes | user |
| D18 | Independent progress | Four workloads, expanded turn after source scheduling missed | Lower limits, reserve worker | Medium | yes | user |
| D19 | Wide scheduling | Database turn and shortest source head during gap | Local timer, lock waits alone | Low | no | agent |
| D20 | Deferred receipts | Hold later same-source claims through the retry | Serialize the source or lose a crossing | Medium | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** Rule order never suppresses a match. Enriched membership does not redefine the live alert. Kind: invariant. Destination: spec: specs/incident-correlation/spec.md → Requirement: Select on the final event
- **C2:** Never add a group lock after taking an alert lock. Check active and latest membership, including first-seen IDs. Kind: invariant. Destination: spec: specs/incident-correlation/spec.md → Requirement: Serialize intersecting batches
- **C3:** The forecast owns no writes. Never reuse it to advance an alert fence. Kind: invariant. Destination: doc comment: correlia_server/lib/src/state/alert_state_service.dart AlertStateService
- **C4:** Never split accepted work or charge contention. Coordinate one incident per operator transaction. Kind: rejected alternative. Destination: ADR 0040
- **C5:** Preserve the crossing intent independently of transport, reopens and subscriptions. Kind: invariant. Destination: spec: specs/incident-correlation/spec.md → Requirement: One durable work item for the first crossing
- **C6:** Crossing work preserves the cause UUID, not the event payload. M6 owns notification delivery and cannot assume the event still exists. M10 must address ledger, work and incident retention together and set the latency target. Kind: deliberate gap. Destination: ADR 0040
- **C7:** Capture version-local state, never member data or a later projection. Kind: invariant. Destination: spec: specs/incident-output/spec.md → Requirement: Snapshot each pipeline incident effect
- **C8:** Preserve the cause tuple for retention and the effect ID for every transport attempt. Kind: invariant. Destination: spec: specs/output-delivery/spec.md → Requirement: Deliver and replay the recorded incident version
- **C9:** Preserve independent pinned subscriptions across edits and restarts. Kind: invariant. Destination: spec: specs/incident-output/spec.md → Requirement: Pin incident destinations independently
- **C10:** Capacity changes must allow completion under older pins. Kind: invariant. Destination: spec: specs/output-delivery/spec.md → Requirement: Account for incident and alert intents together
- **C11:** Event-only NATS definitions cannot certify incident coverage. Kind: invariant. Destination: spec: specs/integration-nats/spec.md → Requirement: Operator-owned stream
- **C12:** Keep correlation independent of optional regex exhaustion. Kind: invariant. Destination: spec: specs/incident-correlation/spec.md → Requirement: Complete selection or roll back
- **C13:** Apply all active memberships across publications, never just the current rule set. Kind: invariant. Destination: spec: specs/incident-correlation/spec.md → Requirement: Apply eligible changes once in alert order
- **C14:** Reuse established lifecycle decisions, including cap, close, reopen and folded effects, without regrouping or resetting counts. Kind: invariant. Destination: ADR 0040
- **C15:** Do not give incident copies a separate allowance, truncate them or reverse accepted enrichment to fit. Kind: rejected alternative. Destination: spec: specs/output-delivery/spec.md → Requirement: Account for incident and alert intents together
- **C16:** Never scan the pending backlog under the publication lock. Kind: rejected alternative. Destination: spec: specs/output-delivery/spec.md → Requirement: Account for incident and alert intents together
- **C17:** Stop all writers and supervisors before step 0024. No mixed versions or downgrade, even with processor and publisher fences. Kind: deliberate gap. Destination: ADR 0040
- **C18:** Physical buckets are not group identity. All writers must use the same mapping and retain exact keys for authorization and rechecks. Kind: invariant. Destination: ADR 0040
- **C19:** Batch SQL without splitting the raw transaction, cutting input sizes or extending the watermark stall. Kind: invariant. Destination: ADR 0040
- **C20:** Jitter transient retries and do not charge shared memory pressure. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Processing errors retry within a budget
- **C21:** Old processors must not finish, delete or park pending rows. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Atomic raw processing outcome
- **C22:** A lost optional patch can remove a group match. Reserve required work before applying local or staged patches. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Only retained staged patches use fanout capacity
- **C23:** Simulated queries do not reproduce the commit cutoff or historical membership. Kind: deliberate gap. Destination: spec: specs/rule-simulator/spec.md → Requirement: Show the decisions without reading incident state
- **C24:** Charge every retained copy exactly once without repeated counter updates or snapshot parsing per delivery. Kind: invariant. Destination: ADR 0040
- **C25:** Use the one-second total wait threshold for a later deadline expiry. Never extend the transaction. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Processing errors retry within a budget
- **C26:** Never reuse sender values outside the row or bypass an exhausted budget. Kind: invariant. Destination: doc comment: correlia_server/lib/src/matcher/matcher_regex_worker.dart MatcherRegexRow
- **C27:** Retry rather than omit enrichment if key contention alone prevents it starting on an incident-capable row. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Only retained staged patches use fanout capacity

## Diagrams (FULL)

### T1: Component responsibilities

```mermaid
flowchart LR
  P[Raw processor] --> A[Alert service]
  P --> M[Matcher and correlation evaluator]
  P --> W[Incident writer]
  W --> E[Effect collector]
  P --> Q[Queue admission]
  E --> Q
  Q --> O[(Outbox)]
  O --> R[Relay]
```

### T2: Processing outcome

```mermaid
stateDiagram-v2
  Pinned --> Processing
  Processing --> Done: atomic commit
  Processing --> Pinned: contention or changed plan
  Processing --> Deferred: output full
  Deferred --> Pinned: capacity returns
  Processing --> Pinned: charged retry available
  Processing --> Parked: invalid batch or exhausted
  Parked --> Pinned: operator replay with active pin
```

### T3: A membership changes during discovery

```mermaid
sequenceDiagram
  participant A as Clear
  participant D as PostgreSQL
  participant B as Fire under another rule
  A->>D: Reserve observation and discover groups
  B->>D: Commit new membership
  A->>D: Lock discovered groups then alert
  A->>D: Prepare with stored ID
  D-->>A: Membership needs an unlocked group
  A->>D: Roll back and schedule retry
  A->>D: Rediscover, lock, prepare and clear all
```

### T4: Delivery and retention

```mermaid
flowchart LR
  C[Canonical event] -->|cause tuple| O[(Outbox)]
  L[Incident entry] -->|effect UUID and bytes| O
  L -->|first crossing| I[(Notification work)]
  O -->|cause| R[Retention references]
  O -->|effect| H[Signed webhook]
  O -->|effect| N[NATS plugin]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Registry, subscriptions, derived definition | Publication transaction | Immutable per revision | Republish, never edit a pin | Snapshot and active pointer |
| Raw claim, pin, attempts and counts | Raw processing protocol, including fenced replay | Receipt through reclamation | Release claim, replay starts new epoch | Raw row and sync progress |
| Wide turn | Pipeline transaction | Lock until completion, one-second gap after settlement | Rollback releases the lock, clock expiry ends priority | `pipeline_wide_turn` singleton |
| Deferred source hold | Raw processing transaction | Busy deferral through next attempt | Other outcome or lease expiry, ordinary rollback permits reclaim | Pending `raw_inbox.wide_deferred` and lease |
| Observation reservation and canonical evidence | Commit transaction | Through evidence horizon and outstanding references | Rollback or maintenance | Observation keys and events |
| Staged queries, forecast, candidates, collector | One processing attempt | In memory until commit or failure | Discard and recompute | Not authoritative |
| Wait durations and predicate results | Row deadline and correlation evaluator | One attempt | Discard on every outcome | Not authoritative |
| Compiled expressions | Regex isolate | Until eviction or isolate stop | Recompile on miss | Pinned rule text |
| Insert transition rows | PostgreSQL statement | One statement | Release on completion or rollback | Stored outbox rows |
| Alert state and freshness | Alert service | Across batches | Advance with locked fold | Alerts |
| Membership, contributions, links, incident version and entries | Incident writer | Through future retention policy | Roll back as a unit | Incident tables and activity |
| Crossing work | Pipeline crossing handler | One per crossed incident | Never clear on reopen | SQL notification intent |
| Queue payload, claim and attempts | Outbox protocol, from enqueue through relay and replay | Through terminal retention | Lease recovery, then reclamation | Outbox and delivery attempts |
| Pin, live, byte, demand and reference counts | SQL accounting functions | Per lane, child or event | Transactional deltas, offline seed or test reset | Queue and storage metadata |
| Retry hints and metrics | Worker | Process lifetime | Eviction or restart | Only the raw retry schedule is durable |
| Preview trace | Simulator | One call | Discard after response | Hypothetical only |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Publisher or migration | No partial activation or version record | Correct input or restart stopped upgrade | Yes | Startup error with field and code |
| Query or matcher | Optional patch lost, or lease superseded | Keep accepted event or discard obsolete attempt | Query may repeat | Matcher evidence or lease recovery counters |
| Selection | Incomplete plan | D4 and S8 | Yes | Preview trace, retry metric and failed raw listing |
| State writers | Lost connection, stale locks or timeout | Abort all effects, rediscover on next attempt | Yes | Worker counters, eventual failed raw listing for charged errors |
| Crossing or outbox insert | No incident commit | Same transaction retry | Yes | Processing metrics and queue status |
| Capacity | Block, discard or exceed D3 | Store demand, record overflow or park | Only deferral retries automatically | Pressure status, overflow activity or failed raw |
| Commit acknowledgement | Outcome unknown | Reclaim only pending work, fence stale error writes | Yes | Raw status and worker diagnostics |
| Plugin or webhook | No acknowledgement | Retry persisted delivery or replay terminal work | At least once, consumer deduplication required | Definition health, attempts and dead letters |
| Maintenance | Interrupted batch | Retry committed cursor | Yes | Maintenance status |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Prepared events, forecasts and staged patches | Up to 1,000 observations, one final event each, shared bytes per D3 | Reject invalid input, skip optional patch that cannot fit | Separate query lease and processing deadline | More raw rows wait on disk, not in worker memory |
| Rule evaluation and preview | 32 rules per publication, at most 32,000 candidate pairs per row, D4 | Missing fields skip, incomplete evaluation fails | 1 s cumulative correlation regex, 20 ms per call, inside 10 s total processing or preview, optional matcher subject to D13 | Independent per row, more failures visible under pressure |
| Regex caches | 4,096 boolean pairs referencing row strings and 128 compiled patterns per isolate | Evict oldest entry, recompute on miss | Never reuse after exhaustion | Memory stays bounded, more misses spend the allowance |
| Insert arguments and transition rows | One accepted batch within D3. Pass destinations once, per-copy indexes, IDs, timestamps and bytes. PostgreSQL may spill transition rows to disk | Reject excess before insert. No second queue or long-lived staging | Same statement and row deadlines | More concurrent transactions multiply memory and temporary storage per worker |
| Active and latest memberships, group keys and incident IDs | Keyset pages of 512, exact transaction plan, D9 physical locks | No truncation. Retry shared pressure, charge processing exhaustion | Before every page and statement, at most 5 s per statement and remaining row time | Plan memory grows with distinct touched rows, not all members of hot incidents. Persistent deadline excess parks under S8 |
| Transaction-local state and effects | Only touched IDs, relevant host counts and memberships. Flush dirty rows and ledger events in 512-row pages, up to 1 MiB of encoded parameters per page, or one larger legal record alone | No history scans, no retaining flushed payloads beyond queue admission needs | Same row deadline, including CPU loops | More pages and WAL, single working set per worker. No global mutable cache |
| Per-effect snapshot and queue intents | 2 KiB encoded per incident, 16 MiB requested total including retained events and copies, 16,384 deliveries per output, 64 outputs | Abort on D3 excess before checking overflow | Same processing deadline | Share bytes across destinations. Keep no messages for zero subscribers |
| Queue metadata and pending rows | One counter per lane. Block minimum per D3. Configured raw, retained storage and output pressure gates | Refuse new ingress, defer or discard by policy | Capacity locks under processing deadline | More backlog, no backlog scan for admission |
| Retry hints | 64 keys per repository, exponential base 1 to 30 seconds before D12 jitter | Evict oldest hint | Durable next-attempt gate | More contention may reset delay, never the failure count |
| NATS and webhook | One webhook or up to 64 plugin messages and 1 MiB per claim, negotiated lower limits apply | Reject individually unsendable payloads, leave aggregate overflow queued | 27 s relay deadline within 30 s lease | More claims, same per-instance limits |
| Ledger, links, memberships and crossing work | Durable growth by effects, memberships and first crossings, no deletion in this change | Monitor database size. Stop intake on disk pressure | Processing deadline per write | 10x or 100x disk demand needs provisioning and M10 retention, not silent eviction |

Existing ceilings: `correlia_server/lib/src/ingest/alertmanager_decoder.dart:128-130`, `correlia_server/lib/src/ingest/generic_decoder.dart:13`, `correlia_server/lib/src/correlation/correlation_document.dart:128`, `correlia_server/lib/src/pipeline/pipeline.dart:37-44`, `correlia_server/lib/src/pipeline/pipeline.dart:1505-1512`, `plugins/output-nats/config.go:144-147`, `correlia_server/lib/src/output/output_relay.dart:345-357`, `correlia_server/lib/src/output/relay_deadline.dart:13-17`. History has no fixed cardinality limit because a recovery must visit every active rule. Record peak set sizes, elapsed processing and retry reasons in the load evidence. Test a permanently over-deadline batch separately from a lock wait.

A placement can end admission, open a successor and cross, at most three entries per candidate. An existing active membership can instead change severity and cross, or clear with one entry (`correlia_server/lib/src/incident/incident_writer.dart:664-672`, `correlia_server/lib/src/incident/incident_writer.dart:707-718`, `correlia_server/lib/src/incident/incident_writer.dart:806-828`). With N observations, R matching rules, H historical active visits outside the candidates and S subscribers, budget conservatively for `(3NR + 2H) × S` incident copies, plus alert copies. There is no finite bound on H from R. For fresh groups at threshold one, 1,000 × 9 × 2 = 18,000 per subscriber, already above the count cap. At 2 KiB each, 4,096 entries to two destinations use 16 MiB before the first retained alert. Charge actual bytes, not these upper estimates. Accept configurations that fit real traffic. On `batch_bound`, reduce fanout (remove incident subscriptions if necessary), publish at a higher revision and replay the **raw** failure. Unchanged inputs and routes can fail again.

## Flow & State Gaps (FULL)

### 1. Publish and pin

Add `incident_output_ids` alongside the existing snapshot sections (`correlia_server/lib/src/ingest/bootstrap.dart:224-236`). Validate UUIDs against the registry, reject duplicates or unsupported plugins, sort and omit empty. Include subscription changes in the active expectation comparison (`correlia_server/lib/src/ingest/config_repository.dart:190-222`). For `output-nats` only, derive `incident_subjects: true` in its pinned config on opt-in. Reject operator injection of the reserved field and enforce the config bound after augmentation. The supervisor matches a digest of the complete definition and passes its config to Configure (`correlia_server/lib/src/plugin/plugin_supervisor.dart:322-330`, `correlia_server/lib/src/plugin/plugin_supervisor.dart:349-354`). Keep old definitions byte-identical. Provision the updated executable and publish its verified digest before opting in. Do not redirect historical work to new binaries.

Add forward SQL step 0024 after `correlia_server/lib/src/schema/schema_steps.dart:123-129`. Stop all old writers and supervisors first. Under the publication lock raise the minimum publisher from 5 to 6 (`correlia_server/schema/0023_incidents.sql:3-10`, `correlia_server/lib/src/ingest/config_repository.dart:14`). No old snapshot subscribes. Start the new incident pin counter at zero and the new message ID at null, preserving attached children, pending work and digests. Test populated cutover, refusal, restart, reset and the repair exclusions. No mixed-version operation or downgrade.

In that step add a `BEFORE UPDATE OR DELETE` trigger to the partitioned raw parent for `OLD.status = 'pending'`. Reject missing or obsolete `correlia.processor_version` with a fixed error code, including old-worker error scheduling and sync deletion. Set the marker locally in pin, lease, commit, deferral and error transactions, never as a pool default. Inserts, terminal reclamation and replay from a failed row are not processing. A rejected worker must be stopped, not retried as new traffic. The database error identifies a stale deployment. Verify both old paths roll back, including alert writes, and the next current process succeeds. This fence does not make old supervisors, operator writers or plugins compatible.

Extend `correlia_raw_pin_routes` by set union with all pinned incident subscribers, even when no current rule can open an incident. A clear can still affect an old membership. Keep commitment deduplication and sorted locks (`correlia_server/schema/0018_pipeline_partitions.sql:443-469`). Adjust `incident_pinned_rows` once per subscribed lane on each pin transition, not once per matching route. Include reset on truncation. Use `correlia_queue_snapshot` for SQL JSON conversion (`correlia_server/schema/0018_pipeline_partitions.sql:245-250`). Serialize first pins against publication on the active row (`correlia_server/lib/src/pipeline/pipeline.dart:648-664`, `correlia_server/lib/src/ingest/config_repository.dart:188-193`). Enforce D3 on the proposed subscription and on existing pending counts while updating each capacity row, including retired and reintroduced lanes. Keep the last budget on retirement. Pin-to-intent transitions and replay retain the same 64-ID and commitment checks.

### 2. Plan without authoritative writes

Inside the processing savepoint, reserve observation keys in event-ID order before calling the incident writer. Keep input-position tie breaking and the stream gates. Determine quarantine winners before charging capacity. Read current alert IDs and fence fields without locks in a bounded query. Reuse the alert service's ordered transition loop on these snapshots without writing alerts, activity or counts. Forecast which candidates will be retained and routed, including eventless reconciles and stale stream evidence.

Choose the reserve before optional work. During forecast read an indexed active-membership existence flag for each eligible alert. A row can change incidents if any eligible firing has pinned rules, or any eligible fire or clear has an active membership, even under a removed rule. Include same-batch opens through the firing test. Stop optional processing at two seconds on such rows and at eight otherwise, measured from processing start. Recheck the reserve decision under the alert locks. If a changed membership would alter it, retry the row without charge, retaining the mandatory COR-9 check for missing exact groups. Do not charge a speculative failure before this validation.

If the optional cutoff passed before optional work began, and would not have passed without the measured waits, roll back and retry without charge. Do not drop patches. This applies only when the row can change incidents and has optional work. Check immediately before the first local match or staged patch application. This is a missed start, not a processing deadline expiry. D15's one-second threshold does not apply to D17.

Compute the baseline for retained events and alert copies. Apply optional patches only against that budget, in retention order, including staged query patches. Return the final typed event alongside its exact bytes and routes. Keep external queries outside the transaction. Replace the fixed reserve (`correlia_server/lib/src/pipeline/pipeline.dart:298-304`) with D13 for both local evaluation and staged application. A cutoff discards the in-progress patch. A selector that needed a field from it can miss the alert. Incident copies are mandatory after selection: never discard an accepted patch to make them fit.

Apply `reachesIncidentWriter` (`correlia_server/lib/src/incident/incident_input.dart:10-19`) to newly reserved decisions only. For each eligible fire evaluate the pinned document with one new row allowance across all its firings. Clears need no rule evaluation. Use one worker with separate matcher and correlation budget objects. The current matcher allowance is hard-coded in `correlia_server/lib/src/matcher/matcher_regex_worker.dart:168-180`. Parameterize it without changing optional evaluation. Preview uses the same evaluator on the last accepted event. Preserve earlier traces, show the failure and explain that required selection would retry. A baseline that already fails cannot reach correlation. Never read incident state in preview.

For a local-only correlation preview, assume a firing is eligible and use the short matcher cutoff if the preview has rules. Keep matcher-only requests unchanged. Preserve the query simulator's separate four-second query phase within eight seconds (`openspec/specs/rule-simulator/spec.md:223`, `openspec/specs/rule-simulator/spec.md:243`). State that the real row shares its budget, may have historical memberships and applies staged query results under a separate commit cutoff. No preview claims that the real transaction will retain every simulated patch.

The worker now compiles on each call (`correlia_server/lib/src/matcher/matcher_regex_worker.dart:203-213`). Cache compiled patterns with the same flags in the isolate. In the correlation evaluator, cache both true and false completed matches, never failures or captures. Check the row deadline and allowance before any hit. Charge actual elapsed regex work, including startup, and abandon the cache with the attempt. A timeout must invalidate the worker before reuse. Unrepeated expensive predicates can still exhaust D4. On repeated selection failure publish corrected, cheaper conditions at a higher revision and replay the raw failure. Automatic retries never pick up the correction.

If forecast-dependent validation or selection fails, check the forecast before charging or parking: with no incident work to commit, lock the alerts in normal order, recompute decisions, then roll back the savepoint. A changed input wins over the speculative failure. Never acquire a group lock on this path. An attempt can run out of its overall processing deadline independently of selection.

### 3. Serialize and recheck

Use one writer for the transaction. Build a `GroupDiscovery` per eligible change from the preliminary ID, possibly absent, plus its candidates. Include clears and repeats without candidates. Call `groupsFor` on the batch and `lockGroups` once. Sort exact signed lock keys globally. Replace the per-key advisory query (`correlia_server/lib/src/incident/incident_writer.dart:319-330`) with distinct ordered buckets `(key >> 54) + 512` using arithmetic shift. Acquire `pg_advisory_xact_lock(0x434f5252, bucket)` using the two-int namespace and the decimal value of the constant as a bound int. Every writer, including the operator path, uses this function. Do not change the stored key or use the bucket for `lockedKeys`, authorization, uniqueness or stale-set detection. A collision only delays work.

Then acquire alert rows in fingerprint order, including first inserts. For each sorted page use one ordered SQL routine that attempts the candidate insert and locks each row in turn, retaining the retry on concurrent tombstone removal. Do not insert the entire page before locking existing rows: two overlapping ranges could then invert lock order. Repeat the ordered fold with the locked state. Compare the retained, routed and writer-eligible decisions per original observation, not volatile freshness or ID equality. A changed decision invalidates the plan. Let the locked fold alone supply actual IDs, state changes and activity. Delete provisional eventless reconcile keys before success.

Construct immutable alert changes from those IDs and the same final events in fingerprint then ordering-key order, not delivery order. Call `prepare` once on those objects. Recheck both active and latest memberships before any incident row lock, then take `FOR NO KEY UPDATE` in increasing incident ID order. A first-seen alert that now exists must use its real ID here. Never extend the group set. Abort on `lock_set_stale`. Apply those same changes in order, updating all active memberships before new placements (`correlia_server/lib/src/incident/incident_writer.dart:416-430`). Groups created earlier in this batch already belong to the lock plan. No operator call shares this transaction.

Use the row deadline through `beforeQuery` (`correlia_server/lib/src/incident/incident_writer.dart:233-246`). Page the active lookups in discovery, preparation and application without paging away required locks. Use stable incident-ID keysets per alert. Discovery is advisory. Under the alert lock no other writer may move a membership. During a clear advance past each processed ID even though it ceased to be active. Select latest memberships only for candidate rules. Never order or limit by a console page.

### Batched state and statement budget

Replace per-item database round trips, not the order of effects. Reserve keys with sorted `INSERT … SELECT … ON CONFLICT DO NOTHING RETURNING` pages. Read duplicate dispositions in a subsequent statement so a concurrent winner is visible. Batch alert updates and alert activity, canonical inserts and provisional deletes. Preserve per-event disposition and stable input order even where a later observation supersedes a prior one.

Join typed input pages to indexed active memberships, latest membership per alert and rule, and admitting and latest destinations per address. Repeat membership reads after the alert locks and collect all IDs before locking any incident. Read only the participating alert/incident pairs and relevant host counts, including prior memberships needed for rejoin. Use the same ordered Dart placement and threshold decisions for single and batch apply. The writer maintains one transaction-local view, keyed by incident ID, group address, alert and rule, and touched host. Allocate new incident IDs and join sequences in ordered blocks from the database sequences. A new incident or rejoin immediately updates the view used by the next change. Gaps after rollback are harmless. Capture each version's immutable ledger data and projection at that point, not at SQL flush.

Write final changes in dependency order: end prior admissions and active memberships before creating replacements under the partial unique indexes (`correlia_server/schema/0023_incidents.sql:60-62`, `correlia_server/schema/0023_incidents.sql:87-89`). Keep newly opened then resolved incidents, inactive memberships, join ordering, host deltas and links. Insert incidents before dependent rows, then activity in effect order and crossing work. Intermediate state is visible in the ledger and messages, not as separate commits. Retain the single-change writer's immediate database visibility on return. Use D14 for the outbox. Do not add a separate fast path with weaker lifecycle rules.

Budget for a fresh 1,000 × 32 fixture: at most 100 fixed SQL calls, 20 per 512 input alerts, 16 per 512 candidate pairs (including destination reads, sequence allocation and state writes), four per 512 entries and four per 512 deliveries. Lock the first bucket separately, then the rest in ascending pages through a server-side ordered loop. This keeps the partial-acquisition failure boundary testable. Count data statements separately from deadline setup, at most one setup per statement. Extra byte pages, historical visits and tombstone conflicts add work under the same deadline. Measure statement counts and the real commit, not a model based on round-trip estimates.

### 4. Capture and deliver

The notification work table supersedes the policy-addressed outbox in `docs/adr/0017-alert-and-incident-state-model.md:124-128` and `openspec/architecture.md:266`. The cause UUID is audit information, not a foreign key or retention claim. It can outlive its event. Existing delivery references, not this work item, protect event payloads.

The ledger insertion identifies the version and cause (`correlia_server/lib/src/incident/incident_writer.dart:1116-1144`). For a pipeline entry, capture the scalar post-effect row immediately, before the next effect. For `threshold_crossed` insert `incident_notification_intents(incident_id, kind, version, cause_event_id, created_at)` with primary key `(incident_id, kind)`, incident foreign key and fixed kind. Do not mask a duplicate insert. The incident latch remains authoritative. No subscriber, delivery outcome or operator action controls the work item.

Encode a structured CloudEvent with `specversion` 1.0, `type` `io.correlia.incident.v1`, `source` `urn:correlia:incidents`, `subject` the incident ID, UTC ledger `time`, `datacontenttype` `application/json` and `id` a UUIDv4 allocated once for the effect. All destinations share those exact bytes. An aborted UUID was never published. The `data` allowlist is `tenant`, `incident_id`, `version`, `change_kind`, `cause_event_id`, `rule_id`, `snapshot_id` (opening version), `group_digest`, `status`, `admission_open`, `crossed`, `active_members`, `distinct_hosts`, `observation_count`, `current_severity` and `peak_severity`. Use decimal strings for bigint values, nullable severity names and the crossing latch at this version. No display projections. The input rule ID is bounded to 64 ASCII characters (`correlia_server/lib/src/correlation/correlation_document.dart:231`). Test maximum encodings and forbid arbitrary extensions.

Charge final canonical bytes and requested alert copies first, then each new snapshot times its recipient count. Check D3 incrementally before appending. Queue alert intents in existing order followed by incident intents in ledger insertion order. Reserve combined demand once per lane in sorted order. Preserve savepoint rollback before recording deferral or validation failure (`correlia_server/lib/src/pipeline/pipeline.dart:1156-1177`). Charge only stored copies to retained storage. Aggregate writer result counts into the raw outcome alongside existing counters (`correlia_server/lib/src/pipeline/pipeline.dart:1267-1294`). Use one injected UTC clock through effects, work, retry scheduling and queue timestamps. Drive SQL time, reads, filters and expiry with the same test clock.

Bind each incident copy to the retained cause's exact observed time, event ID and disposition. SQL protects the tuple by reference count (`correlia_server/schema/0018_pipeline_partitions.sql:665-681`). Project `coalesce(message_id,event_id)` when claiming (`correlia_server/lib/src/output/output_relay.dart:335-342`), not when releasing references. Keep delivery IDs separate. The webhook signs bytes and uses the claim's event ID (`correlia_server/lib/src/output/webhook_output.dart:42-51`). The plugin receives this ID and payload (`correlia_server/lib/src/plugin/plugin_supervisor.dart:651-654`). Replaying a delivery never re-encodes the message. Replaying a failed raw row uses the active compatible pin, unlike automatic retries.

Configure checks the selected stream's filters for complete event and, on opt-in, incident coverage. Generalize the existing token check (`plugins/output-nats/config.go:38-52`, `plugins/output-nats/config.go:122-136`). A wildcard may cover both families. A literal status subset cannot stand for the full incident family. Dispatch by exact CloudEvent type, validate tenant and the closed status set, and reuse headers, acknowledgement and duplicate handling. Update the development stream and subscription, currently event-only (`tool/natsdev/main.go:276`, `tool/natsdev/main.go:298`). No ordering promise: consumers deduplicate by effect UUID and compare versions within one incident.

### Grouped outbox accounting

The current insert triggers update capacity, commitments and child totals for each copy (`correlia_server/schema/0018_pipeline_partitions.sql:559-567`, `correlia_server/schema/0018_pipeline_partitions.sql:663-694`). Plugin commitment lookup parses the snapshot (`correlia_server/schema/0018_pipeline_partitions.sql:273-286`). Replace only the insert branches of those accounting triggers. Keep update, delete, truncate guards, terminal timestamps, dead-letter indexing and retained storage staging. Verify the per-item storage identity and settlement path (`correlia_server/schema/0022_retained_storage.sql:109-120`, `correlia_server/schema/0022_retained_storage.sql:138-139`).

After overflow decisions send all accepted intents in one parameterized parent insert using typed arrays with ordinality and a distinct destination registry, not one bind per column per intent. Exclude discards. Scope the 512-row pages above to state writes, not this bounded insert. An `AFTER INSERT` statement trigger uses `REFERENCING NEW TABLE` to group actual inserts. Install it on the parent and on each existing and future child through the partition guard installer (`correlia_server/schema/0022_retained_storage.sql:363-373`). A statement targeting a child must account once, not zero or twice. For child counts use the actual table OID by joining inserted composite keys back to the partitioned table on `(created_at, delivery_id)`, restricted to inserted times. Do not assume a transition row exposes `tableoid`. Test multi-child statements, direct child writes, inserts with conflicts and rolled-back transactions.

Update each lane once for used rows, live rows and payload bytes. Group protected counts by the full cause tuple and inventory by child and output. Resolve plugin commitments for the inserted batch once per distinct pinned definition in a materialized relation, including shared references just once per delivery. Aggregate live deltas by `(reference, commitment, kind)` using the exact webhook signing tuple or plugin pin. Keep inactive, dead and terminal counts distinct. Preserve prelocking in sorted order before the insert (`correlia_server/lib/src/pipeline/pipeline.dart:479-494`, `correlia_server/lib/src/pipeline/pipeline.dart:514-536`). Pin release and claim completion remain separate accounting transitions. Prove no insert path skips accounting and no grouped update survives rollback.

### 5. Retry and prove the hot group

Classify serialization, deadlock, actual lock waits, lost connections, stale sets and changed plans as transient. Distinguish lock acquisition timeouts from CPU, paging and ordinary SQL deadlines. Use a shorter local lock timeout than the remaining statement time and classify cancellations in explicit locking calls at the acquisition boundary (`correlia_server/lib/src/pipeline/pipeline.dart:245-257`). Charge a processing deadline outside acquisition only after accounting for successful waits under D15. Never map every writer exception to contention. Retain the existing pending, pin, epoch, attempt revision and query lease fences (`correlia_server/lib/src/pipeline/pipeline.dart:1457-1485`). Update per-reason worker counters only after a fenced retry record commits. A dead worker leaves a pending row or an expiring lease. An old callback cannot overwrite a replay.

D15 keeps the wall deadline unchanged. At explicit lock boundaries use a nonblocking probe (`pg_try_advisory_xact_lock` for each ordered bucket, `NOWAIT` in a recoverable subtransaction for ordered row or relation locks). On contention time only the subsequent blocking acquisition. For server-side loops return cumulative wait duration with the result, without releasing earlier locks. For client waits use the attempt's monotonic clock. Use measured intervals, not a timestamp as a clock for retry scheduling. Bound the total by elapsed time and never count the same interval twice. Retry a deadline expiry without charge only if measured waits total at least one second. Otherwise charge it. Elapsed time minus waits is always below the budget at a wall-deadline abort, so it cannot classify the failure. Lock acquisition timeouts remain free. A shorter independent statement timeout is not a row deadline. Inject wait durations for deterministic boundary tests and use a real blocked acquisition to verify capture. Do not infer contention from the duration of a successful ordinary query.

Include observation-key reservation (`correlia_server/lib/src/pipeline/pipeline.dart:890-904`) among the explicit lock boundaries. Try each sorted key page in a savepoint with a short lock timeout. On `55P03`, roll back the savepoint and repeat the page with the normal lock timeout, timing that repeat as a wait. Use a 20 ms probe capped by the remaining lock budget. Include the failed probe's wait once, restore normal local limits on success and discard any provisional results from a rolled-back page. A timeout on the second acquisition remains an ordinary free contention retry.

Treat PostgreSQL `53200` as transient shared resource pressure. Record its own metric and log the fixed code for operators. A failed retry-record transaction leaves the row eligible or leased until expiry. Apply jitter to transient backoff with a uniform delay between half the capped exponential base and that base. Inject the sample and clock for deterministic tests. Preserve the jitter rule in `docs/adr/0017-alert-and-incident-state-model.md:131-134`.

For COR-6 run independent workers against real embedded PostgreSQL with scheduled intake of 10,000 distinct firings for one uncapped group over 60 seconds. Use a paced producer, not sleeps for synchronization. Record offered, accepted and drained counts, actual intake duration, drain time, retry reasons including regex timeouts and final relational checks. Assert one incident, 10,000 distinct active members, one crossing and work item, matching ledger and subscriber intents and no deadlock. Separately force a serialization failure so a zero-conflict run cannot hide a missing metric. M3 proves correctness at this offered load, not completion within 60 seconds or M10 latency. Report missed pacing explicitly and repeat the manual measurement if necessary.

The agent runs all three load cases and commits separate evidence for each. Record intake refusals by status, throughput, attempts, wait and regex metrics, statement counts, elapsed time and relational results. A parked row fails the proof. If a proof fails, diagnose and optimize within the approved limits. Ask the owner before changing any limit. CI uses injected budgets and barriers, not speed assertions. Use a shared fixture helper for legitimate current-processor writes to pending rows under D11, leaving obsolete-worker tests unmarked.

1. Immediately after the required ADR group, start implementation with the wide-row test. Run it against each necessary production path as soon as that path exists, before implementing subscriber delivery. Use 1,000 distinct hosts, 32 threshold-one rules with a shared regex on the varying host, no subscribers and an unrelated worker on the same cluster. Verify real decoding, both commits, exact totals, bucket use, cache misses and hits, and absence of shared memory errors. Run at the production deadline and repeat with an injected two-second optional cutoff consuming the reserve boundary, not a sleep. Keep the real remaining processing budget and record the cutoff effect.
2. With grouped accounting installed, use 512 distinct hosts and 16 distinct threshold-one rules for 16,384 incident messages to one opted-in `output-nats` definition with a secret and no alert copies. Use compact real values and confirm the byte total fits. Prove commit under the production deadline, exact payload bytes and every D14 counter before draining. Include the one-over case and the independent byte bound. If bytes bind first, fill the remaining budget with valid retained event text to prove an exact 16 MiB commit and report the resulting count.
3. Run COR-6 as specified above. The load tier is manual to invoke, not an owner check.
4. Queue ten distinct full-width rows plus one per worker before starting the production loops. Send one unrelated receipt per second through the tenth wide commit. Record every receipt, group wait, attempt and final commit on embedded PostgreSQL with one worker, then two workers both eligible for wide rows. Repeat with one worker for two alternating wide sources and for 1,000 alerts in 13 hosts by 32 rules. Record throughput and source order in `evidence/independent-progress.json`. CI controls the clock and asserts order, not elapsed time.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Shared forecast and locked fold | Yes | A stale reconcile can change the bytes available to another rule | Proof that retention is independent of the alert fence |
| Reservation, group plan and COR-9 retry | Yes | Duplicate increments or a missed concurrent join corrupt membership | A different approved serialization protocol |
| Ordered buckets and exact checks | Yes | A legal storm can exhaust the shared lock table. A bucket alone cannot authorize membership | A coordinated replacement lock protocol |
| Wide turn and gap | Yes | Source ordering alone missed the ten-second bar on shared locks | A simpler policy passes all four cases |
| Deferred source hold | Yes | A clear overtook the deferred firing, leaving only 999 of 1,000 incidents | A different approved ordering contract |
| Batched reads, transaction-local fold and bulk writes | Yes | Per-match round trips can exhaust the watermark budget | Measured alternative that preserves atomicity and maximum inputs |
| Processor marker and jitter | Yes | Old workers can strand active members. Lock waiters can collide on every fixed delay | Enforced single-version deployment or independent retry scheduler |
| Reserve, wait accounting and regex reuse | Yes | Optional work and successful waits can park required changes. Repeated regex IPC consumes the row allowance | Measured alternative preserving D4 and D13 |
| Grouped insert trigger | Yes | Repeated updates and snapshot parsing grow with the number of copies to one subscriber | A measured replacement preserving all accounting paths |
| Separate regex allowance and preview | Yes | A lost selector can commit an incomplete set of groups | Owner permits partial matches |
| Paged membership reads and deadline | Yes | Removed rules can still own active members | A lifetime cap enforced on active rules |
| Entry capture, unique work and cause tuple | Yes | Final state cannot reconstruct earlier versions or protected evidence | A durable versioned event store |
| Capacity counters, combined preflight and pin fence | Yes | A smaller blocking lane can strand a pending row | No historical pins or blocking policy |
| Distinct opted-in definitions and stream check | Yes | A running instance might acknowledge only alerts | A negotiated per-message stream contract |
| Existing claim, lease and retry protocol | Reuse | Process death and lost commit replies are ordinary failures | Replacement queue protocol |
| New sender, second outbox or membership cache | No | Would introduce independent ordering or stale membership | M6 notification policy or measured database bottleneck |
| Splitting, worker-side regrouping, defensive writer wrappers | No | Violates S2 or S8 or duplicates the documented call contract | A new caller or owner-approved protocol change |

## Risks / Trade-offs

- Wide batches can occupy every bucket. D18 limits consecutive wide writes, not intake or discovery cost. The gap can sort the eligible backlog twice. Receipt size is a proxy, not the cost of processing. The ranking is strict. A busy source with the smallest receipts can fill every gap, and another narrow source then waits behind all older wide rows. About 710 distinct groups, for example 23 alerts by 32 rules, can reach 512 buckets, so all workers together commit fewer than one such batch per second. A backlog just below both thresholds gets no gap. The count omits clears of alerts first seen in the same row. A busy worker can repeat external queries before discovering it needs the turn. One wide row needed 23 attempts. Default admission can stop for all sources at 50,000 pending rows or 30 seconds oldest pending age. Load tests seed the inbox directly. Provision shared locks for buckets plus ordinary database work. Deadline failures still roll the whole row back.
- Hot groups serialize. Measure drain separately from admission. No local cache or bypass can substitute for committed membership.
- An opted-in stream sees below-threshold activity. Keep payloads allowlisted and document consumer filtering and version gaps due to operator actions or discards.
- Old plugin digests can still own queued work. Keep their executables available through the offline rollout and verify pending definitions during cutover.

## ADRs

- **In force, constraining this change:** 0001, 0002, 0004, 0016, 0017, 0018, 0021, 0024, 0025, 0027, 0028, 0030, 0032, 0033, 0034, 0035, 0036, 0037, 0038, 0039.
- **To record during apply:** ADR 0040 supersedes ADR 0017's split-after-five rule and policy-addressed crossing outbox, plus the physical advisory lock mapping in ADRs 0017 and 0039. Preserve jitter, the stored key and exact membership checks. Extend 0018, 0038 and 0039 for effect identity, incident subscriptions, grouped accounting, shared limits and crossing work. Update the architecture index, state tables, notification retention, reserve and rollout instructions. Keep accepted ADRs unchanged.
