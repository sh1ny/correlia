# alert-state Specification

## Purpose

Keep one authoritative current state per alert (tenant and fingerprint) that only fenced, newer observations can change, so that delayed, retried or reordered input never corrupts it.

## Requirements

### Requirement: Authoritative alert state per fingerprint

The system SHALL keep exactly one alert state per (tenant, fingerprint). It holds:
- status (firing or resolved);
- current severity;
- display fields;
- an ordering fence;
- `last_observed_at`;
- an entity version.

The first eligible observation of a fingerprint SHALL create the state with its status. Alert state is authoritative: the system SHALL NOT rebuild it from events. A resolved alert SHALL be kept, as a tombstone, at least as long as the lateness horizon.

#### Scenario: First firing observation creates a firing alert
- **WHEN** an eligible firing observation arrives for a fingerprint with no alert state
- **THEN** one alert exists for that fingerprint with status firing, the observation's severity, version 1 and a fence equal to that observation's ordering key

#### Scenario: First observation is a recovery
- **WHEN** the first eligible observation of a fingerprint is resolved
- **THEN** one alert exists with status resolved and version 1, and a later firing observation with an older ordering key leaves it resolved

#### Scenario: Concurrent first observations of one fingerprint
- **WHEN** two workers concurrently process different raw rows that each carry the first observation of the same new fingerprint
- **THEN** exactly one alert exists for that fingerprint, both observations are classified (one applied and one either applied or stale, by fence order), and neither raw row fails

### Requirement: Ordering fence decides state changes

An observation SHALL change an alert only when its ordering key is greater than the alert's fence. The key compares effective source time, then observed time, then event id. Effective source time is the earlier of the source time and the observed time plus the skew allowance (default 5 minutes). An observation that does not pass the fence SHALL be classified `stale` and change no status, severity, display field, fence or version.

#### Scenario: ORD-1 delayed recovery does not clear a newer problem
- **WHEN** a firing observation with source time t2 is processed, then a resolved observation of the same fingerprint with source time t1 < t2 is processed
- **THEN** the recovery is classified stale, the alert stays firing with the t2 fence and its version is unchanged

#### Scenario: ORD-2 stale problem does not resurrect a resolved alert
- **WHEN** a resolved observation with source time t2 is processed, then a firing observation with source time t1 < t2 is processed
- **THEN** the firing observation is classified stale and the alert stays resolved with its version unchanged

#### Scenario: Source clock ahead within the future limit
- **WHEN** an observation's source time is 2 hours after its observed time (inside the 24 hour future limit)
- **THEN** its effective source time is its observed time plus 5 minutes, it is compared by that time, and its original source time is preserved in its event

### Requirement: State converges in any processing order

The final status, severity, display fields and fence of an alert SHALL NOT depend on the order in which its distinct observations are processed. For Icinga2 stream sources, distinct results with equal starts and copies of one result follow their own requirements, and the displayed source follows "Displayed source in a shared namespace". Deliveries of one observation follow "Duplicate deliveries carry one observation".

#### Scenario: ORD-3 equal source times are ordered deterministically
- **WHEN** a firing and a resolved observation of one fingerprint have equal source times and are processed in each of the two orders, on fresh state each time
- **THEN** both orders end in the same status, severity and fence, chosen by observed time and then by event id, and in each order the version equals the number of visible changes that order committed

#### Scenario: ORD-7a two observations in both orders
- **WHEN** observations A (source 10:00, observed 10:10) and B (source 10:05, observed 10:06) of one alert are processed in each order, on fresh state each time
- **THEN** both orders end in B's state, A is classified stale when it comes second, and `last_observed_at` is 10:10

#### Scenario: ORD-7b late and new observations in any schedule
- **WHEN** a late observation L (source 8 days before 10:10, observed 10:10) and a new firing observation N (observed 10:06) of the same new fingerprint are processed in each order and in two concurrent transactions
- **THEN** in every schedule N creates the alert, L is stored as `late`, and `last_observed_at` is 10:06

