# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | A protected RPC calls the incident writer, activity ledger and existing outbox. |
| T2 State | Yes | A merge retires an incident; a split opens a non-admitting incident. Replies and notes survive the process. |
| T3 Concurrency | Yes | Operator calls share group and alert locks with correlation, and race publication and relay completion. |
| T4 Boundaries | Yes | Generated RPCs, a separate credential file, schema step 0025 and an operator origin for incident messages. |
| T5 Volume | Yes | An incident may hold an unbounded number of members. Notes and committed request keys accumulate. |
| T6 Risk | Yes | A partial move can lose membership or leave subscribers with the wrong state. Notes may contain sensitive text. |

TIER: FULL

## Context

Scope and owner choices are in `proposal.md`. Review real operator requests, their races with automatic correlation, and the specs and documentation that define them. In-process callers follow the documented order; extra guards against hypothetical misuse are notes, not blockers.

The following code references describe the baseline at `2e32fe2`, before this change.

- Acknowledge, unacknowledge and close already update one incident through the writer. Non-close operations reject a closed incident; close returns `alreadyClosed` before checking the version. The writer rejects a second incident but currently allows a second call on the same one (`correlia_server/lib/src/incident/incident_writer.dart:231-253`, `:423-528`).
- PostgreSQL enforces one active membership per alert and rule and one admitting open incident per group. Existing link uniqueness is directional (`correlia_server/schema/0023_incidents.sql:57-63`, `:86-87`, `:98-106`). The automatic writer reads prior membership by join sequence and the newest group incident by ID, and clears old active rows before writing replacements (`correlia_server/lib/src/incident/incident_store.dart:127-132`, `:178-186`, `:286-303`).
- Automatic processing discovers full group keys, locks buckets, then calls the alert service and incident `prepare` (`correlia_server/lib/src/pipeline/pipeline.dart:1237-1301`). The group helper loops in bucket order, the alert helper locks by fingerprint with `COLLATE "C"`, and the incident reader locks rows in ID order using `FOR NO KEY UPDATE` (`correlia_server/schema/0024_incident_pipeline.sql:56-112`, `correlia_server/lib/src/incident/incident_store.dart:212-223`).
- The alert fence contains an event ID, but a silent reconcile confirmation can advance it without retaining an event (`correlia_server/lib/src/state/alert_state_service.dart:339-348`, `correlia_server/lib/src/state/transition.dart:250-267`). Observation keys use the same receipt timestamp as the stored event, with a special stream timestamp on both sides. Retention keeps the key while its event exists (`correlia_server/lib/src/pipeline/incident_processing.dart:209-229`, `correlia_server/lib/src/pipeline/pipeline.dart:1094-1105`, `correlia_server/schema/0018_pipeline_partitions.sql:1392-1400`). The stored payload is the final enriched CloudEvent; it is not necessary to re-read the raw receipt to recover a host field (`correlia_server/lib/src/pipeline/pipeline.dart:1169-1203`, `correlia_server/lib/src/pipeline/incident_processing.dart:270-287`, `correlia_server/lib/src/simulator/stored_event_lookup.dart:101-107`).
- The queue operator runtime loads a private credential file, serves only API and all roles, and verifies a single bearer before returning its machine reference. The endpoint suppresses session logging and maps driver failures to a fixed code (`correlia_server/lib/src/pipeline/operator_runtime.dart:16-52`, `:96-130`, `correlia_server/lib/src/endpoints/dead_letter_endpoint.dart:8-11`, `:52-63`). This is distinct from the console's unauthenticated loopback policy (`correlia_server/lib/src/console/console_access_policy.dart:5-20`).
- The general feed reads ledger rows below xmin and expands only alert records (`correlia_server/lib/src/feed/feed_reader.dart:84-113`). Correlation writes first-crossing work from the ledger with a required event UUID today (`correlia_server/lib/src/incident/incident_store.dart:330-349`, `correlia_server/schema/0024_incident_pipeline.sql:25-33`).
- The v1 incident encoder emits a version-local scalar projection, and the relay uses the effect UUID in preference to the event UUID. NATS chooses the incident subject using the type, tenant and status; it does not require `cause_event_id` (`correlia_server/lib/src/pipeline/incident_processing.dart:137-183`, `correlia_server/lib/src/output/output_relay.dart:330-343`, `plugins/output-nats/publish.go:48-75`).
- Output capacity and commitment locks are ordered. Publication locks the active registry before updating capacity; replay holds the outbox row and registry before locking capacity; the pipeline locks the outbox relation before capacity (`correlia_server/lib/src/output/queue_intents.dart:57-114`, `correlia_server/lib/src/ingest/config_repository.dart:198-201`, `:362-370`, `correlia_server/lib/src/pipeline/queue_operations.dart:407-442`, `:722-741`, `correlia_server/lib/src/pipeline/pipeline.dart:545-596`). The retained budget settles staged byte deltas after other work locks, not before (`correlia_server/schema/0022_retained_storage.sql:189-236`).

