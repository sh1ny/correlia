# incident-correlation Specification

## Purpose

Defines how a batch of alert observations changes incident membership, lifecycle and threshold work under concurrent processing.

## Requirements

### Requirement: Select on the final event

For each applied or repaired firing the pipeline SHALL evaluate every correlation rule from the raw row's pin against the final enriched event. It SHALL use that event for candidate keys, member severity and host contributions. Live alert severity SHALL remain the source value. Each matching rule with a complete key contributes at most one candidate. A missing selector excludes only that candidate.

#### Scenario: Enrichment and priority
- **WHEN** an accepted patch supplies a host and maps warning to critical, two rules match that host and severity and a higher priority rule lacks a group dimension
- **THEN** the two eligible incidents each gain one critical member and its host contribution, the incomplete rule gets none and the alert stays warning

#### Scenario: ID-1 structured keys
- **WHEN** two firings use `(host='a|service=b',service='c')` and `(host='a',service='b|service=c')` in one rule
- **THEN** each opens a different incident with its own digest and member

#### Scenario: Pinned query enrichment
- **WHEN** a query stages a grouping label under pin A, publication changes the rule to B and the commit accepts the patch
- **THEN** the stored event and group agree on the label, and the incident records the rule from A

#### Scenario: A rejected patch contributes nothing
- **WHEN** a patch adding a grouping label loses the fanout check or evaluation cutoff and another rule matches the remaining event
- **THEN** only the remaining match opens an incident and no membership uses the lost label

### Requirement: Complete selection or roll back

Correlation SHALL have a separate regex allowance of one second per raw row, with at most 20 ms per call, within the row deadline. Failure or incomplete selection for an eligible firing SHALL roll back all effects and spend one internal attempt. Neither an ineligible observation nor a recovery SHALL require successful selection.

#### Scenario: Enrichment spends its allowance
- **WHEN** optional enrichment exhausts its regex budget but a correlation regex succeeds within its own allowance
- **THEN** the eligible alert joins the selected group

#### Scenario: Selection runs out of budget
- **WHEN** one rule has selected a group and another hits its per-call or cumulative limit on every attempt
- **THEN** no candidate or sibling effect commits and the raw row retains its pin and bytes for replay after the fifth failure

#### Scenario: An excluded firing cannot fail selection
- **WHEN** a stale firing would exhaust a regex allowance and the same batch contains a newer clear
- **THEN** no group is selected for the stale firing and the clear ends all its active memberships

### Requirement: Apply eligible changes once in alert order

The pipeline SHALL pass only newly reserved applied or repaired observations into correlation, in fingerprint order and then alert ordering-key order. Firings update all active memberships before new placements. Recoveries follow all active memberships regardless of current selection. The committed raw outcome SHALL report counts of openings, joins, rejoins, reopens, shrinks, resolutions and crossings.

#### Scenario: Newer clear listed first
- **WHEN** a single raw row lists a newer clear before the older fire of the same fingerprint and both pass the fence
- **THEN** the fire opens its incident before the clear resolves it, with one opening, one shrink and one resolution

#### Scenario: Redelivery and ineligible evidence
- **WHEN** repeat IDs arrive within a row and in another row, followed by stale, late, future-dated and informational observations
- **THEN** only the original applied firing contributes, with no extra incident effects, crossing work or deliveries from the excluded observations

#### Scenario: Sync repairs but silent sync skips
- **WHEN** reconciliation confirms one alert, silently tombstones another and repairs a third
- **THEN** only the repair changes incident state and causes incident activity and delivery

#### Scenario: COR-3 independent recovery
- **WHEN** a host and two services share a group and one service then the host clears
- **THEN** the other service keeps the incident open even outside a displayed page, until its own clear

#### Scenario: COR-4 recovery across publications
- **WHEN** one firing alert accumulates memberships across replacement rule IDs beyond a single snapshot's rule limit, then clears with no rules configured
- **THEN** every membership ends, the shrink count equals the memberships ended and the resolution count equals the open incidents that lost their last member

#### Scenario: COR-5 cap and rule edit
- **WHEN** one uncapped and one capped rule group the same alerts, a repeat and a new alert arrive at the cap and a subsequent edit changes grouping
- **THEN** the uncapped incident keeps both, only the capped rule opens a linked successor, active members keep their original keys and policies and each incident resolves on its own last clear

#### Scenario: COR-7 closed and resolved incidents
- **WHEN** an acknowledged incident resolves, an eligible alert observed before resolution reopens it, an operator closes it and a member repeats, clears and fires again
- **THEN** the reopen keeps ownership and continues the observation count, the repeat leaves the close final and the re-fire joins a linked incident

### Requirement: Serialize intersecting batches

The pipeline SHALL acquire the batch's group locks in increasing lock-key order before alert locks. After locking alerts it SHALL recheck active memberships and the latest memberships under candidate rules before locking incident rows in increasing ID order. A missing lock SHALL restart the whole batch. A first-seen alert SHALL participate even without a stored ID at discovery.

