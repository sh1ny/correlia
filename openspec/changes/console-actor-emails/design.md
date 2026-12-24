# Design

## Triage

TIER: FULL

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | PostgreSQL, the incident reader and Flutter share the projection below. |
| T2 State | No | The joins add no persistent state or state machine. |
| T3 Concurrency | Yes | Removal and incident writes can race a live read. |
| T4 Boundaries | Yes | Three reply strings change meaning and gain separate removal flags. |
| T5 Volume | No | The page stays bounded. Join cost also depends on the number of people. |
| T6 Risk | Yes | A reader learns another person's email. |

## Context

On 2026-12-24 the owner approved the drawing, plan and build on item 636 and added the first-admin cursor fix. [S2 to S5](proposal.md#decision-making) record the answers. These decisions came after the last design review. See [review.md](review.md) for its scope.

Paths below use `S` for `correlia_server/lib/src`, `F` for `correlia_flutter/lib/src` and `R` for `S/console/incident_console_reader.dart`, all at `ea2e6d72`.

### Which identity survives

`S/pipeline/operator_runtime.dart:49-61` takes the actor from the admitted operator or admin. `S/incident/incident_writer.dart:455-456,473,496,566-571,644-652` stores the owner and acknowledgement together, clears them together, and records the closer, note author and activity. A merge closes the source (`S/incident/incident_operator_writer.dart:262-269`). The receipt key and private note reads use the original reference (`S/incident/incident_operator_repository.dart:152-168,275-278`). Do not change any of these paths.

`S/models/person.spy.yaml:1-13` keeps a stable person ID, unique module user, unique email, role and active flag. `S/people/people.dart:83-113,128-171,193-212` deactivates the row, removes pending codes and revokes sessions. It does not erase the address, role or either ID. An invite trims and lowercases the address (`S/people/sign_in_runtime.dart:55-63`). The same address restores that row with the newly specified role, not the old sessions. An unseen address creates a new user and person. An already active address is refused. There is no email edit among the three admin methods (`S/endpoints/people_endpoint.dart:15-31`). Current means the address on the matching row in this read. No rename, alias or historical mailbox service.

`S/endpoints/me_endpoint.dart:14-21` returns only the caller's own ID, role and email. The viewer can read both lists but cannot read private notes, manage people or fetch profiles (`openspec/specs/call-access/spec.md:9-24`, `docs/sign-in.md:131-149`). All admitted roles receive the actor's address and removal state, not their role, sign-in identity or other invitees. Direct API callers get the same facts as the browser.

### Calls and places on screen

`F/console_api.dart:47-82` routes these reads. `S/endpoints/incident_console_endpoint.dart:10-75` requires login and calls `People.admit` before each read. Keep local, readiness, role and session checks unchanged (`S/people/people.dart:12-42`, `S/people/sign_in_runtime.dart:17-31`).

| Call | Actor content |
|---|---|
| `incidentConsole.snapshot()` | `rows` contains the current window. `owner` comes from `owner_ref`, `closedBy` from `closed_by`, `splitBy` from the child's version-one `split_opened` activity. See R:39-42,188-217,314-335. |
| `incidentConsole.feed(cursor, limit)` | `window.rows` and `updates` reuse the same current views, including changed incidents outside the window. `entries` carries kind, incident, version, time and optional peer, never an actor. It is not a displayed activity timeline. See R:51-98,183-188,238-257 and `S/models/console_incident_change.spy.yaml:1-7`. |
| `incidentConsole.members` and `refresh` | Members, paging data and relationships, no actor. The expansion takes its people from the list row. See `S/models/console_incident_members.spy.yaml:1-8`, `console_incident_member_refresh.spy.yaml:1-4` and `console_incident_relation.spy.yaml:1-7` in that directory. |
| `alertConsole.snapshot`, `feed`, `wakeUps` | No incident actor. Alert activity has no actor field and wake-ups have no fields (`S/models/feed_entry.spy.yaml:1-8`, `feed_wake_up.spy.yaml:1-2`). |
| `incidentOperator.listNotes` | Returns authors as IDs or old machine names to operators and admins only. No console call or notes screen (`S/models/incident_operator_note.spy.yaml:1-6`, `docs/console-feed.md:84-90`). Mutations return results, not incident views. No change. |

The starting point is Layout A, `correlia-console/directions/A.html`, states INC11, INC12, INC14, INC15, INC16, INC17 and INC62 (`openspec/changes/archive/2026-12-16-read-only-incident-console/approval.md:1-8,43-51`, `350ec13b`). The header names the reader, not the actor (`correlia_flutter/lib/main.dart:452-459`).

The following are existing constraints, not design choices. Widths are logical pixels at normal text size with 1,440 and 390 available. `F/console_foundation.dart:214-218`, `F/console_glyph.dart:30-38` and `F/incident_widgets.dart:318-415,485-490,719-737,1056-1065,1087-1111,1505-1541` give the arithmetic.

| Place and states | Desktop space today | Phone space today | Long text today |
|---|---|---|---|
| Acknowledged by in every owned row, open or ended, folded or expanded. The same row pins at 700 and above (`F/incident_list_page.dart:817-845`). | 152 including a 16 icon and 7 gap, leaving 129. At 1,101 to 1,439 the text has 119. At 1,001 to 1,100 it has 93. At 700 to 1,000 it shares the count column on a separate line with 146 and no icon. | Six elevenths of the width after two 16 margins and an 8 gap, about 191 including the icon and gap, about 168 for text. | One line with ellipsis. Enlarged text lifts the cap and stacks the phone count. The row button's accessible name has the whole owner (`F/incident_widgets.dart:457-478`). |
| Expanded Acknowledged by, plus time when known (`F/incident_widgets.dart:1473-1482`). | 420 less 132 for the label, leaving 288. | 358 below the label. | Wraps without a line cap. Unowned rows keep Not acknowledged, Nobody yet or Nobody as applicable. |
| Expanded Status: manual close, merged source after its destination, or open split child after its origin. See `F/incident_words.dart:77-109,129-146`. | 1,440 less 60 and 24 margins, 420 timing column, 48 gap and 92 label, leaving 796 for the sentence. | 358 below the label. | The whole sentence wraps, including time and known counts. Linked and unavailable peers use rich and plain text respectively (`F/incident_widgets.dart:1572-1639`). |

At 700 to 1,239 both facts use one column, with 58 and 24 margins and a 132 label. Closed, merged or resolved children use the ended explanation. Related, a merge receiver, the original side of a split, manual links and member rows add no actor (`F/incident_widgets.dart:1431-1469,1544-1564`).

### Drawing reference

The owner approved Claude's `/mnt/f/Dev/study/correlia-actor-emails/` on 2026-12-24, item 636. Drawn against `d9494bfc`. Start with `notes.md` and `overview.png`. The look and wording of all 14 chosen states bind the build, including placement, spacing, sizes, colours, type, icons and marks. Exclude the rejected `alternative.html` and the old `?people=ids` views.

The coordinator chose today's one-line ellipsis over a custom cut. Approval includes the ambiguity in `similar.html`. Do not measure addresses, compare rows or add a tooltip. Enlarged text still wraps. Opening by click, tap, Enter or Space shows the full address. Keep both new texts in `F/incident_words.dart`. In `IncidentRow` let the muted 13 px second line wrap, align the existing icon with the address and keep the 700 to 1,000 layout icon-free. The drawing shows removed rows at 45, 56, 67 and 148 px for widths 1,440, 1,050, 820 and 390. These are comparison sizes, not fixed heights. See AE11 for the correction to the reading-position assumption in the notes.

SHA-256 from `notes.md`, relative to that folder:

```text
f92b127ac9ac3c4668759cfe473e8af7520381d4a52b232224bb12bda4771430  index.html
b8a02626e2e8a97bcf3863e54e25839831af664bfd8fbe2abbf03512042b0184  states/alternative.html
0accbbe20acd9f5f84b020196dacb6ff1bc259be7321007307e56c8bd20c990b  states/closed.html
5df05abb0b0a92c45ba1e7e638d25449c52761dcd457fe2c9fa73778694e51c9  states/list.html
c68b766649899772a2176df0be7c80e8b886ba46b2ec447d489ae1cecf41294a  states/longest.html
d068fe78469aef00b3b66a745fd07f5d919d3b4a402a180b32bcbd2d62b3bd17  states/machine.html
12f0182bb36fd832a1f539d19ee775d38497b7a26c318bd8f228a018868bec95  states/merged.html
473a00443d8a8761e93b8c15629e04dcca71ac171cb03b6b433b42556217e23e  states/no-actor.html
7a28c6ad2d0580fa40f5bd9985a8b0161f413e9a75a6572d2b45df270397211a  states/nobody.html
8db4cfd15bf6c8a4702a9b0a8e6679f1467bb1c36284c515b90e323c6259ae47  states/removed-closed.html
ba2fa0256d5ad36edf18139ee3e5bf87eb778afe6ef8329a5ae14aee198eaab6  states/removed-merged.html
500c353291469ab1803065d0be33ade4dd7a46974d043a9efc0664dd4e6b71bc  states/removed-split.html
39d90237f3042125d6e8fe92c7ff91c046a6dee99bc33371b484b5a4b164191f  states/removed.html
697581909cea20eccafc637232762b6dc5d7e9c5ae66b84258ce29a3005a422d  states/similar.html
7a65c7b5f694ffa777917c136106aeb1319a6f5084818b44cdaadcf73af409a3  states/split.html
a7c2c293ad30ab8b6706f8f0ed2bce151764c706d3f7b13f124f44ad8137e0f1  states/unknown.html
e42cf114b5f0686580ba0fd12c33b45b732c95f70b94f5c71de5b316cf12160e  assets/app.css
93674326ee6ee4b3cf51d3e6205c959f624677dc9dd58bcb1a1a0c9eae14b08a  assets/app.js
16f6f9f82f8f6dd64a1d79d21042616a7c99337b8b425eff8e48d30f528e3edf  assets/data.js
aca6a428580965d2297d1b718042dd427c2a9443ece3b0d02d758e161e0c4030  assets/fonts/AtkinsonHyperlegibleNext-OFL.txt
5a455d1cfa099b601ab70751bb9673e8fe1854dc4500c80e1a220d0d75e31745  assets/fonts/AtkinsonHyperlegibleNext.ttf
```

## Decisions

### D1: Join the named people in the existing query

- **Choice:** In `R:_view`, add three left joins to the existing query that reads the selected crossed rows. Join `person` once each for `i.owner_ref`, `i.closed_by` and `split.actor_ref`, on `'person:' || person.id::text` being equal to the stored reference. The splitter join also requires `i.status = 'open'`. Select `COALESCE(person.email, <stored reference>)` for the text and `person.active IS FALSE` for the flag. `_project` copies the three strings and the three flags.
- **Rejected:** A second query needs Dart code to parse references, a map and a test that counts queries. A client lookup would require a new permission and disclose an arbitrary account lookup. Per-row reads consume the shared deadline.
- **Reversal cost:** low. The joins are private to the reader.
- **Important:** no, the existing query already selects all three references.
- **Chosen by:** agent.

The join compares complete text and never converts a stored reference to a UUID. PostgreSQL writes a UUID in lowercase with dashes, so an uppercase, malformed or unknown reference and a bare UUID match nobody and stay as they are. A missing reference stays null. A person's ID is the primary key, so the joins cannot add rows.

Place the joins after `split ON true` and before `WHERE` at R:211-215. The references are nullable text (`correlia_server/schema/0023_incidents.sql:29,50` and `0002_activity.sql:10`). The UUID key, email and active flag are non-null (`correlia_server/migrations/20261222021726623-people-and-sign-in/migration.sql:50-56`). Existing PostgreSQL and Serverpod support this directly. No new dependency.

### D2: Send the address and removal separately

- **Choice:** Pair `owner`, `closedBy` and `splitBy` with `ownerRemoved`, `closedByRemoved` and `splitByRemoved` in `S/models/console_incident_view.spy.yaml`. Each new field is `bool, default=false`. No table. Generate both models. Flutter owns the wording in AE8 to AE10.
- **Rejected:** A single string hides removal when cut. Parsing it in Flutter risks misidentifying a machine. Each actor can differ, so one flag for the incident is insufficient. Three booleans need no new type, people map or second ID.
- **Reversal cost:** low. Old clients read the strings and ignore extra keys, so they cannot indicate removal. New clients reading old replies show stored references without a notice. Neither direction breaks decoding. Consumers relying on IDs must heed the proposal.
- **Important:** no for transport. S3 and S4 govern disclosure.
- **Chosen by:** agent.

| Stored actor at this site | String in the reply | Paired flag |
|---|---|---|
| Active person | Current email alone | false |
| Removed person | Retained email alone | true |
| Machine, unmatched or malformed ID, or splitter on an ended child | Original text | false |
| Missing actor | null (key omitted) | false |

Only the admitted server read sets these facts. Never use them for identity, authorization or writes. Serverpod 4.1 generates a nullable constructor input and defaults missing JSON keys to false for this declaration (`correlation_group_part_preview.spy.yaml` and both generated `correlation_group_part_preview.dart:17-43`). The current `ConsoleIncidentView.fromJson` reads named keys only. Neither request models nor stored records change.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Current email in existing places | Rewrite or directory | low | yes | user |
| S2 | Drawing, plan and build | Approved, existing cut | Custom cut | low | yes | user |
| S3 | Removed person | Address and notice | Icon or address alone | high | yes | user |
| S4 | Readers | Every signed-in role | IDs for viewers | high | yes | user |
| S5 | First-admin refusal | Fix token focus here | Leave focus on email | low | yes | user |
| D1 | Resolution | Three joins in the existing query | Second query or client lookup | low | no | agent |
| D2 | Transport | Display strings and three independent flags | Combined text or a shared flag | low | no | agent |

## Assumptions

A1, task 3.1 only. After submission the email field regains focus when the button is disabled. On refusal it competes with the token as both fields leave read-only mode. Design review round 3 reproduced this in Chromium, Firefox and WebKit. Dropping focus when the request starts removes the competition, and the existing post-frame request in `F/sign_in_pages.dart:108-145` then focuses an editable token field. Focusing the token before the rebuild leaves its browser input read-only. Stop and ask the coordinator if dropping focus is insufficient.

The approved `04-refused-token` drawing still binds this fix. See `openspec/changes/archive/2026-12-24-signed-in-console-access/tasks.md:131-137` for the drawing and hashes and `evidence/visual-review.md:73` there for all four pairs. No layout or wording changes.

## Carried constraints

- C1. Invariant: every admitted viewer, operator and admin receives actor addresses and removal facts on incident reads. IDs remain authoritative in writes and records. Destination: ADR 0049, or the next free number at apply.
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
| Page | 500 window rows plus at most 1,000 changed IDs, 200 requested by Flutter. Three joins to the invited people. No extra query. R:10-12,65-98,183-188 and `S/endpoints/incident_console_endpoint.dart:25-40`. | Same cap. Older incidents stay out of the window, more activity pages by cursor. |
| Transfer | Three booleans and up to three emails of at most 254 ASCII characters per view (`S/people/sign_in_runtime.dart:51-63`). No actor facts in entries or wake-ups. | Same caps, including duplicates between window and updates. |
| Read | Two admitted reads per API process, two seconds total including connection and statements. No new queue or timeout (`S/console/incident_read_budget.dart:7-8,21-40,102-133`). | Busy or failed read, not partial results. |

## Flow & State Gaps (FULL)

A removal writes no incident activity. A visible current row reflects it on the next successful snapshot or feed whose database view starts after commit. The controller pulls on wake-ups and has a ten-second safety pull, not a ten-second delivery guarantee (`F/incident_feed_controller.dart:112,273-283,365-388`). `_acceptView` replaces the row even at equal version while order waits. `_different` controls tint, not replacement (`F/incident_list_page.dart:191-234,256-262`). A held row outside the window or a frozen expansion can keep its last facts until current again or discarded. Member refresh alone cannot change them. This is separate from revoking the reader's own access under ADR 0048.

**AE11 correction to `notes.md`:** The list does not preserve the reading position for a quiet removal. `_acceptView` replaces rows without `_apply` while the reader is busy. A removal above the reader can therefore move the page once by 5 to 20 px. That is accepted. Add no code and no test for it.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason and reconsideration |
|---|---|---|
| Exact match in three joins | Yes | An old bare UUID must stay a machine name, and a bad reference must not fail the page. |
| People endpoint, cache, extra wake-up or new retry | No | Current windows already refresh. Reconsider only for a separately approved freshness or directory requirement. |
| Email storage or client actor selection | No | Both contradict the attribution contract. |

## Risks / Trade-offs

- An address can identify a former colleague or a reassigned mailbox. The label is not proof of identity. ADR 0046:44-49 describes unwanted code requests.
- Keep both addresses and removal facts out of errors, log parameters, telemetry, browser storage, exports, outputs and demo recordings. The SQL session already disables logging (`S/console/incident_read_budget.dart:48-68`). Never log rows or complete replies. The demo reads replay IDs directly (`correlia_server/tool/demo/private_database.dart:62`, `enrichment_demo.dart:458-461`).
- The production-mode lane may also touch the ADR number, `openspec/architecture.md`, `docs/sign-in.md`, `docs/console-feed.md` and incident access tests. Reconcile those paths without changing admission. No expected overlap with the evaluation README or `drive.py`.

## ADRs

- In force: 0009 as amended, 0046 for identity, 0047 for attribution and 0048 for admission and revocation. None is superseded.
- During apply: record the approved disclosure boundary in the next free ADR and update the architecture index and API description. Do not edit accepted ADRs.
