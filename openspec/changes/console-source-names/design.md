# Source names in the existing console reads

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Bootstrap publishes the data. Three readers feed two Flutter lists. |
| T2 State | Yes | Immutable snapshots, the active pointer and held rows have different lifetimes. |
| T3 Concurrency | Yes | Publication can overlap a read. A reply can outlive its session. |
| T4 Boundaries | Yes | JSON configuration, SQL step and generated wire fields. |
| T5 Volume | No new unbounded collection | Resolve at most 64 configured sources against bounded pages. No name history in memory. |
| T6 Risk | Yes | A label can disclose an internal site to a viewer. An old writer can drop labels. |

TIER: FULL

## Context

Baseline `24797274`. S means `correlia_server/lib/src`, F means `correlia_flutter/lib/src`. See proposal.md for scope. This is the proposal for owner approval, not a record of approval. The coordinator runs the Opus 5.6 review after the drawings. No reviewer verdict or build authority is implied by tasks.md.

`S/ingest/source_config.dart:3-8,154-218,398-432,496-506` handles three input formats. `S/ingest/bootstrap.dart:259-282,498-520` sorts sources after validation and hashes canonical public JSON. `S/ingest/config_repository.dart:241-287,321-328,363-386` checks revisions and writes snapshots. A removed source leaves a disabled admission row. Reading that table cannot distinguish it from a configured disabled source.

`S/feed/feed_reader.dart:38-78,126-156` filters before limiting and projects only current alert rows for returned activity. `S/console/incident_console_reader.dart:64-91,169-210,253-291` projects a union of window and changed IDs and already reads active and opening configurations. `S/console/incident_member_reader.dart:254-286,319-329,338-383,418-424` shares detail SQL, left joins missing alerts and checks peer visibility separately.

## Decisions

### D1: Keep the name in the public configuration

- **Choice:** Add nullable `IngestSource.name` and permit the key in the common source fields. Validate presence before conversion, then omit null on output like `mapping`. Check a full match, including the final character, against `[A-Za-z0-9-]{1,64}`. Track lowercase strings in a set before sorting. Preserve original spelling. Accept even `-`, `007`, UUIDs and names identical to a namespace. A name never participates in ID comparison.
- **Rejected:** A namespace may cover two monitors. A new table or column would duplicate an atomic snapshot and require a second removal policy. Rejecting ID-shaped names would narrow the proposed alphabet without solving eight-character lookalikes.
- **Reversal cost:** medium.
- **Important:** yes, configuration and presentation.
- **Chosen by:** user, planning brief for the optional name, bounds, uniqueness and hash compatibility. ASCII and the treatment of lookalikes are recommendations for approval, not past owner decisions.

Keep the bounded `BootstrapError` path and code at `S/ingest/bootstrap.dart:25-50`. For invalid input explain `sources[0].name: Use 1 to 64 letters A to Z, digits or hyphens.` For the second duplicate explain `sources[1].name: Another source already uses that name. Uppercase and lowercase count as the same.` Use fixed messages for the two new codes only. No raw value, secret or file dump. Test original indexes with reversed UUID order.

A file edit alone does nothing. Publish at startup using an unseen higher revision and the normal expectation rules, including a fresh `expected_active_snapshot` if supplied. Use the same input on restarting roles. Identical active bytes are a no-op. To undo a rename, publish the old spelling at another higher revision. Do not edit historical pins. See `docs/ingest-pipeline.md:780-796`.

### D2: Enforce publisher 8 on upgraded installations

- **Choice:** Register forward SQL step `0030_source_names.sql` after `S/schema/schema_steps.dart:144`. Take publication lock `1129271884` and replace only `correlia_require_publisher_version()` using step 29's comparison with minimum 8. Set `configurationPublisherVersion` to 8. Leave processor 3 and the input and canonical format numbers alone.
- **Rejected:** A Dart constant alone does not stop version 7 from publishing an older file at a higher revision. Editing step 29 cannot protect installations that already recorded it. A trigger only on named writes would allow an old writer to remove all names.
- **Reversal cost:** medium, offline upgrade already required.
- **Important:** yes, older writers stop working.
- **Chosen by:** user, part B brief calls for the publisher floor. Step 30 is the proposed means, not an approved upgrade.