#### Scenario: COR-1 concurrent threshold crossing
- **WHEN** independent workers commit distinct first firings to one uncapped group at threshold two
- **THEN** one open incident has both memberships, one crossing entry and exactly one durable crossing work item

#### Scenario: Opposite batch order
- **WHEN** two multi-alert batches discover the same groups in opposite orders
- **THEN** both complete without deadlock and each group contains both batches' contributions once

#### Scenario: COR-2 close races admission
- **WHEN** a new alert races an operator close of its destination in either commit order
- **THEN** it joins before the close or enters the correct successor after it, without a duplicate admitting incident or unhandled error

#### Scenario: COR-9 cross-rule join
- **WHEN** a second worker commits a join through another rule between a recovery's group check and alert lock, including when discovery found no alert ID
- **THEN** the recovery rolls back before incident mutation, retries with the new group and clears every membership without losing the join history

#### Scenario: COR-9 latest membership moves
- **WHEN** another transaction changes the latest membership under a candidate rule to a group outside the discovered set and clears that membership before the alert lock
- **THEN** the entire attempt rolls back, discovers the new group on retry and applies the current rejoin or placement decision once

### Requirement: Allow unrelated work between wide batches

At 512 distinct buckets or 16,384 planned memberships (active and candidate rules counted once per observation), the pipeline SHALL take one shared turn before group locks. Rollback SHALL release it. Success, park, deferral and retry after acquisition SHALL yield one second unless a new holder owns the turn. During that gap pin and claim SHALL prefer the smallest first eligible receipt across sources, keeping the order among eligible rows within each source.

#### Scenario: Other sources progress between wide commits
- **WHEN** a wide batch commits while another source's narrow row is behind older wide work in both queues
- **THEN** the other source advances during the gap, an early wide retry has no effects or charge and all eligible batches eventually commit once

#### Scenario: A held wide turn defers another worker before group locks
- **WHEN** one worker owns the turn and another discovers at least 512 distinct buckets
- **THEN** the second reschedules the entire row with 0.5–1 second of jitter without changing its pin, increasing backoff, extending the gap, joining the lock queue or consuming its failure budget, and can finish after the gap

#### Scenario: A rolled-back wide settlement yields after recording the retry
- **WHEN** a wide attempt fails during settlement and another worker claims the same due row without advancing time
- **THEN** the retry record starts the gap without partial effects and the second worker commits the contributions once after it ends

#### Scenario: Many operations in few groups take a turn and tolerate clock reversal
- **WHEN** 32,000 planned memberships share 416 groups and two large sources have backlogs
- **THEN** the smaller source advances first during the gap, and a clock reversal placing the next turn more than a second ahead does not block the next large row

#### Scenario: A wide batch_bound yields to a smaller receipt
- **WHEN** a wide row exceeds its subscriber limit after acquiring the turn
- **THEN** it parks without effects and the smaller source advances before older wide work

#### Scenario: A wide output_deferral yields to a smaller receipt
- **WHEN** output capacity defers a wide row after it takes the turn
- **THEN** the smaller source advances before older wide work and no alert or incident changes from the deferred row survive

#### Scenario: A wide processing_deadline yields to a smaller receipt
- **WHEN** a wide row hits its processing deadline after taking the turn without a qualifying wait
- **THEN** the charged retry leaves no partial effects and the smaller source advances before older wide work

#### Scenario: A leased wide row yields and releases its lease on deferral
- **WHEN** a query-bearing wide row loses the turn twice in a row
- **THEN** the worker clears its lease, does not grow the delay or extend the gap, and commits once after the gap

#### Scenario: Wide batch beside another worker
- **WHEN** a raw row with 1,000 distinct first firings hits the optional cutoff and still matches 32 regex-bearing rules with separate keys and threshold one, without subscribers, while an unrelated worker processes another row
- **THEN** the wide row commits under the ordinary processing deadline with 32,000 incidents, 32,000 active memberships, 64,000 entries and 32,000 crossing intents, using at most 1,024 group locks, and the other worker commits without a shared lock memory error

#### Scenario: Correct and replay a failing regex selection
- **WHEN** repeated correlation regex failures park a row and an operator publishes a corrected rule before raw replay
- **THEN** replay evaluates the new pin, applies the complete selection once and leaves no contribution from the failed attempts

#### Scenario: COR-6 hot group
- **WHEN** workers receive 10,000 distinct alerts for one uncapped group over 60 seconds and drain the accepted rows
- **THEN** one incident has all 10,000 members, one crossing and no deadlock, with serialization retries reported separately

### Requirement: Preserve a deferred firing through its next claim

The worker SHALL record `wide_busy` atomically under the existing raw lock. Until the next outcome it SHALL exclude later `(observed_at, raw_id)` claims from that source only. Another busy turn renews this hold. Success, park, other retry, output deferral or lease expiry ends it. Pinning, claims already in flight and ordinary stale rules SHALL remain unchanged.

#### Scenario: A deferred firing precedes its clear
- **WHEN** a wide firing waits on a busy turn and a later same-source clear is otherwise eligible
- **THEN** the firing opens every incident and records every threshold crossing before the clear resolves its incident