## Decisions

### D1: One action plans all of its locks

- **Choice:** A mutation transaction runs one awaited writer action. An acknowledgement, unacknowledgement, close or note targets one existing incident. Link and merge declare two; split declares the source and creates its child within its source group. A scalar action or link does not lock alerts. A merge locks the source's active alert rows; a split locks the selected alert row. No operator action advances an alert fence.
- **Order:** Reserve the request key first (D4). Before buckets, read both immutable group addresses and discover all active rule memberships of every alert to move. Take the `events` relation lock before buckets when a merge needs retained evidence. Lock the distinct 1,024-way buckets in ascending order using the existing namespace and formula. Reread the source's active member selection under its group lock. Lock the selected `alerts` rows in the pipeline's fingerprint order. Recheck all their active memberships against the exact lock keys after acquiring the alert locks and before taking any incident row lock. Bucket coverage alone is insufficient, and the active configuration does not limit discovery or revalidation. A peer can commit a new rule membership after discovery and before the mover holds the source bucket. Once it holds that bucket, the pipeline must wait because its own discovery includes the original active membership. Test both orders with real pipeline writers. Any missing exact key ends the transaction. Rediscover in a fresh transaction, at most three attempts in the same deadline. Lock existing incident rows in ascending ID order with `FOR NO KEY UPDATE`, then apply D4 validation. Lock both link endpoints even when they share a bucket. Never take another bucket after an alert lock. The split child is unpublished and needs no existing row lock.
- **Rejected:** Two single-incident transactions expose a half move. Taking a second bucket after alert rows can deadlock with a pipeline batch. Taking the pipeline's wide turn offers no lock-order benefit; operators do not own raw claims or write the scheduling gap.
- **Reversal cost:** high.
- **Important:** yes, supersedes the shared one-incident contract. The dispatch requires one awaited action and an atomic two-incident move.
- **Chosen by:** user for the atomic boundary; agent for the order-preserving implementation.

### D2: Keep membership history and automatic admission separate

- **Choice:** Close a merged source with `merged_into_id`, the actor and time; preserve a previous cap as its admission-end reason. Mark moved source memberships inactive with the action timestamp, without setting `left_after_close`. Insert or reactivate destination memberships with a new join sequence and preserve an existing row's first join. Keep both observation counts and both crossing latches. Do not copy owners, notes, old peak or older inactive members. Current severity and per-severity/host counts follow active members; a destination peak can rise to the severity carried by an incoming active member. Merge bypasses admission for this explicit move but changes neither the target's admission marker nor the cap clock.
- **Split:** Move only the selected active alert. Copy the source's immutable group and opening snapshot policy, not its counts, time, owner, notes or latch. The split child opens at the action time with admission end `split`; add that value to step 0025's check and the enum. Store `split_from_id`. Use a partial newest-group index with `WHERE split_from_id IS NULL`. Apply the predicate to the SQL lookup and exclude split children from the batch's in-memory group-latest index too. Keep their active and latest-by-alert memberships in the normal indexes. They still resolve on clear and honour D6 if manually closed while firing. After an ordinary clear from a split child, a re-fire uses normal group placement. The child is not an admitting, reopen or ordinary succession candidate.
- **Link:** Add `manual`, `merge` and `split` reasons to the existing link table. A unique index on the unordered pair plus `ON CONFLICT DO NOTHING` keeps the first link and its stored direction/reason. Check for reverse duplicates before upgrading; do not silently discard existing history. For a merge into an already linked incident, `merged_into_id` and the ledger still identify the merge. Standalone duplicate links with current versions return the unchanged versions without an activity entry.
- **Rejected:** Re-key a moved alert, turn a split into an automatic group successor, or import old counters and owner into the receiving incident. These choices would change later automatic correlation or assign history to the wrong incident.
- **Reversal cost:** high.
- **Important:** yes, implements S2 and S3. New stored markers are internal to that choice.
- **Chosen by:** user for the move and history semantics (S2 and S3); agent for stored provenance and index implementation.

