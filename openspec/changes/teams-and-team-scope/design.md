# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Admin client, generated dispatch, People and registry. |
| T2 State | Yes | Permanent keys and mutable grants, `correlia_server/schema/0027_team_access.sql:3-16`. |
| T3 Concurrency | Yes | Removal deletes grants with the person locked, `correlia_server/lib/src/people/people.dart:127-153`. |
| T4 Boundaries | Yes | Five RPCs and a forward SQL step. |
| T5 Volume | Yes | No limit on memberships or retained placements. |
| T6 Risk | Yes | Registering a key changes who may see existing work, ADR 0059:48-55. |

TIER: FULL

## Context

See the proposal for scope. Paths below use `S` for `correlia_server/lib/src`, `Q` for `correlia_server/schema`, `T` for `correlia_server/test`, `F` for `correlia_flutter/lib/src` and `A` for `openspec/changes/archive`. Baseline `a07662be`. The coordinator runs the independent Opus 5.6 review, at most two rounds. No verdict or owner approval is implied by the draft task map.

### Differences from the six-part plan

| Main now | Consequence |
|---|---|
| `S/people/sign_in_module.dart:77-141`, `T/db/sign_in_registry_test.dart:23-81,166-190` | Still 29 unary and one stream. The registry already distinguishes kind and checks start and reload. Extend that test rather than write another inventory. `_protected` covers neither public flows nor the stream or module sign-out. `T/e2e/call_access_e2e_test.dart:109-145,162-215` accepts some business errors as admission. That alone cannot prove SEC-7. |
| `S/people/team_access.dart:20-76,112-154,175-212`, `S/models/person_role.spy.yaml:3-10` | Use `TeamAccess`, `TeamReader` and `ReadScope`, not a new `access` function. The installation role is `incidentOperator`. Team `operator` is different. No operator rights anywhere means `operator_access_denied` even for missing work. The stamp includes person ID too. |
| `Q/0027_team_access.sql:3-16`, `Q/0028_team_reads.sql:1-7`, `Q/0029_team_assignment.sql:1-45`, `openspec/architecture.md:282-288` | Incident key shipped in 2b, alert column and firing index in 2c, both writers in 2e. No proposed `(team_id,id)` incident index. Reads use the incident primary key and 2c found no benefit from another placement index (`A/2026-12-27-team-scoped-reads/measurement.md:7-18`). Only the two administration indexes remain. Publisher 7 and processor 3 already fence writes. |
| `S/simulator/stored_event_lookup.dart:60-80`, `docs/ingest-pipeline.md:495-529,1038-1061` | The simulator compares two NUL replacements so a real NUL cannot become a registered key. Rule syntax accepts nonempty PostgreSQL text, even when it cannot be registered. Publication checks existence, draft simulation does not. Do not narrow existing inputs or rewrite labels. |
| `docs/adr/0057-team-scoped-reads.md:17-39`, `docs/adr/0058-live-list-access.md:16-67` | A readable incident includes all members. The hidden merge actor remains in the API, not the screen. A link entry needs both ends. Only those allowed to read notes get `note_added` on Alerts. Incidents never sends it. The held-back warning is gone. Complete Alerts replaces every third pull, partial every pull. A change of any role resets both lists. A hidden held range costs every poll, not just once. |
| `changes/0.2.0.md:1-32`, `docs/sign-in.md:190-200`, `docs/ingest-pipeline.md:535-566` | 0.1.0 already includes 2a and 2b. Upgrade from 27, not before teams existed. The diagnosis query already ships. Preserve earlier changes even for installations with no registered teams. |

## Decisions

### D1: Keep the administration contract small

- **Choice:** Five named calls with immutable exact keys, literal name search and explicit grants by invited email. The detailed limits and collision replies below are recommendations for owner approval, not recorded owner choices.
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
| `search(prefix:String)` | `List<TeamInfo>` | `invalidPrefix` or first 50 only. No `more`, total or next page. Narrow the prefix. For identical names use a known key with `listMembers`. |
| `listMembers(key:String,after:String?)` | `TeamMemberPage{team:TeamInfo,members:List<TeamMemberInfo>,next:String?}` | Validate key then cursor, then `unknownTeam` if absent. A member is `{personId:String,email:String,role:String}`. No implicit admins. |
| `setMember(key:String,email:String,role:String?)` | `void`, ignore body | Normalize email first as People does, validate key then role, check team exists then active target. `viewer`, `operator` or null. `invalidRole` for other strings, `unknownTeam` if absent. Upsert or delete this pair only. |

