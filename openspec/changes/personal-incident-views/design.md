# Personal incident views

## Triage

| Trigger | Applies? | Evidence at `4a41a130` |
|---|---|---|
| T1 Components | Yes | Controls, router, list reader and people share a private record. |
| T2 State | Yes | A saved query outlives the session and the on-screen list. |
| T3 Concurrency | Yes | A save can race removal, another save or a feed reply. |
| T4 Boundaries | Yes | Schema step, two calls, one window field and stored address. |
| T5 Volume | Yes | Ten per person, no installation cap on people. |
| T6 Risk | Yes | Search text and operator-chosen names are private. |

TIER: FULL

## Context

M4 change 3 F1. S means `correlia_server/lib/src`, F means `correlia_flutter/lib/src`. Baseline PR 208. The owner split F on item 757. No view numbers, space for them or API preparation. The existing navigation and list totals stay. The independent coordinator runs up to two design rounds with Opus 5.6. No review or implementation approval is implied here.

Defend against a caller without a session, an inactive person, a curious signed-in person including an admin, a forged address or ID, concurrent devices and stale replies. Database and backup administrators already control stored data. Do not promise secrecy from them, from someone using the same signed-in browser or from anyone given the current address. No new incident authority, account settings, sharing, rename, default-on-login choice or activity type. The exclusions in S2 apply.

### Differences from the December plan

- A through E shipped in six PRs before this one because D split. The old drawing's single filter row and inline save do not fit E. C put the controls on their own line. D1 added explicit text and absolute time bounds, D2 retained grouping through Clear. E added four direct or folded choices. See the six archived proposals, designs and reviews dated December 30 through January 1. Keep A's row keys, B's live names, C's visible return address, D1's submitted drafts and D2's and E's missing-answer checks.
- `F/incident_query.dart:85-191` now owns the strict parser and canonical writer, not the server. `team=storage` is invalid. The real key is `team=key%3Astorage`. `mine` and `none` have distinct meanings. Server and console accept `owner=free|me|UUID`, not email. The UUID may expose when the person was added, already accepted in E. Times retain nanoseconds. Exact filters include historic members, not just currently configured names.
- `S/console/incident_console_reader.dart:297-422` has separate text or source and ordinary paths. Neither needs changing to execute a view. No new team-access rule, saved label, criteria parser, incident scan or extra lookup per name. The old three-count SQL probe gives no cost estimate for this change.
- `People.remove` deactivates rather than deleting the person. A foreign key cascade alone loses privacy on reinvitation. Use the existing removal transaction. Use a composite personal identity rather than a global UUID key, a versioned address rather than untagged query text, and two methods on `incidentConsole` rather than a separate endpoint. A lost reply requires a later read, not a second write.
- Leave the current query, security and team specs intact where behaviour is identical. Add private data rules to incident-views, people, call-access, change-feed and operator-console. F1 adds no release or configuration floor. Do not combine old timing samples with the new disk.

## Decisions

### D1: Keep the list address as the selection

- **Choice:** Apply the complete applied query, not the name. A changed choice starts at the top and closes panels. Clear retains order and group. Enter on a row still toggles it. Keep the visible address through both authentication transitions.
- **Rejected:** A private ID in the address would break shared links and imply that opening a view grants access. An automatic last view would override incoming links.
- **Reversal cost:** high for distributed links.
- **Important:** yes, user-visible navigation.
- **Chosen by:** user for existing behaviour on item 757, "Yes, at once", "Keep the order", "Keep it through both" and "Opens and closes the row, as today". No change to those decisions.

### D2: Keep one bounded private collection

- **Choice:** Implement the brief's per-person limit, personal identity and account erasure through one SQL step and two viewer writes. Read in the existing incident window. Reuse the current transaction, session checks and generated transport.
- **Rejected:** Synchronized bookmarks need a browser account. Browser storage can expose one person's search to the next at the same machine. A separate list call needs its own freshness, admission, stamp and retry rules. A settings blob requires read-modify-write of unrelated views and cannot constrain names independently.
- **Reversal cost:** medium. A later storage change needs a migration, but no link changes.
- **Important:** no for the implementation under the requested account and ten-view rules. The owner still approves the proposed behaviours below.
- **Chosen by:** agent for implementation only.

