# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | New correlation evaluator behind the existing config publisher and simulator. |
| T2 State | Yes | Persist a correlation section in existing immutable snapshots and raise the database publisher fence. No incident state. |
| T3 Concurrency | Yes | Publication shares the current lock. Simulation performs bounded asynchronous regex evaluation outside its read transaction. |
| T4 Boundaries | Yes | New config format, stable group digests and additive RPC and CLI fields. |
| T5 Volume | No | The evaluator takes one bounded event and one bounded rule document. It holds no membership or history. |
| T6 Risk | Yes | A previous publisher could remove rules without a compare-and-swap check. The existing simulator access and no-write policies still apply. |

TIER: FULL

## Context

- Format-version-2 ingest config validates top-level keys; canonical public JSON omits absent optional content and hashes its bytes (`correlia_server/lib/src/ingest/bootstrap.dart:214-230`, `:279-295`). Publication sets the publisher version, takes the advisory lock, reads the active snapshot, compares a supplied expectation and rejects missing expectations on matcher edits (`correlia_server/lib/src/ingest/config_repository.dart:154-172`, `:190-215`). The publisher trigger currently rejects version numbers below 3 (`correlia_server/schema/0019_query_matcher.sql:12-19`).
- Matcher conditions use one field catalog and evaluation path for `matches` and `explain`. `explain` records short-circuited leaves without evaluating them (`correlia_server/lib/src/matcher/matcher_condition.dart:84-113`, `:451-494`). The snapshot encoder transforms condition text (`correlia_server/lib/src/matcher/matcher_document.dart:199-206`, `:253-258`, `:452-475`). Group selectors use a separate catalog. Extracting the snapshot text transform must leave existing matcher evaluation and tracing unchanged.
- The existing tuple encoder length-prefixes ordered names and values. Identity values retain an inline/hash tag (`correlia_server/lib/src/event/identity.dart:131-144`, `:246-285`). Both Icinga2 decoder paths use `host` and optional `service` identity parts (`correlia_server/lib/src/ingest/icinga2/mapper.dart:118-121`, `correlia_server/lib/src/ingest/icinga2/stream/decoder.dart:386-389`). Alertmanager selects identity fields separately from its projected labels (`correlia_server/lib/src/ingest/alertmanager_decoder.dart:192-204`, `:286-297`).
- The simulator resolves pasted or stored input and reads the active snapshot in one read-only transaction. It runs its matcher outside the transaction and returns the final event's projected fields (`correlia_server/lib/src/simulator/rule_simulator.dart:103-121`, `:132-168`, `correlia_server/lib/src/simulator/rule_simulation.dart:415-438`). The endpoint checks console access and disables session logging (`correlia_server/lib/src/endpoints/rule_simulator_endpoint.dart:8-12`, `:23-43`). The CLI already bounds input reads and escapes terminal control characters in JSON and diagnostic text (`correlia_server/tool/simulate_cli.dart:64-90`, `:170-199`, `:215-233`).

## Decisions

### D1: One immutable snapshot, separate rule section

- **Choice:** Add optional `correlation` to format-version-2 ingest config. Accept `language: matcher`, `version: 1`, and `rules`. Each rule has `id`, `when`, `group_by`, optional integer `priority` (default zero), a `threshold` object with required positive `count` and optional `unit`, and optional positive integer `max_open_seconds`. Under the existing publication lock, require the same CAS guard for correlation changes as for matcher changes. Omit an empty correlation section from public JSON. Canonicalize it before computing the ID and comparing it to the active section. Materialize applicable defaults for priority, threshold unit, host and service selectors and namespace scope. Sort selected label keys and preserve rule and explicit tuple order. Omit an unset cap. Store `when` using the matcher snapshot text transform. Exact restarts, immutable pins and higher-revision restores follow the existing publication rules.
- **Rejected:** Make grouping an action in `matcher`. That would couple rule selection and configuration to the order in which the matcher stages effects.
- **Reversal cost:** High once operators provision the format.
- **Important:** yes, user-facing configuration and snapshot format.
- **Chosen by:** user, item 295: "Own section in the ingest config" and "No, same config" for spelling out defaults.

### D2: Explicit group fields and structured identity

