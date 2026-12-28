# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Admin client, generated dispatch, People and registry. |
| T2 State | Yes | Permanent keys and mutable grants, `correlia_server/schema/0027_team_access.sql:3-16`. |
| T3 Concurrency | Yes | Removal deletes grants with the person locked, `correlia_server/lib/src/people/people.dart:127-153`. |
| T4 Boundaries | Yes | Five RPCs using the existing registry. |
| T5 Volume | Yes | No limit on memberships or retained placements. |
| T6 Risk | Yes | Registering a key changes who may see existing work, ADR 0059:48-55. |

TIER: FULL

## Context

See the proposal for scope. Paths below use `S` for `correlia_server/lib/src`, `Q` for `correlia_server/schema`, `T` for `correlia_server/test`, `F` for `correlia_flutter/lib/src` and `A` for `openspec/changes/archive`. Baseline `a07662be`. The coordinator runs the independent Opus 5.6 review, at most two rounds. No verdict or owner approval is implied by the draft task map.

### Differences from the six-part plan

| Main now | Consequence |
|---|---|
| `S/people/sign_in_module.dart:77-141`, `T/db/sign_in_registry_test.dart:23-81,166-190` | Counted 31 entries in `_listed`: 30 unary and one stream, one more unary than the six-part plan counted. Add five for 36 rows. The registry already distinguishes kind and checks start and reload. Extend it. `_protected` omits public flows, the stream and module sign-out. `T/e2e/call_access_e2e_test.dart:109-145,162-215` accepts some business errors as admission. That alone cannot prove SEC-7. |
| `S/people/team_access.dart:20-76,112-154,175-212`, `S/models/person_role.spy.yaml:3-10` | Use `TeamAccess`, `TeamReader` and `ReadScope`, not a new `access` function. The installation role is `incidentOperator`. Team `operator` is different. No operator rights anywhere means `operator_access_denied` even for missing work. The stamp includes person ID too. |
| `Q/0027_team_access.sql:3-16`, `Q/0028_team_reads.sql:1-7`, `Q/0029_team_assignment.sql:1-45`, `openspec/architecture.md:282-288` | Incident key shipped in 2b, alert column and firing index in 2c, both writers in 2e. No proposed `(team_id,id)` incident index. Reads use the incident primary key and 2c found no benefit from another placement index (`A/2026-12-27-team-scoped-reads/measurement.md:7-18`). D3 drops both proposed administration indexes. Publisher 7 and processor 3 already fence writes. |
| `S/simulator/stored_event_lookup.dart:60-80`, `docs/ingest-pipeline.md:495-529,1038-1061` | The simulator compares two NUL replacements so a real NUL cannot become a registered key. Rule syntax accepts nonempty PostgreSQL text, even when it cannot be registered. Publication checks existence, draft simulation does not. Do not narrow existing inputs or rewrite labels. |
| `docs/adr/0057-team-scoped-reads.md:17-39`, `docs/adr/0058-live-list-access.md:16-67` | A readable incident includes all members. The hidden merge actor remains in the API, not the screen. A link entry needs both ends. Only those allowed to read notes get `note_added` on Alerts. Incidents never sends it. The held-back warning is gone. Complete Alerts replaces every third pull, partial every pull. A change of any role resets both lists. A hidden held range costs every poll, not just once. |
| `changes/0.2.0.md:1-32`, `docs/sign-in.md:190-200`, `docs/ingest-pipeline.md:535-566` | 0.1.0 already includes 2a and 2b. Upgrade from 27, not before teams existed. The diagnosis query already ships. Preserve earlier changes even for installations with no registered teams. |

## Decisions

### D1: Keep the administration contract small

- **Choice:** Five named calls with immutable exact keys, literal name search and explicit grants by invited email. The length limit, collision replies and Python example are implementation details.
- **Rejected:** A generic directory service or Serverpod scopes would duplicate person records and would not bind existing labels, assignments and team roles. A separate management program adds another client to support until M4b.
- **Reversal cost:** high, permanent identifiers and client compatibility.
- **Important:** yes, public API and visibility.
- **Chosen by:** user for the five calls, permanent keys, member roles and API-only scope on 2026-12-25. The implementation contract below is a draft.

