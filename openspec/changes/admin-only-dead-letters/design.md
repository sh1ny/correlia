# Design

## Triage

Paths use S = `correlia_server/lib/src`, T = `correlia_server/test`, D = `correlia_server/tool/demo`, B = `tool/evaluation/bundle`. Line numbers refer to `2bfc26de`.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The recipe and demo call the endpoint, which delegates to queue operations (`B/dead-letters:57-66`, `D/enrichment_demo.dart:203`, `S/endpoints/dead_letter_endpoint.dart:52-64`). |
| T2 State | No | The role exists already. Change admission only, not the replay transaction (`S/people/people.dart:12-24`, `S/pipeline/queue_operations.dart:478-493`). |
| T3 Concurrency | Yes | A role can change between pages on one session (`T/e2e/dead_letter_operations_e2e_test.dart:398-432`). |
| T4 Boundaries | Yes | Four public methods share one guard (`S/endpoints/dead_letter_endpoint.dart:15-59`). |
| T5 Volume | Yes | A listing or replay can span pages (`S/pipeline/queue_operations.dart:321-339`). |
| T6 Risk | Yes | An operator can inspect status and requeue real deliveries (`T/e2e/dead_letter_operations_e2e_test.dart:39-41,80-90,108-122`). |

TIER: FULL

## Context

S1 in the proposal covers a signed-in non-admin, including one holding a former admin's selection. Server operators with database, configuration or secret access and correctly admitted admins are trusted. A source, output or machine token is not a person. There is no team filter for failures, including raw work that never decoded.

`requireLogin` and `logSessions = false` are already set (`S/endpoints/dead_letter_endpoint.dart:8-13`). `People.admit` checks the process and looks up the active person. `admitOperator` then accepts operator and admin (`S/people/people.dart:12-55`, `S/people/sign_in_runtime.dart:21-30`). `OperatorRuntime.admit` uses that result for both APIs and returns `person:<id>` (`S/pipeline/operator_runtime.dart:53-62`, `S/endpoints/incident_operator_endpoint.dart:147-151`). Tightening that shared minimum unconditionally would break incident work. The method registry lists names, not permissions (`S/people/sign_in_module.dart:77-98`). Serverpod session scopes cannot reflect a change to the person on the next call (ADR 0046:12-20).

## Decisions

### D1: Check the current person once

- **Choice:** Give `OperatorRuntime.admit` a required, server-selected operation area, queue or incident. Keep `People.admitOperator` and reject its non-admin result for queue work before returning the runtime or accessing secrets. Pass the area at the two shared entry points. Keep `QueueOperatorException(code: 'operator_access_denied')` for both lower roles. Do not compare enum ordinals. Keep `QueueOperations` independent of HTTP and sessions.
- **Rejected:** A second lookup per method would repeat the read and could disagree about the caller. A script check would leave direct RPCs open. No new auth dependency, database policy or permission registry is needed.
- **Reversal cost:** low. Two internal callers.
- **Important:** no. Implements S1 with the same person lookup and refusal contract.
- **Chosen by:** agent

### D2: Use the existing private runner account

- **Choice:** Invite the demo runner as admin instead of operator. Keep its distinct mailbox address, ordinary code exchange and in-memory session. Keep the optional visitor a viewer. The current setup signs out the installer first, and the mailbox keeps only the first code per non-viewer address (`D/operator.dart:48-72,153-165`). Use accurate role names in demo output and instructions. The shipped recipe still signs in and requests sign-out on every run, even after refusal (`B/dead-letters:47-54,85-103`).
- **Rejected:** Reusing the installer token skips ordinary sign-in and the wrong-code check. Sharing admin access with the visitor would expose failed work. Two simultaneous runner sessions add no protection in this private demo.
- **Reversal cost:** low. The invitation lasts one run.
- **Important:** no. Internal test and demo setup follows S1. It grants no real installation access.
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | All queue calls | Installation admin | Operator reads | medium | yes | user |
| D1 | Admission | One person read and explicit area | Per-method reads or client gate | low | no | agent |
| D2 | Private runner | Ordinary admin sign-in | Reuse setup proof or share with visitor | low | no | agent |

## Assumptions

- A1: The merged HTTPS change will retain the same role check and code exchange. It is not in this baseline. Before task 1.2 compare the merged method list, production boundary, demo mail waits and bundle against these deltas. D1 and D2 depend on this. Preserve HTTPS changes and stop on conflicting behavior.

## Carried constraints

- C1: Inspection and retry are installation-wide admin operations, even without teams. Kind: invariant. Destination: ADR 0053.
- C2: Every page and retry requires current admin access before selection or operational diagnostics. Kind: invariant. Destination: spec: specs/dead-letter-operations/spec.md → Requirement: Authorize queue calls by current person
- C3: Neither a role denial nor a completed replay excuses the recipe from requesting sign-out. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Maintain production queues as a signed-in person

## Diagrams (FULL)

T1. The server alone decides.

```mermaid
flowchart LR
  Recipe --> DeadLetterEndpoint
  Demo --> DeadLetterEndpoint
  DeadLetterEndpoint --> OperatorRuntime
  IncidentOperatorEndpoint --> OperatorRuntime
  OperatorRuntime --> People --> PostgreSQL
  DeadLetterEndpoint -->|admitted| QueueOperations --> PostgreSQL
```