- **Choice:** Parse `group_by.kind` as `fields`, `same_host`, `same_service`, or `same_labels`. `fields` takes an ordered `fields` list; a helper for host or service takes one optional `field`, and `same_labels` takes `keys` sorted canonically. Selectors can name `identity_fields.<key>`, `labels.<key>`, or `resource.<key>`. Same-host and explicit field tuples are namespaced. Service and label helpers are namespaced unless `across_namespaces: true`. Any missing required value prevents selection; an empty present label is still a value. Do not recover values from descriptions or other telemetry. Icinga2 defaults use `identity_fields.host` and `identity_fields.service`.
- **Choice:** Hash a `correlia.group.v1` tuple of ordered dimensions plus the namespace when scoped. Encode each dimension as its selector and a tagged UTF-8 value or existing identity digest. Use the existing length-prefixed tuple encoder; put the full selector in a value field, not a tuple name constrained by the identity-field length bound. Keep display parts separately bounded; display cropping never changes the digest. The group address is `(tenant, rule ID, group digest)`; revision and priority are not identity inputs. Keep original selector order for explicit fields. Reject duplicate selectors. Use the same typed key builder for preview and future pipeline selection.
- **Rejected:** Guess common field aliases or map missing fields to one bucket. Either can group unrelated alerts. A delimiter-joined display string can collide even when all values are present.
- **Reversal cost:** High once incidents store these keys; pin the digest with golden vectors and an ID-1 collision pair.
- **Important:** yes, identity contract for later incident storage.
- **Chosen by:** user, item 295: "Explicit fields; missing value means no match". The tuple encoding follows ADR 0024.

### D3: Contributions and crossings, not incident decisions

- **Choice:** `threshold.unit` is `distinct_active_alerts` (default), `distinct_hosts`, or `observations`. A distinct-host rule can set `threshold.host_field`, defaulting to `identity_fields.host`. The typed policy identifies contributions by active fingerprint, active namespace/host pair, or applied firing event ID assigned to the incident from opening until it resolves or closes. Unknown hosts contribute nothing and do not change eligibility. For observations, the caller supplies the applied or non-applied disposition; no other observation contributes. The pure crossing predicate compares previous and current counts with the positive threshold. It holds no set or counter for a live group. An admission cap does not reset the count, and there is no rolling window.
- **Rejected:** Block incident creation below the threshold or use a rolling fingerprint cache to count observations. The first would decide lifecycle here; the second conflates alerts and events.
- **Reversal cost:** Medium, rule semantics could change which incidents trigger later work.
- **Important:** yes, affects operator policy and later lifecycle.
- **Chosen by:** user, item 295: "Count per rule; next change decides what a crossing does" and "Whole incident, opening to resolve".

### D4: Cap new-member admission only

- **Choice:** No cap or quiet period by default. An optional `max_open_seconds` is an age limit on admitting a new member to an open incident, measured from the opening observed timestamp against the candidate event's observed timestamp. At the deadline the incident no longer admits new members. A firing observation of an active member remains with that incident even after the cap. A later new matching alert opens or joins a linked successor. The old incident can remain open until all its own members clear; D6 manual close is separate. This PR implements the no-cap/capped decision and the active-member exemption only, with no scheduler, wall clock or storage.
- **Rejected:** A quiet period or maximum lifetime that ends an incident while a member is still firing. That splits one ongoing alert into several incidents without a recovery.
- **Reversal cost:** High, sets the admission and membership invariants for the next M3 change.
- **Important:** yes, changes COR-5 and the incident uniqueness contract.
- **Chosen by:** user, item 295, 2026-12-03: "No cap by default; optional per-rule cap".

### D5: Opt-in preview in the existing simulator

- **Choice:** Optional RPC `includeCorrelation` and JSON `draftCorrelation`, with CLI `--correlation` and `--draft-correlation`. A draft implies opt-in. Read the selected correlation section in the existing transaction; validate it before starting any evaluation, and evaluate it on the final canonical event in memory after matcher simulation. Append a nullable, separately typed correlation result with rule source and an ordered trace. Include the group and policy on a match, and use distinct missing-field, rule-failure and not-attempted outcomes. The preview does not inspect incident state or apply event disposition and recovery logic. Preserve current matcher behavior and output for requests without opt-in.
- **Rejected:** Run the preview for every invocation or add a new endpoint. One changes existing cost and output; the other duplicates input validation, read-only lookup and matcher simulation.
- **Reversal cost:** Medium, additive RPC fields and CLI flags become consumer contracts.
- **Important:** yes, public preview behavior and output.
- **Chosen by:** user, item 295: "Opt-in preview on the existing simulator".

### D6: Fence old publishers

