# 0040. Commit correlation with the raw batch

- Status: accepted (2026-12-12)
- Date: 2026-12-12
- Supersedes: the advisory lock mapping, retry limit, batch splitting and first-crossing outbox in
  [0017](0017-alert-and-incident-state-model.md), and the advisory lock mapping in
  [0039](0039-incident-storage-and-lifecycle.md).
- Chosen by: user (item 388), except the SQL paging, grouped accounting and work table layout (agent).

## Context

One accepted row can contain 1,000 alerts. Each can match 32 rules. One advisory lock and several
round trips for each group can exhaust PostgreSQL's shared lock table or hold back the change feed.
Splitting the row would expose only some of its effects. A customer who subscribes to incident updates
also needs each version, even if a later effect in the same row changes the incident again.

## Decision

Commit the whole raw row or none of it. Reserve observation keys before counting, select on retained
enriched events and discover both candidate and historical groups. Every writer takes distinct buckets
in ascending order in the two-integer advisory namespace `0x434f5252`. For a signed 64-bit key use
`(key >> 54) + 512` with arithmetic shift. The 1,024 buckets limit lock use. Two groups can share a
bucket, but a bucket never identifies a group or authorizes a write. Keep exact stored keys. Lock alert
rows in order, repeat discovery and compare exact sets before preparing and locking incident rows.
Apply the prepared inputs in order. An operator transaction still changes only one incident.

A full-width batch can occupy all 1,024 buckets. The owner chose to measure before introducing a
pause (item 388). With a continuous backlog, unrelated small batches waited up to 44.93 seconds
with one worker and 45.59 seconds with two. Both exceeded the ten-second measurement target.
A later baseline on the same machine was slower, at 90.1 and 94.3 seconds. The runs do not
support a throughput comparison.

A pipeline batch covering at least 512 distinct buckets or planning at least 16,384 membership
operations must first take the single database-wide turn without waiting. Count each observation's
candidate rules and existing active rules once per rule. The count estimates work before the locks.
It does not replace the exact recheck. Neither threshold reduces the accepted batch size.

After a wide commit, park, deferral or retry record, reserve one second for smaller work. During
that second, rank sources by the byte length of their first eligible receipt at both pin and claim.
Keep the usual order among eligible rows within each source. Outside the gap restore the
ordinary order among eligible rows. A turn lasts
only for the transaction. If rollback releases it, record the gap without waiting on a new holder.
A worker that dies before recording an outcome leaves no gap. Ignore a timestamp more than a
second ahead. A busy turn leaves the pin and failure count intact, retries with 0.5–1 second of
jitter and never extends the gap.

Record `wide_busy` in the same transaction that locked the raw row. Roll back the work
savepoint, not the claim. While the row waits and through its next claim, exclude later
receipts from that source by `(observed_at, raw_id)`. Keep the flag on another busy turn.
Clear it on every other recorded outcome. An expired query lease no longer blocks claims
and a replacement lease cannot revive the hold. An ordinary worker that dies loses its row
lock, leaving the original receipt reclaimable. No source-wide lock survives the worker.

This prevents a new claim for a clear from passing a deferred firing. It does not recall
claims already in flight or give ordinary retries a new ordering guarantee.

A trial that preferred sources by recent worker time still let two workers queue behind consecutive
wide lock holders. One small receipt took 13.75 seconds. The turn and the gap let all four measured
workloads meet the owner's ten-second bar on one machine. Neither is a latency guarantee.

Keep the opening rule and key, admission cap, closed links, reopen policy and lifetime observation
counts from ADRs 0037 and 0039. The cap stops admissions, not updates to active members. Keep one
ledger entry per effect, folding its sub-effects into that entry. Capture the post-effect version for
each subscribed output. The live alert retains source severity.

On the first threshold crossing, insert one `incident_notification_intents` row with the incident,
kind, version, cause UUID and creation time, even without subscribers. The incident latch prevents a
second crossing after reopen. This work item neither retains the event payload nor records delivery.
M6 owns notification delivery and must tolerate expired cause evidence. M10 must decide retention for
work, ledger and incidents together and set a latency target.

Page discovery, ordered state writes and outbox inserts within the same transaction. Charge each
retained copy once, grouping insert deltas by child and accounting key. Resolve the pinned definition
once per destination rather than parsing the snapshot per delivery. Alert and incident copies share the
16 MiB allowance and 16,384 deliveries per output. A row that cannot fit fails as a unit for replay.

Keep the ten-second processing deadline and existing input limits. Reserve eight seconds for required
work when incidents can change, two otherwise. An optional patch that overruns is lost and can cost a
match. Retry free if a key wait alone prevented optional matching from starting on an incident-capable
row. Retry the whole row with jitter on contention, deadlock, serialization failure or a changed lock
set. A later processing deadline costs an attempt unless measured waits total at least one second.
That threshold is policy, not a measured cost. Park after five charged failures. Never split the row or
extend a transaction to compensate for waiting: the xmin watermark must be able to advance.

## Consequences

Unrelated groups can contend. Capacity planning must allow for all buckets plus ordinary database work.
Stop every writer and supervisor before schema step 0024. The publisher and processor fences catch stale
writes, but cannot make two different lock mappings safe. Neither mixed versions nor downgrade is supported.