### D3: Reuse the host key only for the same host selector

- **Choice:** Transfer the existing host digest when both policies count with the same selector; the digest already includes the alert's namespace. Otherwise compute the target's contribution from the most recent retained applied firing. Probe the alert's exact fenced event through its observation key and the event tuple first; confirm it is a `ready` applied firing. If that evidence is absent, use the existing observation-key fingerprint or event subject index to find retained applied evidence for that fingerprint only. This second path handles silent confirmation and older retained evidence without assuming the current fence has a payload. Page by a stable retained tuple, compare the full ordering key on decoded canonical evidence when stored timestamps tie at PostgreSQL precision, and do not read stale, late, duplicate or uncommitted evidence. Reuse the same host contribution function as automatic placement. When no eligible retained observation exists, use no host. Do not add a payload copy, pin raw or event history, or use live alert severity as the incident's enriched severity. Splits reuse the host key because the opening policy is unchanged.
- **Rejected:** Read a sender host field from the alert summary, or assume all members have a retained event matching the alert fence. Neither would implement the target selector faithfully.
- **Reversal cost:** medium.
- **Important:** yes, host counts after a rule edit are S9. The lookup is internal.
- **Chosen by:** user for S9; agent for indexed evidence lookup.

### D4: Keep a durable reply and a private note record

- **Choice:** `IncidentOperatorEndpoint` exposes typed methods for the actions and a keyset-paged `listNotes`. Represent IDs and expected versions as positive canonical decimal strings fitting PostgreSQL `bigint`, so they round-trip without JSON number rounding. Validate the entire input before database work. Mutations require one canonical, non-nil UUID. A composite primary key `(actor_ref, request_id)` records a SHA-256 request fingerprint over ordered, typed normalized fields and the exact successful result. Include the action kind and expected versions; normalize the symmetric link pair by ID, but not a merge's direction. Reserve before the incident plan. A concurrent duplicate waits only within the RPC budget; the next statement sees the committed winner under READ COMMITTED. Compare before any state validation. Return historical IDs and versions for a match or `idempotency_conflict` for a different request. Refusals roll back the reservation. Retain the receipt with the incident ledger until the retention decision in M10; a successful response never depends on rereading current state.
- **Notes:** Store private text under `(incident_id, note_version)` with the actor and action time. Add a note on any status, on the incident named. Reject empty, NUL-containing, malformed Unicode and >4,096 UTF-8 bytes before writes. Do not trim or interpret valid text. The append receipt returns the note ID, not text. The note read uses an exclusive lower version cursor and a limit of 1 to 100, default 25. Serve existence and the requested page in one bounded statement with a five-second timeout. Require note text in the request body, never the URL; bind it as a SQL parameter. Do not put note fields in general feed models, projections, messages or logs. Disable session logging and sanitize driver errors before returning them. Document that the database operator must not enable parameter logging for these calls.
- **Errors:** Auth and input validation precede DB work. After a successful receipt miss, check in order: existence of every named incident (`not_found`), same tenant for merge or link (`incompatible_tenant`), same rule for merge (`incompatible_rule`), status, versions (`stale_version`), then membership (`member_not_active` or `last_active_member`). Merge and split return `incident_not_open` for resolved or closed incidents. Only acknowledge and unacknowledge return `incident_closed`, and only close returns `already_closed`. Link and notes have no status check. `actor_required` remains a typed writer rejection; the API denies callers without a verified actor before that writer. A driver or connection failure with an unknown commit outcome returns `operations_unavailable`. The caller retries the same key rather than assuming rollback.
- **Rejected:** Rely on stale results instead of returning the committed reply; expire keys while the original operation is still in history; include text in append-only activity; accept an unrestricted page size.
- **Reversal cost:** high for the request/response contract and notes.
- **Important:** yes, the dispatch requires retry safety and the owner chose S8. The key, cursor and error representations implement those contracts.
- **Chosen by:** user for retry safety and S8; agent for receipt and paging details.