- **Choice:** Install schema step 20 to raise the existing PostgreSQL publisher gate to 4, using the existing publication advisory lock; raise the setting in the publishing transaction too. Add no tables. An offline upgrade remains required, and binary downgrade after the schema step is unsupported.
- **Rejected:** Depend on a warning about binary downgrades. A v3 publisher can submit a higher revision that omits `correlation` without checking the new expectation.
- **Reversal cost:** Medium. Reverting the gate could allow old writers to discard configuration.
- **Important:** yes, upgrade and configuration-loss risk.
- **Chosen by:** user, item 295: "Yes, raise the publisher gate".

### D7: Keep the incident's opening policy

- **Choice:** The opening rule version supplies the threshold, host selector and cap for the lifetime of an incident. Removing a rule stops selecting it for newly evaluated events; recoveries still follow recorded memberships. Renaming a rule ID is a removal and an addition, so it starts a distinct rule identity.
- **Rejected:** Switch all open incidents to the active policy at publication. That could apply a new cap immediately to an existing incident.
- **Reversal cost:** High once open incidents carry rule versions.
- **Important:** yes, binds incident state and policy changes.
- **Chosen by:** user, item 295: "Yes, keep the opening version's settings".

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Change boundary | Rules, grouping, policy, and simulation | Incident state and execution in this PR | Medium | yes | user |
| S2 | D28 | Select every eligible rule | First eligible rule wins | High | yes | user |
| S3 | D30 | Stored keys and opening versions stay immutable | Re-key open incidents at publication | High | yes | user |
| S4 | D37 and COR-5 | Preserve active membership; cap new admission only if configured | End incidents by time while members still fire | High | yes | user |
| D1 | Config | Separate section in immutable ingest snapshot with CAS | Matcher action | High | yes | user |
| D2 | Keys | Explicit fields, structured identity, no missing fallback | Guessed fields or missing-value bucket | High | yes | user |
| D3 | Threshold | Typed contribution and crossing functions | Gate creation or count through a cache | Medium | yes | user |
| D4 | Cap | Observed-time admission limit; active members stay | Maximum lifetime or quiet period | High | yes | user |
| D5 | Simulator | Opt in at the existing RPC and CLI | Automatic or separate endpoint | Medium | yes | user |
| D6 | Publisher gate | PostgreSQL requires version 4 | Rely on operator warning | Medium | yes | user |
| D7 | Open incident policy | Use the opening version for its lifetime | Replace open policy at publication | High | yes | user |

The owner approved the design gate on item 295: "Approve the design". Implementation still requires a passing Claude review and the owner's separate build approval.

## Assumptions

None.

## Carried constraints

- **C1:** Priority is evaluation and display order. It never suppresses a rule that is eligible. Kind: invariant. Destination: `spec: specs/correlation-rules/spec.md → Requirement: Select every eligible rule in priority order`.
- **C2:** Full structured key identity is independent of display, priority and snapshot revision. D30 preserves stored keys and opening versions. Kind: invariant. Destination: `ADR 0037`.
- **C3:** A group can have several open incidents but at most one admitting new members. Once admission ends it cannot resume, even for an observation processed later whose observed time precedes the deadline. The predecessor and successor share one group lock; the lifecycle writer updates a persisted admission marker under that lock. The partial unique index covers admitting incidents. The later lifecycle change writes links and state. A capped incident retains active members, automatic resolution requires every member to clear, and D6 manual close is unchanged. Kind: invariant. Destination: `ADR 0037`.
- **C4:** `incident-state-and-lifecycle` owns whether a crossing or re-crossing changes an incident, whether a re-fire after all members have cleared reopens the incident, and whether a former member that re-fires while its incident is still open rejoins it or counts as new for admission. Kind: deliberate gap. Destination: `ADR 0037`.
- **C5:** The preview cannot predict a state mutation. Kind: deliberate gap. Destination: `spec: specs/rule-simulator/spec.md → Requirement: Show the decisions without reading incident state`.
- **C6:** Never allow an older publisher to discard the new section. Kind: invariant. Destination: `spec: specs/correlation-rules/spec.md → Requirement: Fence configuration publishers that do not understand correlation rules`.
- **C7:** The opening rule version governs the incident's threshold, host selector and admission cap. A removed rule is no longer selected, but its members can still recover. Renaming a rule ID establishes a distinct rule identity. Kind: invariant. Destination: `ADR 0037`.
- **C8:** A capped group can accumulate open predecessors for as long as their members fire. Observation counting spans the incident lifetime, so a row per observation can grow without a time bound. Before implementing those writes, lifecycle and pipeline must bound or justify retained state, find active memberships by alert without scanning predecessors, and show that the chosen count storage does not add a per-event history scan under the group lock. Kind: deliberate gap. Destination: `ADR 0037`.
- **C9:** Group selectors use their own catalog. The matcher condition catalog and its SQL projection stay unchanged to preserve Dart/PostgreSQL parity. Kind: invariant. Destination: `doc comment: correlia_server/lib/src/matcher/matcher_condition.dart _Field.parse`.
- **C10:** The preview treats correlation like optional matcher work: it shares the simulation's regex allowance and optional cutoff and reports `failed` or `not attempted` rule outcomes. In the pipeline a skipped or failed correlation rule for an applied firing alert loses incident membership with nobody finding out, so the change that runs correlation in the pipeline must decide its budget and failure handling (for example a separate bounded allowance with retry or parking, never a silent skip) and amend `specs/rule-simulator/spec.md` so the preview's outcomes match it. Kind: deliberate gap. Destination: `ADR 0037`.