This is a database change, not a Serverpod model migration. No table, index, data rewrite or backfill. `correlia_server/schema/0005_secret_reuse.sql:42-47` attaches the function to inserts into both `ingest_config_snapshot` and `ingest_secret_commitment`. `0029_team_assignment.sql:1-17` currently accepts 7. The repository sets the transaction marker at `S/ingest/config_repository.dart:14-15,217`. The database cannot detect an old reader or guarantee an old no-op startup fails. `S/schema/schema_steps.dart:194-232` commits the version with the step. Never edit a recorded step.

### D3: Add names to the rows the reader already gets

- **Choice:** Use nullable `String?` fields on `S/models/alert_view.spy.yaml:8`, `console_incident_view.spy.yaml:8` and `console_incident_member.spy.yaml:7`. Resolve `sourceName` by `sourceInstance` or `source`, and `namespaceSourceName` by `namespace`. Join in the existing SQL statements as described below. Keep names on those projections only.
- **Rejected:** A directory call would expose unrelated labels. A client map, local bootstrap or long-lived cache can mix rights or revisions. Reusing the opening name breaks rename. One extra query per row or page adds latency without improving consistency.
- **Reversal cost:** low for the join, medium for the wire fields.
- **Important:** yes, affects the API.
- **Chosen by:** user, planning brief requires nullable labels on existing reads only. Field names follow those IDs.

### D4: Keep one bounded lookup inside each read

- **Choice:** For Alerts, wrap the existing scoped, ordered, limited result and the current feed row query respectively. Left join by text UUID to a single materialized relation of `id` and `name` extracted from the singleton active snapshot's `publicJson` sources array. Use the same fixed relation in member detail SQL after `page`, including refresh. Keep the final order explicit. A left miss gives null, never fewer rows. Do not include an extra lookahead row in the response. For Incidents add an active-only expression to the existing config SELECT, returning just ID/name pairs matching the bound set of selected UUID namespaces, not source objects. Bind IDs as text, never cast a free namespace to uuid. Attach the resulting pairs while projecting the existing union. Avoid parsing historical source lists.
- **Rejected:** Loading the entire configuration into Dart exposes unrelated fields to the presentation code. A second query would also require another budget setup in `S/console/incident_read_budget.dart:104-128`. A correlated scan per row repeats JSON parsing.
- **Reversal cost:** low.
- **Important:** no, internal query shape.
- **Chosen by:** agent.

Use the existing PostgreSQL JSON operators and `jsonb_array_elements` on the active source array, with missing arrays producing no rows. Keep aliases distinct from team SQL. Project only the matching text value, not the relation, to each result. Do not change the correlation comparison or compare whole snapshots to decide whether a rule changed. The `id` uniqueness check at `S/ingest/bootstrap.dart:517` prevents a join multiplying rows.

### D5: Retain the existing client read order

- **Choice:** On an accepted feed reply, if a currently displayed firing alert has the same version and same UUID, replace only its changed name, including null. Otherwise keep existing version and tombstone rules. Keep using full snapshot replacement, incident row replacement and member replacement by alert ID. Use the existing reading-position machinery when name wrapping changes heights.
- **Rejected:** Changing an entity version, emitting activity, sharing a mutable name map or scheduling a reload would change event semantics or let a stale panel overwrite newer data.
- **Reversal cost:** low.
- **Important:** no, implements the requested next-projection behavior.
- **Chosen by:** agent.

