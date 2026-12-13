# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The retry runs in Alertmanager against the API while a separate worker drains PostgreSQL. `correlia_server/test/e2e/ingress_pressure_e2e_test.dart:234-264` already exercises separate API and worker roles. |
| T2 State | No | The change adds two process-local counter fields. No durable state or state transition changes. |
| T3 Concurrency | Yes | Retrying groups can overlap one another and the workers that free capacity. `correlia_server/lib/src/ingest/ingress.dart:178-196` governs request slots. |
| T4 Boundaries | Yes | `correlia_server/lib/src/ingest/ingress.dart:419-429` maps admission results to the HTTP contract. |
| T5 Volume | Yes | Sender retries can increase request and log volume without increasing the queue cap. |
| T6 Risk | Yes | The pinned Docker run lost the firing state when it resolved before the next flush. |

TIER: FULL

## Context

The HTTP boundary turns inbox pressure into `429` today. `503` already gets a default `Retry-After: 1`, including disk and output refusals. The authenticated bearer bucket runs before the body read. The HMAC bucket runs after signature verification. Both early returns currently send `429` (`correlia_server/lib/src/ingest/ingress.dart:141-152,354-358,382-401,419-429`).

Admission checks the live receipt before reserving shared capacity. A refused reservation rolls the candidate back and keeps any refreshed storage sample (`correlia_server/lib/src/ingest/admission.dart:149-159,212-241,265-270`). Protected queue status reports the current reason from storage and queue state. It is not a record of what rejected a particular request (`correlia_server/lib/src/pipeline/queue_operations.dart:799-817,836-844`). The route currently logs HTTP outcome and the counters combine all refusals (`correlia_server/lib/src/ingest/ingress.dart:48-62,155-161,225-228`).

## Decisions

### D1: Classify at the HTTP route

- **Choice:** Keep the queue admission outcomes and rate limiter unchanged. Group inbox, storage and output pressure under HTTP `503`. Use one mapping for bearer and HMAC rate refusals from the validated source kind. Preserve the existing rate-limit wait, checks and their order.
- **Rejected:** Move sender-specific logic into the database or add a retry queue to the API. Neither is needed to change what the sender receives, and both add ownership for work the API has not accepted.
- **Reversal cost:** Low. The private code can move without changing the contract.
- **Important:** no; this implements S1 and S2 without a new boundary or setting.
- **Chosen by:** agent

### D2: Separate HTTP status from refusal diagnostics

- **Choice:** Keep protected queue status unchanged. Append `reason=inbox`, `reason=storage`, `reason=output` or `reason=rate_limit` to the existing `outcome=<status>` log for those refusals. Other `503` responses keep their existing logging. For inbox and storage, include the updated count for that reason from the existing per-source, process-local counters; the aggregate rejection count still includes both. Use the actual refusal, not an inference from status or a second queue read.
- **Rejected:** Add a new metrics endpoint or infer pressure from `503`. The first widens operator access; the second cannot distinguish simultaneous or changing conditions.
- **Reversal cost:** Low. The counters are not durable and no RPC payload changes.
- **Important:** no; the owner requested distinct diagnostics and this reuses the existing facilities.
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Shared inbox pressure | `503` on every webhook route | Keep `429` | Low | yes | user |
| S2 | Per-source rate refusal | `503` for Alertmanager, `429` otherwise | Keep `429` for all or use `503` for all | Low | yes | user |
| D1 | HTTP classification | Map at the route | Move classification to the database or keep sender work in the API | Low | no | agent |
| D2 | Refusal diagnostics | Use the actual reason in logs and counters | Add an endpoint or infer from status | Low | no | agent |

## Assumptions

