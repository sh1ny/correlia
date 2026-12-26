# Design

## Triage

Paths at `a3e81e36`: S = `correlia_server/lib/src`, T = `correlia_server/test`, Q = `correlia_server/schema`, E = `S/endpoints/incident_operator_endpoint.dart`, R = `S/incident/incident_operator_repository.dart`, W = `S/incident/incident_operator_writer.dart`.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Endpoint, runtime, repository and writer share one actor and transaction (`E:147-178,279-297`, `R:151-171`). |
| T2 State | Yes | Removal keeps the person (`S/people/people.dart:128-147`). Splitting creates an incident (`W:401-416`). Both need new persistent data. |
| T3 Concurrency | Yes | An identical request can commit during the storage sample or the claim (`R:128-161`). |
| T4 Boundaries | Yes | New references cross the managed person and SQL-owned incidents boundary (`S/models/person.spy.yaml:1-13`, `Q/0023_incidents.sql:12-19`). |
| T5 Volume | Yes | Notes page by version and moves page by alert (`R:275-295`, `W:174-191,211-222`). Membership count varies independently. |
| T6 Risk | Yes | A saved reply can reveal two IDs and versions. A note page returns private text (`E:299-305`, `R:288-303`). |

TIER: FULL

## Context

S1 and S2 cover a signed-in outsider guessing IDs, a viewer trying to act and a former member retaining a session, cursor or request key. Trust installation admins and server, database, configuration and secret access. Incorrect source labels and recipients of NATS or webhooks are outside this boundary.

### What changed since the six-part estimate

| At main, compared with the plan based on `2bfc26de` | Consequence here |
|---|---|
| HTTPS and part 2a have merged. `call-access` includes LP5, H15 and H16. The incident spec and guide still say local only (`openspec/specs/incident-operator-api/spec.md:98-107`, `docs/ingest-pipeline.md:1608-1610`). | Follow the actual production, local, Host, Origin and readiness checks (`S/console/console_access_policy.dart:15-36`, `S/people/sign_in_runtime.dart:21-30`). Keep all 29 unary methods and one stream, including the restricted module call (`S/people/sign_in_module.dart:77-107`). No new registry entry. |
| ADR 0053 is taken. `OperatorRuntime.admit` now accepts an area and calls `People.admitOperator` for **both** areas (`S/pipeline/operator_runtime.dart:10-17,63-73`, `S/endpoints/dead_letter_endpoint.dart:52-63`). | Isolate incident admission. Do not relax the queue or change shared tool admission. Reserve 0055 because the source release uses 0054. |
| The stored installation role is `incidentOperator`, not `operator`. The person ID is UUID, distinct from `authUserId` (`S/models/person_role.spy.yaml:1-10`, `S/models/person.spy.yaml:5-13`). | Bind the correct installation role. Use `operator` only for team storage. Do not join on email or session ID. |
| A viewer currently gets the same role refusal for unknown and invalid input. A new missing-ID mutation at capacity gets `storage_capacity`, not an unconditional `not_found` (`T/support/denied_callers.dart:70-102`, `T/e2e/call_access_e2e_test.dart:41-69,207-232`, `T/e2e/incident_operator_delivery_e2e_test.dart:221-260`). | Preserve these no-team results, including the actor-key conflict that precedes storage (`R:128-141,206-220`). See D3. |
| The writer does not require threshold crossing for actions (`S/incident/incident_writer.dart:334-345,498-528`, `W:85-94,139-171`). The console does for member pages (`S/console/incident_member_reader.dart:198-199`). | Here “hidden” means no team read grant. Do not add a crossing, tenant or lifecycle restriction to the access predicate. Keep the existing business checks. |
| The 11,000-line estimate assumes a managed migration. The project already owns incident tables outside the ORM (`openspec/architecture.md:206-217,261-270`). | Use the same SQL path. `incidents.team_id` must exist here, before 2c reads it and before 2e assigns openings. It is not a new rule field. |
| Standalone database fixtures do not all run SQL steps before removal (`T/db/people_test.dart:33-47,155-175,359-360`, `T/db/sign_in_capacity_test.dart:323-352`). | Initialize the real schema before those tests remove anyone. Keep the HTTPS mail barrier. `T/db/feed_watermark_test.dart:109-123` already does this. |