### D5: Enforce one database deadline

- **Choice:** Use one ten-second monotonic work budget starting before pool acquisition, shared across every attempt. Do not enter work if the pool returns a connection after expiry. Race the callback against the deadline *inside* the transaction so expiry throws and the driver rolls back. Guard every continuation before it can issue SQL. Before each statement set a PostgreSQL idle-in-transaction allowance of at most one second and at most half the remaining budget. A statement uses at most the remaining budget minus that idle allowance, and a lock wait uses no more than five seconds of the statement allowance. Account for the idle timer starting after statement completion. Stop rather than rounding either setting down to zero, which would disable it. Refresh these limits before the final commit check as well. A deferred receipt trigger requires the completed result and checks the server-side deadline at commit. Wait for settlement; do not time out only the HTTP future. The backend timers cover a stalled Dart handler on PostgreSQL 16. The timers bound work under a responsive database, not disk failure or the arrival of a commit acknowledgement. A connection loss after sending commit can be ambiguous; retrying the key settles the result.
- **Outcomes:** Map lock timeout, deadlock and serialization conflict to `operator_busy`; map elapsed request budget to `operator_deadline`. Rediscover only on `lock_set_stale` within D1's limit, with no budget reset. A third `lock_set_stale` returns `operator_busy`. A full destination is an immediate `output_capacity` refusal after capacity is read, and a retained-budget refusal is `storage_capacity`. Neither waits for the queue to drain. Use an injectable elapsed clock for deadline tests and one injectable UTC clock through state, evidence fixtures and retention. Use explicit barriers to prove cancellation and feed progress rather than asserting millisecond runtimes.
- **Rejected:** A timeout on the returned HTTP future leaves transactions running. Reapplying a fixed statement timeout allows several shorter stages to accumulate beyond the request budget. PostgreSQL 17-only `transaction_timeout` would raise the supported PostgreSQL minimum.
- **Reversal cost:** low for numeric limits, medium for the commit boundary.
- **Important:** yes for bounded failure behavior required by the dispatch and ADR 0039; purely internal scheduling and refusal choice delegated in Ormy's Q3 answer.
- **Chosen by:** user for an end-to-end limit; agent for the deadline, retry budget and capacity refusal.

### D6: Keep incident credentials separate

- **Choice:** Extract the existing file validation and bearer verification into one implementation with two independent scopes. `CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE` uses the queue operator format: owner-private JSON mapping 1 to 8 machine names to unique SHA-256 digests of canonical random 32-byte bearer tokens. Refuse overlapping digests across scopes at startup. No file means disabled, not anonymous. Apply the ready and role checks before DB access. Record the verified name as `actor_ref`; ownership is self-claim, takeover by acknowledging and clear by unacknowledging. Do not introduce assignment or auth roles. M4 must replace the file with authenticated user and scoped automation identities, preserve historical machine attribution, and define note permissions before reusing this endpoint for humans.
- **Rejected:** Reuse the existing credential or the loopback console policy. Neither preserves the owner's separate permission boundary.
- **Reversal cost:** medium.
- **Important:** yes, implements S5 and S7.
- **Chosen by:** user for the isolated scope and ownership; agent for the config spelling and common validator.

### D7: Send operator versions through the existing outbox