`F/alert_feed_controller.dart:119-128,262-285,326-343` replaces snapshots every third ten-second safety tick or every tick if partial. The current `<=` guard discards equal versions on feed replies. `F/incident_feed_controller.dart:127,290-302,389-446,730-780` reads current windows and schedules refreshes for accepted, unfrozen panels every ten seconds. `F/incident_list_page.dart:202-231,256-262` replaces the row even when tint is unnecessary. Do not tint a rename as new activity. An empty alert feed cannot update an absent row. Pages can disagree until each has been read again. Offline and frozen rows retain their existing age indications. No wall-clock delivery promise.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Both existing lists | Directory and later controls | medium | yes | user, brief |
| D1 | Configuration | Optional name in snapshot | Separate registry | medium | yes | user, brief, spelling policy proposed |
| D2 | Publication | Raise minimum to 8 | Application-only check | medium | yes | user, brief, SQL step proposed |
| D3 | API | Nullable row fields | Lookup endpoint | medium | yes | user, brief |
| D4 | SQL | Join in existing reads | Extra statements | low | no | agent |
| D5 | Refresh | Accept equal-version name only | Invalidate all rows | low | no | agent |

## Privacy and identity

`call-access` AC1 already admits active signed-in viewers, including operators and admins, to these six reads. No new view or request argument. `S/people/team_access.dart:20-49,139-150,189-211` gives admins all teams and other readers unassigned incidents and their teams. For Alerts any readable past or current crossed team placement suffices. If there are none, the alert's registered team decides. A missing or unregistered key makes it public to signed-in viewers. A refused placement does not fall back. The readable crossed parent already grants its member facts even where standalone Alerts would not. Do not ask for independent alert permission in that panel. Check peers as today. No names on links, notes, notices, wake-ups, errors or counts.

`payroll-fra` reveals a department and site that a UUID did not. The label is public to everyone who sees that ID, including on old rows and across teams using the same source. Use neutral names, not credentials, customer names or private topology. Removing a name cannot recall copies. UI39 treats an exact lowercase 8-4-4-4-12 hex namespace as a source ID. Early format 1 allowed such text even as a namespace (`docs/console-feed.md:260-277`). The proposal uses exactly that existing classification, not a guess from members. A legacy string equal to an active ID can therefore show its current name. Call this out for owner approval and in upgrade guidance. Never resolve arbitrary text, uppercase lookalikes or a source name as a key.

## What the drawings must show

Follow the approved `incident-list-in-new-frame` archive design's Revision 2 SHA-256 manifest at merge `9e9c1cd1`, `/mnt/f/Dev/study/correlia-incident-frame/console.html` B with Keep, and all 13 owner exceptions in `/mnt/f/Dev/study/correlia-incident-frame-build/differences.md` SHA-256 `82d7c98a592917b38d6e741fd3b76eaea4da258833d30724f73a3782d663359b`. The December `correlia-overall-design/final` reference against `7ee53b5c` supplies `icinga-fra` and `am-prod`, not a replacement history screen. The coordinator must attach the approved B file paths and commit or immutable hashes before build. The drawings bind layout, type, colors, spacing, marks, wording and interactions. No new visual treatment is approved here.

| Place | With a name | Without a name, including a removed source |
|---|---|---|
| Alerts and active or departed members | Read the entire name and identify the actual ID separately, even for an ID-shaped name. | ID alone. Only an expired member without an alert shows Unknown and no link. |
| Folded open or ended rows | Add the name to an existing source distinction only. | UI37 to UI39 as today. No label for split or ordinary unique rows. Short even on phone unless colliding. |
| Open grouping sentence | Name the opening UUID, not the member or a peer. Preserve single, plural, merged, split and masked wording. | Same ID wording. Shared text stays a namespace, null adds no phrase. Admission text is unchanged. |
| Also in, Moved to, Related, Open source | Show the member's name only in its source field. | Same numbers, link visibility, generator URL and touch areas. Never add a peer name. |
| Tooltip, selection and header | Name and full UUID on short-ID hover. Show full keeps the name. Copy just the ID or the full displayed sentence without inserted breaks. | Same full-ID tooltip, Show short and Show full and selectable UUID. |
| Speech | Include the unabridged name once per existing label before the ID distinction. Read the opening sentence once. | Row says source ending plus suffix unless whole by collision or length. Source node says Source ending or Source plus displayed ID, or Source unknown. |
| Local Alerts filter | Match the name separately, case-insensitive, in addition to the old combined text. | Full ID, suffix, severity and summary still match. No new Incidents search. |