The planned shared edits with `signed-source-releases` are `openspec/architecture.md` and `docs/sign-in.md` (its planning snapshot `4c3bac46ba`, tasks 1.1 and 2.2). Keep its distribution instructions and index entry. Its package must include the new SQL file. `tool/packaging/stage.sh:33-36` takes the schema directory. No change here to packaging, roadmap, manifests, locks, build filters, CI or release specs. On the merged baseline keep the new admin row, HTTPS cases, and mail completion in `T/support/incident_operator_pipeline.dart:66-78`. Reconcile the generated client comment with 2a, not an earlier copy.

## Decisions

### D1: Keys and ownership

- **Choice:** Use the approved immutable text key, display name, pair of person and team, and nullable incident reference. Removing a person clears their grants. Team roles survive an installation role change.
- **Rejected:** An additional numeric identity requires a second unique lookup. Keeping grants on inactive rows would restore them on reinvitation (`S/people/people.dart:89-102`).
- **Reversal cost:** high once rules and incidents refer to keys.
- **Important:** yes, stored contract for later changes.
- **Chosen by:** user, approved plan of 2026-12-25.

### D2: Declare the tables once

- **Choice:** Append `Q/0027_team_access.sql` and register step 27 after 26 in `S/schema/schema_steps.dart:127-138`. Use `applySchemaSteps` on install and upgrade. This follows the SQL exception for composite identities in ADR 0039 and `openspec/architecture.md:206-217`. Keep `person` managed.
- **Rejected:** [Serverpod 4.1.0 models](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/skills/serverpod-models/SKILL.md#custom-id-types) offer integer or UUID model IDs. `serverOnly: true` suppresses the client class, not the server ORM or schema snapshots. A unique pair plus a surrogate ID is not the approved primary key. Editing only [migration.sql](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/skills/serverpod-migrations/SKILL.md#editing-a-generated-migration) misses fresh installations. No second migration system.
- **Reversal cost:** low for the installer choice before activation. D1 owns the lasting data contract.
- **Important:** no, applies the existing ownership rule.
- **Chosen by:** agent

| Object in step 27 | Why it is needed |
|---|---|
| `team(key text PRIMARY KEY, name text NOT NULL)` | Distinguish identically named teams. Only the name can change in 2f. |
| `team_member(person_id uuid REFERENCES person(id), team_id text REFERENCES team(key), role text NOT NULL CHECK (role IN ('viewer','operator')), PRIMARY KEY(person_id,team_id))` | One grant per person and team. The primary key supports both point checks and clearing one person's grants. No team admin. |
| `incidents.team_id text NULL REFERENCES team(key)` | Check the stored assignment, never a rule, label, owner or linked peer. No default, inference or backfill. The foreign key also rules out assigned rows when the registry is empty. |

Use the primary keys alone for this change. A call names one or two `incidents.id` values. Build the planned `(team_id,id)` incident index with the scoped scans in 2c, not during this upgrade. Leave the reverse membership index `(team_id,person_id)` and `(lower(name),key)` for member pages and prefix search in 2f. Match [prefix collation](https://www.postgresql.org/docs/16/indexes-opclass.html) there. No alert, event, receipt, note or activity column, role version, extra sequence, job, flag or publisher change here.

Before removing a person, retain the ordered admin and target locks and last-admin test. Delete by the locked person's ID within `People.remove`'s existing transaction, alongside deactivation, code removal and token revocation (`S/people/people.dart:128-147,187-216`). A soft removal never fires a delete cascade. Do not change `invite`, `changeRole`, `me.get` or historical attribution. In 2f, a grant writer must take the same target lock and check active status before granting. No grant writer ships here.

### D3: One decision on the submitted incidents

- **Choice:** Use the approved SQL condition for read or act on a resource. Check the complete submitted set once per call, before releasing even a saved result. For valid inputs with teams, absence beats read-only, which beats business state. Keep main's receipt and pressure order for admitted work and its no-team errors. A change of access ends authority on the next call, not midway through an admitted write.
- **Rejected:** Checking only the source permits moving alerts into another team's incident. Checking the saved targets again makes a changed request reveal an old target. Checking state first discloses a hidden version or membership. Returning `not_found` unconditionally would break main's no-team storage case.
- **Reversal cost:** high. The API, retry clients and later reads share this rule.
- **Important:** yes, access and retry contract.
- **Chosen by:** user, approved plan and instruction to preserve main where it differs.

### D4: Put the decision in the first query

- **Choice:** Use one server-side SQL predicate builder in `S/people/team_access.dart`. Pass it to the incident repository through the existing per-pod runtime. Use a typed action and fixed resource expressions, not client identifiers or SQL fragments. Keep the writer independent of requests.
- **Rejected:** Endpoint scopes cannot express grants on a pair or see a later membership change. [Dart rbac 1.0.1](https://pub.dev/documentation/rbac/latest/rbac/RBACController-class.html) exposes an access stream, not a predicate evaluated with the target rows. [PostgreSQL row security](https://www.postgresql.org/docs/16/ddl-rowsecurity.html) normally excludes owners and would need pooled request identity and different worker access. It cannot alone order a pair refusal against a receipt. Use [Serverpod's parameterized SQL](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/skills/serverpod-database/SKILL.md#raw-sql) unchanged. No new package, service or session policy.
- **Reversal cost:** low. The generated RPCs and stored request digests do not depend on the helper.
- **Important:** no, internal placement of D3.
- **Chosen by:** agent

#### Caller and input

Keep `requireLogin`, disabled session logging, `SignInRuntime.check`, and the running runtime requirement (`E:15-21`, `S/people/sign_in_runtime.dart:21-30`, `S/pipeline/operator_runtime.dart:49-73`). Keep queue admission on `People.admitOperator` plus the admin check. Replace the now redundant area switch with separate queue admission and incident runtime lookup. The three tools still call `People.admitOperator` (`S/endpoints/mapping_preview_endpoint.dart:23`, `rule_simulator_endpoint.dart:39`, `icinga2_stream_endpoint.dart:19` in that directory).

Parse the existing wire fields locally. Do not return an input error ahead of the caller check. If parsing fails, use only the active caller and their ability to operate anywhere, never a supplied target. Return `operator_access_denied` for a viewer with no operator grant, otherwise `invalid_input`. Preserve the existing POST-only note body, Unicode and byte checks, decimal IDs, UUID, distinct pair and paging rules (`E:129-144,162-177,249-277`, `S/incident/operator_input.dart:3-54`). Serverpod still handles malformed transport before dispatch. Never put note text in a diagnostic.

For valid inputs, pass the parsed source and optional target explicitly, not positions inferred from the receipt hash. Use the same parsed IDs for authorization and writing. A split names only the source incident, not its alert as a second incident. Preserve directional merge and normalized link order in the digest (`E:250-278`).

#### Query and outcome

1. In `mutate`, start the existing budget and use `OperatorTransaction.query` at the start of attempt zero's first transaction (`R:112-132`). In `listNotes`, use the same decision in the page statement. Bind the session's authenticated module UUID to active `person."authUserId"`, following `S/people/people.dart:14-34`. An absent active person gives the same unauthenticated exception, not an empty page or a database error. Derive `person:<lowercase UUID>` from `person.id` alone. Preserve that exception through the repository's error handlers.
2. In that statement select only the named IDs allowed by `access(person, read, incident)` and compute `access(person, act, incident)` for each readable one. One branch grants admin. For null `team_id`, grant read or require installation `incidentOperator` for act. Otherwise test membership by `person_id` and `team_id`, requiring team `operator` for act. Parameterize all values with `QueryParameters.named`. Only this helper knows the grants. No Dart filtering, global role maximum, per-team requests or lock on a person during the action. A test can substitute false for both predicates, including for admins, on one isolated runtime.
3. Reduce to one decision in SQL. Compare the number of readable IDs with the requested cardinality **before** testing whether all permit action. Never treat an empty set as success. Return no side-specific result. Use one [Read Committed statement snapshot](https://www.postgresql.org/docs/16/transaction-iso.html#XACT-READ-COMMITTED) without row locks. Never compose the two sides from successive snapshots.
4. Preserve main's empty-registry errors without a second policy. In the same statement use `EXISTS (SELECT 1 FROM team)` only to distinguish legacy refusals. With no teams a viewer fails before target lookup. An installation operator or admin with a missing ID retains the receipt-conflict and storage precedence below. With any team, never consult a receipt or sample on a hidden or missing set. The existence bit grants no rights, never leaves SQL as team data and needs no setting or cache. Without that distinction a changed request for a missing ID would either break main or let a former member distinguish an exact hidden retry from a missing control with the same key.
5. For `listNotes`, restrict the lateral query to an admitted parent in the same statement (`R:267-304`). Preserve a decision row on refusal and a distinct successful empty page. Never return private columns on a denial. No storage or receipt query. An earlier cursor, source merge or link grants nothing.

#### Error and receipt order

Compare HTTP status and the entire serialized body, not timing. Use the existing code-only `IncidentOperatorException` (`S/models/incident_operator_exception.spy.yaml:1-3`). Typed business refusals are HTTP 400. A missing session on an eligible server is 401 (`T/e2e/call_access_e2e_test.dart:139,218,364-397`). Keep process and startup errors distinct.

| First applicable case after caller and input checks | Result |
|---|---|
| Teams exist and at least one named ID is absent or unreadable | `not_found`, including a read-only other side, an old key, an exact revoked retry, pressure or an incompatible pair. No receipt, storage, state or member lookup. |
| All readable but not all operable | `operator_access_denied`, even for notes or an old success. |
| No teams, operator or admin, missing ID | Notes give `not_found`. For mutations preserve main's own-key mismatch, then full sample, otherwise `not_found`. Never convert that miss into permission to write an ID created later. |
| Admitted mutation with an existing actor and UUID | Same normalized inputs return the committed result. A mismatch gives only `idempotency_conflict`. Never load original targets to authorize the changed request. The split child shares its source's immutable assignment. |
| Receipt miss | Sample pressure. If full, reread the receipt before returning `storage_capacity`. Commit the refreshed sample even on refusal. Only admitted work proceeds to the claim transaction. |
| Concurrent duplicate or later state change | `ON CONFLICT DO NOTHING` losing the claim reads the winner in a new statement. Only a successful claimant reaches state, membership, version and output checks. |

Keep the distinct transactions, lock-set rediscovery and same budget in `R:125-202,224-261`. Carry the admitted actor across internal attempts, not across RPCs. A missing decision is final even if a concurrent transaction creates the ID. Do not expose a matching result on that path. No new reservation, stored permission, target list or retry loop. The deferred receipt check remains in `Q/0026_incident_console_history.sql:49-62`.

#### Writes

Scalar actions keep group locking, closed-before-stale errors and note insertion (`S/incident/incident_writer.dart:501-558`). Merge and link check both IDs before `changeMembership` discovers groups or locks rows (`W:81-113,123-169`). Keep same-tenant, same-rule where required, state and version checks. Preserve the target's team and the source's team and notes. Add `team_id` on both sides of `_splitOpening`'s `INSERT ... SELECT` (`W:401-416`). Leave the update list alone so updates and reopens cannot overwrite a team (`S/incident/incident_store.dart:468-480`). No change to thresholds, event retention, output payloads or settlement (`W:233-267,300-320`, `S/output/incident_operator_delivery.dart:39-90`).

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Roles | Team role on assigned incidents, installation admin everywhere | Higher or lower of both roles | high | yes | user |
| S2 | Activation | Administration last | Create before reads are protected | high | yes | user |
| D1 | Identity | Stable text key and one membership per pair | Surrogate team ID or dormant grants | high | yes | user |
| D2 | Installation | Existing SQL steps | Managed surrogate IDs or upgrade-only SQL | low | no | agent |
| D3 | Authorization | Submitted set once per call, before receipts | Check one side or old targets | high | yes | user |
| D4 | Placement | Bound predicates in the first query | Scopes, access stream or row security | low | no | agent |

## Assumptions

None. Size figures are estimates, not measured performance.

## Carried constraints

- C1: Incident teams stay fixed for life. Check current rights once per call, including retries, on the full submitted set. Kind: invariant. Destination: ADR 0055.
- C2: Until the reads, feeds and assignment checks ship, no supported path may create a team. Kind: deliberate gap. Destination: ADR 0055.
- C3: A refused retry cannot reveal a committed result or identify a hidden side. Kind: invariant. Destination: spec: specs/incident-operator-api/spec.md → Requirement: Retried actions have one committed result
- C4: A later grant writer must serialize with person removal and check the locked active person. Kind: invariant. Destination: doc comment: correlia_server/lib/src/people/people.dart People.remove

## Diagrams (FULL)

T1. Only the incident branch uses the new predicate.

```mermaid
flowchart LR
  IncidentOperatorEndpoint --> IncidentOperatorRepository
  IncidentOperatorRepository --> TeamAccess
  TeamAccess --> PostgreSQL
  IncidentOperatorRepository --> IncidentWriter
  IncidentWriter --> PostgreSQL
  DeadLetterEndpoint --> QueueAdmission --> People
```

T2. Only fixtures supply grants in this release.

```mermaid
stateDiagram-v2
  [*] --> ActiveWithoutTeams
  ActiveWithoutTeams --> Member: fixture grant
  Member --> Member: installation role changes
  Member --> Inactive: remove and clear grants
  ActiveWithoutTeams --> Inactive: remove
  Inactive --> ActiveWithoutTeams: reinvite same person
```

T3. The second call gets a new decision.

```mermaid
sequenceDiagram
  Client->>API: merge A and B
  API->>DB: check both, then receipt and sample
  API->>DB: claim and write
  Fixture->>DB: revoke B and commit
  API->>DB: commit action and result
  Client->>API: retry after lost reply
  API->>DB: check A and B again
  API-->>Client: not_found
```

T4. A note cursor cannot open a page by itself.

```mermaid
flowchart LR
  Session --> Caller[Active person]
  Request[Parent and cursor] --> Decision
  Caller --> Decision{Parent rights}
  Decision -->|refused| Code[Code only]
  Decision -->|operator| Notes[Bounded private page]
```

## State & Ownership (FULL)

| State | Owner and authority | Lifetime and invalidation |
|---|---|---|
| Schema and registry | SQL step runner creates empty tables. Only test fixtures populate them here. | Durable. Version and DDL commit together. No team deletion. |
| Active identity and memberships | People owns deactivation and clearing grants in PostgreSQL. Auth module owns proof. | Stable person row. Grants end on removal. No grants in sessions. |
| Incident team | Incident writer at creation only | Null on upgrade and normal opening. Split copies its source. No mutation or derived cache. |
| Decision | One repository call | Discard on reply or failure. A client retry starts over. |
| Receipt, actions, notes and output intents | Existing action transaction in PostgreSQL | Commit together. Keep history and actor namespaces under ADRs 0042 and 0047. Sample belongs to the separate storage transaction. |

## Failure & Visibility (FULL)

| Failure | Who sees it and how to recover |
|---|---|
| Startup step or lock fails | Operator sees the step and sanitized class. Startup stops. Release contention or fix the deployment and restart. No partial schema version (`S/schema/schema_steps.dart:21-35,186-218`). |
| Membership cleanup fails | Admin call fails. Roll back grants, status, codes and sessions together. No successful removal. Retry through the people API. |
| Caller or query fails | Fail closed. Keep authentication errors distinct. Map query failures to the existing sanitized busy, deadline or unavailable codes, not a hidden-row fallback (`R:192-201,305-322`). |
| Write, output or commit fails | Caller receives the existing refusal or loses the reply. A rollback keeps no receipt or partial action. Retry an ambiguous outcome with the original key after checking current rights. No background replay. |

## Resource Bounds (FULL)

| Resource | Bound, timeout and behavior at 10x or 100x |
|---|---|
| Access | One person, one or two incident PK probes, indexed grants, one decision. No team list in Dart. Removal deletes all of one person's memberships in one transaction, proportional to their actual grants. Never leave a partial batch. |
| Actions | Existing 10-second budget across at most three write attempts, including permission SQL, waits and commit checks (`R:11-29,53-86,174-177`). More contention can refuse work, never extend the budget. Moves keep bounded pages and atomic output checks (`W:175-180,210-222`). |
| Notes | At most 4,096 UTF-8 bytes each, 25 by default, 1 to 100 requested plus one lookahead, five-second SQL timeout (`E:135-144`, `R:275-293`, `S/incident/operator_input.dart:29-54`). More history means more requests. |
| Durable data | One row per grant, no duplicated grants per incident. Notes and receipts keep existing history retention (`openspec/architecture.md:128-130`). No new queue or cache. Measure real action p95 in 2f, not a CI clock assertion. |

## Flow & State Gaps (FULL)

- **Before 2c:** If someone inserts teams and assigns incidents directly, a signed-in outsider can still read lists, counts, members, actors, links and changes. An installation operator can still inspect stored events. A private note's contents stay behind the note check, but activity can disclose that work happened. See `S/console/incident_console_reader.dart:54-57,112-131,157-168,192-217`, `S/console/incident_member_reader.dart:198-199,329-332`, `S/feed/feed_reader.dart:42-48,78-85` and `S/simulator/stored_event_lookup.dart:77-85,111-115`. This is not a confidentiality release.
- **Why main stays safe:** Install and upgrade create no grants or teams. The registry admits no creation method, rule fields exclude team (`S/correlation/correlation_document.dart:136-145`), normal inserts have no assignment (`S/incident/incident_store.dart:393-410,468-469`) and a split can only copy one. A source label alone cannot register a team. Do not seed real installations, downgrade after assignment or claim team isolation, private lists or completed SEC-7. 2c alone still leaves feeds open. Keep creation disabled through 2e. The approved alert precedence belongs to later reads, not these actions.
- **Upgrade:** Stop old processes, back up, deploy the schema with all roles, run managed migrations then SQL steps, and bring up only upgraded binaries. Adding a nullable column requires [no heap rewrite](https://www.postgresql.org/docs/16/sql-altertable.html#SQL-ALTERTABLE-NOTES), but allow time for locks and foreign-key validation. Use the existing stopped-writer step timeout for 27 (`S/schema/schema_steps.dart:34-41,198-214`). Preserve both tables, the column and their constraints during repair (`docs/ingest-pipeline.md:413-428`). Restore the matching offline backup for rollback.
- **Out-of-order calls:** A role or membership change committed before the access statement wins. Later changes apply on the next call. The fixed incident team and non-reused person identity make the decision usable across the two transactions. Lock rediscovery still rechecks the writer's facts, not permission. Reinvitation restores no team rights.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason or condition for reconsideration |
|---|---|---|
| Two tables, one reference and a shared predicate | Yes | Roles can disagree. A single installation check either leaks data or wrongly denies work. |
| In-query empty-registry distinction on refusals | Yes | I12 is observable on main. Delete only if the no-team error contract changes. No independent query or configuration switch. |
| Extra indexes, role cache, version column, background cleanup | No | Named IDs and the membership primary key suffice. Revisit indexes for scans, not for individual actions. |
| Membership locks during work, second grant check, receipt target table | No | Not needed for immutable incident teams and next-call revocation. Revisit before any reassignment or immediate cancellation requirement. |
| Separate retry, sampling or output machinery | No | Keep the current transaction order and deadline. Revisit only if the action contract changes. |

## Risks / Trade-offs

- The two error regimes can indicate whether any team exists. Neither names a team. Compare hidden and absent controls under identical conditions, including a lost grant and an existing actor key. No constant-time promise.
- The previous managed migration totals 10,590 lines across the five files in `correlia_server/migrations/20261222021726623-people-and-sign-in/`. D2 generates none of them. Allow two diff lines for the existing client comment (`correlia_client/lib/src/protocol/client.dart:317`). Review the **entire** diff, including schema, runner, generator inputs and comment. Run the pinned generation check. Do not exclude a directory, migration SQL or generated-looking hunks. Unexpected generated churn stops the build for explanation and a recount.
- The coordinator runs the independent Opus 5.6 design review, at most two rounds. The task map accompanies the draft for that review. No verdict, waiver, design approval or build permission is implied. Do not apply until the review record and owner approval are present.

## ADRs

During apply write ADR 0055 `team-access-and-actions` and update `openspec/architecture.md` together. Extend 0046's installation identity and follow 0039's schema ownership. Supersede only the installation minimum for assigned incident work in 0047 and 0048. Separate incident admission from the shared guard described in 0053 without changing its queue decision. Keep actor identity, the next-call rule, listener policy, deadline and outputs. Do not edit accepted ADRs.

## Open Questions

None.