- **Choice:** Merge and split append one effect per incident (`merged_out` and `merged_in`, or `split_out` and `split_opened`). Fold severity, counts, links and member changes into those entries. A first crossing uses the action time, increments the version again and gets its own activity, work and snapshot. Manual close publishes one snapshot for the `closed` activity, with the new status and version and the same attached members. `already_closed` produces no new activity or snapshot. Acknowledgement, unacknowledgement, standalone link and notes stay silent. Add `related_incident_id` to move and link ledger entries. In messages, only the four move entries include that decimal string. Close, `threshold_crossed` and pipeline messages omit it. Use the bounded v1 encoder and existing subject rules. Operator messages have null `cause_event_id` and omit note text, the actor, the request key and member identifiers. Preserve the pipeline wire shape. Use one UUID and one encoding per effect, shared across every destination. Return final versions.
- **Origin:** Outbox rows with a canonical cause keep their existing tuple. Add a nullable operator activity ID and make the event tuple nullable as a unit. The database requires either the complete event tuple or the activity ID with a non-null message UUID, never both. Give first-crossing work the same event-or-activity distinction. Copy no synthetic event into the event store. For outbox rows without an event cause, grouped insert accounting and status/reclamation triggers still count capacity, lanes, commitments, child inventory and retained bytes but skip event-reference deltas. Update dead-letter expiry to accept an operator intent under its held lane without looking for a cause reference. Relay claims use the existing effect UUID; relay completion skips cause row locking only for operator origin. Replay still uses the stored definition and bytes. A rolled-back write leaves no ledger, outbox, crossing work or receipt.
- **Reservation:** S11 checks receipts and shared storage in a separate transaction before the action. Inside the action, recheck the receipt under D4. After incident work, lock the parent outbox relation, the active config row `FOR SHARE`, then destination capacity, historical commitments and partition insertion in their existing sorted order. Resolve subscribers from that one snapshot and keep the registry lock through commit. After insertion, record `saturated` with zero discards for a lane with no rows or bytes left. Use the retained-storage `accept` settlement after all work locks. There is no raw receipt to fund `process` settlement. If any lane or the shared budget is too full, roll back the entire action, including any staged overflow entry. A refusal adds no discard, demand or deferred action. No subscription means no outbox rows. Delivery is asynchronous and replayable.
- **Rejected:** Emit after commit, wait for a destination to acknowledge inside the transaction, or leave subscriber status open after a manual close or merge. A synthetic canonical event would imply a sender observation to retention and simulation.
- **Reversal cost:** high.
- **Important:** yes, S4 and S10 change the subscriber contract. The event-or-ledger origin is the corresponding storage contract.
- **Chosen by:** user for atomic merge, split and close publication; agent for origin, encoding and queue admission details.

### S11: Check shared disk pressure before a new action

Item 417 records the owner's decision to use the existing shared watermark for every new mutation without adding a setting or migration. After credential and input checks, look up the receipt before sampling. Run `correlia_disk_pressure()` in that short transaction and commit any refreshed sample. If it reports full, recheck for a receipt that may have committed during sampling, then refuse with `storage_capacity` before incident lookup or request reservation. New keys get the same refusal for missing, stale and current incidents. A known key still replays or reports a conflict. The whole admission check uses the existing request deadline.

The action transaction still reserves the key before validating incident versions and settles required output copies before commit. No disk budget means no new refusal. A small overshoot between shared samples is accepted. A separate storage share, exact accounting, request limits and retention remain M10 work.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | M3 API and race proofs | Console, packaging, auth and REST | Medium | yes | user |
| S2 | Merge | Merge open incidents of one rule, including across groups | Merge only within group or move between rules | High | yes | user |
| S3 | Split | One of multiple firing alerts; new child cannot admit | Move the only firing alert | High | yes | user |
| S4 | Publication | Queue both sides in the action commit | Leave subscribers with old state | High | yes | user |
| S5 | Access | Separate opt-in incident credential | Broaden dead-letter permissions | High | yes | user |
| S6 | Prior decisions | Preserve D6, D8, D28, D30, D37, counts, ledger and privacy | Change automatic lifecycle or disclose sender data | High | yes | user |
| S7 | Ownership | Self-claim, takeover and clear | Assign another machine | Medium | yes | user |
| S8 | Notes | Protected append and read on all statuses | Write only until M4 | High | yes | user |
| S9 | Host evidence | Use retained evidence or no host until another report | Discard available evidence or refuse the merge | High | yes | user |
| S10 | Manual close output | Queue one snapshot atomically; an already closed incident emits nothing | Leave the subscriber with the old status | High | yes | user |
| S11 | Shared storage pressure | Refuse all new actions at the configured watermark; keep replays and reads available | Exact accounting or a new setting in M3 | Low | yes | user, item 417 |
| D1 | Lock plan | One action; declare and lock its full group, alert and incident set | Partial transactions or late group locks | High | yes | user boundary; agent implementation |
| D2 | Lifecycle | Separate provenance, admission and membership history | Re-key, redirect admissions or copy history | High | yes | user behavior; agent storage |
| D3 | Host read | Use matching digest or retained applied evidence | Guess from source fields or fence | Medium | yes | user behavior; agent lookup |
| D4 | Replies and notes | Atomic request receipt and separate private notes | Stale-only responses or note text in feed | High | yes | user behavior; agent API/storage |
| D5 | Deadline | One budget, rollback before commit, immediate capacity refusal | A detached timeout or indefinite wait | Medium | yes | user invariant; agent implementation |
| D6 | Machine auth | Independent credentials and shared verification | Reuse dead-letter or console access | Medium | yes | user scope; agent implementation |
| D7 | Publication origin | Atomic close and move effects, distinct ledger origin, existing queue | Synthetic cause or post-commit publication | High | yes | user behavior; agent implementation |