### D3: Reuse the existing address codec

- **Choice:** Store one bounded private string. Interpret it only through the supported version's strict local reader before choosing. Send the resulting typed query through today's RPCs. See PV4 through PV7.
- **Rejected:** A stored JSON model can silently ignore newer optional keys. A second parser in the server would have to mirror every future spelling. An opaque string never reaches SQL as a predicate or the router as a destination.
- **Reversal cost:** medium. Retain the decoder for saved formats or mark them unavailable.
- **Important:** no for the internal encoding. The brief already requires fail-closed opening.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| D1 | Selection | Applied address | Private link | High | Yes | User, existing rules |
| D2 | Persistence | Personal rows and existing reads | Browser or settings blob | Medium | No | Agent |
| D3 | Encoding | Strict address round trip | Permissive model | Medium | No | Agent |

### Owner approval required before build

The following are recommendations, not recorded owner decisions. Item 757 settles only the split and previous controls. Approve or amend these together with the drawing and update affected scenarios before apply.

1. Keep the three built-ins, save, removal and ten places. A bookmark can reproduce every result including `mine` and `me`, but it does not put those choices in every console or follow a Correlia account. All incidents resets even grouping and order. Waiting for my teams exposes the difference between membership and admin access. Acknowledged by me recovers the person's current open work. Removal frees a place and removes private text from future reads. Ten bounds clutter and every window. The alternative is built-ins only, losing private cross-device choices.
2. Reserve built-in names, ignore case on duplicate names, allow equal criteria under different names. Mark the first matching name, not the most recently clicked. This keeps save-again then remove as the rename path. The alternative, rejecting duplicate criteria, breaks that path. The old name can stay marked until removal.
3. Confirm removal with Cancel focused. Keep the query and rows even when the name disappears. Undo could collide with a later save or a full account. Switching to All would widen the list. Save the applied query even with drafts, explaining that in the form. Choosing a different view replaces those drafts. The alternative is to block switching until the person clears drafts.
4. Approve the new drawings, including space lost, focus, wording and overflow. Recommend the existing server error on an incompatible window, even unfiltered. A separate degraded mode would leave people guessing whether a missing view had been deleted. This extends the D2 and E error rule to a new case.

## Assumptions

- **A1:** The approved F1 reference set is not available yet. Before group 1 the coordinator must attach the approved path, revision, hashes, states, copy and any accepted exceptions. Compare with the matrix below. No visual implementation or approval by inference. Depends on it: 4.1 and 5.3.

## Carried constraints

- **C1:** Private IDs have meaning only with the authenticated person. Kind: invariant. Destination: doc comment on `S/endpoints/incident_console_endpoint.dart` `removeView`.
- **C2:** Never partially interpret an unfamiliar saved address. Kind: invariant. Destination: doc comment on the saved address reader in `F/incident_query.dart`.

## Storage and calls

Use `correlia_server/schema/0031_incident_view.sql`, registered after step 30 in `S/schema/schema_steps.dart:145`. Add it to `openspec/architecture.md`'s SQL exceptions at apply. `incident_view` needs only person_id uuid referencing person(id), id uuid generated by PostgreSQL `gen_random_uuid()` on insertion, name text and description text, all required. Primary key `(person_id,id)` scopes removals and gives a left-prefix index for reads. Unique index on `(person_id,lower(name))` covers collisions and ordering. Use the database's installed case mapping, not a second browser fold or an extension. Tie ordering by id. Do not promise locale-independent Unicode normalization. Never require case-folding across installation restores with a different locale. Use the original locale.