## Diagrams

### T1: Component graph

```mermaid
flowchart LR
  P[Ingest publisher] --> D[Correlation document]
  P --> S[Snapshot store]
  R[Existing simulator] --> S
  R --> D
  R --> E[Correlation evaluator]
  D --> E
  E --> M[Shared matcher and group key encoder]
```

### T2: Publication states

```mermaid
stateDiagram-v2
  [*] --> Candidate
  Candidate --> Rejected: invalid config or outdated publisher
  Candidate --> Rejected: stale expectation
  Candidate --> Active: validated and atomically published
  Active --> Retained: a later revision activates
  Retained --> [*]
```

### T3: Preview sequence

```mermaid
sequenceDiagram
  Client->>Simulator: One event and optional drafts
  Simulator->>Postgres: Read-only event and active snapshot lookup
  Postgres-->>Simulator: Input and snapshot
  Simulator->>Matcher: Evaluate with existing budgets
  Matcher-->>Simulator: Final canonical event
  Simulator->>Correlation: Evaluate ordered rules with time left
  Correlation-->>Client: Hypothetical groups and explanations
```

### T4: Group identity boundary

```mermaid
flowchart LR
  S[Validated group selectors] --> V[Canonical event values]
  V --> T[Ordered typed dimensions]
  T --> H[Canonical tuple and SHA-256]
  T --> D[Bounded display parts]
  H --> R[Typed preview or later state consumer]
  D --> R
```

## State & Ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Immutable correlation document | Configuration publisher | Snapshot retention | Never mutate; publish another revision | Canonical public snapshot content |
| Current active snapshot | Configuration publisher | Until next activation | Replaced under the existing lock | Active-snapshot row |
| Publisher protocol floor | Correlia schema step | Database lifetime | Replaced by a later schema step | PostgreSQL trigger |
| Preview plan and trace | One simulation | One request | Dropped at response or failure | Request-local values only |

## Failure & Visibility

| Component | Failure | Recovery and retry | Who finds out |
|---|---|---|---|
| Document parser | Unknown field, invalid rule or cap, oversized draft | Reject before publication or evaluation; retry after correction | Operator gets a bounded field and code |
| Configuration publisher | CAS mismatch, lock timeout or v3 publisher | Transaction rolls back; re-read active revision for a deliberate retry | Publisher error, no partial activation |
| Group selector | Required event field is absent | Skip that rule for that event; continue in order | Preview names the missing selector; no automatic regrouping |
| Rule evaluator | Matcher regex unavailable, optional work exhausted | Mark the failing rule with its fixed code. An unavailable regex allowance stays unavailable, so later regex rules can fail with `regex_budget` while regex-free rules still run. At the optional cutoff, later rules are not attempted. | Preview trace; no durable simulator counters |
| Read-only preview | Lookup, database or transport fails | Existing input/lookup errors or RPC failure are returned; retry is read-only | RPC caller or CLI stderr |