T3. Authority lasts one call.

```mermaid
sequenceDiagram
  Client->>API: list as admin
  API->>DB: read active person, then list
  API-->>Client: page and continuation
  Admin->>DB: commit role change through people API
  Client->>API: continue with same session
  API->>DB: read active person
  API-->>Client: operator_access_denied, no queue query
```

T4. The client supplies a selection, never an actor.

```mermaid
flowchart LR
  Request[Session and arguments] --> Admission{Current admin?}
  Admission -->|no| Refusal
  Admission -->|yes| Work[Validate and read or replay]
  Work --> SanitizedReply
  Work -->|committed replay| Ledger[Person ID and queued count]
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Active role | People API after setup | Reread per call, no cache | PostgreSQL person (`S/people/people.dart:12-24,111-135`) |
| Session | Serverpod auth | Until expiry, revocation or sign-out. Clients discard local proof after use | Module, not the mailbox (ADR 0046) |
| Selection | Queue operations | Client returns a bounded continuation. Server rechecks eligibility. No permission stored in it | Failure directory, not the cursor (`S/pipeline/queue_operations.dart:188-210,260-268`) |
| Work and audit | Existing queue transaction for replay | Successful replay records actor and count. Keep prior machine entries | PostgreSQL (`S/pipeline/queue_operations.dart:478-493`, ADR 0047:26-40) |

## Failure & Visibility (FULL)

| Component | Failure and visibility | Recovery and retry |
|---|---|---|
| Admission | No valid session gives 401. Wrong role gives typed denial, HTTP 400. The caller gets no queue result (`T/e2e/call_access_e2e_test.dart:107-110,131-141,215-219`). | Sign in as a current admin. Fail closed if the lookup fails. Keep readiness and process errors. |
| Queue | The caller sees the existing typed refusal or sanitized `operations_unavailable` (`S/endpoints/dead_letter_endpoint.dart:65-70`). | Rollback before commit leaves no success. After a lost reply, list again before any replay. No automatic retry. |
| Recipe | The person gets an admin-specific refusal on stderr, no protected body. A failed sign-out warns of a live session. | Keep the outcome, exit codes and interruption behavior (`B/dead-letters:65-70,88-103`). |
| Demo | Failed sign-in stops the run, with no credential or false recovery message (`D/operator.dart:75-80`, `T/support/enrichment_demo_process.py:352-360`). | Fix setup and start a fresh run. No fallback. |

## Resource Bounds (FULL)

| Work | Bound and behavior at limit | Timeout | At 10x / 100x |
|---|---|---|---|
| Admission | Same one active person per call. No retained grants, buffer or parallel work. | Existing session and database limits, no new wait | One lookup per request, zero queue queries on denial |
| Queue and response | Pages of 1 to 100, reject invalid sizes and continuations over 256 characters. Status truncates to 64 lanes (`S/pipeline/queue_operations.dart:13-23,234-235,265,848-851`). | Existing five-second database budget (`S/pipeline/queue_operations.dart:30-57`) | More pages, never a scan per team or a larger response |
| Recipe and runner | One code and session at a time for the runner. Recipe requests one selection per run. | Existing runner deadline and HTTP timeout (`D/operator.dart:34-39,75-80`, `B/dead-letters:23-32,85-95`) | No new fan-out or service |

## Flow & State Gaps (FULL)

Use the admission read as the decision point, as in ADR 0047:18-24. An admitted call may finish after demotion. Later requests, even reordered retries from another process, read the current person again. A continuation survives a restart but never substitutes for admission. Do not change replay locks, deadlines, pins or activity kind `operator`. That value records a human action, not the minimum role.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason and reconsideration |
|---|---|---|
| D1 at the existing guard | Yes | Direct calls bypass all tools. Revisit only if the endpoint boundary changes. |
| Role cache, session grant, new queue lock or retry | No | Stale authority or changed replay behavior. Revisit only with evidence the current lookup cannot meet the load or a new in-flight revocation requirement. |
| Separate demo bypass or credential | No | It would not prove S1. No need beyond the public sign-in flow. |

## Risks / Trade-offs

- An unattended operator script stops working. Give the recovery procedure to an admin. Do not promote production automation or change installed roles automatically.
- `alertConsole.feed` still returns generic activity metadata (`S/feed/feed_reader.dart:78-85,125-143`), including replay activity. This PR restricts the endpoint, not all activity. Team enforcement must cover the feed before anyone can create a team.
- The coordinator runs the independent design review, at most two rounds. This is a draft for that review, not a pass. Build only after owner approval and merge of `https-access` into main.

## ADRs

- In force: 0035 for queue semantics, 0042 for incident actions, 0046 for current identity, 0047 for attribution and in-flight calls, 0048 for the allowlist, 0049 and 0051 for production. Preserve the merged HTTPS boundary.
- During apply, record 0053 `admin-only-dead-letters` (recheck the next free number). Supersede only the queue minimum in 0047 and 0048. Update the API and index in `openspec/architecture.md`. Do not edit accepted ADRs.

## Open Questions

None about the queue role. The owner has not approved the split or authorized implementation.
