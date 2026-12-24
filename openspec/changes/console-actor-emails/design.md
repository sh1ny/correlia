# Design

## Triage

TIER: FULL

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | PostgreSQL, the incident reader and Flutter share the projection below. |
| T2 State | No | The lookup lasts one read. No new persistent state or state machine. |
| T3 Concurrency | Yes | Removal and incident writes can race a live read. |
| T4 Boundaries | Yes | Three console reply strings change meaning. |
| T5 Volume | No | The additional work has a page limit, even with more people. |
| T6 Risk | Yes | A reader learns another person's email. |

## Context

Draft for review, not permission to build. The two questions in [proposal.md](proposal.md) are **Important: yes** because they change what people learn about others. Neither has a chosen answer. The estimates use the recommendations. Claude supplies the drawing. The coordinator records the reference and gets the owner's answers before the build.

Paths below use `S` for `correlia_server/lib/src`, `F` for `correlia_flutter/lib/src` and `R` for `S/console/incident_console_reader.dart`, all at `ea2e6d72`.

### Which identity survives

`S/pipeline/operator_runtime.dart:49-61` takes the actor from the admitted operator or admin. `S/incident/incident_writer.dart:455-456,473,496,566-571,644-652` stores the owner and acknowledgement together, clears them together, and records the closer, note author and activity. A merge closes the source (`S/incident/incident_operator_writer.dart:262-269`). The receipt key and private note reads use the original reference (`S/incident/incident_operator_repository.dart:152-168,275-278`). Do not change any of these paths.

`S/models/person.spy.yaml:1-13` keeps a stable person ID, unique module user, unique email, role and active flag. `S/people/people.dart:83-113,128-171,193-212` deactivates the row, removes pending codes and revokes sessions. It does not erase the address, role or either ID. An invite trims and lowercases the address (`S/people/sign_in_runtime.dart:55-63`). The same address restores that row with the newly specified role, not the old sessions. An unseen address creates a new user and person. An already active address is refused. There is no email edit among the three admin methods (`S/endpoints/people_endpoint.dart:15-31`). Current means the address on the matching row in this read. No rename, alias or historical mailbox service.

`S/endpoints/me_endpoint.dart:14-21` returns only the caller's own ID, role and email. The viewer can read both lists but cannot read private notes, manage people or fetch profiles (`openspec/specs/call-access/spec.md:9-24`, `docs/sign-in.md:131-149`). The recommendations expose the actor's address and removal state, not their role, sign-in identity or other invitees. The server would disclose these labels to a direct authenticated API caller as well as a browser. If the owner excludes viewers, revise the server projection and role tests first. Hiding text in Flutter would still disclose it.

### Calls and places on screen

`F/console_api.dart:47-82` routes these reads. `S/endpoints/incident_console_endpoint.dart:10-75` requires login and calls `People.admit` before each read. Keep local, readiness, role and session checks unchanged (`S/people/people.dart:12-42`, `S/people/sign_in_runtime.dart:17-31`).

| Call | Actor content |
|---|---|
| `incidentConsole.snapshot()` | `rows` contains the current window. `owner` comes from `owner_ref`, `closedBy` from `closed_by`, `splitBy` from the child's version-one `split_opened` activity. See R:39-42,188-217,314-335. |
| `incidentConsole.feed(cursor, limit)` | `window.rows` and `updates` reuse the same current views, including changed incidents outside the window. `entries` carries kind, incident, version, time and optional peer, never an actor. It is not a displayed activity timeline. See R:51-98,183-188,238-257 and `S/models/console_incident_change.spy.yaml:1-7`. |
| `incidentConsole.members` and `refresh` | Members, paging data and relationships, no actor. The expansion takes its people from the list row. See `S/models/console_incident_members.spy.yaml:1-8`, `console_incident_member_refresh.spy.yaml:1-4` and `console_incident_relation.spy.yaml:1-7` in that directory. |
| `alertConsole.snapshot`, `feed`, `wakeUps` | No incident actor. Alert activity has no actor field and wake-ups have no fields (`S/models/feed_entry.spy.yaml:1-8`, `feed_wake_up.spy.yaml:1-2`). |
| `incidentOperator.listNotes` | Returns authors as IDs or old machine names to operators and admins only. No console call or notes screen (`S/models/incident_operator_note.spy.yaml:1-6`, `docs/console-feed.md:84-90`). Mutations return results, not incident views. No change. |