Use required positional Dart parameters. Send nullable arguments explicitly, including JSON `null` to remove or start. Treat a wire omission decoded as null exactly like null. Warn raw clients not to drop `role`. No change to `PersonRole`. The email rule trims, lowercases, validates one mailbox and limits it to 254 characters (`S/people/sign_in_runtime.dart:77-90`).

**Recommendation for approval.** Accept 1 through 128 Unicode scalars, including upper case, punctuation, non-ASCII and spaces exactly where supplied. Reject malformed UTF-16, U+0000 through U+001F and U+007F through U+009F. Reject a key or name empty after Dart `trim` but never store the trimmed value. Use `invalidKey`, `invalidName` or `invalidPrefix`. Prefix may consist of spaces. Rejecting everything except slugs would strand more real labels. Accepting every label up to 1,024 scalars risks an oversized UTF-8 B-tree entry. At 128 each, key and name together need at most 1,024 raw UTF-8 bytes before case conversion. Unregistrable labels stay unknown, never truncated. Use simple lowercase keys in examples, show escaped exact values before creation and quote ambiguous YAML scalars. A missed space can disclose an alert.

Search with `lower(name) COLLATE "C" LIKE <bound pattern> ESCAPE '!'`, using the database's `lower` on the prefix under the same database locale as the name, escaping `!`, `%` and `_` before adding the trailing `%`. Order by the indexed expression, then key. This is database lowercase, not accent folding. Use a canonical lowercase `8-4-4-4-12` hexadecimal UUID string only for `after`, otherwise `invalidCursor`. A valid cursor is a position, not proof or a pointer to a required row. A foreign position works as a bound. Read the team and its next 51 ordered grants with the person join in one statement, using a lateral left join so absence differs from an empty page. Return at most 50, with the fiftieth ID only if a 51st exists. A concurrent add behind the cursor waits for a new traversal. Restart at null to check a final roster.

### D2: Serialize with People, not incident openings

- **Choice:** Share the existing admin transaction in `S/people/people.dart:184-232` with `setMember`. Keep the People role check separate from team resource checks. Create and rename need only the active caller, not all admins.
- **Rejected:** Locking a team cannot protect a person from removal. Locking a target before the admins reverses People's order. An advisory lock would have no effect on existing writers.
- **Reversal cost:** low
- **Important:** no, internal order implements the approved current-role rule.
- **Chosen by:** agent

Extract a narrow public People operation for an active target in the existing transaction or keep that edit inside People. Reuse `_asAdmin` and `_activePerson` rather than copying the lock query. Keep existing People errors. If checking team before target, expose the locked nullable target to the internal callback and use the shared active check there. For create and rename use the shared current-admin check and lock only that caller's active admin row, rechecking after any wait, before touching the registry. Reads use a read-only repeatable view for active admin and data. A read already admitted can finish. No team rights come from the client.