## Assumptions

None.

## Carried constraints

- **C1:** One awaited operator action owns all locks; exact post-alert-lock recheck precedes any incident row lock. Kind: invariant. Destination: ADR 0042.
- **C2:** A split child is not an ordinary admitting, reopen or predecessor candidate. Kind: invariant. Destination: spec: specs/incident-lifecycle/spec.md → Requirement: Split moves one firing member into a non-admitting incident
- **C3:** A move keeps the target's opening policy and does not invent an observation or extend evidence retention. Kind: invariant. Destination: spec: specs/incident-lifecycle/spec.md → Requirement: A merge counts moved members under the target policy
- **C4:** The deadline does not reset after waiting or apply only to the client reply. Kind: invariant. Destination: spec: specs/incident-operator-api/spec.md → Requirement: Operator work has one deadline
- **C5:** Operator credentials cannot grant queue access or vice versa. M4 replaces machine access and preserves audit identities. Kind: deliberate gap. Destination: ADR 0042.
- **C6:** Note text is confined to the note write/read path and never copied to activity or public payloads. Kind: invariant. Destination: spec: specs/incident-operator-api/spec.md → Requirement: Notes are private and append-only
- **C7:** Retain receipts, notes and incident activity together until M10 defines their lifetime. Kind: deliberate gap. Destination: ADR 0042.
- **C8:** Subscriber capacity refuses the whole close, merge or split, without charging discards or recording deferred raw work. Kind: invariant. Destination: spec: specs/output-delivery/spec.md → Requirement: Queue all operator incident deliveries or refuse the action
- **C9:** Operator output and crossing work use ledger origin, not synthetic events. Kind: rejected alternative. Destination: ADR 0042.
- **C10:** Subscriber delivery does not provide external atomicity or an ordered mirror of silent operations. Kind: invariant. Destination: spec: specs/incident-output/spec.md → Requirement: Publish close and both sides of a merge or split
- **C11:** Stop all writers and maintenance before SQL step 0025. Older relay and maintenance code cannot settle operator-origin rows. Kind: deliberate gap. Destination: ADR 0042.

## Diagrams (FULL)

### T1: Component responsibilities

```mermaid
flowchart LR
  Client[Typed operator RPC] --> Auth[Credential scope]
  Auth --> Writer[Incident writer]
  Pipeline[Automatic correlation] --> Writer
  Writer --> State[(Membership and activity)]
  Writer --> Queue[(Existing outbox)]
  Queue --> Relay[NATS and webhook relays]
```

### T2: Status and admission

```mermaid
stateDiagram-v2
  [*] --> Open: automatic admission
  [*] --> Open: manual split, admission off
  Open --> Open: receive moved members
  Open --> Closed: merge source or manual close
  Open --> Resolved: last clear
  Resolved --> Open: eligible automatic reopen
  Resolved --> Closed: manual close
```

### T3: Cross-rule join after the operator's group check

```mermaid
sequenceDiagram
  participant O as Operator
  participant D as PostgreSQL
  participant P as Pipeline
  O->>D: Discover membership and plan buckets
  P->>D: Commit a join under another rule
  O->>D: Lock planned buckets and alert, recheck exact keys
  D-->>O: A group was not in the plan
  O->>D: Roll back and rediscover
  O->>D: Lock both groups, alert and incident rows, then move
```