#### Scenario: Duplicate deliveries carry one observation
- **WHEN** two eligible, state-bearing deliveries produce the same event ID but differ in observed time, and are processed in each order
- **THEN** the observation's fence uses the observed time of the delivery processed first, and the second is a `duplicate_observation`

#### Scenario: Same observation key from two sources
- **WHEN** two sources in one namespace report the same object with the same observation key
- **THEN** their event IDs differ and each is processed as its own observation

#### Scenario: Late duplicate of a ready observation
- **WHEN** an eligible observation has been applied, and a delivery with the same event ID, other than an Icinga2 stream or sync item, arrives after the lateness horizon has passed for it
- **THEN** it is a `duplicate_observation`, and the alert's `last_observed_at`, status, fence and version do not change

#### Scenario: ORD-7c duplicate of a late observation
- **WHEN** the late observation L of ORD-7b is delivered again
- **THEN** it is a `duplicate_observation` and the alert's status, version and `last_observed_at` do not change

### Requirement: Ordering keys compare at full precision

Ordering-key times SHALL compare at the canonical timestamp's full nanosecond precision, also after the fence is stored and reloaded.

#### Scenario: Source times less than a microsecond apart
- **WHEN** a firing observation with source time t + 900 ns commits, and a resolved observation of the same fingerprint with source time t + 800 ns and a later observed time is processed in a later transaction
- **THEN** the recovery is classified stale and the alert stays firing with its fence's source time at t + 900 ns

### Requirement: Applied observations update state in place

An applied observation SHALL set the alert's status, severity and display fields to the observation's values and advance its fence. When status, severity or a display field changes, the version SHALL increase by exactly one. An applied observation that changes none of them SHALL advance the fence and `last_observed_at` and refresh the team key without activity. A silent reconcile confirm follows "Reconcile observations confirm or repair" and leaves display fields unchanged.

#### Scenario: ID-7c severity changes in place
- **WHEN** a source excludes severity from identity and a newer firing observation of the same alert changes severity from warning to critical
- **THEN** one alert exists, its severity is critical and its version increased by one

#### Scenario: ID-7b severity-labelled alerts are separate
- **WHEN** warning and critical observations of one condition fire under default identity, and then the critical one resolves
- **THEN** two alerts exist; the critical one is resolved and the warning one stays firing with its version unchanged

#### Scenario: Newer repeat with no visible change
- **WHEN** a newer firing observation arrives with the same status, severity and display fields as the alert
- **THEN** the fence advances, the version is unchanged and no activity entry is written

### Requirement: Last observed time advances monotonically

`last_observed_at` SHALL advance to the greatest observed time of the alert's applied and stale observations and of duplicates of those. It SHALL never move backwards. It SHALL NOT be advanced by late or future-dated observations or by their duplicates. Changing it SHALL NOT change the version or write activity.

#### Scenario: Stale observation with a later observed time
- **WHEN** a stale observation arrives whose observed time is later than the alert's `last_observed_at`
- **THEN** `last_observed_at` equals that observed time and status, fence and version are unchanged

#### Scenario: Older observed time never moves it backwards
- **WHEN** an applied or stale observation arrives whose observed time is earlier than the alert's `last_observed_at`
- **THEN** `last_observed_at` is unchanged

#### Scenario: Late observation advances nothing
- **WHEN** an observation whose effective source time is older than the lateness horizon arrives for an existing alert
- **THEN** the alert's `last_observed_at`, status, fence and version are unchanged and no alert is created for an unknown fingerprint

### Requirement: Single writer for alert state

Only the state mutation service SHALL write alert state. It SHALL run inside the transaction that commits the observation's event, or, for a reconcile observation that stores no event, inside the transaction that processes its raw row. It SHALL lock the alert rows of one transaction in ascending fingerprint order. It SHALL report the count of applied, stale, late and duplicate observations per transaction. Observations with status `info` SHALL change no alert state.