1. In a read-committed member transaction check the caller before waiting. Normalize the email. Select all active admins **or** the target by normalized email, including an inactive target, ordered by immutable person UUID `FOR UPDATE`. Check the caller is still among locked active admins, then validate the remaining input. Check team existence by plain lookup. Check the locked target is active. Mutate `(person_id,team_id)` last. No reverse acquisition, nested session or new lock service.
2. A grant first is deleted by removal in the same commit that ends access. Removal first leaves an inactive target and `notFound`. A first invite invisible to the locking statement can give `notFound` even if it commits during the wait. Retry only after confirming the address. Reinvitation restores the same ID with no roles. A waiting explicit grant that sees the reactivated row is a new grant. No incarnation or stale-write guard. Demoting the target leaves grants alone. Demoting or removing the caller first prevents the edit. Two edits by still-active admins resolve in lock order. Last-admin protections still belong to People.
3. Never select `team FOR UPDATE`. Opening an incident and adding a grant check the FK with `FOR KEY SHARE`. Updating only `name` takes `FOR NO KEY UPDATE`, compatible with that check ([PostgreSQL 16 table 13.3](https://www.postgresql.org/docs/16/explicit-locking.html#LOCKING-ROWS)). Prove compatibility with a stopped rename transaction and a real opening using a nonwaiting key-share probe and an ordered completion barrier, not a latency assertion.

### D3: Index the two new page orders

- **Choice:** Add `Q/0030_team_administration.sql` after `S/schema/schema_steps.dart:139-145`, with `team_name_key_idx ON team(lower(name) COLLATE "C", key)` and `team_member_team_person_idx ON team_member(team_id,person_id)`. Keep the normal transactional runner and default deadline (`S/schema/schema_steps.dart:200-232`).
- **Rejected:** A sequential name scan and a person-first primary key alone force scanning unrelated names or memberships to find the first page. No incident or alert query changes.
- **Reversal cost:** low, forward SQL only.
- **Important:** no, the owner already approved both access paths. No new persisted fact.
- **Chosen by:** agent for index definitions and migration placement.

Regular [index builds](https://www.postgresql.org/docs/16/sql-createindex.html), no `CONCURRENTLY` inside a transaction, no `IF NOT EXISTS` masking a wrong object. Both tables are empty on every supported upgrade. Test a populated fixture too. Preserve both in repair SQL. No generated table migration, new column, job, flag or timeout.

**Local index measurement, 2026-12-28.** PostgreSQL 16.14 Linux single-user, C.UTF-8, isolated fresh cluster, synthetic logged tables, three warm builds measured inside a transaction with `clock_timestamp()` excluding drop and commit. Both administration indexes together took 8.4, 7.5 and 7.7 ms empty. With 1,000 `tN` keys named `Team N`, 100,000 grants across 20,000 UUIDs, five per person, they took 90.8, 93.0 and 86.1 ms. The already planned step 28 firing index took 184, 160 and 168 ms over 1,019,804 synthetic rows with bigint ID, text status, 300 payload bytes and 120,239 firing. Those are warm build costs, not total downtime. Disk, row width, contention and commit vary. Rehearse on a restored copy. Only step 28 scans alerts.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Activation | Admin API last | Early creation | high | yes | user |
| S2 | Diagnosis | Existing query | Sixth call | low | yes | user |
| D1 | Contract | Five calls and permanent keys | Separate directory | high | yes | user for scope, limits and replies proposed |
| D2 | Locking | People order | Team lock | low | no | agent |
| D3 | Paging | Two registry indexes | Full scans | low | no | agent |

**Archive check.** Counted each requirement paragraph by hand against the 500-character limit, excluding headings and scenarios, and cross-checked mechanically. Modified: Exact access list 458, Team roles follow the person 328, Empty registry on installation and upgrade 425. Added in file order: 431, 378, 452 and 449. Repeat after any amendment. Strict change validation alone misses overlong modified text.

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
| Step record | Schema runner writes `correlia_schema_versions` | One transaction per step. A repair must preserve recorded objects, not expect a restart to restore them. |

## Failure & Visibility (FULL)

| Component and failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|
| Bad input, no grant or missing target | Domain refusal, no mutation. Verify invitation and key. | Correct first | Caller sees D1 reason |
| Lock wait, database failure or process death before commit | Transaction rolls back. Keep the existing database failure path. | Recheck before writing | Caller receives failure or loses reply. Operator checks server and database logs. No new logging of names or credentials. |
| Reply lost after commit | Inspect `listMembers` by exact key, including every page. Check name as well as grants. | Create cannot replace. Blindly repeating rename or set could overwrite a later edit. | Caller cannot infer failure from silence. No automatic replay. |
| Wrong rule, stale snapshot or missing key | Startup fails. Correct file, check active snapshot, restart. A committed migration stays committed. | Same accepted file is a no-op | Publisher sees field error. |
| Offline console or slow catch-up | Keep marked old rows on transport loss only as today. Recheck on reconnect. Drop both on refusal or stamp change. | Snapshot restores current state, not missed history | Reader sees the existing connection state. |
| Step 30 fails | Both builds and marker roll back together. Remove cause and restart one upgraded process. | Yes | Startup exits with step and failure class, `S/schema/schema_steps.dart:48-61,200-232`. |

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

1. Before downtime, inventory clients that depend on notices or retain rows. Do not silently promote a service to admin. Explain the loss of notices, note markers, simulator change, membership rendering fix, cursor progress and resnapshot on `console_read_failed`, stamps, ten and thirty second behavior and loss of held warning. Read `docs/ingest-pipeline.md:436-486`. Rehearse step 28 on a restored copy. Allow disk and downtime for its exclusive alert scan. Its one-hour client deadline can be raised with `CORRELIA_PARTITION_CUTOVER_TIMEOUT_SECONDS`. The 30-second per-lock wait is different. Step 30 does not scan alerts or incidents.
2. Stop intake, let workers finish pending work, stop every process and supervisor on every host and back up PostgreSQL. Remaining pinned work keeps its original configuration. Upgrade every role. Start one process without assignments, wait for readiness through steps 28, 29 and 30, then start the rest and reload consoles. Keep the publisher 7 and processor 3 errors verbatim. These fences do not stop old readers. Never mix versions. To revert, stop all, restore the whole backup with old binaries and matching config and secrets. Later work is lost.
3. With no teams, check baseline visibility. For each intended key review sources, mappings, enrichment including query results, exact stored values and similar spellings, and which incidents already crossed. A database operator can group by `alerts.team_id` with counts and inspect exact JSON-escaped values. Use the existing `docs/ingest-pipeline.md:535-566` query per fingerprint and mailbox, after checking firing status and the 500-row window. Retention may prevent reconstructing who caused a label. A label change can also make a distinct source identity. Check the recipient list and invitations first. Schedule the next step with an admin watching the queues and both lists.
4. Creation has no preview or atomic roster. Every matching fallback alert and stored simulation becomes admin-only immediately, until the first grant. A crossed team incident takes precedence. A new key changes no stamp. Keep an admin on duty until members confirm visibility. Remove or correct false labels upstream and verify a winning observation, not a duplicate. Old unassigned incidents stay public and old alerts can stay public forever. An already disclosed result cannot be recalled.
5. On a clean install start without `team` as well. After the first admin claim, create teams, add members and verify. Only then add `team: payments` to the desired rule in the complete format 2 or 3 file. Read `SELECT c.revision,c.\"snapshotId\" FROM ingest_active_config a JOIN ingest_config_snapshot c ON c.\"snapshotId\"=a.\"snapshotId\" WHERE a.singleton=1;` (`S/ingest/config_repository.dart:70-80`). Set top-level `expected_active_snapshot` to that ID and increase `revision`. Restart the publishing process with the updated file, keep all copies current, verify a new opening and check access from a member and an outsider. A stale expectation requires reviewing the new active file. Unknown key gives exit 1 and e.g. `ingest bootstrap config correlation.rules[0].team: unknown_team`. Restore earlier rules as another guarded higher revision. No change moves old incidents or reopens. Verify local keys and members before transferring a file (`docs/ingest-pipeline.md:1018-1061`).
6. A typo is permanent. Do not rename the display to pretend it changed the key. Check collisions before leaving the wrong team empty. Remove unintended members, use a warning display name, keep an admin monitoring its matches, create the correct key and fix sources and future rules. Give intended responders explicit rights on the wrong key if needed for old incidents. Never delete or reassign a key with SQL. A new revision cannot undo past access.

### What an admin actually does

There is no team client in 0.1.0. The Dart example needs a checkout and SDK (`docs/sign-in.md:203-236`). The bundle's `dead-letters` only knows failed work but already demonstrates Python 3, loopback POST and token handling (`tool/evaluation/bundle/dead-letters:14-55,83-105`). Requiring a self-hoster to develop a client is unreasonable. Ship one editable Python 3 example with the source, linked from both guides and the bundle, with no command parser, package install, SDK or proxy. Use `http.client` and `getpass` as there. This is a sample API session, not a supported management CLI. Do not import a private script or ask anyone to paste JavaScript into the console.

1. Configure mail. For a fresh install open `/first-admin`, use the latest logged installer token, own address and mailed code, then confirm Incidents (`docs/sign-in.md:96-114`). Otherwise use the existing admin address. On the host use `127.0.0.1:18080` or forward that port over SSH as in `docs/systemd.md:181`. Use 8080 for development. Run the example with Python 3 on a trusted terminal. Keep the browser cookie separate.
2. The example asks for the admin address. POST JSON `{\"email\":\"admin@example.org\"}` to `/codeSignIn/requestCode`, read the new six digits without echo, POST `{\"email\":\"admin@example.org\",\"code\":\"123456\"}` to `/codeSignIn/signIn` with the actual code. Use `Content-Type: application/json`, no cookie marker, no Origin. Set `Authorization: Bearer <token>` from the returned `token` in memory only. Never put it in argv, history, logs or output. POST `{}` to `/me/get` and verify email and `role: admin`. Fail closed on a non-200, print only safe domain reasons, never a response containing credentials.
3. In the same session POST `/people/invite` with `{\"email\":\"sam@example.org\",\"role\":\"viewer\"}` only for a new person. It sends no mail. Confirm an existing invitation before continuing, never change an installation role as a shortcut. POST `/teams/search` with `{\"prefix\":\"Pay\"}`. This checks names, not availability. Confirm the escaped key and impact from step 3 above before POST `/teams/create` with `{\"key\":\"payments\",\"name\":\"Payments\"}`. Stop on `keyTaken` and inspect by key, never assume ownership.
4. POST `/teams/setMember` with `{\"key\":\"payments\",\"email\":\"sam@example.org\",\"role\":\"operator\"}`. Repeat with the next invited address and `viewer`. POST `/teams/listMembers` with `{\"key\":\"payments\",\"after\":null}` and follow each non-null `next` as `after`. Verify the key, display name, addresses and explicit roles. Check member sign-in by fresh code and an outsider control. For later edits skip creation, POST `/teams/rename` with the key and new name, or send an explicit null `role` to remove. Read back again.
5. In `finally` POST `{}` to `/serverpod_auth_core.status/signOutDevice` with the bearer header, report any unconfirmed sign-out and discard the token. Use a fresh code next session. On a lost response choose inspection before another write. The shipped example must allow inspect-only and editing an existing team without repeating invite or create.

### Independent access proof

Use a single hand-written **test** table, not a copy of `_calls` imported from production. Key by module, endpoint, method and unary or stream. For each entry specify minimum admission, expected result class and effects by persona, and resource probe family or explicit global reason. Compare exact sets before restriction (table plus six known drops), after restriction and on rebuild, retaining injected unknown module, endpoint and wrong-kind checks (`T/db/sign_in_registry_test.dart:54-81,121-188,191-293`). Compare actual exercised keys per persona to the same table, not just row counts. A missing driver or expectation must fail. Keep the existing negative dispatch tests for every dropped method even as admin.

| Independent rows after restriction | Required evidence |
|---|---|
| `codeSignIn.requestCode`, `.signIn`, `firstAdmin.requestCode`, `.claim` | Four public calls for each persona, including no session. Use distinct unknown addresses and wrong installer proofs to avoid replacing real codes. Check neutral acceptance or typed refusal, no session or new admin. Keep separate successful claim and code controls. |
| `me.get`, `serverpod_auth_core.status.signOutDevice`, `alertConsole.wakeUps` | Only an active session. Check exact self, stream opens and emits only the empty signal after an observed subscription and controlled event, no unauthorized delivery. End own device last with another device as control. |
| `people.invite`, `.changeRole`, `.remove`; `teams.create`, `.rename`, `.search`, `.listMembers`, `.setMember`; `deadLetter.list`, `.status`, `.replay`, `.replayBatch` | Twelve admin-only rows. No team role helps. Check admin result or precise business error and intended effects. Include valid denials, invalid inputs, page two and replay continuations. Compare people, grants, registry and queues before and after refused writes. |
| `icinga2Stream.status`, `mappingPreview.preview`, `ruleSimulator.simulate` | Installation operator or admin only for status, samples and drafts. These tools have installation-wide inputs. For stored simulation add the row probe below, including internal notices, sibling and raw failures. |
| `incidentConsole.snapshot`, `.members`, `.refresh`, `.feed`; `alertConsole.snapshot`, `.feed` | Six signed-in reads. Seed public, permitted and hidden sentinel work, crossed and uncrossed, expired or missing controls. Compare all four counts, omitted counts, ordered rows, page anchors, history, links, peer masking, projections, note and operational entries, `more` and `heldBack` below and above the watermark. |
| `incidentOperator.acknowledge`, `.unacknowledge`, `.close`, `.merge`, `.link`, `.split`, `.addNote`, `.listNotes` | Eight scoped calls with valid versions and fresh independent state. Check both pair orders, readable-only, hidden and nonexistent, exact retry and changed request. Compare notes, placements, links, receipts, activity, intents and outbox as well as incidents. |

Run all 35 rows as anonymous, ordinary viewer, ordinary installation operator, admin without grants, outsider with operator rights elsewhere, viewer operating Blue and viewing Red, and installation operator viewing Blue and operating Red. Include an installation operator with no membership as outsider too. Use explicit expected grants for Blue, Red and public work, not a second production decision algorithm. A signed-in viewer can read public work. A mixed installation viewer still cannot use the tools. Compare full hidden and absent replies with identical valid input shape. With no operator right anywhere both actions give `operator_access_denied`, otherwise hidden gives `not_found` before a readable-only refusal. A stored event gives `event_not_found`. For collections use corresponding fixture without the hidden rows, comparing data and counts, not global cursor numbers or timing. Give each positive control data that actually appears, including the otherwise hidden work under a permitted identity. An empty setup cannot pass.

Bind the 15 resource methods (six list/detail, eight operator, stored simulation) to the same table's exercised set under `T/support/team_fixture.dart:29-43` `NoAccess`, including admin and ordinary positive controls. Extend rather than duplicate `T/e2e/incident_operator_delivery_e2e_test.dart:346-400` TA3 and `T/e2e/team_access_e2e_test.dart:187-366,419-555` TR6, which already covers LV2. Record invoked method keys in the test drivers and compare each family's actual set to its table subset. Verify notices and a known alert without team incidents as well as crossed work. No protected row, detail, note, author, receipt, count, entry, flag or mutation. Only public framing such as the stamp, cursor or empty signal remains. Restore test overrides in teardown. Installation-only administration is not an incident grant. `NoAccess` must not replace People, sign-in or tool admission.

SEC-7 remains open until both exact-set comparisons and the real denial, missing and positive controls pass in the ordinary DB and e2e tiers. New calls reopen the obligation. This proves today's console and RPC boundary, not the future page, rules UI, history or deliveries. It does not defend against admins, database/server operators, false source or enrichment labels, rule publishers, NATS or webhook recipients. Configured outputs still receive all routed work. It does not hide traffic timing, cursor gaps, readable-incident membership, inferable version changes or previously delivered data.

### Local load protocol

Extend `T/load/incident_subscribed_test.dart:17-78` for the subscribed 512-event batch with assignment and contention. Keep its original baseline. Reuse the two-worker setup from `T/load/incident_wide_test.dart:22-44`. Add the named companion `T/load/team_scope_load_test.dart`, since a transactional pipeline benchmark alone cannot measure committed HTTP calls across connections. Use the existing isolated child API and signed-in generated clients with real serialization, not direct repository reads. Run only these files with the `load` tag locally via mise. Gate on the gaming check before heavy work. No CI timing, sleep-based correctness, machine-wide Postgres or shared Compose state.

- Reproduce `A/2026-12-27-team-scoped-reads/measurement.md:19-24` and `A/2026-12-28-team-scoped-live-views/measurement.md:16-28` using valid full rows and deterministic SQL fixtures. 1,000 teams, 20,000 people, 100,045 roles, five per ordinary person and 50 for one with 25 operator grants. Include an admin and a quiet team. Use 25,000 incidents, every 101st unassigned and every 11th uncrossed, 100,196 placements, 120,000 alerts and 100,000 mixed entries. For the long history interleave 1,019,804 alerts and one million placements. Retain history at both firing levels. Analyze tables. Check expected distinct IDs and counts before sampling. Separate visibility cohorts with 500 or fewer and over 500 visible firing alerts.
- Warm each case once then time 30 complete loopback RPCs per principal and case through client decode. Record machine, database version, process count, data mix, p50, p95, counts, errors and timeouts separately. Do not discard failed calls. Include admission, commits and response bytes, exclude fixture setup and browser rendering. Give writes distinct fresh targets and request IDs. Verify committed effects outside timing. No timing threshold in a test.
- Local p95 goals in ms: first 500 incidents with totals 100, 200 incident feed entries with window and held probe 150, 200 alert entries 300, first 50 of 200 members 50, single action 100, real merge with 200 members 250, whole Alerts snapshot at 2,000 firing 250. At 120,000 firing report only. Also report subsequent members, refresh, private note pages, team searches and roster pages. The 150 ms whole incident page belongs to M4 change 4. Prior SQL p95 of 35 and 354 ms is not a whole-call result.
- For both feeds, time ordinary pages, a 100,000-entry hidden prefix and the subsequent short-page jump. Put visible controls after the gap. In a separate run hold an older allocated transaction with a barrier while other sessions commit hidden rows, poll repeatedly with returned cursors before releasing and measure the repeated held scan. Add a visible held control, release and verify progress. Compare otherwise equal `opened` and `note_added` mixes as viewer, team operator and admin. Measure recovery by snapshot after a real `console_read_failed` if seen. Exercise that branch deterministically with the existing injected deadline separately. The earlier 450 ms p95 was hidden Alerts SQL only.
- Simulate 25 then 100 independent connected consoles against one API. Drive both lists, two empty-signal subscriptions each, ten-second pulls and replacement instead of feed on every partial Alerts tick. Include complete controls every third tick, synchronized and staggered demand, six ticks per minute, at both firing levels. Record achieved calls, missed ticks, coalescing, busy refusals, end-to-end tails, stale duration, database load and recovery. Keep wakes distinct from scheduled load. A clock schedules load, never decides correctness. Run competing alert inserts, status flips, updates and assigned openings, same and disjoint groups, alongside rename and grant edits. Compare uncontended and contended throughput, lock waits, retries, raw budget exhaustion and delivery progress. Repeat with short labels and long unregistered labels. No guaranteed finish in a minute for a real minute of demand per cohort.
- On a usual target miss report the case before shipping, separate admission, SQL and response costs with buffers and waits, and propose the smallest measured query or batching fix to the owner. For burst pressure try smaller sender batches first. For long gaps use a fresh snapshot where current state suffices. Consumers needing history must follow every page. Never drop hidden candidates after limiting, weaken the checks, add an index or change refresh cadence without approval. The heavy snapshot exception does not waive missed normal targets, starvation or wrong data.

### Screen inventory, not a redesign

No new state needs a drawing. Keep the approved 2c reference at `/mnt/f/Dev/study/correlia-team-reads/`, `notes.md` SHA-256 `238cfac0163c96f4eebd6ee44c509ce65502aab2149f562de5afd6be77cd32ab` in lieu of a Git commit, excluding `states/alternative.html` (`A/2026-12-27-team-scoped-reads/design.md:104-116`). Both themes, spacing, wording, type, icons and layout remain binding. No team badge, picker, note UI, team-specific refusal or explanation appears.

- Loading, full, partial, filtered, empty, open, ended and below-threshold states use readable totals only. Keep “No firing alerts”, “No alerts match”, “No incidents yet”, “No correlation rules are configured”, “No incident is open.” and “No incident is resolved or closed.” (`F/alert_list_page.dart:88-101,225-249`, `F/incident_list_page.dart:687-729,764-770`). The header names the installation role, not the person's team rights.
- Keep one “linked elsewhere” under Related even for many hidden peers. None when all are visible. Only readable crossed peers in Also in. A hidden merge target gives “Closed” and “Closed at 14:20:33.” without the actor, not “Closed by hand”. Omit hidden origins, splitter, successor and move destination. Keep neutral grouping, “Left” and no duplicated departure line. Preserve normal visible links, off-window text, frozen details, visible actor addresses and removed markers (`F/incident_words.dart:6-24,84-178`, `F/incident_widgets.dart:1495-1510`, ADR 0057). A member of a readable incident can be absent from Alerts.
- A role change clears both lists, search, selection, scroll, frozen and expanded details and late replies before reloading. A creation, crossing or label change can silently remove or add an alert on the timed replacement. Both lists check every ten seconds. Expect change within a minute for responsive connected clients, not a suspended or offline page. Old rows remain marked until reconnection on transport loss. No held warning or note marker UI (`docs/adr/0058-live-list-access.md:29-75`).
- “Offline”, “Reconnecting”, “Catching up”, “Delayed”, “Error” and “No access” keep their existing text. “Connection lost.”, “Reconnecting.”, “Connected again. Loading the list.”, “Connected again. Loading what changed since $at.”, “This list may be out of date. Last update $at.” and “The server reported an error.” retain the applicable “This is the list as of $at.” and “Trying again in $n s.” suffixes (`F/console_foundation.dart:381-409`). Initial “The alerts did not load” or “The incidents did not load” uses “The server reported an error. The console tries again by itself every 10 seconds.”
- Hidden and missing details take the same failure path before reset. Keep “The alerts in this incident did not load.”, “The next alerts did not load. The $n above loaded earlier and may have changed since.”, “This alert did not update. It loaded earlier and may have changed since.” and its plural “These alerts did not update. They loaded earlier and may have changed since.” with “Try again” (`F/incident_widgets.dart:1078-1085,1234-1249`). Session loss clears data and returns to sign-in. Process denial uses “This console does not have access”, not a missing-team message (`correlia_flutter/lib/main.dart:846-861`). Never imply the admin sees a new screen.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Reason | Evidence that would change this |
|---|---|---|---|
| Generated DTOs, single endpoint and People transaction | Yes | Only a registered admin call may bind historical labels. No existing call manages a pair. | Different approved admin client |
| Two registry indexes and forward marker | Yes | Neither existing primary key supports its new order. | Measured replacement access path |
| Keyset, one extra member and input bounds | Yes | A roster may exceed 50 and a deleted anchor must still work. | Snapshot-consistent export requirement |
| Independent table plus refusing check | Reuse and extend | A missing method or bypass would disclose stored work. | Extend with every new view |
| Second policy, directory sync, job, revision field, actor column, receipt, preview, feature flag, stored visibility, audit table, CLI or extra call | No | The approved scope needs none. Last-write ordering and the guide suffice for now. | Owner changes the scope or M4b starts |

## Risks / Trade-offs

- A permanent key can bind the wrong work. Inspect first, print escaped values and verify afterwards. Approval should explicitly cover the proposed spelling limits and last-write behavior. Prefer these over slug-only keys and optimistic versions. A version column alone would not undo disclosure.
- The example is less convenient than a screen. Prefer it to requiring a Dart build or a new command. Admins who lack database access need someone with it to diagnose a missing alert.
- Do not interpret a successful load run as capacity for every installation. Keep the real measurements with the change, including misses.

## ADRs

- **In force, constraining this change:** 0039, 0042, 0046 through 0048, 0050, 0052, 0053, 0055 and 0057 through 0059. Keep accepted ADRs unchanged.
- **To record during apply:** 0060 `team-administration`, ending only the temporary creation ban in 0055, 0057, 0058 and 0059 after the proof. Carry C1 through C3. Update `openspec/architecture.md:282-288,401-405` and `openspec/roadmap.md:80-94`. Replace the universal attribution promise with “Incident actions record the person who made them. From M4b the audit log also records who changes a team or its members.” Preserve the later milestones and tests. At archive correct the stale `team-access` purpose about live feeds and creation, which delta operations do not change.