### T4: Atomic data ownership

```mermaid
flowchart LR
  Request[Actor plus request UUID] --> Tx[One database transaction]
  Tx --> State[(Incidents and memberships)]
  Tx --> Ledger[(Activity)]
  Tx --> Receipt[(Committed reply)]
  Tx --> Note[(Private note when requested)]
  Ledger --> Work[(First crossing work)]
  Ledger --> Intent[(Pinned operator delivery)]
```

## State & Ownership (FULL)

| State | Writer | Lifetime and authoritative copy |
|---|---|---|
| Incident status, provenance, counters, memberships, host refs and links | Incident writer | PostgreSQL rows stay with their incident; historical membership and notes are never moved as new observations. |
| Temporary exact lock plan | One writer transaction | PostgreSQL work relation or bounded pages within one attempt; drop with the attempt, never reuse on retry. |
| Effect metadata, actor and related IDs | Incident writer through activity insert | Append-only activity. Incident row remains authoritative for current state. |
| Notes | Incident writer | `incident_notes`, private to the protected API; retain with incident history. |
| Idempotency receipts | Operator action transaction | `incident_operator_requests`, immutable on commit; authoritative for repeat replies. |
| Credentials | Operator runtime reads each configured file at startup | Private file is authoritative; rotate by replacing it and restarting API processes. |
| Crossing work | Incident writer | One row per incident and first crossing; remains valid without payload retention. |
| Delivery bytes, tenant/status subject inputs and original pin | Action transaction creates; relay and maintenance own delivery transitions | Partitioned outbox. Authoritative for redelivery and replay until ordinary terminal retention. |

## Failure & Visibility (FULL)

| Failure | Outcome | Recovery and visibility |
|---|---|---|
| Authorization, validation or ineligible status | No incident work or committed receipt | Fixed refusal code; operators can correct a request or reload versions. |
| An alert gains a group, or the pipeline sees a moved alert | Stale lock plan is rolled back before incident writes | Retry the whole attempt with fresh memberships; an operator out of time gets a retryable result. |
| Capacity or retained-storage pressure | The close, merge or split rolls back, including any staged output and accounting | Caller sees a retryable refusal and retries the same key once capacity returns. |
| Lock wait, suspended handler or cumulative deadline | Driver rollback or database timeout releases locks; later ledger transactions become visible | Caller sees timeout or busy and can retry. Database backstop does not depend on handler progress. |
| Process or network dies during commit | PostgreSQL settles all of the work or none | Repeating the same key returns the saved reply or attempts the action again. |
| Publisher changes outputs or relay crashes | Intent retains its original pin and exact bytes | Existing lease expiry, retries and dead-letter replay. No incident changes on replay. |

## Resource Bounds (FULL)

| Work | Bound and behavior at 10x / 100x |
|---|---|
| Input and notes | One action, at most two incident IDs, one alert ID, one UUID; note body 4 KiB before database work. At most 100 bounded notes per read; no offset scan. |
| Credentials | Two private files, up to 4,096 bytes and eight entries each. Extra entries fail startup. |
| Member movement and lock discovery | Work is proportional to the source's active members, their active rule memberships and the mismatched host evidence it must inspect. Do sorted set operations in PostgreSQL and bounded transfer pages. Do not materialize the incident's full history or a complete event list in Dart. No fixed member cap; a larger action that cannot complete within the deadline rolls back. |
| Group locks | At most 1,024 physical buckets for the full transaction, including hash collisions and members of older rules. Check actual full keys independently of buckets. No wide-turn wait from the operator path. |
| Subscriber work | One snapshot for a close and at most three for a merge or split. Each is at most 2,048 bytes, with one copy per effect per destination. Share encodings and use existing retained-byte and per-output limits. A full lane refuses the whole action. |
| Notes, request index and ledger | Append-only rows live with incident history. Width is bounded, count grows with committed actions. No in-memory key cache, per-action history scan or background queue. M10 owns retention for all of this state. |

## Flow & State Gaps (FULL)