The approved starting point is Layout A, `correlia-console/directions/A.html`, states INC11, INC12, INC14, INC15, INC16, INC17 and INC62. The recorded approvals and breakpoint changes are in `openspec/changes/archive/2026-12-16-read-only-incident-console/approval.md:1-8,43-51`, merged in `350ec13b`. The original drawings use machine names. They do not decide how to show email. The current header includes the signed-in reader, not the actor (`correlia_flutter/lib/main.dart:452-459`).

The following are existing constraints, not design choices. Widths are logical pixels at normal text size with 1,440 and 390 available. `F/console_foundation.dart:214-218`, `F/console_glyph.dart:30-38` and `F/incident_widgets.dart:318-415,485-490,719-737,1056-1065,1087-1111,1505-1541` give the arithmetic.

| Place and states | Desktop space today | Phone space today | Long text today |
|---|---|---|---|
| Acknowledged by in every owned row, open or ended, folded or expanded. The same row pins at 700 and above (`F/incident_list_page.dart:817-845`). | 152 including a 16 icon and 7 gap, leaving 129. At 1,101 to 1,439 the text has 119. At 1,001 to 1,100 it has 93. At 700 to 1,000 it shares the count column on a separate line with 146 and no icon. | Six elevenths of the width after two 16 margins and an 8 gap, about 191 including the icon and gap, about 168 for text. | One line with ellipsis. Enlarged text lifts the cap and stacks the phone count. The row button's accessible name has the whole owner (`F/incident_widgets.dart:457-478`). |
| Expanded Acknowledged by, plus time when known (`F/incident_widgets.dart:1473-1482`). | 420 less 132 for the label, leaving 288. | 358 below the label. | Wraps without a line cap. Unowned rows keep Not acknowledged, Nobody yet or Nobody as applicable. |
| Expanded Status: manual close, merged source after its destination, or open split child after its origin. See `F/incident_words.dart:77-109,129-146`. | 1,440 less 60 and 24 margins, 420 timing column, 48 gap and 92 label, leaving 796 for the sentence. | 358 below the label. | The whole sentence wraps, including time and known counts. Linked and unavailable peers use rich and plain text respectively (`F/incident_widgets.dart:1572-1639`). |

At 700 to 1,239 both facts use one column, with 58 and 24 margins and a 132 label. At 1,240 the facts split independently of the 1,440 row change. Closed, merged or resolved children use the ended explanation. Related, a merge receiver, the original side of a split, manual links and member rows add no actor (`F/incident_widgets.dart:1431-1469,1544-1564`). Test different owner and closer, long and similar addresses, removed, machine, missing and unknown actors, linked and absent peers, live replacement, frozen and disconnected rows. The new approved reference must name the file and revision or content hashes. All visual choices and wording await that reference.

## Decisions

### D1: Read all named people once in the existing transaction

- **Choice:** In `R:_view`, use the selected crossed rows, not all activity or a list of people. Collect distinct person UUIDs from the three source fields while walking `rowMaps`. Resolve a splitter only for an open split child. Keep the existing reference on an ended child, even if the same person owns another row in the batch. Skip an empty set. Use one bound `SELECT id::text, email, active FROM person WHERE id = ANY(@ids::text[]::uuid[])` via the same `IncidentReadSql.query`. Build a map for this read keyed by the complete canonical reference. `_project` uses the match or the original value. Never serialize the map.
- **Rejected:** A client lookup would require a new permission and disclose an arbitrary account lookup. Three joins repeat the mixed text and UUID conversion in SQL. Per-row reads consume the shared deadline. No cache invalidation or new call is needed.
- **Reversal cost:** low. The batch is private to the reader.
- **Important:** no, implements the requested page bound within the existing reader.
- **Chosen by:** agent.