`F/console_source_ids.dart:8-66,136-191`, `F/alert_list_page.dart:62-77,298-312,401-471` and `F/incident_widgets.dart:550-565,609-636,1011-1065,1927-2013,2169-2196` own these distinctions. Preserve the shared collision set across both tabs until reset. Never put names into it. Keep the 80 px values rule, normal 170 px Alerts and 120/160 px member columns unless the owner approves a difference. Use existing Flutter text, selection, tooltip and semantics widgets and English messages. No custom clipboard code. Keep tooltips out of custom semantics.

Compare every applicable state in the drawing handoff at 1440 and 390 in both themes, including long final-character pairs, unnamed, removed, expired, disabled, collisions, UUID-like names, hover, selection, both modes, filtered and no matches, held and frozen rows, reconnect, rename and refusal. Include 320, 699/700, 759/760, 900/901, 915/916, 975/976, 1216/1217, 1366, 1399/1400 and 200% text. `F/../main.dart:372-377,459`, `F/console_foundation.dart:252-253` and `F/incident_widgets.dart:18-22` use scaled available width, not raw window width. At normal scale the rail subtracts 216 above 900. Capture each changed screen with the same viewport and data, drawing left and build right. Fix each visible difference or obtain individual owner approval before a walk or PR.

## Upgrade and client compatibility

Amend `changes/0.2.0.md:1-17`, `docs/ingest-pipeline.md` and `docs/console-feed.md:160-169,260-277` during build. From 0.1.0 retain all preparation, rehearsal, team, index and access-stamp steps. From a running earlier 0.2.0 build check which steps have run. Even with 29 installed, pause senders, drain where possible, stop every api, worker, all and supervisor, and back up PostgreSQL with the matching files, secrets and programs. Upgrade all roles. Start one on the unchanged configuration, wait for readiness and step 30, then start the rest, reload browser tabs, verify a known incident and resume. Do not run mixed versions. Introduce names only after upgrade. If startup fails, correct the reported problem before restarting. To go back stop all and restore the whole matching stopped backup. Later writes are lost. Editing a file is not a binary downgrade. Leave VERSION and 0.1.0 notes alone.

Regenerate both server and Dart client with the pinned toolchain and rebuild web. Old clients that ignore unknown fields retain IDs. Strict decoders must allow the new optional keys before rollout. New clients treat missing keys as null. This does not make pre-team clients safe for 0.2.0 access changes. Verify against old wire fixtures in both directions. No endpoint signature or cursor changes.

## Standard tools checked