#### Scenario: Death during a deferred claim leaves the original row reclaimable
- **WHEN** a worker takes the deferred row and dies without recording an outcome
- **THEN** another worker can reclaim it, later same-source claims cannot skip it during the retry and unrelated sources still progress

#### Scenario: Lease expiry ends the hold without reviving the lost worker
- **WHEN** the deferred retry acquires a query lease and loses it
- **THEN** the expired lease no longer blocks later claims, the stale worker cannot apply effects, and reclaiming the row cannot revive the old hold

#### Scenario: Another outcome ends the deferral
- **WHEN** the deferred row parks, records a deadline retry or defers for output capacity
- **THEN** the same-source hold clears with that outcome without restoring partial effects

### Requirement: One durable work item for the first crossing

The incident writer SHALL create one durable intent keyed by incident and `threshold_crossed` in the crossing transaction, independent of outputs. Pipeline work SHALL identify its cause event. An operator crossing SHALL use the action time and identify the crossing activity, without an event cause. Reopens and later crossings SHALL NOT duplicate the intent. The intent does not send notifications.

#### Scenario: Crossing without subscribers
- **WHEN** an incident crosses on opening with no incident outputs configured
- **THEN** one work item identifies the crossing version and cause and no incident delivery is queued

#### Scenario: Cause evidence expires
- **WHEN** the cause of a crossing becomes eligible for event retention with no protecting delivery
- **THEN** maintenance can remove the event and the notification intent still identifies its UUID and crossing version without retaining the payload

#### Scenario: Recross and rollback
- **WHEN** a first crossing rolls back, succeeds on retry, then the incident resolves and reopens above threshold
- **THEN** no work survives the rollback and exactly one work item remains for the committed crossing

#### Scenario: A manual move causes the first crossing
- **WHEN** a move makes an incident reach its threshold, a failed publication rolls the move back, and the same request later succeeds
- **THEN** only the committed crossing has a work item, with the crossing's version and activity ID and no event cause; subsequent retries or re-crossings add none

### Requirement: Serialize operator membership moves with correlation

An operator move and an automatic writer SHALL use the same group buckets, alert lock order and incident row order. Each SHALL rediscover and retry its entire transaction when a moved or newly joined alert requires an unplanned exact group. A move SHALL change only the requested rule's memberships and SHALL NOT lose an automatic join through another rule.

#### Scenario: COR-9 an automatic join commits between an operator's check and alert lock
- **WHEN** merge or split discovers the affected alert's group locks, and before the operator takes those locks or the alert lock automatic correlation commits a join through another rule
- **THEN** after locking the alert the operator detects the missing exact group even if its bucket is held, rolls back and retries with the new group, and both the new automatic membership and the intended move persist once

#### Scenario: COR-9 an automatic join waits behind the operator's held group
- **WHEN** merge or split already holds the moved alert's original group lock, and automatic correlation attempts a firing which adds a membership through another rule
- **THEN** the automatic writer cannot commit that join before the move; it continues from the committed membership after the operator releases the lock, re-planning if necessary, with one active membership per rule and no lost join

#### Scenario: COR-9 a recovery discovers its alert before a move
- **WHEN** a real pipeline recovery discovers an alert under its old incident, then a merge or split moves it before the recovery locks its alert row
- **THEN** the recovery finds the current destination, refreshing its plan when a new exact group is required, and clears both the moved membership and any other active rule membership without reviving the source

#### Scenario: A same-group join races a close through the API
- **WHEN** an automatic join and an operator close race in both commit orders
- **THEN** the join commits before close and a stale close sees `stale_version`, or close commits first and the join follows the normal successor policy, with no duplicate admitting incident

### Requirement: An incident keeps its opening team

Every new ordinary incident SHALL store the team or absence of a team from the candidate rule in the raw pin, even below threshold. Neither the label nor a later rule edit SHALL assign an existing incident. A split SHALL copy the source team. Merging and linking SHALL preserve both assignments.

#### Scenario: AS6 Independent openings
- **WHEN** a Green alert matches a Red rule below threshold, a Blue rule at threshold and an unassigned rule
- **THEN** the incidents start Red, Blue and unassigned respectively, only Blue grants alert access until Red crosses, and a Red outsider cannot count the hidden Red group

#### Scenario: AS7 Edit while admitting
- **WHEN** two batches enter the same group in sequence under different pins, one before and one after a rule changes teams, loses its team or gains one
- **THEN** the first opening fixes both snapshot and team or null, and joins, rejoins, first crossing and recovery preserve that one group and its assignment

#### Scenario: AS8 Reopen or replace
- **WHEN** after a change from Red to Blue a resolved group reopens inside its window, or a new group follows expiry, manual close or the admission cap
- **THEN** the reopen stays Red, each new successor is Blue and no predecessor or automatic link transfers ownership

#### Scenario: AS9 Operator moves
- **WHEN** an authorized operator links Red to Blue, splits Red, then merges the split into Blue after the original rule changes
- **THEN** the new split starts Red, the target stays Blue, both Red rows stay Red and the moved alert retains access through both crossed teams, not the link alone