- A merge performs inactive-source updates before destination activation to respect the partial membership index. A repeated firing or recovery cannot observe that intermediate state. A later firing can rejoin the target while it is open; brand-new members of a different source group still use that group's admission. A split child never shadows the ordinary newest incident, including when a batch already loaded its membership.
- A stale incident version can be caused by a pipeline member change before the action gets its locks. Return a conflict rather than silently performing a move on a new view. An internal observation-only change does not increment a version; count from the state held under the locks, not from the caller's displayed numbers.
- A split keeps the original alert row and other rules' memberships. If the split child resolves, do not reopen it; a subsequent firing may revisit the source as an ordinary former member. A capped source remains capped. If a split child is itself merged into another open incident, the new membership owns later updates.
- Manual close and merge give subscribers a closed version that supersedes an older open record. Applying received versions monotonically handles transport reordering, not permanent delivery failure. A repeated close request returns its saved result; an independent `already_closed` refusal creates no effect.
- Read retained host evidence only after the stable alert lock; a concurrently expiring event can be observed present or absent in a statement snapshot, but never changes the alert move into a guessed host. An applied firing arriving after the commit recomputes the contribution normally.
- If a merge, split or link repeats a pair that already has an automatic relationship, retain that row. The incident provenance and activity still explain the manual move.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Consequence or evidence that would change the choice |
|---|---|---|
| Shared bucket and row order with exact recheck | Yes | A cross-rule join can otherwise commit between planning and taking the alert lock. |
| Atomic stored result keyed by caller and UUID | Yes | A lost successful split reply would not identify the new incident by rereading source state. |
| Backend idle timeout and commit cutoff | Yes | A stalled request can hold xmin past statement completion. |
| A separate delivery-origin column | Yes | A delivery must remain replayable without creating false alert evidence or dropping op bytes from shared accounting. |
| Separate private note table | Yes | Generic ledger and output readers must not be able to accidentally serialize a note body. |
| Retain every member's canonical evidence | No | The owner chose current retention and a no-host contribution when evidence expired. |
| Queue a close, merge or split when capacity is full | No | A queued action would execute against later versions or introduce another operator claim protocol. The caller retries explicitly. |
| Alter the pipeline's wide-turn scheduler | No | Operators use its lock order and a bounded retryable refusal. Consider a change only if actual operator progress cannot be achieved between wide batches. |

## Risks / Trade-offs

- A large or heavily contended incident can be too expensive to move within the ordinary deadline. Report a retryable refusal instead of taking partial action. Prove real races and bounded work in gate tests; use an opt-in measurement for pressure, not a CI speed assertion.
- Retained history may no longer supply a destination host key. The next eligible observation corrects the missing contribution. Do not count the moving action itself as an observation.
- Operator outbox rows require compatible expiry and completion callers before any are written. Apply the schema offline; no mixed writers, relays or maintenance processes and no downgrade.
- This scope does not add sign-in or a browser operator client. The credential is a machine secret. Enabling it does not grant authorization to console requests or change deployment network policy.

## ADRs

ADR 0042 will supersede the one-incident rule and deadline handoff in ADR 0039 and the one-incident limit in ADR 0040. It retains the group/alert/incident hierarchy from ADR 0017 and the bucket mapping and raw batch behavior from ADR 0040. It extends ADR 0035 with an independent operator scope and uses ADR 0038's shared retained-budget fence. ADR 0037's automatic opening policy and cap still apply. Add 0042, the SQL-owned exception tables and the stopped-upgrade policy to `openspec/architecture.md` during apply. Leave accepted ADRs unchanged.

Update `docs/ingest-pipeline.md` during apply. Document close and move messages, the null operator cause, the move-only related incident ID and cause retention only for pipeline copies. Keep `incident_notes` and `incident_operator_requests` in the SQL-owned repair exclusions and `COALESCE(message_id, event_id) AS message_id` in the delivery inspection query. Document the credential file, RPC methods, request keys, retryable refusal codes, the stopped upgrade and the PostgreSQL parameter logging restriction. Describe both COR-9 orders in `docs/plan/acceptance-scenarios.md`: a join can commit after pre-lock discovery, but it must wait once the source bucket is held.

## Open Questions

None. The M4 identity migration and M10 retention policy do not change the work in this change.