## Resource Bounds

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Rule document | Existing 64 KiB config file bound, shared by every section (`correlia_server/lib/src/ingest/bootstrap.dart:709-716`), and the same bound per draft (`correlia_server/lib/src/simulator/rule_simulator.dart:15-17`); at most 32 correlation rules, 4096 document nodes, eight group parts per rule and the existing per-condition bound | Field error; never partially load | No asynchronous work in parser | Reject excess size or rule complexity before evaluation |
| Group values | Canonical event field limits; display parts at most 256 Unicode scalars each, with a marker on truncation | Hash the complete canonical input or retained identity digest | Synchronous bounded tuple work | Fixed work per rule; no cache or member load |
| Regex and query calls in preview | Existing one-simulation budget and matcher regex-row allowance, shared in sequence; correlation runs no queries | Preserve completed decisions; mark incomplete and later work separately | Existing optional cutoff; bounded regex isolate (`correlia_server/lib/src/matcher/matcher_regex_worker.dart:172-197`) | More requests share existing process behavior; no new queue or concurrency introduced |
| Trace | One ordered entry per rule with its bounded condition tree and parts | No trace allocation when rules are evaluated without explanation | Same as preview | No unbounded match history |
| Numeric settings | Signed 32-bit priority; positive signed-32-bit count and cap seconds | Field error for out-of-range values | None | Cap arithmetic compares observed epoch seconds and nanoseconds, without needing a representable deadline timestamp |

## Flow & State Gaps

- Publication either commits the whole snapshot and activation or neither. Preview takes one read snapshot and does not mix in a newer revision during evaluation. An empty section keeps old input and snapshot bytes unchanged. Restoring earlier rules still publishes a new revision. Restarts do not reinterpret a retained pin.
- Matcher conditions keep their existing bounded short-circuit semantics. Correlation shares the matcher evaluator and its trace format, but its rule conditions all read the same final canonical event. Conditions never read incident rows. If the matcher reaches the optional cutoff, later correlation rules are not attempted; a baseline over the fanout bound also prevents a correlation preview based on an uncomputed matcher result.
- For a selected distinct-host rule, preview the namespace/host contribution, or name the missing host selector. The preview does not load membership or show a count.
- Correlation selection outputs candidates, not apply decisions. In the later pipeline, an applied new firing alert may join a candidate group, but recovery must act on actual membership. A stale or duplicate observation cannot reopen a group, refresh a cap or create a contribution. No pipeline code changes now.
- The cap predicate compares the two observed times supplied by its caller and does not slide. `incident-state-and-lifecycle` must make the end of admission irreversible for that incident, including when observations are processed out of order. It owns deciding which open incident is admitting under the group lock and how to persist predecessor links.

## Mechanism Ledger

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Use the existing publication lock and version trigger | Yes | A v3 writer lacks the new CAS guard and can erase rules; a parallel guard could disagree with the matcher publisher | A replacement publication protocol that fences both formats |
| Share condition matching and optional explanation | Yes | Drift between execution and simulator would let an operator approve the wrong rules | A new rule language approved through an ADR |
| Duplicate SQL correlation evaluator | No | This change has no membership queries; the existing matcher condition still exposes SQL filters for stored values | A later use case requiring correlations over stored data |
| Stateful contribution map or timer | No | A simulator cannot own live membership or deadlines | Incident-state implementation under `StateMutationService` |
| Guess missing group data | No | Grouping by accidental values hides missing metadata and merges unrelated alerts | A future explicit, validated fallback policy |
| Separate simulator RPC or query service | No | The existing boundary already owns source lookup, access and trace transport | A preview that cannot use the existing single-event contract |

## Risks / Trade-offs

- Same-named services in different namespaces only share a group after opt-in. Grouping by projected labels uses the canonical values, which may differ from source originals. For exact original identity, choose an `identity_fields` selector where available.
- Changing a group selector changes the key when its dimension identity changes, even if the display looks unchanged. The simulator shows both the parts and digest; old incident keys remain immutable.
- Capping a group requires the next change to distinguish open from admitting. Treating them as the same would reject the successor or close an active incident. Preserve this distinction in ADR 0037 before adding incident state.

## ADRs

- In force: ADR 0017 (state ownership and group locks), ADR 0024 (identity and dedup), ADR 0032 (conditions and snapshots), ADR 0033 (offline upgrade), ADR 0034 (simulator) and ADR 0036 (query deadlines and publisher fence).
- During apply: ADR 0037 records correlation rules and admission caps. It supersedes only ADR 0017's rule that at most one incident for each group can be open at a time; it keeps one admitting incident per group and preserves immutable keys, the lock protocol and all other state decisions. Update the architecture index and affected state description with it.

## Open Questions

Carried to `incident-state-and-lifecycle`; none changes this PR:

- What does a threshold crossing do to an incident?
- If a member re-fires soon after an incident has fully cleared, should the system reopen it or link a new incident? Decide whether there is an anti-flap window only after all member alerts have cleared. Automatic resolution still requires all of an incident's member alerts to clear.
- If a former member re-fires while its old incident is still open, does it rejoin or count as new for admission?