- **A1:** Alertmanager 0.35.1 abandoned all three Correlia `429` refusals after one attempt and did not store their firing state. Not checked in Correlia source because this is an external sender. See the run in [baseline evidence](evidence/baseline.md). Depends on it: S1, S2 and verification. This check pins 0.35.1; the older M2 lab pins 0.35.0 (`docs/verification/m2-real-feeds/compose.yaml:32`).
- **A2:** Alertmanager 0.35.1's webhook notifier retries `5xx` and treats `429` as final. It does not honor `Retry-After`. Not checked in Correlia source because this is behavior of the [external notifier](https://github.com/prometheus/alertmanager/blob/v0.35.1/notify/webhook/webhook.go#L139-L155). Depends on it: S1, S2 and verification.
- **A3:** Each Alertmanager notification starts immediately, then has jittered exponential backoff within its flush deadline. Not checked in Correlia source because it comes from the external [retry stage](https://github.com/prometheus/alertmanager/blob/v0.35.1/notify/retry_stage.go#L117-L169) and [dispatcher](https://github.com/prometheus/alertmanager/blob/v0.35.1/dispatch/dispatch.go#L849-L878). Depends on it: verification and the resource analysis.

## Carried constraints

- **C1:** `503` describes shared inbox, storage or blocking-output pressure. Neither a refusal nor the HTTP change may commit new raw work or a receipt. Kind: invariant. Destination: spec: specs/source-ingress/spec.md → Requirement: Shared inbox and storage pressure
- **C2:** Only Alertmanager sources receive `503` for a source budget refusal. Authentication order and quota scope stay the same. Kind: invariant. Destination: spec: specs/source-ingress/spec.md → Requirement: Per source request rate
- **C3:** Keep the first committed receipt authoritative even if the inbox is still full when an exact retry arrives. The main spec already states this invariant. Kind: invariant. Destination: spec: specs/source-ingress/spec.md → Requirement: Pressure preserves known transport outcomes
- **C4:** Do not return `429` for shared inbox pressure. The tested Alertmanager version ends its notification after a `429`. Kind: rejected alternative. Destination: ADR 0041
- **C5:** Raising `Retry-After` does not slow down the tested Alertmanager webhook notifier. Kind: invariant. Destination: ADR 0041
- **C6:** Correlia does not schedule retries of work it has refused and adds no sender fairness policy here. Kind: deliberate gap. Destination: ADR 0041

## Diagrams (FULL)

Components (T1):

```mermaid
flowchart LR
  AM[Alertmanager] -->|POST or retry| API[Webhook API]
  API -->|Admission transaction| DB[(PostgreSQL)]
  Worker -->|Drains committed rows| DB
  Operator -->|Protected status| API
```

Concurrency (T3):

```mermaid
sequenceDiagram
  participant S as Sender group
  participant A as API process
  participant D as PostgreSQL
  participant W as Worker
  S->>A: New request
  A->>D: Try reserve and insert
  D-->>A: Inbox full, no commit
  A-->>S: 503, Retry-After
  W->>D: Complete earlier work
  S->>A: Retry from the same flush
  A->>D: Reserve and commit
  D-->>A: Committed
  A-->>S: 202
```

HTTP boundary (T4):

```mermaid
flowchart TD
  Reason{Refusal reason} -->|Shared queue pressure| Unavailable[503]
  Reason -->|Source rate limit| Kind{Alertmanager source?}
  Kind -->|Yes| Unavailable
  Kind -->|No| Limited[429]
  Reason -->|Permanent error| Existing[Existing status]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Pending slots, storage and transport receipts | Admission and completion transactions under the existing PostgreSQL lock protocol | Existing queue and receipt lifetimes | Existing recovery and retention | PostgreSQL |
| Source request credits | Ingress rate limiter in each API process | Configuration revision and process lifetime | Rekey on revision or restart | That process, for its own quota |
| Counts by refusal reason | Ingress route in each API process | Active source and process lifetime | Existing counter eviction and restart rules | Process-local, non-authoritative |
| Retry attempt and delay | Each Alertmanager notification pipeline | Current group flush | Context deadline or success | Alertmanager |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| API admission | Candidate rolls back, or a committed response can be lost | Webhook sender retries; live receipts recognize an exact repeat | Yes within the existing receipt window | Correlia logs classify completed refusals; Alertmanager logs failed notifications |
| Worker | Pending work can fill or age in the inbox | Workers recover through the existing pipeline | Yes; no refused candidate is stored | Operator reads protected queue status and the per-request reason and process-local count in ingress logs |
| Alertmanager | Until success, its group can fail, expire or be canceled | Within an active flush it can retry `503`; later flushes use then-current alert state | Same notification can retry | Alertmanager logs and correlated Correlia outcomes |
| Icinga 2 webhook sender | Treats either status as failure | Icinga reminders apply to open problems only. Event Streams is unchanged. | A separate notification may follow, but the command does not retry | The sender logs the numeric status and exits 1 (`correlia_icinga2_notify/lib/src/sender.dart:83-89`, `docs/ingest-pipeline.md:1430-1436`) |
| Generic sender | Behavior depends on its client | Document backoff for Correlia's retryable responses | Preserve body and idempotency key, refresh an expired HMAC timestamp | The client observes its response and the operator can check Correlia logs |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| API admission | 16 in flight; HMAC at most 8 total and 2 per source; source buckets unchanged (`correlia_server/lib/src/ingest/ingress.dart:178-196,354-358,398-401`) | Requests can get `503` before admission or rate refusal after authentication | Existing body and query deadlines | Additional group retries can contend for shared slots and credential lookups. The caps do not guarantee fairness or timely recovery. |
| Durable work | Existing age, count, disk and blocking-output policies | No new admitted row or receipt while the relevant limit holds | No server-side retry timer is added | Retried requests cannot bypass the quotas. Newly accepted retries can keep the inbox near capacity if arrivals outrun drain. |
| Diagnostics | Existing fixed source registry and one line per outcome (`correlia_server/lib/src/ingest/ingress.dart:36-62,155-161,225-228`) | Two counts per bucket, no per-group state | No new timers | Log volume follows attempts. No new retained collection grows with attempts. |
| Sender retry | Per group, inside the flush context | Alertmanager can abandon a failed flush | Group pipeline deadline | Many groups retry independently, with jitter rather than global coordination. |

In the Docker baseline, Alertmanager 0.35.1 logged `notify retry canceled due to unrecoverable error after 1 attempts: unexpected status code 429` in all three cases. Its [webhook notifier](https://github.com/prometheus/alertmanager/blob/v0.35.1/notify/webhook/webhook.go#L139-L155) attaches no server-provided delay to a retry. The [retry stage](https://github.com/prometheus/alertmanager/blob/v0.35.1/notify/retry_stage.go#L117-L169) starts immediately, then uses jittered exponential backoff inside the flush context. The first interval is 500 ms with 50% jitter. Its [dispatcher](https://github.com/prometheus/alertmanager/blob/v0.35.1/dispatch/dispatch.go#L849-L878) supplies the timeout based on the group interval. `Retry-After` is still useful to senders that honor it. It does not spread these retries.

## Flow & State Gaps (FULL)

An accepted retry can race a new request. Both use the same transaction and capacity checks. A retry can meet a different bottleneck, especially if several groups are draining a backlog at once. A source-rate failure can clear as tokens refill; the retry still spends a token before it can reserve capacity. Restart discards local credits and counts, while the database and protected status retain their existing semantics. Only a group whose retry fits the active notification deadline can recover within that flush.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Retryable HTTP classification | Yes | `429` silently loses a short-lived firing alert in the measured runs. | A different approved sender contract. |
| Per-reason counters and log tags | Yes | An aggregate `503` hides the refusal reason. Inbox and storage log lines expose their per-source counts since process start or source registration, so operators can measure refusal growth without inferring it from HTTP status. No metrics API reads the counter snapshot. | A later metrics project can replace log-based counts with equivalent diagnostics. |
| New retry scheduler, fairness policy or queue limits | No | Correlia does not own refused work. Existing caps still apply; dispatch scheduling and tuning are outside this change. | Evidence that independent retries block recovery at the expected workload. |

## Risks / Trade-offs

- Concurrent retries may prolong time near the queue limit or repeatedly reach the request slot limit. Keep the existing bounds and document grouping and source-rate tuning. Do not promise delivery while pressure persists.
- Icinga 2 webhook notifications remain lossy under refusal. The sender already treats any non-202 as failure, and the shipped notification setup does not retry failed delivery.
- Generic clients that retry only `429` must also handle `503` for shared pressure. The generic setup and response table will state both cases. Generic rate limiting remains `429`.

## Verification

Run `prom/alertmanager:v0.35.1`, pinned to digest `sha256:4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36`. Use a private test database, an API and a separate worker on free loopback ports, and a uniquely named host-network container with clustering disabled and temporary storage. Pass the original Alertmanager body and the Correlia response unchanged through a loopback recorder. Stop the children, drop the private database and remove the container and its temporary files after the run. Do not write to the queue to cause or clear pressure.

For count pressure, admit a seed alert with a one-row limit. For age pressure, keep the count limit well above one and wait for the seed to cross a short age limit. Use a row lock to let the worker start without processing the seed, then release the lock after observing the refusal. For rate pressure, use a one-request burst and one request per second with spare inbox capacity. Spend the token immediately before forwarding the real notification and let the bucket refill while the same API runs.

Use a 1-minute group interval in the success runs. Record the Alertmanager `flushing`, retry and success lines for each group, and require exactly one flush before its `202`. Run several distinct groups together against the one-row inbox: wait for all initial refusals before allowing the worker to drain. Count each stored firing payload and each distinct incident using a one-alert opening rule keyed by alertname. For the failure case hold the seed through the 10-second notification context of a short group interval, and use Alertmanager's retry-canceled log as the barrier. Inspect the database for absence of work and receipts for that group. Use real time only to observe Alertmanager's own schedule and guard against hangs. Record configuration, logs and results in `evidence/alertmanager-retry.md`.

Update the architecture, acceptance and milestone plan, `docs/ingest-pipeline.md`, the generic, Alertmanager and demo runbooks, and the outdated assumption in `docs/research/plugin-architecture.md`. The Icinga 2 delivery limits must say that shared pressure can lose notifications in both credential modes. Keep the dated M2 real-feeds report and accepted ADRs as historical records. Update the affected status checks in `ingress_pressure_e2e_test.dart`, `dead_letter_recovery_e2e_test.dart` and `ingress_credentials_test.dart`. Add an HMAC rate case for Alertmanager, keep generic and Icinga rate refusals on `429`, and narrow the Alertmanager-only `incident_hot_group_test.dart:171` expectation to `503`.

## ADRs

- **In force, constraining this change:** 0016 and 0035 for shared queue admission and protected status, 0029 for per-source quotas, 0038 for the shared retained-storage budget, and 0040 for atomic incident writes.
- **To record during apply:** ADR 0041 supersedes only the inbox HTTP status clauses of 0016 and 0035 and the Alertmanager rate-refusal status clause of 0029. Other decisions remain in force.