Use the installed `uuid` package's `Uuid.isValidUUIDFormat` on the suffix after the exact `person:` prefix. Only accept canonical lowercase, dashed text. Compare the complete key exactly, never normalize a bad reference to somebody's ID. A bare UUID can be a machine name (`docs/adr/0047-signed-in-operators.md:26-38`). No match, including malformed text, keeps the original reference. Null stays null. A database failure is not a missing person.

The existing Serverpod 4.1.0 and PostgreSQL stack already binds arrays in this transaction (`R:214-228`, `S/console/incident_read_budget.dart:117-133`, `package:serverpod_database/src/query_parameters.dart:2-23`). `PersonRow.db.find` with `inSet` can read people but does not use this private statement budget or project just these columns. `uuid` 4.6.0 checks the dashed shape (`package:uuid/validation.dart:72-92`). Both are pinned in `correlia_server/pubspec.yaml:23-28`. No package or setting knows Correlia's mixed actor convention. Keep the existing dependencies unchanged, with no new license, advisory or transitive dependency to accept.

### D2: Keep one display value at each existing site

- **Choice:** Apply S1 inside the console projection. Use the existing nullable display strings (`S/models/console_incident_view.spy.yaml:12-30`). Return the email for an active match. For an inactive match use the owner's answer and approved wording. Treat the result as text only. Never parse an email or a removal label to decide access, match identity or submit a write. No change to a request. Flutter uses the same value in visible and accessible text. Make only the screen changes Claude's approved reference requires.
- **Rejected:** Parallel ID, email and status fields or a second people map on the wire would require a client change and a second fallback rule. The current reader has no action that consumes these strings as keys (`F/console_api.dart:24-44`, `F/incident_widgets.dart:457-478,1473-1482`, `F/incident_words.dart:77-146`). Callers outside this repo that rely on the current text must heed the compatibility notice in the proposal.
- **Reversal cost:** low for this paired client and server. An old server still supplies references, an old client displays the new strings.
- **Important:** no for the transport implementation. S1 and the pending disclosure answers govern the displayed content.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Current email in existing places | Rewrite or directory | low | yes | user |
| D1 | Resolution | One bounded batch | Per-row reads or client lookup | low | no | agent |
| D2 | Transport | Existing display strings | Parallel fields | low | no | agent |

## Assumptions

None. The recommendations in the proposal are pending owner choices, not assumptions of approval.

## Carried constraints

- C1. Invariant: actor addresses are for approved, signed-in incident reads only. IDs remain authoritative in writes and records. Destination: ADR 0049, or the next free number at apply.
- C2. Invariant: match only an exact person reference and keep unknown references and old machines. Destination: `spec: specs/change-feed/spec.md → Requirement: Resolve people only for signed-in incident views`.

## Diagrams (FULL)

T1. Components.

```mermaid
flowchart LR
  Flutter --> IncidentConsoleEndpoint --> IncidentConsoleReader --> PostgreSQL
```

T3. Removal between reads.

```mermaid
sequenceDiagram
  participant UI as Signed-in reader
  participant API as Incident reader
  participant DB as PostgreSQL
  UI->>API: Snapshot or feed
  API->>DB: Begin one repeatable read
  Note over DB: Admin commits removal after this view starts
  DB-->>API: Incidents and people in the original view
  API-->>UI: Original labels
  UI->>API: Next pull, even without activity
  API->>DB: Read a new view
  API-->>UI: Labels reflect removal
```

T4. Data boundaries.

```mermaid
flowchart LR
  Session --> Writer --> Records[Stored actor IDs]
  Records --> Projection
  Person[Person row] --> Projection
  Projection --> Views[Admitted snapshot and feed views]
  Records --> Summaries[Feed entries without actors]
```

## State & Ownership (FULL)

| State | Owner | Lifetime and refresh | Authority |
|---|---|---|---|
| Person | People service | Retained across removal and reinvite | `person`, `openspec/architecture.md:121` |
| Attribution | Incident writers | Existing lifecycle and retained activity | Stored references, never labels |
| UUID set and results | Reader | Discard on reply or failure | Same database snapshot |
| Displayed labels | Incident controller and its derived page | Replace with each current read. Clear on session loss. | Last successful window, not per-entry history |