The composite owner key prevents global lookup and makes random IDs local. [Serverpod models](https://docs.serverpod.dev/concepts/data-and-the-database/models) support scalar IDs, not this key. The server-only option still generates ORM and full schema snapshots. The last managed migration contains 10,590 lines. Size alone is not the reason for the exception. `schema/0027_team_access.sql` already handles composite personal keys. No managed table points back. Do not edit generated migration SQL or add a new migration runner.

Extend `S/endpoints/incident_console_endpoint.dart`, `S/people/sign_in_module.dart:_calls`, `test/support/approved_calls.dart`, the protected e2e inventory and generated clients and test tools. Use `Future<void> saveView(String name, String description)` and `Future<void> removeView(String id)` after the framework Session. Separate methods avoid nullable command fields and ambiguous intent. No caller-supplied person or creation ID. Require login and `People.admit` before business validation. Writes touch personal settings only and do not enter the read-only incident budget. No role shortcut. Use existing `IncidentConsoleException.code`, no new exception class.

Trim the name once, require 1 to 64 Unicode scalars and reject control characters in submitted names, malformed scalars and empty trimmed text. Apply the same control check as `searchFault` before trim. Reject a reserved or existing name by the same SQL lower comparison. Reject a zero-length, control-bearing or overlong UTF-8 envelope before storage. Opaque unsupported descriptions can occupy a place, never open by default. Names and descriptions are caller-supplied text, never HTML, SQL fragments or authenticated facts. Use bound parameters. Return `invalid_view_name`, `invalid_view_description`, `duplicate_view_name` or `view_limit`, in that order. Treat malformed removal IDs like absent ones without casting invalid strings. A repeated delete is harmless.

Use a normal read-committed write transaction. Lock just the active caller's person row by authenticated identity with `FOR UPDATE`, like `People._asAdmin` without the admin set. Recheck the originating live server-side session after lock acquisition, including expiry, using the existing token manager's session lookup with that transaction. Reuse `People.requireLive`'s check with transaction propagation, not a second connection held while waiting for the pool. Do not count this as session use. A prior removal and reinvite reuses the same person ID but revokes that session. Read duplicates and capacity in a subsequent statement under the lock so it sees a previous commit. Insert once or delete by both keys. Use the existing database timeout policy, set local lock timeout to two seconds for this interactive write and map lock timeout after rollback to `view_busy`. A network failure is not a known rollback. Delete by person in `People.remove` beside team membership deletion at lines 148-172. No event, incident mutation, separate lock, cleanup job, retry token or new log of names, queries or IDs. Keep parameter values out of errors and request logs. Ordinary account removal records, if any, do not list views.

Use one immutable `ConsoleSavedView` with String id, name and description. A map by name loses delete identity. `ConsoleIncidentView` already means an incident row. Add nullable `List<ConsoleSavedView>? savedViews` to `ConsoleIncidentSnapshot`. Return a non-null list including `[]` for every snapshot and feed window. Fetch once in `IncidentConsoleReader._view` using `ListScope.parameters` and `person_id=@callerId::uuid`, within the same `IncidentReadSql` transaction. No `ReadScope.reads` shortcut for admins. Never resolve a saved criterion during projection. Neither the active query's two SQL paths nor the ledger, `heldBack`, panel replies, Alerts or wake-ups change. A second device learns an edit on the next successful incident read, usually by the existing ten-second safety check, not by an extra timer.

## Applied criteria and write lifecycle

Use `1:` followed by `incidentAddress(query).toString()` including `/incidents`. Reject any unknown format. Parse the remainder with `Uri` and `readIncidentLink`, require a valid link and exact byte-for-byte reserialization against the original string, not a normalized input. Catch malformed URI errors. Do not navigate to the stored string. Compare typed queries, as in `IncidentFeedController.show`. Make a new format mandatory before changing the meaning of an old spelling. An unsupported view stays named and removable with an explanation. Its criteria never run. Unknown identities in valid links stay active. Present E's Chosen wording until the server resolves them, then E's unavailable wording for hidden or missing values. A removed person can still own a readable incident. A retired rule or past source may still match. No cached label or fallback to a broader search.

Construct the built-ins from `defaultIncidentQuery` and `copyWith`: defaults, `st=open&team=mine&owner=free`, `st=open&owner=me`. Use the real membership predicate at `S/console/incident_console_reader.dart:317-339`, not admin visibility. Equal names by criteria use PV15. No personal selection field, storage for built-ins, query parameter or redirect. Through `F/incident_controls.dart:127-272` reset all drafts to the incoming query even when only order changed, close menus and call the existing `onChoose` once for a different query. Keep `main.dart:127-157,252-254,437-449,896-976` in charge of parsing and history. Reselect is a no-op. No write changes history. Keep IQ6 and SG14 recovery exclusive on invalid links. No action when not holding a compatible accepted window.

Extend `F/console_api.dart` and the existing controller. Read saved choices from its accepted window, not the held row arrangement. Keep one pending write per signed-in list controller. Capture immutable name and applied address or immutable ID, never a menu index. Disable further submissions while pending. A confirmed duplicate, invalid input, full account or busy refusal keeps the draft for correction or cancellation. Refresh capacity on full and duplicate. Do not clear the list to report a write error. On success or transport uncertainty call the existing `pull` queue once, behind a running read. Set checking state before requesting. Only an accepted read that started while checking can finish it. A read already in flight can update the list but cannot settle the write. A subsequent busy read follows the existing read policy. Keep uncertainty visible through read failure with the usual recovery action. Never claim that a matching name proves this write succeeded. Once refreshed, show the current collection and let the person decide. No automatic replay even after reconnect. A committed request can outlive a closed browser.

Keep the pending guard with the controller, not an overlay that can close. Drop dialog drafts and focus callbacks when the visit ends, including Back, navigation, sign-out or access replacement. A changed query does not redirect an outstanding save to the new query. A still-current controller refreshes the then-current list after completion. Ignore all callbacks for a disposed or replaced session. Preserve `_usable`'s generation and stamp checks ahead of compatibility, and the existing refusal and session handling. Do not keep a root navigator dialog over sign-in. Offline retain the last accepted names only with their stale list and age. Disable all view actions while offline or rechecking identity. On reconnection read before enabling. Never expose private data in a hidden return address.

## Controls and binding references

Reuse Flutter's existing menu, choice button, focus traversal, text editing, English ARB, `Semantics`, `Tooltip`, `TextField` and scrollable Material dialog primitives, styled to the approved drawing. A `TabBar` requires a selected index even on unmatched queries. A single `DropdownMenu` does not provide independent removal and confirmation. Prefer one shared chooser body at all widths, without separate mobile state. Use [showDialog](https://api.flutter.dev/flutter/material/showDialog.html) closed traversal and [AlertDialog](https://api.flutter.dev/flutter/material/AlertDialog-class.html) scrolling where they match the approved design. Use standard SDK widgets unchanged. No new package, copied renderer, router or browser storage. Flutter 3.47.9 and Serverpod 4.1.0 remain pinned in mise. No new licensing, advisory or transitive dependency exposure. [Serverpod endpoints](https://docs.serverpod.dev/concepts/endpoints-and-apis/endpoints) and [model compatibility](https://github.com/serverpod/serverpod/blob/4.1.2/packages/serverpod/skills/serverpod-models/SKILL.md#backward-compatibility) support the additive record. Verify against the pinned generator, not the newer documentation alone.

Reference root `/mnt/f/Dev/study/`. Bind the 17 December `correlia-overall-design/final/` only where still current, `correlia-list-controls/` revision 2, `correlia-search-grouping/` T1, `correlia-incident-grouping/`, `correlia-name-filters/` E1/P2 with No team. Preserve the hashes in archived E design lines 159-192 and its upstream references. The current build is `correlia-name-filters-build/` at `4a41a130`, `pictures.sha256` SHA-256 `d6585c8cb34d38bf2e51dd27b2a7f3eb89c5b498be8cf8de83fd75d2fdb9a07b`. Preserve only accepted exceptions in the search-times, incident-grouping and name-filters build `differences.md` files, including real text metrics, cursor at end, unchanged margins at double text, shortened row email, Admin, offline focus, low-menu scrolling, Search incidents and the singular heartbeat sentence. These do not excuse new differences.

F1 references await A1. The requested placement is adjacent to today's controls, with space available above Search, never inside a row. The designer sets exact placement, folds, overflow, action order, copy and styling. Attach the approved result here before build. The following is the existing frame, not permission to redesign it. Every size must expose all three built-ins, current match or none, ten personal choices, save or limit explanation and removal, including when Filters is closed. No view numbers. Keep the other totals.

| Window | Normal list width, rows, name filters | Effective width and names at 200% |
|---|---|---|
| 1440 | 1224, single, line two | 720, line three |
| 1400 | 1184, single, line two | 700, line three |
| 1217 | 1001, two lines, line three | 608.5, Filters |
| 901 | 685, phone, line three | 450.5, Filters |
| 760 | 760, two lines, line three | 380, Filters |
| 680 | 680, phone, line three | 340, Filters |
| 390 | 390, phone, Filters | 195, Filters |
| 320 | 320, phone, Filters | 160, Filters |

Normal rail above 900, menu otherwise. All eight use menu and phone rows at double text. Preserve 44 px phone targets, 4.5:1 text and 3:1 control and focus contrast, visible non-color selection, reduced motion and keyboard access. Tab and reverse Tab reach every action. Use E's opening, arrow, Home, End, Escape and focus return rules for menus. Enter and Space activate buttons, never submit removal on opening. Start Save in the name field, confirmation on Cancel. Trap modal traversal only while open. Keep editing keys local. Announce full names, chosen state, unavailable reason, busy, uncertainty and field errors once, not every live read. Focus a surviving trigger after deletion or fold. Reveal full names by keyboard and touch, not hover alone. Scroll vertically on short screens.

### Deterministic picture set

Use the approved revision of `projects/correlia-personal-views-drawing-list.md` in Mastermind. Sam, Berlin 2026-12-30 15:20, E BASE and the exact saved set in that brief. Capture all of `first waiting mine-empty mine saved text filters edited cleared draft full choose save empty long duplicate saving limit busy confirm removing removed unknown checked offline loading old lost incompatible twins` at 1440×900 and 390×844 light and dark normal. Also `full choose` light normal at 1400×900, 1217×900, 901×800, 760×900, 680×900, 320×700 and light double at all eight. Also `save duplicate confirm` light double at 320×568 and 844×390 and light normal 390×420. This gives 157 base comparisons. For every approved scrolled end or additional changed state include every corresponding manifest image, once per distinct state, size, scale, scroll and theme. Freeze the expanded file list with A1, include explicit aliases and reject omissions. No rejected or today variants. Match dimensions, data, time, focus, theme and scale. Drawing left, build right without rescaling, outside Git. Record hashes, whole visible rows versus E `names-fit`, alignment and contrast. Fix or obtain individual owner acceptance before any walk or PR. A reviewer checks the actual pairs. Record any untested screen reader and request a real phone check during the walk.

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Controls --> Router --> Controller
  Controls --> Controller --> IncidentConsoleEndpoint
  IncidentConsoleEndpoint --> Reader --> ListScope
  IncidentConsoleEndpoint --> People
  People --> PostgreSQL
  Reader --> PostgreSQL
```

T2. Write state

```mermaid
stateDiagram-v2
  Ready --> Editing: save or remove
  Editing --> Ready: cancel
  Editing --> Pending: submit once
  Pending --> Editing: known refusal
  Pending --> Checking: accepted or unknown
  Checking --> Ready: later accepted read
  Checking --> Checking: failed read
  Pending --> Disposed: session replaced
  Checking --> Disposed: session replaced
```

T3. Competing devices

```mermaid
sequenceDiagram
  A->>DB: lock active person and check session
  B->>DB: request same person lock
  A->>DB: insert tenth and commit
  DB-->>B: lock granted
  B->>DB: check session then read ten
  DB-->>B: full, no insert
```

T4. Data boundary

```mermaid
flowchart LR
  Window --> Description --> StrictDecoder
  StrictDecoder -->|exact| AppliedQuery --> ScopedReader
  StrictDecoder -->|other| Unavailable --> Removal
  AppliedQuery --> CanonicalAddress --> PrivateSave
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Private copies | PostgreSQL transaction | Until removal | Explicit delete or account removal | Personal primary key |
| Applied choices | Router | Current history entry | Choice or history | Parsed address |
| Collection and match | Incident controller | Accepted window | New window or session replacement | Database and applied choices, derive match |
| Write and check | Same controller | Submission through fresh read | Refusal or disposal | Server outcome, then observed set |
| Field, focus and confirmation target | Current controls | One visit | Dismiss, navigation or access loss | Draft and immutable ID |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Safe retry | Who sees it |
|---|---|---|---|---|
| Schema | Lock or DDL failure | Roll back, release blocker, restart | Yes | Operator, sanitized step and class |
| Write | Validation or lock refusal | Correct or retry manually | Known rollback only | Caller, field or busy message |
| Transport | Lost response | Check next collection | No automatic retry | Caller, uncertainty message |
| Reader | Missing support or timeout | Existing Error and retry path | Read only | Reader, never false empty |
| Session | Revocation or replacement | Dispose private state and recheck | New session only | Sign-in or existing refusal |
| Codec | Unsupported | Keep removable, never apply | No | Reader, named unavailable view |

## Resource Bounds (FULL)

| Work | Bound | At bound | Timeout | At 10x or 100x |
|---|---|---|---|---|
| Storage | Ten rows per person | Refuse new name | Write lock above | 20,000 people can have 200,000 rows, 2 or 20 million at scale. No global collection read |
| Window | Ten descriptions of 4096 bytes plus 64 scalars and UUID each | No paging or truncation | Existing two seconds and two incident readers per process | Same personal index range. More traffic and possible busy replies |
| Client | One write and one coalesced check per controller | No submission queue | Existing client transport failure | Independent devices serialize at their person, not globally |
| UI | Three built-ins, ten saved and one form | Scroll and explain limit | No draft timer | Unchanged |

The 4096 byte bound covers two worst-case 128-scalar UTF-8 percent-encoded terms (3072 ASCII bytes together), two exact IDs, rule and normalized times plus syntax. Measure actual serialized bytes including JSON escaping. Canonical addresses are ASCII. Names can still need escaping. A full account adds up to 40 KiB of descriptions alone per answer. At six quiet reads a minute that is 240 KiB per minute per full account before framing. No new timer or history join. More bytes and an extra statement may extend the two busy slots. No claim about throughput and no load run in F1. Measure read work, payload and restored upgrade in group 5. The existing E contention remains a risk.

## Flow & State Gaps (FULL)

No local optimistic insert. Deletion by immutable personal ID survives concurrent name reuse. A save never changes if the person edits the list elsewhere. A lost request can commit after the first check. State only what that read observed. A later read reconciles it. A second explicit attempt may get duplicate. Ordinary live reads update choices even while incident movements wait. Preserve confirmation target by ID. If it has vanished, a confirmed delete still does nothing. Discard pending state on browser restart. The next list is authoritative.

### Upgrade and rollback

Before any compile or large database work run `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. On exit 1 wait. Check `free -m` before compiling. Run one Flutter process, a few targeted test files and only headless browsers. Use a private embedded cluster on free ports with invented data and file logs. Never touch another Postgres, existing Compose data or the reference folders. Remove only this run's scratch files and private cluster after shutdown. No timing gates in CI.

Stop all old processes, take and test an offline backup including schema versions, people and views. Run normal managed migrations then SQL steps on one upgraded server. Wait for readiness before other upgraded roles, then reload the console. No backfill. The FK takes a SHARE ROW EXCLUSIVE lock on the referenced person table during creation, conflicting with writers. Check the [PostgreSQL 16 lock table](https://www.postgresql.org/docs/16/explicit-locking.html) and [foreign key rules](https://www.postgresql.org/docs/16/sql-createtable.html). Rehearse with synthetic restored step 30 data and an actual held person writer, inspect the waiting lock, then release and record time and row preservation. Keep `defaultSchemaLockTimeout` at 30 seconds. Inject a short lock budget only for the blocked test. Never kill another session. Older backups can restore deleted private queries. Protect and expire backups as account data. Never print their contents in evidence.

Old clients omit the new calls and ignore the nullable addition. New consoles require the collection in every incident window, including default and empty. Check support on each reply, not on a preflight. Missing methods fail without fallback or a replay. Existing access checks win. Old processes cannot erase views on account removal, so mixed writers are unsupported even though old clients can read the upgraded API. On rollback stop everything and restore matching pre-upgrade data, binaries and console. Explain loss of all intervening writes. Do not down-migrate, run old writers against new data or remove address terms. Existing E links still work on E.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Reconsider when |
|---|---|---|---|
| Personal table, FK, two keys and existing row lock | Yes | Atomic quota, erase and stale delete identity | Different account lifecycle |
| One record, optional window field and two methods | Yes | Typed private copies and exact support signal | Demonstrated cost of whole collection |
| Versioned canonical address and strict check | Yes | Unknown criteria could widen results | New format needs its own decoder |
| Pending guard and post-write pull | Yes | Double submission and late read races | Existing controller gains equivalent support |
| Separate endpoint, new poll, cache, event, retry log, alias, undo or global view ID | No | No requirement beyond existing queue and fresh read | Changed scope or measured failure |

## Risks / Trade-offs

The view control takes height from rows, especially at 901 and on phones where expanded Filters can already leave zero complete rows. Overflow adds steps. A long personal name can misdescribe a valid query. Keep applied filters visible. Duplicate criteria can select an earlier name. A second device can show an old set until its next read. Every window now carries private text, old servers give Error even for defaults and installation requires downtime. Use the new server first and treat backups like account data.

### Size and review boundary

Count additions plus deletions including YAML, ARB, browser drivers and guides. E against its first parent cost 1,987 product, 2,717 tests and 98 guides versus 1,435, 1,815 and 70. Of its 1,482 excess lines, 552 were code, 902 tests and 28 guides. Flutter alone changed 1,671 product lines including 1,286 in controls and 254 in lookup. Flutter tests changed 1,410, database tests 656, e2e 478 and other tests 173. The plan's 515 control test lines missed much of the keyboard, fold and async coverage. C went 3,590 to 4,226, D1 3,485 to 4,851 and D2 2,595 to 2,731. Do not project E's ratio onto only server work.

| Group | Code | Tests | Guides | Basis |
|---|---:|---:|---:|---|
| 1 | 105 | 300 | 25 | Step, erasure, upgrade fixture |
| 2 | 315 | 590 | 25 | Lock, writes, call inventory, projection |
| 3 | 270 | 440 | 0 | Address helpers, adapter, session and queue |
| 4 | 700 | 500 | 20 | One responsive control, dialogs, English, widgets |
| 5 | 0 | 120 | 20 | Existing browser journey, measurements and release note |
| Total | 1390 | 1950 | 90 | 3430 hand-written |

One PR, 15 tasks, five groups, five specs including one new. Allow 1,050 generated lines for one record pair, dispatch, helpers and messages. Allow 930 planning, review and evidence lines including archive copies. At 40/30/100 bytes per hand/generated/planning line and 50% context, 393 kB and 151k review tokens at three bytes each plus 20k context. Only 570 hand lines remain. Avoid E's second search and focus machinery. Cut custom overflow first in favour of one standard chooser at every width, subject to owner approval if the drawing changes. Then ask about built-ins alone rather than weaken lifecycle or tests. Recount each group, escalate a projection above 3,700 and stop before 4,000, 20 tasks, eight groups, three new specs, 1 MB or 250k tokens are exceeded.

Reviewers name concrete steps that break the brief, harm a caller in today's installation or regress main. Ask what can be deleted. List other findings once. No new machinery to fix findings without owner direction. Round two checks fixes and their effects. Stop on unresolved blockers. No build before the coordinator's review and owner approval.

## ADRs

- **In force, constraining this change:** 0017, 0039, 0046, 0048, 0055, 0057 and 0058. Extend the existing composite identity convention in the architecture index.
- **To record during apply:** none. No new schema mechanism or access policy.

### Archive length check

Manually counted the only MODIFIED body, Exact access list, between its heading and first scenario after trimming: 458 characters, below 500. Repeat on amendment. Strict change validation alone misses this archive check.

## Open Questions

A1 awaits the designer and owner. The coordinator owns the independent review record. The owner decides the four recommendations above and whether to build. No prior approval applies.