Use the pinned [Serverpod 4.1.0 package](https://pub.dev/api/archives/serverpod-4.1.0.tar.gz), `skills/serverpod-endpoints` and `skills/serverpod-database`: generated endpoint, non-table protocol models, transactions with explicit `transaction: tx`, named `QueryParameters` for every value. No dependence on later 4.1.x behavior. `S/endpoints/people_endpoint.dart:8-32` supplies the model. The registry has text and composite IDs outside the ORM (ADR 0055:28-31). Reuse PostgreSQL constraints, [ON CONFLICT](https://www.postgresql.org/docs/16/sql-insert.html) and [pattern matching](https://www.postgresql.org/docs/16/functions-matching.html). No new package, auth protocol or parser.

All methods require login, disable session logging and run `SignInRuntime.check` before business work. Keep the existing request, process, readiness, origin and cookie rules (`S/console/console_access_policy.dart:15-55`, `S/people/sign_in_runtime.dart:17-31`). Use JSON POST for tools. Serverpod checks transport shape before application validation. For well-typed arguments on a ready eligible process, no valid session gives 401. Require the active installation admin before interpreting any business value. Reuse `PeopleException(reason: notAdmin)` for failed admin admission, `invalidEmail` and `notFound` for the target. Other domain refusals use `TeamException(reason: TeamRefusal)` by name, also HTTP 400. Never echo input. No enum parsing of team role before admission.

| Method and JSON arguments | HTTP 200 result | After admin admission |
|---|---|---|
| `create(key:String,name:String)` | `TeamInfo{key:String,name:String}` | Validate key, name. One insert returning the row, conflict on key gives `keyTaken` even for an identical retry. Never add the creator. |
| `rename(key:String,name:String)` | `TeamInfo` | Validate key, name. One update of name returning the row or `unknownTeam`. Last serialized name wins. Same name succeeds. |
| `search(prefix:String)` | `List<TeamInfo>` | An empty prefix gives the first 50 teams. Type more to narrow the results. No `more`, total or next page. For identical names use a known key with `listMembers`. |
| `listMembers(key:String,after:String?)` | `TeamMemberPage{team:TeamInfo,members:List<TeamMemberInfo>,next:String?}` | Validate key then cursor, then `unknownTeam` if absent. A member is `{personId:String,email:String,role:String}`. No implicit admins. |
| `setMember(key:String,email:String,role:String?)` | `void`, ignore body | Normalize email first as People does, validate key then role, check team exists then active target. `viewer`, `operator` or null. `invalidRole` for other strings, `unknownTeam` if absent. Upsert or delete this pair only. |

Use required positional Dart parameters. Send nullable arguments explicitly, including JSON `null` to remove or start. Treat a wire omission decoded as null exactly like null. Warn raw clients not to drop `role`. No change to `PersonRole`. The email rule trims, lowercases, validates one mailbox and limits it to 254 characters (`S/people/sign_in_runtime.dart:77-90`).

Keys and names accept 1 through 128 Unicode scalars. A prefix is 0 to 128 Unicode scalars. Keep upper case, punctuation, non-ASCII and spaces exactly where supplied. Reject malformed UTF-16, U+0000 through U+001F and U+007F through U+009F. Reject a key or name empty after Dart `trim` but never store the trimmed value. Use `invalidKey`, `invalidName` or `invalidPrefix`. Rejecting everything except slugs would strand more real labels. A 1,024-scalar label can take 4,096 UTF-8 bytes and exceed the existing primary key's B-tree limit. Unregistrable labels stay unknown, never truncated. Use simple lowercase keys in examples, show escaped exact values before creation and quote ambiguous YAML scalars. A missed space can disclose an alert.

Search with `lower(name) COLLATE "C" LIKE <bound pattern> ESCAPE '!'`, using the database's `lower` on the prefix under the same database locale as the name, escaping `!`, `%` and `_` before adding the trailing `%`. Order by that expression, then key. This is database lowercase, not accent folding. Use a canonical lowercase `8-4-4-4-12` hexadecimal UUID string only for `after`, otherwise `invalidCursor`. A valid cursor is a position, not proof or a pointer to a required row. A foreign position works as a bound. Read the team and its next 51 ordered grants with the person join in one statement, using a lateral left join so absence differs from an empty page. Return at most 50, with the fiftieth ID only if a 51st exists. A concurrent add behind the cursor waits for a new traversal. Restart at null to check a final roster.

### D2: Serialize with People, not incident openings

- **Choice:** Share the existing admin transaction in `S/people/people.dart:184-232` with `setMember`. Keep the People role check separate from team resource checks. Create and rename need only the active caller, not all admins.
- **Rejected:** Locking a team cannot protect a person from removal. Locking a target before the admins reverses People's order. An advisory lock would have no effect on existing writers.
- **Reversal cost:** low
- **Important:** no, internal order implements the approved current-role rule.
- **Chosen by:** agent

Keep the membership edit inside People. Reuse `_asAdmin` and `_activePerson` rather than copying the lock query. Keep existing People errors. For the other four calls extract the initial active-admin check from `_asAdmin` (`S/people/people.dart:13-26,197-202`). Await it after the request checks and before validation, registry lookup, any disclosure or write. Only then run one statement per call. No caller row lock or repeatable-read transaction for those four. A demotion after admission can let the admitted operation finish. The next request reads the current role again. Team-scoped reads retain their existing snapshot rules.

1. In a read-committed member transaction check the caller before waiting. Normalize the email. Select all active admins **or** the target by normalized email, including an inactive target, ordered by immutable person UUID `FOR UPDATE`. Check the caller is still among locked active admins, then validate the remaining input. Check team existence by plain lookup. Check the locked target is active. Mutate `(person_id,team_id)` last. No reverse acquisition, nested session or new lock service.
2. A grant first is deleted by removal in the same commit that ends access. Removal first leaves an inactive target and `notFound`. A first invite invisible to the locking statement can give `notFound` even if it commits during the wait. Retry only after confirming the address. Reinvitation restores the same ID with no roles. A waiting explicit grant that sees the reactivated row is a new grant. No incarnation or stale-write guard. Demoting the target leaves grants alone. Demoting or removing the caller first prevents the edit. Two edits by still-active admins resolve in lock order. Last-admin protections still belong to People.
3. Never select `team FOR UPDATE`. Opening an incident and adding a grant check the FK with `FOR KEY SHARE`. Updating only `name` takes `FOR NO KEY UPDATE`, compatible with that check ([PostgreSQL 16 table 13.3](https://www.postgresql.org/docs/16/explicit-locking.html#LOCKING-ROWS)). Prove compatibility with a stopped rename transaction and a real opening using a nonwaiting key-share probe and an ordered completion barrier, not a latency assertion.

### D3: Keep the registry schema

- **Choice:** Use the existing primary keys. The approved plan named `lower(name),key` and `team_member(team_id,person_id)`. Neither needs an index for current admin use. No step 30, new repair instructions or change to the lifecycle version.
- **Rejected:** Two indexes would speed infrequent administration at the cost of a migration and maintenance on every edit. Reconsider if measured page costs grow at larger installations.
- **Reversal cost:** low, add a forward step later.
- **Important:** no, the calls and their results are unchanged.
- **Chosen by:** agent

The first review measured 0.2 ms for a search over 1,000 teams and 1.5 ms for the first member page without those indexes. A separate local check on 2026-12-28 used isolated PostgreSQL 16.14, C.UTF-8, the step 27 primary keys, 1,000 teams, 20,000 people and 100,000 grants. After `ANALYZE`, one warm-up and three `EXPLAIN (ANALYZE,TIMING OFF)` runs of the D1 lateral page with person join took 0.036, 0.059 and 0.037 ms for the last two of 10,002 members, including finding the anchor in SQL. Reading a one-member team took 1.800, 1.795 and 1.708 ms. Both are below 50 ms. These are SQL execution times, not RPCs.

Only the earlier step 28 firing index scans alerts. Three warm builds on the same PostgreSQL version took 184, 160 and 168 ms over 1,019,804 synthetic rows with bigint ID, text status, 300 payload bytes and 120,239 firing, excluding commit. Rehearse on a restored copy rather than treating this as downtime.

### D4: Report slow catch-up on both feeds

- **Choice:** Measure and report the 100,000-entry hidden backlog on both feeds without applying normal feed latency goals to that case. A result above 300 ms does not delay merge.
- **Rejected:** Blocking on the normal target would stop on a known slow catch-up. Alerts alone already took 450 to 594 ms in SQL against 300 ms.
- **Reversal cost:** low
- **Important:** yes, release acceptance.
- **Chosen by:** user, 2026-12-28, "Yes, only report it". This does not approve the plan or build.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Activation | Admin API last | Early creation | high | yes | user |
| S2 | Diagnosis | Existing query | Sixth call | low | yes | user |
| D1 | Contract | Five calls and permanent keys | Separate directory | high | yes | user for scope, agent for technical details |
| D2 | Locking | People order | Team lock | low | no | agent |
| D3 | Paging | Existing primary keys | Two administration indexes | low | no | agent |
| D4 | Long hidden backlog | Measure and report both feeds | Gate on ordinary latency | low | yes | user |

**Archive check.** Counted each requirement paragraph by hand against the 500-character limit, excluding headings and scenarios, and cross-checked mechanically. Modified: Exact access list 458, Team roles follow the person 328, Empty registry on installation and upgrade 425. Added in file order: 431, 420, 452 and 449. Repeat after any amendment. Strict change validation alone misses overlong modified text.

## Assumptions

None. Estimates below are budgets to check during apply, not claims about measured RPC speed.

## Carried constraints

- **C1:** A key never changes owner. Registration immediately affects stored fallback labels. Kind: invariant. Destination: ADR 0060.
- **C2:** Serialize member changes with person removal and avoid team row locks that block openings. Kind: invariant. Destination: ADR 0060.
- **C3:** Extend both independent access proofs for every new call or resource view. Team administration has no actor history until M4b. Kind: deliberate gap. Destination: ADR 0060.

## Diagrams (FULL)

T1. The admin path changes the data the existing check reads.

```mermaid
flowchart LR
  Client --> Dispatch --> Teams --> People
  People --> Registry
  Teams --> Registry
  Registry --> TeamAccess --> Reads
  TeamAccess --> Actions
```

T2. One explicit grant, independent of the installation role.

```mermaid
stateDiagram-v2
  [*] --> Absent
  Absent --> Viewer: set viewer
  Absent --> Operator: set operator
  Viewer --> Operator: set operator
  Operator --> Viewer: set viewer
  Viewer --> Absent: null or remove person
  Operator --> Absent: null or remove person
  Absent --> Absent: invite again
```

T3. Removal first, with both operations using the same ordered set.

```mermaid
sequenceDiagram
  participant R as People.remove
  participant P as PostgreSQL
  participant G as Teams.setMember
  R->>P: Lock admins and target by id
  G->>P: Request ordered locks
  R->>P: Deactivate, clear grants and sessions, commit
  P-->>G: Locked inactive target
  G-->>G: Refuse notFound
```

T4. Registration affects stored work before publication.

```mermaid
flowchart TD
  Label[Winning label] --> Alert
  API[Admin creates key] --> Registry
  Registry --> Fallback
  Alert --> Fallback
  Registry --> Publication --> Opening --> Crossed
  Crossed --> Decision
  Fallback -->|only without crossed teams| Decision
  Decision --> Lists
  Decision --> Simulation
```

## State & Ownership (FULL)

| State | Owner and authoritative copy | Lifetime and refresh |
|---|---|---|
| Key and name | Teams writes `team` | Permanent. Rename changes only the name. Never infer identity from it. |
| Active identity and installation role | People writes `person` | Retained on removal. Read only the active identity for admission. |
| Explicit grants | People transaction writes `team_member` on set and removal | One row per pair until cleared. Re-read per request. No copied grants in the session. |
| Assignments | Existing pipeline writes `alerts.team_id` and opening rule writes `incidents.team_id`, with split copying the latter | A winning observation can replace the former. Opening pins the latter. No writes on registration. |
| Client pages | Clients hold the response, not an authority | Page cursors are disposable. Lists compare stamps, details expire with the list. Never cache a grant in the server. |

## Failure & Visibility (FULL)

| Component and failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|
| Bad input, no grant or missing target | Domain refusal, no mutation. Verify invitation and key. | Correct first | Caller sees D1 reason |
| Lock wait, database failure or process death before commit | Transaction rolls back. Keep the existing database failure path. | Recheck before writing | Caller receives failure or loses reply. Operator checks server and database logs. No new logging of names or credentials. |
| Reply lost after commit | Inspect `listMembers` by exact key, including every page. Check name as well as grants. | Create cannot replace. Blindly repeating rename or set could overwrite a later edit. | Caller cannot infer failure from silence. No automatic replay. |
| Wrong rule, stale snapshot or missing key | Startup fails. Correct file, check active snapshot, restart. A committed migration stays committed. | Same accepted file is a no-op | Publisher sees field error. |
| Offline console or slow catch-up | Keep marked old rows on transport loss only as today. Recheck on reconnect. Drop both on refusal or stamp change. | Snapshot restores current state, not missed history | Reader sees the existing connection state. |

## Resource Bounds (FULL)

| Resource | Bound and overflow | Timeout | At 10x and 100x |
|---|---|---|---|
| Team values and responses | D1 caps. One key and name per team, at most 50 teams or 50 explicit members plus one team in a reply. One extra member in SQL only. Never return the directory. | Existing request and database limits, no new timer | 10,000 or 100,000 teams still use one query. A broad prefix may cost more work. Capture buffers before changing search. |
| Registry and locks | No artificial cap on teams, people or grants. Retain them because history references stable keys. Admin set locks and materializes all active admins plus target as People already does. One transaction per call. | Existing People database limits, no retry queue | 1M or 10M grants add index and storage work, not round trips. Many admins serialize edits and can consume connections. Use sequential administration, measure waits. |
| Read cost | Stamps include all actual grants. Two simultaneous incident reads per API, then `console_read_busy`. Lists return 500, feeds measured at 200. | Two seconds for incident reads, then `console_read_failed` (`S/console/incident_read_budget.dart:7-43`). No new Alerts deadline. | More grants enlarge stamp input. More history slows negative scans. 250 or 2,500 consoles multiply demand, not a capacity claim. |
| Load driver | Generate fixture rows in SQL, one outstanding call per simulated controller, at most 100 consoles. Aggregate samples, not payloads. | Generous outer hang guard only, report server limits | No unbounded queue of missed ticks. Report skipped ticks, errors and saturation. |

## Flow & State Gaps (FULL)

### One upgrade and one way to switch on

`changes/0.2.0.md:1-32` is not a usable sequence yet. It starts processes before discussing incompatibilities, lacks the drain, mixes rollback with activation and still says the registry is unavailable. Rewrite it during apply, not as another appended change log. Keep the notice table and all four parts' client changes.

1. Before downtime, inventory clients that depend on notices or retain rows. Do not silently promote a service to admin. Explain the loss of notices, note markers, simulator change, membership rendering fix, cursor progress and resnapshot on `console_read_failed`, stamps, ten and thirty second behavior and loss of held warning. Read `docs/ingest-pipeline.md:436-486`. Rehearse step 28 on a restored copy. Allow disk and downtime for its exclusive alert scan. Its one-hour client deadline can be raised with `CORRELIA_PARTITION_CUTOVER_TIMEOUT_SECONDS`. The 30-second per-lock wait is different.
2. Stop intake, let workers finish pending work, stop every process and supervisor on every host and back up PostgreSQL. Remaining pinned work keeps its original configuration. Upgrade every role. Start one process without assignments, wait for readiness through steps 28 and 29, then start the rest and reload consoles. Keep the publisher 7 and processor 3 errors verbatim. These fences do not stop old readers. Never mix versions. To revert, stop all, restore the whole backup with old binaries and matching config and secrets. You lose later work. Restoring the backup also removes every team created since.
3. With no teams, check baseline visibility. Review sources, mappings, enrichment including query results, exact stored values and similar spellings. Use the guide query in task 4.4. Right after the upgrade no alert has a stored key, so an empty result proves nothing. Run this check only after every source has sent new alerts through the upgraded version. A duplicate of an old alert fills in nothing. An alert that keeps firing can stay without a key, and everyone still sees it. Once a team incident crosses, its rights take precedence. Check the existing `docs/ingest-pipeline.md:535-566` query per fingerprint and mailbox after checking firing status and the 500-row window. Retention may prevent reconstructing who caused a label. A label change can also make a distinct source identity.
4. Before you create the team, write down every address and role. Invite the people who are missing. `alreadyInvited` means that the person is already active. Then send `create` and all `setMember` calls directly after each other. Until the first grant, only admins see matching alerts. To avoid the gap completely, create the team and add its people before any source or enrichment rule sets this label. Registration also affects stored simulation but does not change the stamp. Keep an admin watching until members confirm visibility. Correct false labels upstream and verify a winning observation. Old incidents without teams stay public. Already delivered information cannot be recalled.
5. On a clean install start without `team` as well. After the first admin claim, create teams, add members and verify. Only then add `team: payments` to the desired rule in the complete format 2 or 3 file. Read `SELECT c.revision,c."snapshotId" FROM ingest_active_config a JOIN ingest_config_snapshot c ON c."snapshotId"=a."snapshotId" WHERE a.singleton=1;` (`S/ingest/config_repository.dart:70-80`). Set top-level `expected_active_snapshot` to that ID and increase `revision`. Restart the publishing process with the updated file, keep all copies current, verify a new opening and check access from a member and an outsider. A stale expectation requires reviewing the new active file. Unknown key gives exit 1 and e.g. `ingest bootstrap config correlation.rules[0].team: unknown_team`. Restore earlier rules as another guarded higher revision. No change moves old incidents or reopens. Verify local keys and members before transferring a file (`docs/ingest-pipeline.md:1018-1061`).
6. Run the query from step 3 for the wrong key. If it matches nothing, leave the team empty and create the right one. The key stays registered, so check future labels too. If it matches work, remove unintended members, use a warning display name, keep an admin monitoring its matches, create the correct key and fix sources and future rules. Give intended responders explicit rights on the wrong key if needed for old incidents. Never delete or reassign a key with SQL. A new revision cannot undo past access.

### What an admin actually does

The Dart example requires a checkout and SDK (`docs/sign-in.md:203-236`). Ship a Python 3 API example in `correlia_server/tool/team_session.py` using `http.client` and `getpass` like `tool/evaluation/bundle/dead-letters:14-55,83-105`. Link the file from both guides and the bundle. No SDK, packages or separate management program.

1. Configure mail. For a fresh install open `/first-admin`, use the latest logged installer token, own address and mailed code, then confirm Incidents (`docs/sign-in.md:96-114`). Otherwise use the existing admin address. Run `python3 team_session.py` from the directory containing the downloaded example, on the host or through the SSH forward from `docs/systemd.md:181`. On a Windows workstation with that tunnel the Python launcher is `py`. The server stays on Linux. Use `127.0.0.1:18080` even with HTTPS configured. No browser cookie, Origin or proxy is needed.
2. Prompt for the address. POST JSON `{"email":"admin@example.org"}` to `/codeSignIn/requestCode`, read the new six digits without echo, POST `{"email":"admin@example.org","code":"123456"}` to `/codeSignIn/signIn` with the actual code. Use `Content-Type: application/json`. Keep `Authorization: Bearer <token>` from the returned `token` in memory only. Never put it in argv, history, logs or output. POST `{}` to `/me/get` and verify email and `role: admin`. Never print the sign-in reply.
3. After sign-in the script reads one line at a time, such as `teams/search {"prefix":"Pay"}`, sends it, prints the status and the reply, and signs out on an empty line, on an error or on Ctrl+C. Accept only the five exact `teams/` paths and `people/invite` with a JSON object. No arbitrary URL, authentication or token-returning call. Escape JSON strings on output and handle a void reply. For `teams/setMember` reject a missing `role` locally before sending anything. Say `Supply "role":"viewer", "role":"operator" or explicitly "role":null to remove membership.` Raw clients must also send the field. Omission may decode as null.
4. Start with `teams/search {"prefix":""}` and narrow if 50 appear. Check escaped key spellings against the inventory, not just display names. Prepare the roster. Invite each missing person with `people/invite {"email":"sam@example.org","role":"viewer"}`. This sends no mail. On `alreadyInvited` confirm the person is active and start a fresh session before creating anything. Prepare these lines in advance. Send the first three back to back, stopping on failure, then inspect the roster:

```text
teams/create {"key":"payments","name":"Payments"}
teams/setMember {"key":"payments","email":"sam@example.org","role":"operator"}
teams/setMember {"key":"payments","email":"ann@example.org","role":"viewer"}
teams/listMembers {"key":"payments","after":null}
```

5. Pass each non-null `next` as `after`. Verify key, name, addresses and roles, then check access as member and outsider. On `keyTaken` or a lost response inspect by key in a new session before another write. Later use `teams/rename {"key":"payments","name":"Billing"}` or `teams/setMember {"key":"payments","email":"sam@example.org","role":null}` and check again. In `finally` POST `{}` to `/serverpod_auth_core.status/signOutDevice` with the bearer header, report any unconfirmed sign-out and discard the token. Sessions expire after 12 idle hours or seven days (`docs/sign-in.md:128`).

### Independent access proof

Use a single hand-written **test** table, not a copy of `_calls` imported from production. Key by module, endpoint, method and unary or stream. For each entry specify minimum admission, expected result class and effects by persona, and resource probe family or explicit global reason. Compare exact sets before restriction (table plus six known drops), after restriction and on rebuild, retaining injected unknown module, endpoint and wrong-kind checks (`T/db/sign_in_registry_test.dart:54-81,121-188,191-293`). Compare actual exercised keys per persona to the same table, not just row counts. A missing driver or expectation must fail. Keep the existing negative dispatch tests for every dropped method even as admin.

| Independent rows after restriction | Required evidence |
|---|---|
| `codeSignIn.requestCode`, `.signIn`, `firstAdmin.requestCode`, `.claim` | Run all four anonymously and as one signed-in viewer. Use distinct unknown addresses and wrong installer proofs to avoid replacing real codes. Check neutral acceptance or typed refusal, no session or new admin. Retain the successful claim and sign-in controls. |
| `me.get`, `serverpod_auth_core.status.signOutDevice`, `alertConsole.wakeUps` | Only an active session. Check exact self, stream opens and emits only the empty signal after an observed subscription and controlled event, no unauthorized delivery. End own device last with another device as control. |
| `people.invite`, `.changeRole`, `.remove`; `teams.create`, `.rename`, `.search`, `.listMembers`, `.setMember`; `deadLetter.list`, `.status`, `.replay`, `.replayBatch` | Twelve admin-only rows. No team role helps. Check admin result or precise business error and intended effects. Include valid denials, invalid inputs, page two and replay continuations. Compare people, grants, registry and queues before and after refused writes. |
| `icinga2Stream.status`, `mappingPreview.preview`, `ruleSimulator.simulate` | Installation operator or admin only for status, samples and drafts. These tools have installation-wide inputs. For stored simulation add the row probe below, including internal notices, sibling and raw failures. |
| `incidentConsole.snapshot`, `.members`, `.refresh`, `.feed`; `alertConsole.snapshot`, `.feed` | Six signed-in reads. Seed public, permitted and hidden sentinel work, crossed and uncrossed, expired or missing controls. Compare all four counts, omitted counts, ordered rows, page anchors, history, links, peer masking, projections, note and operational entries, `more` and `heldBack` below and above the watermark. |
| `incidentOperator.acknowledge`, `.unacknowledge`, `.close`, `.merge`, `.link`, `.split`, `.addNote`, `.listNotes` | Eight scoped calls with valid versions and fresh independent state. Check both pair orders, readable-only, hidden and nonexistent, exact retry and changed request. Compare notes, placements, links, receipts, activity, intents and outbox as well as incidents. |

Of 36 rows, run all 32 protected rows as anonymous, ordinary viewer, ordinary installation operator, admin without grants, outsider with operator rights elsewhere, viewer operating Blue and viewing Red, and installation operator viewing Blue and operating Red. Include an installation operator with no membership as outsider too. Only anonymous and ordinary viewer have 36 expected rows. Include AC15 inside AC16 for the five team methods, with both valid and invalid inputs and a demoted admin using the same session. Use explicit expected grants for Blue, Red and public work, not a second production decision algorithm. Compare hidden and absent replies with identical valid input shape. With no operator right anywhere both actions give `operator_access_denied`, otherwise hidden gives `not_found` before a readable-only refusal. A stored event gives `event_not_found`. For collections compare with a fixture without hidden rows, excluding global cursor numbers and timing. Require actual visible data for every positive control.

Bind the 15 resource methods (six list/detail, eight operator, stored simulation) to the same table's exercised set under `T/support/team_fixture.dart:29-43` `NoAccess`, including admin and ordinary positive controls. Extend rather than duplicate `T/e2e/incident_operator_delivery_e2e_test.dart:346-400` TA3 and `T/e2e/team_access_e2e_test.dart:187-366,419-555` TR6, which already covers LV2. Record invoked method keys in the test drivers and compare each family's actual set to its table subset. Verify notices and a known alert without team incidents as well as crossed work. No protected row, detail, note, author, receipt, count, entry, flag or mutation. Only public framing such as the stamp, cursor or empty signal remains. Restore test overrides in teardown. Installation-only administration is not an incident grant. `NoAccess` must not replace People, sign-in or tool admission.

SEC-7 remains open until both exact-set comparisons and the real denial, missing and positive controls pass in the ordinary DB and e2e tiers. New calls reopen the obligation. Later M4 pages, rules UI, history and deliveries need their own proof. Installation operators can still see the global counts in `icinga2Stream.status` and use active mappings in `mappingPreview`. Readers see the email addresses of people who acted on a readable incident. The check does not defend against admins, database/server operators, false source or enrichment labels, rule publishers, NATS or webhook recipients. Configured outputs still receive all routed work. It does not hide traffic timing, cursor gaps, readable-incident membership, inferable version changes or previously delivered data.

### Local load protocol

Use the `load` tag locally via mise after the gaming check. Add `T/load/team_scope_load_test.dart` with the existing isolated child API and signed-in generated clients. A transactional benchmark alone cannot measure committed HTTP calls. Extend `T/load/incident_subscribed_test.dart:17-78` for one mixed writer run, keeping its 512-event baseline and borrowing the two-worker setup from `T/load/incident_wide_test.dart:22-44`. No CI timing, sleep-based correctness or shared operator database.

- Load once and reuse the fixture. Follow `A/2026-12-27-team-scoped-reads/measurement.md:19-24` and `A/2026-12-28-team-scoped-live-views/measurement.md:16-28` with full valid rows. Use 1,000 teams, 20,000 people, 100,045 roles, five per ordinary person and 50 for one with 25 operator grants. Include an admin and a quiet team. Use 25,000 incidents, every 101st unassigned and every 11th uncrossed, 100,000 mixed entries and a million placements interleaved over 1,019,804 alerts. Change firing status in place and analyze, keeping history. Check expected IDs, counts and whether the chosen console reader has a complete list at 2,000 firing and a partial one at 120,000. Reserve distinct targets for writes.
- Single calls first. Warm once then time 30 complete loopback RPCs per principal and case through client decode. Record machine, database version, process count, data mix, p50, p95, counts, errors and timeouts separately. Include admission, commits and response bytes, exclude fixture setup and browser rendering. Give writes fresh request IDs. Verify committed effects outside timing. No timing threshold in a test.
- Local p95 goals in ms: first 500 incidents with totals 100, 200 incident feed entries with window and held probe 150, 200 alert entries 300, first 50 of 200 incident members 50, single action 100, real merge with 200 members 250, whole Alerts snapshot at 2,000 firing 250. At 120,000 firing report snapshot time only. Also report subsequent incident members, refresh and private note pages. No admin search or roster series. The 150 ms whole incident page belongs to M4 change 4.
- For both feeds, time ordinary pages, a 100,000-entry hidden prefix and the subsequent short-page jump. Put visible controls after the gap. Hold an older allocated transaction with a barrier while other sessions commit hidden rows. Poll repeatedly with returned cursors before releasing and measure the held scan on every poll. Add a visible held control, release and verify progress. Compare otherwise equal `opened` and `note_added` mixes as viewer, team operator and admin. Measure recovery by snapshot after a real `console_read_failed` if seen. Exercise that branch deterministically with the existing injected deadline separately.
- Five one-minute runs alone against one API. Spread 25 and then 100 consoles across the ten-second interval at each firing level. Also start 100 together at 2,000. Drive both lists, two empty-signal subscriptions each and six pulls per minute. Complete Alerts replaces every third tick, partial every tick. No extra complete series. Record achieved calls, missed ticks, coalescing, busy refusals, response tails, stale duration, database load and recovery. Separate wakes from scheduled demand. A clock schedules load, never decides correctness.
- In the one writer run mix competing alert inserts, status flips, updates and assigned openings with rename and grant edits. Compare throughput, lock waits, retries, raw budget exhaustion and delivery progress against the subscribed baseline. No separate label-length or group combinations. Console runs do not compete with this run.
- Apply D4 to the long hidden backlog only. Keep the two-second incident deadline and report recovery. Correctness still applies everywhere. Every other missed goal goes to the owner before merge. Separate admission, SQL and response costs with buffers and waits. Propose the smallest measured query or batching fix. For burst pressure try smaller sender batches first. After long gaps use a snapshot where current state suffices. Consumers needing history must follow every page. Never limit before filtering, weaken checks or silently change refresh cadence.

### Screen inventory

No new drawing or Flutter change. Keep the binding 2c states identified in `A/2026-12-27-team-scoped-reads/design.md:104-116` and 2d's reset behavior. Reuse their widget cases. One live check should show an alert disappear and return, without new comparison images.

- Alerts and incidents can disappear or return, counts fall or rise, and a list may be empty despite other teams' work. A readable incident can contain an alert absent from Alerts.
- Both lists restart on role changes, clearing filters, position and open or frozen details. Offline rows stay marked stale until reconnection. Open details can fail to load when access ends.
- Keep one "linked elsewhere", "Closed" without a name on a hidden merge, and no hidden origin or destination. The header shows the installation role, so a Blue operator can still read "viewer".

## Mechanism Ledger (FULL)

| Mechanism | Built? | Reason | Evidence that would change this |
|---|---|---|---|
| Generated DTOs, single endpoint and People transaction | Yes | Only a registered admin call may bind historical labels. No existing call manages a pair. | Different approved admin client |
| Registry indexes, caller locks and special read transactions | No | D3 found low page costs. D2 checks current admin rights before each operation. | Measured slow pages or a stronger revocation contract |
| Keyset, one extra member and input bounds | Yes | A roster may exceed 50 and a deleted anchor must still work. | Snapshot-consistent export requirement |
| Independent table plus refusing check | Reuse and extend | A missing method or bypass would disclose stored work. | Extend with every new view |
| Second policy, directory sync, job, revision field, actor column, receipt, preview, feature flag, stored visibility, audit table, CLI or extra call | No | The approved scope needs none. Last-write ordering and the guide suffice for now. | Owner changes the scope or M4b starts |

## Risks / Trade-offs

- A permanent key can bind the wrong work. Inspect first, print escaped values and verify afterwards. Check current state before retrying an edit. A version column alone would not undo disclosure.
- The example is less convenient than a screen. Prefer it to requiring a Dart build or a new command. Admins who lack database access need someone with it to diagnose a missing alert.
- Do not interpret a successful load run as capacity for every installation. Keep the real measurements with the change, including misses.

## ADRs

- **In force, constraining this change:** 0039, 0042, 0046 through 0048, 0050, 0052, 0053, 0055 and 0057 through 0059. Keep accepted ADRs unchanged.
- **To record during apply:** Draft 0060 `team-administration` in group 1 with status proposed. Set its final status in group 4 only after the access proof passes. It ends only the temporary creation ban in 0055, 0057, 0058 and 0059. Carry C1 through C3. Update `openspec/architecture.md:282-288,401-405` and `openspec/roadmap.md:80-94`. Replace the universal attribution promise with “Incident actions record the person who made them. From M4b the audit log also records who changes a team or its members.” Preserve later milestones and tests. At archive correct the stale `team-access` purpose about live feeds and creation, which delta operations do not change.