#### Scenario: Effect counts per raw row
- **WHEN** one raw delivery carries one applied, one stale and one duplicate observation
- **THEN** the raw row's committed outcome reports applied 1, stale 1 and duplicate_observation 1, and each counted observation is classified once

#### Scenario: Opposite fingerprint order in concurrent deliveries
- **WHEN** two concurrent raw rows each carry observations of fingerprints A and B, listed in opposite orders
- **THEN** both commit without exhausting their retry budgets, and each alert's final status, severity and fence equal those of processing the observations one at a time in ordering-key order

#### Scenario: Informational observation
- **WHEN** an eligible observation with status info is processed for a fingerprint
- **THEN** no alert is created or changed and no activity entry is written

#### Scenario: Silent reconcile write
- **WHEN** a reconcile observation advances an alert's fence without storing an event
- **THEN** the fence change commits in the transaction that processes its raw row (which deletes a sync row that stored nothing), and rolls back with it

### Requirement: Resolved alert fences late evidence after its events expire

A resolved alert's row SHALL keep its fence after its events and keys are gone, except for eligible silent
tombstones under reclamation. An observation older than the lateness horizon SHALL change no alert. Without
its observation key (never written, or removed with the alert's events) it SHALL be stored as `late`; with the
key it SHALL be a `duplicate_observation` and store no event. Icinga2 stream or sync row items are counted
`late`, never stored.

#### Scenario: ORD-6 late firing after resolution and expiry
- **WHEN** an Icinga2 service alert resolves, its event rows and observation keys are removed, and a firing observation of it whose source time is 8 days old arrives
- **THEN** the observation is stored as `late`, the alert stays resolved with its version and fence unchanged, and no output intent is created

#### Scenario: Late firing for a fingerprint with no alert
- **WHEN** a firing observation older than the lateness horizon arrives for a fingerprint that has no alert row
- **THEN** it is stored as `late` and no alert is created

#### Scenario: Late stream item after resolution
- **WHEN** an Icinga2 stream item whose start is 8 days old reports a problem for a resolved alert
- **THEN** it is counted `late`, no event or key is stored, and the alert stays resolved with its fence unchanged

### Requirement: Duplicate deliveries carry one observation

Deliveries with the same event ID are one observation, whose evidence comes from the first delivery that keeps a key; only an eligible, state-bearing observation sets the fence, and a duplicate refreshes `last_observed_at` only when itself eligible. Late or future-dated Icinga2 stream and sync items and silent reconcile observations SHALL write no key; such an item is counted late or future even when its key exists.

#### Scenario: Late stream copy after the prompt copy
- **WHEN** an Icinga2 stream copy of an applied result arrives after the lateness horizon
- **THEN** it is counted `late`, not `duplicate_observation`, and the alert's `last_observed_at`, status, fence and version do not change

#### Scenario: Late stream copy is not a first delivery
- **WHEN** an Icinga2 stream copy of a result arrives after the lateness horizon and is processed before a prompt copy of the same result
- **THEN** the late copy writes no key, and the prompt copy is processed as the first delivery

### Requirement: Reconcile observations confirm or repair

A reconcile observation SHALL use the ordinary ordering fence and SHALL create an event only if it
creates a firing alert or changes an existing alert's status or severity. After passing the fence,
an observation that agrees in status and severity SHALL update only the fence and `last_observed_at`;
one that disagrees SHALL apply and be published. A resolved reconcile observation with no alert
SHALL create a resolved tombstone holding its fence, with no event, activity or output intent.

#### Scenario: Sync agrees with the alert
- **WHEN** a firing CRITICAL alert receives a newer reconcile observation reporting CRITICAL
- **THEN** the alert's fence and `last_observed_at` advance, its version is unchanged, and no event row, activity row or output intent is written

#### Scenario: Sync repairs a missed recovery
- **WHEN** a firing alert receives a newer reconcile observation reporting OK
- **THEN** the alert is resolved, its version advances, `resolved` activity is written, and one event is stored and routed

#### Scenario: Recovered object with no alert
- **WHEN** a reconcile observation reports OK for a fingerprint with no alert
- **THEN** a resolved tombstone with the observation's fence is created, and no event, activity or output intent is written

#### Scenario: Older problem after a silent tombstone
- **WHEN** a silent tombstone was created by a sync OK (start 10:02), and a stream CRITICAL with start 10:01 is processed
- **THEN** the CRITICAL is stored as `stale`, no alert fires, and the committed outbox holds no intent for it

#### Scenario: Stale reconcile observation that disagrees
- **WHEN** a reconcile observation older than the fence reports a state different from the alert's
- **THEN** it changes nothing except `last_observed_at`, and it is counted `stale` on the row's outcome and `diverged` on the sync

#### Scenario: Late reconcile observation
- **WHEN** a reconcile observation's effective source time is older than the lateness horizon
- **THEN** it is counted `late`, writes no event and changes no state, and it is counted `diverged` on the sync when it disagrees with the alert

### Requirement: Silent confirms keep no key

A silent reconcile observation SHALL leave no observation key, so a later copy of the same Icinga2
result is a first delivery. Within the clock skew, processing these copies in different orders SHALL
converge on the same alert state and effective fence source time; only the fence receipt time MAY
differ. Beyond the skew, a keyed stale stream copy MAY block its sync copy from repairing the alert;
the documentation SHALL state this.

#### Scenario: Stale stream copy beyond the skew
- **WHEN** a firing alert is fenced at 10:06, and a recovery starting at 10:30 arrives on the stream at 10:00 (clamped to 10:05) and in a sync at 10:02 (clamped to 10:07), in both orders
- **THEN** sync first: the alert is resolved and the stream copy is a `duplicate_observation`; stream first: the stream copy is stored `stale` with its key, the sync copy is a `duplicate_observation`, and the alert stays firing

#### Scenario: Stream copy after a silent confirm
- **WHEN** HARD CRITICAL results A (start 10:00) and B (start 10:01) are processed, with B's sync copy received at 10:02 and its stream copy at 10:03, in the orders B-sync, B-stream, A and A, B-sync, B-stream
- **THEN** in both orders the committed alert is firing CRITICAL with fence source time 10:01, and its fence's observed time is 10:02 in the first order and 10:03 in the second

### Requirement: Displayed source in a shared namespace

In a shared namespace, the same ordering fence SHALL govern writes from every source. The displayed
source is guaranteed to converge only when one source writes the alert: a silent confirmation
preserves the displayed source, so the order in which different sources write MAY affect it. The
documentation SHALL state this.

#### Scenario: Webhook and sync in both orders
- **WHEN** an older HARD CRITICAL from a webhook source and a newer HARD CRITICAL from a stream source's sync, with different starts, are processed for one service in a shared namespace in both orders
- **THEN** both orders end firing CRITICAL with the sync's fence; the displayed source is the webhook source in the first order and the stream source in the second, and the limits documentation names this

### Requirement: Tombstones are reclaimed after the lateness horizon

Only a marked silent tombstone without retained events, activity or keys SHALL be reclaimable. Under
the alert lock, its fence SHALL predate the lateness horizon relative to both the durable admission
cutoff and every pending receipt, including those from other sources. Equality is not eligible.
Queued items SHALL still use their original receipt for lateness.

#### Scenario: Objects deleted upstream
- **WHEN** 100,000 objects are synced OK, deleted in Icinga 2, and 100,000 other objects are synced OK
- **THEN** once the first set's fences are older than the lateness horizon their tombstones are gone, and the second set's remain

#### Scenario: Older problem after reclamation
- **WHEN** a tombstone was reclaimed, and a problem whose start is older than its fence arrives
- **THEN** it is counted `late` and creates no alert, as it would have with the tombstone present

#### Scenario: A promptly received older problem is still pending at reclamation
- **WHEN** a stream CRITICAL is received promptly, a newer sync OK creates a silent tombstone, and a sweep runs after the tombstone's fence becomes old enough while the CRITICAL row is still pending
- **THEN** the sweep retains the tombstone and the CRITICAL is processed as stale with no output intent

#### Scenario: A pending webhook shares the tombstone's namespace
- **WHEN** the old pending problem belongs to a webhook source sharing the sync source's namespace
- **THEN** the sweep also retains the tombstone; processing the webhook row does not make the alert fire

#### Scenario: Older admission is in flight during reclamation
- **WHEN** a transaction inserting an old receipt is concurrent with a sweep that advances the cutoff beyond that receipt
- **THEN** if admission wins the fence, the committed row is visible to the sweep and keeps the tombstone; if the sweep wins the fence, the new raw row and its reservation cannot commit

#### Scenario: Ordinary resolution outlives its history
- **WHEN** a normally resolved alert has no remaining events, activity or observation keys and its fence is older than both reclamation bounds
- **THEN** reclamation retains the resolved alert and its fence

#### Scenario: Fresh problem races deletion after an insert conflict
- **WHEN** an eligible firing observation races a sweep that deletes the silent tombstone after the worker's insert conflicts but before it locks the alert
- **THEN** the worker reacquires the alert row and commits a new alert at version 1, its `created` activity, the event and its output intents together

#### Scenario: Fresh problem precedes a sweep
- **WHEN** the same problem locks and refires the silent tombstone first
- **THEN** it retains the original alert ID, increments its version and records the refire; the sweep does not delete the firing row

#### Scenario: Reclamation is bounded under contention
- **WHEN** a pass encounters locked alert rows or the supervisor is stopped while reclaiming
- **THEN** the pass skips locked candidates, stops by its local deadline or cancellation, and reports deletion only for an acknowledged commit

### Requirement: An alert stores the final applicable team label

For each applied or repaired observation the alert writer SHALL replace the stored key with the final enriched `team` string, or null for absence or embedded NUL. Keep unknown strings exactly. No other outcome SHALL change the key. A change of key alone SHALL NOT change identity, displayed state, version or activity.

#### Scenario: AS11 Insert and recovery
- **WHEN** an accepted patch overwrites the source team on the first firing or the first resolution, including with no correlation rules
- **THEN** the sole inserted alert carries the final value, its severity remains the source severity and the event retains the enriched labels and origins

#### Scenario: AS12 Replace and clear
- **WHEN** successive winning observations of one fingerprint change only its team, omit it, resolve under a different key and refire with an unknown key
- **THEN** the stored key changes, clears, changes and changes again, without an extra version or activity entry for assignment

#### Scenario: AS13 Losing evidence
- **WHEN** stale, duplicate, late, future-dated, soft or informational input carries a different team, including a duplicate that advances freshness
- **THEN** the stored key does not change and ineligible evidence cannot create an assigned alert

#### Scenario: AS14 Reconciliation
- **WHEN** sync confirms an alert under another label, silently tombstones an unknown recovered object, then repairs a missed firing or recovery
- **THEN** confirmation preserves the key, the new silent tombstone has null, and only the applied firing or repair takes its final label

#### Scenario: AS15 Exact text
- **WHEN** winning labels include empty text, spaces, different Unicode forms, punctuation, a literal backslash followed by u0000, an actual NUL and 1024 Unicode scalars
- **THEN** all except the NUL case round-trip exactly, NUL clears the key without altering the event and no value is trimmed, truncated or matched by prefix

#### Scenario: AS16 Bad label input
- **WHEN** a canonical label value is a number or has 1025 scalars, or an enrichment action cannot apply its patch
- **THEN** the invalid canonical input cannot change state, and a rejected patch contributes nothing to the key taken from an otherwise valid winning event

#### Scenario: AS17 Ordered fold
- **WHEN** one batch lists multiple observations of a fingerprint out of order with a trailing duplicate, or a concurrent writer changes the forecast
- **THEN** the committed row carries the last applied or repaired label in locked order, including an explicit clear, with no losing forecast leaking into it
