# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The pipeline, matcher and simulator need one query client. The evaluator currently calls the regex worker for optional I/O (`correlia_server/lib/src/matcher/matcher_evaluation.dart:459-467`). |
| T2 State | Yes | The processing claim currently relies on a row lock until commit; a query needs a durable lease (`correlia_server/lib/src/pipeline/pipeline.dart:650-668`). |
| T3 Concurrency | Yes | The live claim uses `SKIP LOCKED`; retries and operator replay already use processing versions (`correlia_server/lib/src/pipeline/pipeline.dart:662-665,1329-1335`; `correlia_server/lib/src/pipeline/queue_operations.dart:585-589`). |
| T4 Boundaries | Yes | This extends matcher version 1, which rejects unknown root keys today, and calls an external HTTP API (`correlia_server/lib/src/matcher/matcher_document.dart:64-68`; [Prometheus HTTP API](https://prometheus.io/docs/prometheus/latest/querying/api/#instant-queries)). |
| T5 Volume | Yes | Matchers process raw batches of up to 1,000 Alertmanager items, and multiple simulations can run independently (`correlia_server/lib/src/ingest/alertmanager_decoder.dart:121-130`; `correlia_server/lib/src/endpoints/rule_simulator_endpoint.dart:23-43`). |
| T6 Risk | Yes | A new keyed credential must join the two-way bare-commitment check; the previous publisher declares version 2 (`correlia_server/lib/src/ingest/secret_reuse.dart:65-85`; `correlia_server/lib/src/ingest/config_repository.dart:155-159`). |

TIER: FULL

## Context

- The roadmap and the owner-approved handoff set the scope and carry over the earlier review findings about reuse, credential echoes, retained fanout, claim selection, shared DNS limits, cutoff and offline rollout (`openspec/roadmap.md:75-80`; `openspec/changes/archive/2026-11-27-rule-simulator-and-classification/design.md:501-537`). See `proposal.md` for what ships.
- The current claim reads the body and allocates an attempt revision under a row lock. It loads the pinned snapshot and parses the matcher afterwards (`correlia_server/lib/src/pipeline/pipeline.dart:650-722`). `readDecodeInputs` reads the snapshot as text and obtains stream admission metadata separately (`correlia_server/lib/src/pipeline/row_decode.dart:243-250,309-324`). Casting snapshot JSON to `jsonb` would reject permitted U+0000 escapes; the stream reader already avoids that cast (`correlia_server/lib/src/pipeline/row_decode.dart:309-313`).
- Today observation-key reservation, state and reconciliation decisions, and successful quarantine insertion determine which items enter `retained`. Only then does the repository charge baselines and call the matcher. Rejected patches do not reduce the remaining fanout allowance (`correlia_server/lib/src/pipeline/pipeline.dart:870-923,1003-1063`; `correlia_server/lib/src/matcher/matcher_evaluation.dart:475-491`).
- Optional matcher work currently shares a ten-second processing deadline and stops before the final two seconds. The cutoff drops a partial rule, counts it and stops later optional work (`correlia_server/lib/src/pipeline/pipeline.dart:285-306`; `correlia_server/lib/src/matcher/matcher_evaluation.dart:452-456,481-505`). The new lease path gives evaluation and commit separate budgets. The no-query path keeps this cutoff.
- Publication already guards the public matcher section, records matcher digests and inserts immutable snapshots under one lock. It checks reuse before importing secrets (`correlia_server/lib/src/ingest/config_repository.dart:142-145,167-200,221-230,250-265`). The current fence replaces an existing trigger function while holding that lock (`correlia_server/schema/0010_publisher_version_2.sql:1-10`).
- The simulator loads its inputs in a read-only transaction and runs the evaluator after that transaction. Its endpoint applies the development/test local console policy and opts out of session logging (`correlia_server/lib/src/simulator/rule_simulator.dart:94-110,114-124`; `correlia_server/lib/src/endpoints/rule_simulator_endpoint.dart:9-12,31-43`; `correlia_server/lib/src/console/console_access_policy.dart:9-17`). It already treats drafts as new content, using active outputs (`correlia_server/lib/src/simulator/rule_simulator.dart:150-178`).

## Decisions

### D1: Single numeric context values from configured targets

- **Choice:** Item 146 choice 1A. Keep `language: matcher`, `version: 1`. Use the target registry, four action fields and closed result/tenant contract in the matcher delta. Preserve the original spelling of the returned number. There is no selection by series or response field. Target names, URLs, static tenant headers and bearer references/commitments are immutable matcher content. A target-only registry is valid so an operator can publish a destination before drafting a rule.
- **Rejected:** Extract arbitrary response fields or pick one of many samples, and allow arbitrary headers. Both would need policies for which upstream data can be copied and which request behavior an operator can override. A separate enricher stage was rejected in change 6 because a query should contribute to the matching rule's atomic patch.
- **Reversal cost:** medium
- **Important:** yes (public format, output values and egress boundary)
- **Chosen by:** user

### D2: Interpolate only exact label operands

- **Choice:** Item 146 choice 2A. Build a template once during document validation. Recognize PromQL comments, string delimiters and escapes while finding a quoted right operand of an exact selector label comparison. Resolve placeholders through `MatcherTextField`; substitute the original event's values and re-encode the entire literal. Missing field text is a fixed failure before I/O. Leave static expressions and non-template strings unchanged; do not parse or validate unrelated PromQL syntax locally.
- **Rejected:** Permit placeholders in every double-quoted string. String escaping alone would still let event text act as a regex in a regular-expression operand. A full PromQL parser is not needed to recognize the permitted positions.
- **Reversal cost:** medium
- **Important:** yes (template language and event data sent to an external service)
- **Chosen by:** user

### D3: The simulator uses the active target registry

- **Choice:** Item 146 choice 3A. A draft supplies rules only; it cannot declare or override `query_targets`. The existing read transaction captures the active public registry and its commitments and closes before execution. Apply the real query and patch code. The simulator keeps its eight-second matcher cutoff (`correlia_server/lib/src/simulator/rule_simulation.dart:36-38`), with a fresh four-second query phase inside it. A query that reaches the phase limit fails its rule without stopping later local rules that still have evaluation time. Use the existing typed trace for the label, no-data outcome or fixed failure code. The API, client arguments and console policy stay the same.
- **Rejected:** Simulate the condition and replace every draft query action with a pretend result. This would not let an operator check the result or error behavior before publication.
- **Reversal cost:** medium
- **Important:** yes (simulator behavior and who can choose a credential destination)
- **Chosen by:** user

### D4: Lease only rows that pin query-bearing rules

- **Choice:** Item 146 choice 4A. Publication writes a primary-key marker alongside a query-bearing immutable snapshot. Select the row and its marker, then commit a lease before any body, decode-input or matcher read for that branch. Retain the current locked path for everything else. The leased path stages rule outcomes for deterministic potential candidates, then applies those outcomes only to retained candidates; authoritative retention and the fanout bound stay in the write transaction. A candidate may have sent a query before losing a concurrent database race. This does not count as a retained matcher failure or an output effect.
- **Rejected:** Lease every row, which changes the claim and recovery behavior for local-only matchers; select a path by parsing public JSON in the claim, which puts fallible reads ahead of the lease; or execute network I/O under processing locks.
- **Reversal cost:** high (a durable claim protocol, grounded in the existing lock and retry code above)
- **Important:** yes (persistent state, crash behavior and egress before authoritative retention)
- **Chosen by:** user

### D5: Deadline, historical reuse and cutover constraints

- **Choice:** Carry forward the limits and timestamp choice from change 6. Allow query bearers only over HTTPS under the webhook URL policy. Use a keyed commitment and the historical two-way reuse check. Fence publisher version 2 during the offline cutover. Check echoes on decoded consumed values. Follow ADR 0033's drain and stop procedure for this release.
- **Rejected:** Keep the old version-2 publisher, which can later create a bare commitment for a retired query bearer; screen raw JSON for echoes, which misses escaped values; merge identical requests or add tuning settings, which would change evaluation and bounds.
- **Reversal cost:** high (creation of a bare digest cannot be undone once it appears in a backup)
- **Important:** yes (credential confidentiality and durable compatibility)
- **Chosen by:** user (change 6 handoff, not a new choice)

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M2 scope | Query enrichment in change 7; demo stays in change 9 | Recombine changes | medium | yes | user |
| D1 | Query contract | Named targets and one numeric sample | Arbitrary result extraction and headers | medium | yes | user |
| D2 | Template boundary | Exact quoted label comparisons only | Every quoted string | medium | yes | user |
| D3 | Simulator trust | Real queries to active targets only | Pretend draft queries | medium | yes | user |
| D4 | Processing boundary | Lease only query-bearing pins | Lease all rows or parse JSON at claim | high | yes | user |
| D5 | Limits, reuse and cutover | Carry over change 6 decisions | Old publisher, raw echo scan, coalescing | high | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** Query actions take original-event text and contribute at most one atomic matcher label. Kind, identity, state and delivery eligibility stay outside the patch. Kind: invariant. Destination: ADR 0036.
- **C2:** A simulator draft never supplies a destination, tenant header or bearer. Kind: invariant. Destination: spec: specs/rule-simulator/spec.md → Requirement: Simulated queries use only published targets.
- **C3:** The bearer reuse check covers both directions and retired values; publisher version 2 cannot bypass it after the cutover. Kind: invariant. Destination: ADR 0036.
- **C4:** The commit deadline is separate from the evaluation and lease deadlines. Staged patches still leave a write reserve, and a stale owner cannot write any outcome. Kind: invariant. Destination: ADR 0036.
- **C5:** The offline drain and all-process stop in ADR 0033 remain required. Kind: invariant. Destination: ADR 0036.
- **C6:** Losers of a retention race and rejected patches never spend the retained fanout allowance. Kind: invariant. Destination: spec: specs/durable-pipeline/spec.md → Requirement: Only retained staged patches use fanout capacity.
- **C7:** No request coalescing, range query or arbitrary response extraction. Kind: deliberate gap. Destination: ADR 0036.
- **C8:** Credential-echo checks inspect the decoded sample value used by the action; unused response fields never reach an event or trace. Kind: invariant. Destination: spec: specs/secret-store/spec.md → Requirement: Query bearer material stays keyed and private.

## Diagrams

### T1. Components

```mermaid
flowchart LR
  P[Pipeline worker] --> M[Matcher]
  S[Local simulator] --> M
  M --> Q[Process query client]
  Q --> V[Secret resolver]
  Q --> U[Prometheus or Thanos]
```

### T2. Inbox lease state

```mermaid
stateDiagram-v2
  [*] --> PinnedPending
  PinnedPending --> Leased: claim and commit token
  Leased --> Leased: expired lease replaced
  Leased --> PinnedPending: fenced retry or output deferral
  Leased --> Terminal: fenced commit or terminal failure
  PinnedPending --> Terminal: existing local-only transaction
```

### T3. Query-bearing attempt

```mermaid
sequenceDiagram
  participant W as Worker
  participant D as PostgreSQL
  participant Q as Query target
  W->>D: Claim key and marker; commit token and now+30s
  W->>D: Read body and inputs; close short read transaction
  W->>Q: Evaluate bounded instant queries without a transaction
  Q-->>W: Staged outcomes; no durable writes
  W->>D: Lock row and verify current lease; new 10s commit budget
  W->>D: Apply retained patches and commit atomic outcome
```

### T4. Request and response boundary

```mermaid
flowchart LR
  E[Original normalized event] --> T[Typed template]
  C[Pinned target and commitment] --> R[Bounded HTTPS POST]
  T --> R
  R --> N[Decode one sample and screen for echo]
  N --> A[Staged matcher label or fixed result]
```

## State & ownership

| State | Sole writer | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Matcher targets, bearer commitments, query marker | Existing guarded publisher | Snapshot lifetime | New publication, never change an old marker. Existing snapshots predate `query` and have no marker. | PostgreSQL snapshot and `ingest_query_matcher_snapshot` |
| Encrypted bearer and historical reuse digest | Existing guarded publisher | Secret-store lifetime | Import new references; removal does not delete history. | `secret_record` and reuse inventory |
| Raw evaluation lease | Raw claim and outcome code under the same key lock | One evaluation attempt | Clear with a committed retry, deferral or terminal outcome. Replace expired ownership without changing the pin or spending an attempt. | `raw_inbox.lease_token` and `lease_until` |
| Evaluated rule outcomes | Owning attempt | Until commit, expiry, cancellation or error | Drop on rollback or stale lease. Re-evaluate only on a new attempt. | In-memory effects keyed by input position |
| DNS and operation permits | Process query client | Until the underlying work ends or transfers to its own gate | A timed-out DNS lookup keeps its DNS permit, not the query permit. Never queue waiters at capacity. | Process memory |
| Failure counts, quarantine, alert state, outbox and raw outcome | Existing atomic commit | Existing retention policy | No publication from the query phase. | Existing PostgreSQL tables |

## Failure & visibility

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Target/parser | Unsupported shape, missing field or bearer policy violation | Reject publication or draft before use. Missing event text at evaluation fails the rule before sending. | No network or durable effect. | Operator gets a field error; committed rule failures and traces use fixed codes. |
| Query client | DNS, connect, TLS, timeout, status, overflow, shape, echo or overload | Abort the operation, discard its patch and continue within the remaining budget. Ignore late completions. | A retry may read the target again; no promised target-side exactly-once behavior. | Retained events get normal matcher evidence when it fits. Simulator trace reports a fixed outcome only. |
| Lease acquisition/load | Process dies after acquiring; load or decoding fails | Expiry lets another worker use the same pin. A current owner records validation or infrastructure failure with existing classification and retry policy. | Lease/token checks precede any effect. | Existing queue retry, dead-letter and status surfaces. |
| Processing commit | Owner is stale, an output blocks, or the transaction rolls back | A stale owner writes nothing. A current owner reuses the existing fenced deferral or error path and clears its lease with that outcome. | State, fanout and matcher counts commit together or roll back. | Existing pressure signals and durable outcomes. |
| Publisher fence | Version 2 tries to publish after cutover | PostgreSQL rejects it before any new revision commits. | The old runtime cannot continue publishing. Upgrade all processes offline. | Publication refusal, no credential details. |

## Resource bounds

| Queue, buffer or operation | Bound and treatment | At 10x / 100x |
|---|---|---|
| Config, rule list and decoded raw members | Existing 64 KiB bootstrap/draft input, 1,024 matcher nodes, 1,000 Alertmanager items and 100 stream items (`correlia_server/lib/src/ingest/bootstrap.dart:699-706`; `correlia_server/lib/src/simulator/rule_simulator.dart:14-16`; `correlia_server/lib/src/matcher/matcher_document.dart:70-85`; `correlia_server/lib/src/ingest/alertmanager_decoder.dart:121-130`; `correlia_server/lib/src/ingest/icinga2/stream/decoder.dart:468-470`). Targets count against the same matcher shape bound. | Rejected inputs never extend the per-row work. No additional durable queue. |
| Query phase and transport | Use the matcher delta's count, concurrency, time and byte bounds. Start the phase once immediately before candidate evaluation and share its clock across requests. Each action includes render, resolution, DNS, socket/TLS, headers, streamed body and result parsing in its deadline. The first applicable deadline wins. | One process has a shared, non-queuing admission cap for query operations and a separate cap for outstanding platform DNS calls. Short-lived clients do not pool idle sockets. Saturation fails optional rules, not ingest. |
| Matcher evaluation and commit | Use the durable pipeline delta's separate budgets. The bounded load transaction and candidate preparation use the evaluation budget. Start the fresh commit clock when opening the processing transaction. Keep the existing two-second write reserve for optional patch application, even though its inputs are staged. | More backlog adds no in-process raw queue. A worker still handles one raw row at a time (`correlia_server/lib/src/pipeline/pipeline.dart:1561-1584`). |
| Speculative outcomes | Keep bounded typed effect records, not serialized interim event payloads. Each candidate needs at most two 32-bit slots per validated matcher node: fixed rule codes, indices for static effects and offsets into original text for regex captures. That is at most 8,192,000 bytes for 1,000 candidates, plus bounded indexing and at most 32 validated sample strings. Allocate per candidate as it starts evaluation, not for rows without queries. | Losing candidates can spend evaluation time but cannot spend the retained fanout cap. No scratch files or cross-row result cache. |
| Retained fanout | Existing 16 MiB cap on baselines plus accepted patches, including each routed copy. Charge only after authoritative retention. Skip and count an individual oversize patch; a later fitting patch can still succeed. | Same bound and pressure accounting regardless of load, query success or number of losing candidates. |

## Flow & state gaps

### Publication and loading

- Use one target parser for provisioned, stored and simulator inputs. Only publication can bind new target definitions. Validate an exact `/api/v1/query` suffix on the decoded path without accepting user info, query strings, fragments, or traversal segments. Apply the existing webhook scheme restriction (`correlia_server/lib/src/ingest/bootstrap.dart:630-656`). No bearer on the HTTP exception. Allow only one of the two defined token-named headers, matched case-insensitively, with a static bounded value containing no controls. Match the existing reference grammar and reject bearer bytes outside the HTTP bearer token alphabet.
- Persist the registry canonically, including when it has no rules. A registry change participates in the existing digest/expected-active guard, and an exact no-query snapshot retains its current bytes. Store only reference and keyed commitment. Include bearer refs in reference discovery, import validation and startup prefill. Use the existing keyed commitment scheme and password reuse digest domain so both directions hit the same indexed inventory. A bare legacy record cannot satisfy a keyed query import. Check candidates and history atomically even when the current configuration has no bearer. The existing resolver verifies the pinned commitment on every cache hit or miss (`correlia_server/lib/src/secrets/secret_store.dart:252-275`).
- Add the query marker and lease fields as a forward Correlia-owned schema step and replace the publisher guard under the publication advisory lock. No historical snapshot parse or payload rewrite is needed. The marker's foreign key references its snapshot. Set version 3 before any guarded writes. The existing reuse backfill boundaries remain authoritative. Do not start any old process after the cutover, including one that would only read a query-bearing snapshot.

### Claim, evaluation and commit

1. Keep `pinOne` as the durable active-config pin (`correlia_server/lib/src/pipeline/pipeline.dart:603-636`). To choose a path, claim the next pending eligible key, pin, epoch and query marker under the raw lock. For ordinary rows, read the body and continue in that transaction. For a query-bearing row, allocate its revision under the raw lock and commit it as the lease token, with expiry alongside it. The existing sequence survives rollback (`correlia_server/schema/0018_pipeline_partitions.sql:29-36`). Lease eligibility excludes tokens still live without changing retry ordering. Use the database clock for production lease comparisons, with a controlled clock for takeover tests.
2. Load the body, the pinned decode inputs and the immutable replay floor in one short read transaction with budget checks; no observation keys, sync rows or output capacity locks are acquired. Capture expected failures as data to commit later. Normalize once, preserve input order for equal event IDs, and omit any candidates that already cannot be retained by the deterministic within-row rules. Do not try to predict authoritative cross-row retention with a long read transaction. A failure to load or prepare mandatory baseline data still follows existing processing failure handling; an optional cutoff after baseline prep is not a retry.
3. Split rule evaluation into an effect producer and a synchronous patch assembler used by both paths and the simulator. Conditions, location picks, regex captures and query calls run once. Stage the picked effects in rule/action order; defer applying and validating against the prior accepted patch until the write path knows which earlier patches fit. The original event supplies every operand. Stage only references or bounded dynamic data; a regex capture is an offset/length into the already-owned original field, not a copied field retained per rule. The simulator uses the same assembler and keeps its richer trace locally.
4. Run at most four in-flight candidate evaluations. A candidate keeps rule/action order and never starts a later action after its rule fails. Serialize regex calls for this row: the current worker accepts one at a time and charges one shared allowance (`correlia_server/lib/src/matcher/matcher_regex_worker.dart:128-148,172-197`). A queued regex call checks the cutoff when it reaches the worker. Record query attempt admissions under one shared counter without waiting when a process limit is full. Do not commit in completion order. At the evaluation cutoff, discard incomplete active patches and mark their rules as failed on retained events; count rules never started separately. Work completed before the cutoff remains eligible for commit. Recheck monotonic deadlines on completion even if a timer fired late.
5. Lock the raw key by identity in the fresh write transaction. After acquiring the lock, sample `clock_timestamp()` in a separate statement (or the injected lease clock in tests). Then verify pending status, pin, processing epoch, attempt revision and live token. A timestamp captured when opening the transaction or starting to wait for the lock cannot authorize the write. Fence the independent error and deferral transactions the same way before touching retry counts, sync progress or demand. Once authorized, keep the row lock until commit so takeover cannot interleave. Preserve revision guards for non-leased rows and prevent them from crossing a live lease. Terminal rows clear both lease fields or disappear through the existing reconcile deletion. On rollback record the failure only if the owner can still fence its outcome; otherwise allow takeover.
6. Keep retention, ordering and storage eligibility in the existing transaction. Sum retained baselines before patch admission. A quarantine insert that loses its unique key spends nothing. Other retention depends on observation-key success and the state service. Apply and validate staged patches only for retained events. Check the write reserve before starting any optional patch or diagnostic and again after validation and serialization, before charging bytes or accepting the result. A rule crossing the reserve loses its in-progress patch and counts once as `matcher_cutoff`; already accepted patches remain, and later optional work, even if evaluated, is left unapplied and reported separately from failures. Carry forward baseline writes, state and outputs; the optional cutoff alone does not cause a retry. Record counts and write event/delivery bytes only for kept candidates. An oversized patch uses no capacity. Shutdown stops acquisition and waits for the bounded current attempt before closing its sessions.

### Query transport and result

- Use one process client for worker and simulator traffic. Own cancellable socket/HTTP handles per operation. Set no proxy and no redirect following. Resolve once and connect to the selected address; keep the configured hostname for TLS verification and the Host header. The development/test HTTP exception only connects to a loopback address. With an approved HTTPS destination, private service addresses are allowed under the same operator-controlled policy as webhook destinations. Certificate validation remains on.
- A shared admission cap holds at most 16 query operations, independent of host or caller. A separate 16-slot DNS gate holds a slot until lookup completion even if the caller times out; a saturated gate starts no platform call. After cancellation, a query waiting on DNS releases its query permit because the DNS gate still owns the lookup. It cannot start a socket when the lookup returns. An unfinished secret lookup instead keeps its query permit so canceled callers cannot accumulate resolver waiters. Cancel known connect/request/stream handles on deadline and release their permit when they no longer own work. Re-check cancellation after each asynchronous stage. Neither gate queues work.
- Send only `query`, `time` and a remaining `timeout` in the form body. For `time`, send `min(event.observedAt, capturedQueryPhaseStart)`; use monotonic elapsed time for deadlines. Request identity encoding, reject compressed replies and count bytes as they arrive without trusting Content-Length. Accept only the approved scalar or single float shape. Before staging, check the decoded sample value for the bearer and its import representation, and fail with a fixed code if the value exceeds the canonical label length or is not a finite numeric string. Keep the exact spelling on success. Ignore metric fields, warnings and metadata; never copy them to results or logs. Do not retry or follow a redirect within an action.

## Mechanism ledger

| Mechanism | Build? | Reason | Evidence that would change the call |
|---|---|---|---|
| Durable lease plus immutable query marker | Yes | Worker death or a corrupt load must not leave an unowned attempt able to commit, and no-query rows must keep their path without a fallible parse at claim. | A future claim contract approved for all matcher types. |
| DB-independent matcher outcomes | Yes | It keeps the query out of write transactions without charging patches for events lost at commit or running a query twice. | None within the agreed transaction contract. |
| Independent process gates and transport cancellation | Yes | Name resolution may outlast caller timeouts, and an unbounded number of simulators can otherwise retain sockets, DNS calls or secret-lookup waiters. | A reliably cancellable, bounded transport primitive with the same rules. |
| Persisted response cache, request coalescing, adaptive retries | No | All require new consistency or retry semantics; the approved limits already contain an unavailable target. | A measured need and owner-approved query consistency contract. |
| New simulator RPC schema or separate demo | No | The typed trace can carry the action; the milestone demo belongs to change 9. | A later approved roadmap change. |

## Risks / trade-offs

- The query could succeed and the database commit fail. A subsequent attempt can query again and see different results. The pin, event ID, observation identity and atomic commit guarantees do not change.
- TLS authenticates the configured host, not the result's quality. Document that the operator must configure a trusted, read-only endpoint and use a PromQL expression that produces a single value. A response warning is not a supported data source.
- A stalled OS resolver may exhaust the DNS gate until its calls settle. Optional failures keep ingestion and existing non-query work available without adding an unbounded lookup backlog.
- A possible candidate that loses a database race may have sent its approved event fields upstream; its speculative result and counters never become durable. Document the distinction to operators configuring data egress.

## ADRs

- In force: 0016 (atomic durable processing), 0028 (encrypted secrets), 0032 (matcher ordering and publication), 0033 (offline upgrade), 0034 (simulator and classification), 0035 (replay and durable queue pressure).
- To record during apply: ADR 0036, query matcher and leased processing. Update the architecture index, database exceptions and raw processing description, and document the offline drain, trust boundary and setup in `docs/ingest-pipeline.md`.