The existing parser already knows the input index, redaction rules and canonical order. Dart core RegExp, String and Set cover the new grammar and equality. No general schema package can apply the existing publication rules instead. [Serverpod 4.1.2 models](https://github.com/serverpod/serverpod/blob/4.1.2/packages/serverpod/skills/serverpod-models/SKILL.md) support nullable additions. [PostgreSQL 16 JSON](https://www.postgresql.org/docs/16/functions-json.html) provides array expansion and text extraction. [Flutter Tooltip](https://api.flutter.dev/flutter/material/Tooltip/excludeFromSemantics.html) supports a separate spoken label. These are already in the build. No new package, dependency, license, browser permission, generator or service. The only application logic these tools cannot choose is which authorized UUID a label qualifies and when an equal-version response is safe.

## Assumptions

None about a new service or store. The owner decisions below remain approval conditions, not assumptions of approval.

## Carried constraints

- **C1:** Names never grant access. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Resolve source names only for returned IDs
- **C2:** Missing names do not change hashes. Kind: invariant. Destination: spec: specs/source-ingress/spec.md → Requirement: Publish an optional source name
- **C3:** UUIDs remain usable independently. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Show source IDs without ambiguity on both lists

## Diagrams (FULL)

T1. Data paths.

```mermaid
flowchart LR
  Bootstrap --> Active[Active snapshot]
  Active --> Alerts
  Active --> Incidents
  Active --> Members
  Alerts --> Flutter
  Incidents --> Flutter
  Members --> Flutter
```

T2. One source across publications.

```mermaid
stateDiagram-v2
  Unnamed --> Named: publish name
  Named --> Named: rename or disable
  Named --> Unnamed: omit name
  Named --> Removed: omit source
  Removed --> Named: restore with name
```

T3. Publication during a read.

```mermaid
sequenceDiagram
  Console->>Reader: scoped request
  Reader->>DB: establish repeatable read
  Publisher->>DB: commit rename
  DB-->>Reader: prior rows and spelling
  Reader-->>Console: accept only current generation and stamp
  Console->>Reader: next projection
  Reader-->>Console: same version with new name
```

T4. Wire compatibility.

```mermaid
flowchart LR
  Row --> ID[Existing ID]
  Row --> Name[Optional name]
  ID --> Old[Old tolerant reader]
  ID --> New[Updated reader]
  Name --> New
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Public name | Publisher | Snapshot | New active revision | Active JSON |
| Returned label | Reader | One read | Next projection | Same transaction |
| Shown label | List controller | Accepted row | Replace or clear on access change | Current response, frozen copy marked old |
| Collisions | ConsoleSourceIds | Console session | Refusal, changed scope or reload | Seen UUIDs only |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Step | Lock or SQL failure | Roll back step and restart offline | Yes | Installer sees step number |
| Publication | Bad name or revision | Keep prior active data, correct file | Yes | Installer sees bounded error |
| Lookup | No active match | Return ID alone | Yes | Viewer |
| Read | SQL failure or disconnect | Existing failure state, retain dated rows and retry | Yes | Viewer |
| Access | Refusal or replaced stamp | Clear both lists and discard late replies | Reauthorize first | Viewer |

## Resource Bounds (FULL)

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Configuration | 64 sources, 64 ASCII bytes each | Reject overflow | Existing startup limits | Same cap |
| Alert read | 500 snapshot, activity clamp 1,000, UI asks 200 | Existing partial or next cursor | Existing request policy | More pages, never a lookup per row |
| Incident read | 500 plus distinct changed IDs, first 50 members then up to 200 per page or refresh | Existing windows and paging | Existing two-second budget | Same limits and busy response |

Added SQL statements per snapshot, live pull, page and refresh: zero. Alerts adds one active pointer and snapshot lookup per row-bearing statement, not per alert. An empty feed skips the row statement. Members add the same lookup per detail statement. Incidents reuse the config read, with one active array expansion. This adds parsing and up to 64 name bytes per returned object plus JSON keys and punctuation, not zero work. `S/feed/activity_page.dart:37-53`, `S/console/incident_read_budget.dart:7-41` and `docs/console-feed.md:245-251` set the bounds. No speed benchmark for this design. If implementation adds a query, justify it first and measure only that change locally on synthetic rows, never by CI elapsed time.

## Flow & State Gaps (FULL)

A failed publication cannot expose half a registry. A step can commit before a later startup failure, so stopping the upgrade does not restore version 7. A new transaction may see a rename before the earlier panel refresh finishes. Do not propagate names sideways across responses. Old generations fail before updating filters, collision state or semantics. An unresolved row outside the window receives no special fetch.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Optional field and wire labels | Planned | No existing field identifies a monitor by name | An existing authorized label with the same meaning |
| SQL step | Planned | Both inserts currently admit publisher 7 | A pre-existing fence that rejects 7 |
| Directory, table, job, timer, new event, flag or index | No | Existing projections and active pointer suffice | A different approved scope or measured need |

## Risks / Trade-offs

Owner approval must cover public labels, the legacy UUID convention, ASCII and lookalike names, the offline step and the actual drawings. Recommend the behavior above rather than a second access check, rejecting valid UUID-shaped strings or changing old namespaces. If the owner declines, revise the plan before implementation. Review blocks only on a brief or spec violation, harm by a named actor in today's installation, or a regression on main. Give steps and the violated rule. List other notes once. Stop for the owner before adding machinery. Ask what can be deleted. Round two checks fixes and affected paths only. Send remaining blockers together to the owner.

## ADRs

- **In force, constraining this change:** 0014, 0024, 0029, 0032, 0045, 0054 and 0059.
- **To record during apply:** none. This reuses the publisher check and does not change assignment or identity.