## Failure & Visibility (FULL)

| Component | Failure and recovery | Retry and visibility |
|---|---|---|
| Admission | Refuse before data. Keep the signed-out state empty. | No automatic retry of denial. The reader sees sign-in or refusal (`correlia_flutter/lib/main.dart:233-257,332-346`). |
| Reader | Missing key preserves text. Failed SQL or deadline returns no partial page. A stopped process loses only this read. | Safe to read again. Use existing busy and sanitized failure behavior (`S/console/incident_read_budget.dart:24-39,69-89`). |
| Flutter | Disconnection keeps the last view and shows the connection state. Reconnect or cursor rejection gets a snapshot. | Existing retry only. Discard old session completions (`F/incident_feed_controller.dart:365-388,427-460,771-801`). |

## Resource Bounds (FULL)

| Work | Bound and response at the limit | At 10x or 100x |
|---|---|---|
| Page and map | 500 window rows plus at most 1,000 changed IDs, 200 requested by Flutter. At most 4,500 candidate references before deduplication. No unbounded invitation list. R:10-12,65-98,183-188 and `S/endpoints/incident_console_endpoint.dart:25-40`. | Same cap. Older incidents stay out of the window, more activity pages by cursor. Keep the UUID column indexable. |
| Transfer | At most three label slots per serialized view and 254 ASCII characters per email plus the approved removal indication (`S/people/sign_in_runtime.dart:51-63`). No address in entries or wake-ups. | Same caps, including duplicates between window and updates. |
| Read | Two admitted reads per API process, two seconds total including connection and statements. No new queue or timeout (`S/console/incident_read_budget.dart:7-8,21-40,102-133`). | Busy or failed read, not partial results. Check work counts, not a wall-clock assertion. |

## Flow & State Gaps (FULL)

A removal writes no incident activity. A visible current row reflects it on the next successful snapshot or feed whose database view starts after commit. The controller pulls on wake-ups and has a ten-second safety pull, not a ten-second delivery guarantee (`F/incident_feed_controller.dart:112,273-283,365-388`). `_acceptView` replaces the row even at equal version while order waits. `_different` controls tint, not replacement (`F/incident_list_page.dart:191-234,256-262`). A held row outside the window or a frozen expansion can keep its last facts until current again or discarded. Member refresh alone cannot change them. This is separate from revoking the reader's own access under ADR 0048.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason and reconsideration |
|---|---|---|
| Exact match and one batch | Yes | An old bare UUID can collide and bad casts can fail a page. A full window must not issue hundreds of queries. |
| People endpoint, cache, extra wake-up or new retry | No | Current windows already refresh. Reconsider only for a separately approved freshness or directory requirement. |
| Email storage or client actor selection | No | Both contradict the attribution contract. |

## Risks / Trade-offs

- An address can identify a former colleague or a reassigned mailbox. The owner chooses disclosure. The label is not proof of identity. ADR 0046:44-49 describes unwanted code requests.
- Keep resolved values out of errors, log parameters, telemetry, browser storage, exports, outputs and the demo. Return labels only on successful incident views. The SQL session already disables logging (`S/console/incident_read_budget.dart:48-68`). Never log rows or complete replies. The demo reads replay actor IDs directly (`correlia_server/tool/demo/private_database.dart:62`, `enrichment_demo.dart:458-461`), not this projection. No changes to those callers.
- The production-mode lane may also touch the ADR number, `openspec/architecture.md`, `docs/sign-in.md`, `docs/console-feed.md` and incident access tests. Reconcile those paths without changing admission. No expected overlap with the evaluation README or `drive.py`.

## ADRs

- In force: 0009 as amended, 0046 for identity, 0047 for attribution and 0048 for admission and revocation. None is superseded.
- During apply: record the approved disclosure boundary in the next free ADR and update the architecture index and API description. Do not edit accepted ADRs.
