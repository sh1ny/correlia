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

Baseline `24797274`. S means `correlia_server/lib/src`, F means `correlia_flutter/lib/src`. See proposal.md for scope. This is the proposal for owner approval, not a record of approval. Opus 5.6 reviewed `97265bcf` and returned APPROVE_WITH_CHANGES without blockers. The coordinator checks the revisions. The owner has not approved the plan or build.

`S/ingest/source_config.dart:3-8,154-218,398-432,496-506` handles three input formats. `S/ingest/bootstrap.dart:259-282,498-520` sorts sources after validation and hashes canonical public JSON. `S/ingest/config_repository.dart:241-287,321-328,363-386` checks revisions and writes snapshots. A removed source leaves a disabled admission row. Reading that table cannot distinguish it from a configured disabled source.

`S/feed/feed_reader.dart:38-78,126-156` filters before limiting and projects only current alert rows for returned activity. `S/console/incident_console_reader.dart:64-91,169-210,253-291` projects a union of window and changed IDs and already reads active and opening configurations. `S/console/incident_member_reader.dart:254-286,319-329,338-383,418-424` shares detail SQL, left joins missing alerts and checks peer visibility separately.

## Decisions

### D1: Keep the name in the public configuration

- **Choice:** Add nullable `IngestSource.name` to the common fields. Check presence before conversion. Require a full match against `[A-Za-z0-9-]{1,64}`. Reject exactly eight hexadecimal characters and the 8-4-4-4-12 hexadecimal form, ignoring case. Reuse `_uuidPattern` at `S/ingest/bootstrap.dart:692-694`. Do not check UUID version, variant, registration or whether a suffix is in use. Keep the original spelling, check lowercase uniqueness before sorting and omit null on output like `mapping`.
- **Rejected:** A namespace may cover two monitors. A new table would duplicate an atomic snapshot. Accepting ID-shaped names would make a name alone ambiguous. Rejecting a substring would also ban valid names like `am-deadbeef`.
- **Reversal cost:** medium.
- **Important:** yes, configuration and presentation.
- **Chosen by:** user, planning brief and item 757, 2026-12-30. The owner refused names that look like IDs.

Keep the bounded `BootstrapError` path and code at `S/ingest/bootstrap.dart:25-50`. For invalid input explain `sources[0].name: Use 1 to 64 letters A to Z, digits or hyphens.` For the second duplicate explain `sources[1].name: Another source already uses that name. Uppercase and lowercase count as the same.` For an ID shape use `sources[0].name: Choose a different name. This looks like a source ID.` Keep all three messages fixed. No raw value, secret or file dump. Test original indexes with reversed UUID order. Update the comment on `BootstrapError.code`: it can hold a fixed explanation as well as a short code.

A file edit alone does nothing. Publish at startup using an unseen higher revision and the normal expectation rules, including a fresh `expected_active_snapshot` if supplied. Use the same input on restarting roles. Identical active bytes are a no-op. To undo a rename, publish the old spelling at another higher revision. Do not edit historical pins. See `docs/ingest-pipeline.md:780-796`.

### D2: Enforce publisher 8 on upgraded installations

- **Choice:** Register forward SQL step `0030_source_names.sql` after `S/schema/schema_steps.dart:144`. Take publication lock `1129271884` and replace only `correlia_require_publisher_version()` using step 29's comparison with minimum 8. Set `configurationPublisherVersion` to 8. Leave processor 3 and the input and canonical format numbers alone.
- **Rejected:** A Dart constant alone does not stop version 7 from publishing an older file at a higher revision. Editing step 29 cannot protect installations that already recorded it. A trigger only on named writes would allow an old writer to remove all names.
- **Reversal cost:** medium, offline upgrade already required.
- **Important:** yes, older writers stop working.
- **Chosen by:** user, item 757, 2026-12-30. Block older publishers even without names. Step 30 enforces this on installations already at 29.

This is a database change, not a Serverpod model migration. No table, index, data rewrite or backfill. `correlia_server/schema/0005_secret_reuse.sql:42-47` attaches the function to inserts into both `ingest_config_snapshot` and `ingest_secret_commitment`. `0029_team_assignment.sql:1-17` currently accepts 7. The repository sets the transaction marker at `S/ingest/config_repository.dart:14-15,217`. The database cannot detect an old reader or guarantee an old no-op startup fails. `S/schema/schema_steps.dart:194-232` commits the version with the step. Never edit a recorded step.

### D3: Add names to the rows the reader already gets

- **Choice:** Use nullable `String?` fields on `S/models/alert_view.spy.yaml:8`, `console_incident_view.spy.yaml:8` and `console_incident_member.spy.yaml:7`. Resolve `sourceName` by `sourceInstance` or `source`, and `namespaceSourceName` by `namespace`. Join in the existing SQL statements as described below. Keep names on those projections only.
- **Rejected:** A directory call would expose unrelated labels. A client map, local bootstrap or long-lived cache can mix rights or revisions. Reusing the opening name breaks rename. One extra query per row or page adds latency without improving consistency.
- **Reversal cost:** low for the join, medium for the wire fields.
- **Important:** yes, affects the API.
- **Chosen by:** user, item 757, 2026-12-30. Everyone who sees an ID may see its name. Field names follow those IDs.

### D4: Keep one bounded lookup inside each read

- **Choice:** Define one SQL fragment, a materialized relation of `id` and `name` from the active snapshot's `publicJson` sources that have a name. Left join it by text in the Alerts snapshot, the current feed row query, the shared member detail SQL and the incident row query, there on `group_namespace`. Join after the access check and the limit, and keep the final order explicit. A miss gives null, never fewer rows. Never cast a namespace to uuid.
- **Rejected:** Loading the entire configuration into Dart exposes unrelated fields to the presentation code. A second query would also require another budget setup in `S/console/incident_read_budget.dart:104-128`. A correlated scan per row repeats JSON parsing.
- **Reversal cost:** low.
- **Important:** no, internal query shape.
- **Chosen by:** agent.

Use the existing PostgreSQL JSON operators and `jsonb_array_elements` on the active source array, with missing arrays producing no rows. Keep aliases distinct from team SQL. Project only the matching text value, not the relation, to each result. Do not change the correlation comparison or compare whole snapshots to decide whether a rule changed. The `id` uniqueness check at `S/ingest/bootstrap.dart:517` prevents a join multiplying rows. Keep the Alerts severity, firing time and ID order. The current feed row query has no order today. Order its selected IDs explicitly without changing activity order. Keep the existing member page and refresh orders. Incidents already rebuild the window and updates in selected ID order. Leave the separate configuration read for rule comparison unchanged.

### D5: Keep the version rules

- **Choice:** Change nothing in the version and tombstone rules. An Alerts snapshot replaces every row, so a rename shows at the next snapshot, within 30 seconds while connected, or with a newer version of the alert. Incident rows and members are already replaced at an equal version. Use the existing reading-position code when a name changes a row's height.
- **Rejected:** An equal-version patch would shorten the wait only when the feed happens to return the same alert. It would complicate the guard against stale data.
- **Reversal cost:** low.
- **Important:** no, the coordinator accepted the existing snapshot interval.
- **Chosen by:** agent, following the coordinator’s decision, not an owner decision.

`F/alert_feed_controller.dart:119-128,262-285,326-343` replaces snapshots every third ten-second safety tick or every tick if partial. The current `<=` guard discards equal versions on feed replies. `F/incident_feed_controller.dart:127,290-302,389-446,730-780` reads current windows and schedules refreshes for accepted, unfrozen panels every ten seconds. `F/incident_list_page.dart:202-231,256-262` replaces the row even when tint is unnecessary. Do not tint a rename as new activity. An empty alert feed cannot update an absent row. Pages can disagree until each has been read again. Offline and frozen rows retain their existing age indications. The 30 seconds describes the snapshot schedule, not a deadline for a stalled request.

### D6: Use the name alone in wide tables

- **Choice:** Use Revision 2 below. Keep the existing widths and the shared Show full control. After Show full, use 14 px for both name and ID in member cells and 15 px in Alerts. Reuse `sourceIdSegments` to allow a break after every hyphen, even before a digit, in source cells, folded labels and the opening sentence. Do not insert characters into copied or spoken text.
- **Rejected:** Printing a UUID beside every short name adds lines to the default view. A separate copy action would duplicate selection.
- **Reversal cost:** low.
- **Important:** yes, affects both lists.
- **Chosen by:** user for wide tables, item 757. The coordinator specified narrow views, phones, folded labels, the sentence and matching ID endings. The designer put `ID` at the end of the name line after Show full.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Both existing lists | Directory and later controls | medium | yes | user, brief |
| D1 | Configuration | Optional name, refuse ID shapes | Separate registry or ambiguous names | medium | yes | user, item 757 |
| D2 | Publication | Raise minimum to 8 | Application-only check | medium | yes | user, item 757 |
| D3 | API | Nullable row fields under existing rights | Lookup endpoint | medium | yes | user, item 757 |
| D4 | SQL | Join in existing reads | Extra statements | low | no | agent |
| D5 | Refresh | Keep the version rules | Patch the name at an equal version | low | no | agent, per coordinator |
| D6 | Display | Name alone in wide short mode | Always show both | low | yes | user for wide tables, coordinator and designer as noted above |

## Privacy and identity

`call-access` AC1 already admits active signed-in viewers, including operators and admins, to these six reads. No new view or request argument. `S/people/team_access.dart:20-49,139-150,189-211` gives admins all teams and other readers unassigned incidents and their teams. For Alerts any readable past or current crossed team placement suffices. If there are none, the alert's registered team decides. A missing or unregistered key makes it public to signed-in viewers. A refused placement does not fall back. The readable crossed parent already grants its member facts even where standalone Alerts would not. Do not ask for independent alert permission in that panel. Check peers as today. No names on links, notes, notices, wake-ups, errors or counts.

`payroll-fra` reveals a department and site that a UUID did not. The label is public to everyone who sees that ID, including on old rows and across teams using the same source. Use neutral names, not credentials, customer names or private topology. Removing a name cannot recall copies. UI39 treats an exact lowercase 8-4-4-4-12 hex namespace as a source ID. Early format 1 allowed such text even as a namespace (`docs/console-feed.md:260-277`). Use exactly that existing classification, not a guess from members. A legacy string equal to an active ID can therefore show its current name. Explain this in upgrade guidance. Never resolve arbitrary text, uppercase lookalikes or a source name as a key.

## What the drawings must show

Use only `/mnt/f/Dev/study/correlia-source-names/` Revision 2, pinned below. It incorporates all 13 accepted differences from part A at `9e9c1cd1`. Neither Revision 1, the December screens nor the `today` comparisons are build targets. The layout, spacing, colors, type, icons, controls and words bind the build. Do not copy the drawing code. The owner has not approved the plan or build.

At normal scale the 216 px rail appears above 900 window px. Use available list width adjusted for text size (`correlia_flutter/lib/main.dart:372-377,459`, `F/console_foundation.dart:252-253`, `F/incident_widgets.dart:18-22`). Keep one-line incident rows from 1184 list px and phone incident rows below 760. For Alerts and members:

- Above 1,000 list px, normally a window of at least 1217 px, show the name alone in short mode. On hover give the name and full ID. After Show full the designer placed `ID` at the end of the name line, with the whole UUID on the next two lines. Keep Show short, focus and exact ID selection. No suffix beside a name.
- At 700 to 1,000 list px the name and `ID` followed by the whole ID sit under the summary on one line if they fit. Below 700, put the name on its own line, then `ID` and the whole ID. No toggle or source tooltip where the whole ID is already visible.
- Use normal text for names, grey for ID text and grey for both on departed alerts. Names wrap after hyphens first, then within a piece if necessary. Never shorten them. IDs break only after hyphens. Keep Alerts at 170 px and members at 120 px, or 160 px in full mode or while known IDs collide. Keep tracking every accepted UUID across tabs. With equal endings only unnamed sources need full IDs in short mode. A removed source looks unnamed. A missing alert alone says `Unknown`.
- A folded source name follows the short-label 80 px rule. It never includes the ID, even on a phone, after Show full or in a collision. Hover gives both. `namespace fra-shared` stays on its own line. Keep `any source`, split exclusions and rows needing no label. In the opening sentence add the parenthesized ID after Show full or at 1,000 list px and below. In `open` the sentence names `icinga-fra` and says `except those merged in`. The two members from 1047 say `am-prod`. Keep Also in, Moved to, Related, admission text and generator links unchanged.
- Keep `Filter by summary, source or severity`. Match the name separately from the existing combined text. A rename changes no tint or announcement. Keep the first visible surviving row at its offset when the height changes. Offline and frozen rows, and rows waiting behind Show changes, keep their last read names. Rows on screen update in place. Clear names with the rows on access loss.

Use the existing controls in `F/console_source_ids.dart:8-66,136-191`, `F/alert_list_page.dart:62-77,298-312,401-471` and `F/incident_widgets.dart:550-565,609-636,1011-1065,1927-2013,2169-2196`. Use English messages and Flutter text, selection, tooltip and semantics widgets.

### Exact wording

| Where | New text |
|---|---|
| Source cell, short | `icinga-fra` |
| Source cell after Show full | `icinga-fra  ID`, then `3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` |
| Under the summary, no Show full | `icinga-fra  ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` |
| Folded label | `source icinga-fra` |
| Tooltip on a name | `icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` |
| Sentence, several alerts | `…, and come from source icinga-fra.` |
| Sentence, one alert | `…, and by its source icinga-fra.` |
| Sentence, split off or linked elsewhere | `…, source icinga-fra.` |
| Each sentence with the whole ID | `… source icinga-fra (ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7).` |

All other text is today's.

### What a screen reader gets

| Item | Named source | No name, as today |
|---|---|---|
| Alerts row, both modes | `critical: Host db-07 is unreachable; source icinga-fra` | `…; source ending 11111111` |
| Source cell, short | `Source icinga-fra` | `Source ending 11111111` |
| Source cell, whole ID | `Source icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` | `Source 11111111-1111-4111-8111-111111111111` |
| Folded incident with a label | `…, rack = fra2-r14, source icinga-fra. …` | `…, source ending 11111111. …` |
| Sentence, short | Read once, ending `source icinga-fra.` | `source ending 11111111.` |
| Sentence, whole ID | Read once, ending `source icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7.` | `source 11111111-1111-4111-8111-111111111111.` |
| Expired alert | | `Source unknown` |

The tooltip is not announced. Where the whole ID is shown, the name and the ID are separate pieces of text, so a reader can select and copy the ID alone.

### Build comparisons

First check `icinga-frankfurt-rack-monitoring-2` in the 120 px member column. The drawing fits `rack-monitoring-2` in 119.6 px. If Flutter moves `2` to a third line, show the owner that difference. Do not widen the column. Compare both 64-character names through their last A or B and `open-long` in the sentence. In `alerts-filter-id` a UUID finds a name-only row. Also test `4e5c91d7`. In `alerts-renamed-filtered`, `icinga-FRA` stops matching after `icinga-west` replaces `icinga-fra`. Do not use `fra` for the empty result because summaries include `fra2`.

Compare all 32 Revision 2 states from `index.html` in both themes at 1440 and 390. Include the supplied fit windows, 320, 699/700, 759/760, 900/901, 915/916, 975/976, 1216/1217, 1366, 1399/1400 and 200% text. Use the same Revision 2 HTML for sizes without a picture. Check actual text scaling, not page zoom. Report spacing differences. No new picture is needed for unchanged refusal, a configured disabled source, focus ring or a member held in place. Verify those behaviors in the build. Capture matching data and size, drawing left and build right. Fix or obtain individual approval for every new visible difference before a walk or PR.

### Where the examples differ from live data

Revision 2 governs source presentation. Its sample data cannot all occur together. Preserve these existing contracts in the build. Flag the differences in the comparisons for the owner, not as changes to the product:

- `open-long` shows Critical now with only Error and Warning firing. The maximum is Error (`incident-lifecycle`, Current and peak severity). Use a Critical member to reproduce the drawn current severity.
- `open-kinds` and `open-kinds-full` give the expired member no severity. CF17 and UI19 retain its stored severity. They also link 1044 and 1049 although only 1041 and 1042 are listed. UI20 requires a loaded target for a link. Use loaded targets for the linked examples and a real omission for plain 1052. Keep UI5 totals and warnings on partial lists.
- The `open` examples put Critical 1041 at 13:31 before Critical 1042 at 13:58. The initial window sorts equal severity newest first. Match the positions with consistent opening times, not a change to ordering. `open-more` samples departed members among the first 50 despite 58 of 64 firing. A fresh page under CF14 and UI16 starts with 50 firing members. Keep departures in place only after a live update under UI17.
- `open-frozen` includes the frozen incident in the two-row Open count. UI8 excludes it. Show the real current total and the frozen warning.
- `open-split` links 1044 although only 1041 and 1042 are listed. UI12 requires a loaded target. Load 1044 for the comparison.
- `labels`, `labels-hover` and `labels-collision` list Critical 1041, 1042 and 1060 from oldest to newest. The product sorts them newest first. `labels-kinds` lists 1068 before 1064 and 1065 at the same opening time, where the product sorts by number. Match the positions with consistent opening times.

### Revision 2 SHA-256

`shots.sha256` pins all 264 pictures relative to the drawing directory.

```
3ade26457738803160d9d60c471e5a47c63b56c052bf128ad00fc817f187a3f9  notes.md
ba87e0006b4b2446d25c5f7d5a4876d28bebd4ae37f06f058a062d10c872e79d  assets/approved.css
b45e7a9a2aba5923e8bb28a08946c9d4164ea57f8ec5e1ca69815753ab02dd2f  assets/console.js
39f83a7ee6fc3a858c122992e1131c5a074ac81bf249694068b11b9cfd559594  assets/data.js
05327050630a640eb824c8fcb7de8b2e605600d8863e4f531ca7c348239916c6  assets/fonts/OFL-AtkinsonHyperlegibleMono.txt
474a034e99845062f661855caaa505880d0e9009deddc2727a92795eab374955  assets/fonts/OFL-AtkinsonHyperlegibleNext.txt
2706b1ee4f452e744ea91f7e4908cbde9c5d35521bf5ffffc71a382a2de89613  assets/fonts/atkinson-hyperlegible-mono-latin-wght-normal.woff2
7dae0c6c66af1aec82e096186aeb1f0e6fa36ab8061ed65422f2b7daf4dd93f3  assets/fonts/atkinson-hyperlegible-next-latin-ext-wght-normal.woff2
18b2a1a39a2fa298b0ba5390aca68462669826c90925656f1c1f6796e0e1bbaf  assets/fonts/atkinson-hyperlegible-next-latin-wght-normal.woff2
21140620d25a749b4df391404be5d91e4962afada88d9160dd5f3ce6d598a678  assets/frame.css
0668b33fc45d8afb926daeabeddff8f27da96da2e077bd1d9c84528a56ee677c  assets/marks.js
44952c7a39b95234b0deddbf8db8b45a5cbfe2875c50fb33f47df53cf5db4dcc  assets/names.css
e604bf4d2acdd241b3ec172e3437cfbbe9cc8bcf7bc4afed40fa4695641cdc58  console.html
5c747fe5f5eaa8d4bc821e028c61b94f11e8a7294e416738894692239dcd23ea  index.html
f93f1fa027a0232a5a69e75516ec5c393b9eef2d4960cf7ee88d7ce3ebcabb71  overview-parts/alerts-new.png
e0a11bbdbea11d07d19cb5668be3cfc19c6d5841bb519b1252ab845f7a3bb7d2  overview-parts/alerts-today.png
52fcddf9faeb01fcd9124422a0bccc1f9e6502006bf8f1d11c5aaad7e57208f6  overview-parts/clash-new.png
810bc48899caf5bca9f1ad5400338f8de55a7bd0d32867ce9c0ba617704c3275  overview-parts/clash-today.png
668dabb3ce375481781e6b3b6c67cd4ec7ed48eb545dc93aecc78d244b8a2c37  overview-parts/full-new.png
2ef7e8af2fe99f94be2067d1f42016d548340417f3bfad5d824a4e14fe1a46b3  overview-parts/full-today.png
a2cd115a553c88a1dd3fceb0fe065e9d3fbadf90d8125580fb6e449343af1707  overview-parts/label-new.png
0bfda78674c7a0223b15a61e2a85e81a344a6eef8425d12bcb1082d62dc624d4  overview-parts/label-today.png
161c0a5586b0b55111c1acddb36e401ba5a3fb111005ad63d1f135de435659b4  overview-parts/lead-new.png
df611d2df36233e86582866d7e8ec1a72cc3f82dc58bdc6576dfaad6ec9bebb5  overview-parts/lead-today.png
26199a4618365a668b063addeb05855e90e487d37fcc22fae71f2ff24f5a39a6  overview-parts/long-new.png
828081cfcb25beaf5a760c9ba13e550f70e14b34fdd92a5fbe98614e031ff2e9  overview-parts/long-today.png
2987168e15368add230cf3e0c117c4e63821417a23e1da45a7e3ac0811595792  overview-parts/noname-new.png
2987168e15368add230cf3e0c117c4e63821417a23e1da45a7e3ac0811595792  overview-parts/noname-today.png
cff09c140224ca522f7bc21df1f5d4e6130b53f4f434647c55d4563c1323012d  overview-parts/open-new.png
fb365e776fdc982784879acd78036c07eafa0c0b188d994a2dd198c5c237a918  overview-parts/open-today.png
87351ba93bcdd3d62d500406ffd5d5cf4964b701e480c64bd0f14615bb3c2247  overview-parts/phone-new.png
856787e7c070c1eb0a13d14298781b65a950586a369fa9ed8ea2a1bbd9fbe63c  overview-parts/phone-today.png
3d65da1719d2a34cf90e295ad020efb5d32aafd2d9608331781cad50c4626ac1  overview.html
47d392bd960325704b79497b4254a84f3b411cd946f3b166085a1fb4d4524ef2  overview.png
dc93abc088a948b61cf67cc5737455043c2a6c3bf6f46e64a5e32d45d627b6be  shots.sha256
```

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
  Console->>Reader: next accepted snapshot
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

Added SQL statements per snapshot, live pull, page and refresh: zero. Each Alerts, incident or member row statement adds one active pointer and snapshot lookup and expands up to 64 sources once. This includes incident rows even though a separate query already reads rules. No lookup per row. An empty Alerts feed skips the row statement. This adds parsing and up to 64 name bytes per returned object plus JSON keys and punctuation, not zero work. `S/feed/activity_page.dart:37-53`, `S/console/incident_read_budget.dart:7-41` and `docs/console-feed.md:245-251` set the bounds. No speed benchmark for this design. If implementation adds a query, justify it first and measure only that change locally on synthetic rows, never by CI elapsed time.

## Flow & State Gaps (FULL)

A failed publication cannot expose half a registry. A step can commit before a later startup failure, so stopping the upgrade does not restore version 7. A new transaction may see a rename before the earlier panel refresh finishes. Do not propagate names sideways across responses. Old generations fail before updating filters, collision state or semantics. An unresolved row outside the window receives no special fetch.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Optional field and wire labels | Planned | No existing field identifies a monitor by name | An existing authorized label with the same meaning |
| SQL step | Planned | Both inserts currently admit publisher 7 | A pre-existing fence that rejects 7 |
| Directory, table, job, timer, new event, flag or index | No | Existing projections and active pointer suffice | A different approved scope or measured need |

## Risks / Trade-offs

The owner answered item 757 on 2026-12-30:

- "Correlia source names: what should the wide tables show for each source?" "Name alone" (option text: "ID on hover and with Show full")
- "Correlia: refuse source names that look like an ID?" "Refuse them"
- "Correlia: may everyone who sees a source ID today also see its name?" "Yes, everyone who sees the ID"
- "Correlia: after the upgrade, block older versions from publishing a configuration?" "Yes, block them"

The coordinator accepts these six costs and will name them to the owner at approval. No extra controls or workarounds:

1. An ID search can find a name alone. Hover or Show full explains the match.
2. The tooltip is not keyboard reachable. Keyboard users need Show full. The drawing did not verify touch long press.
3. A folded name never shows an ID. Phone readers open the incident to find it.
4. Short-mode speech omits the named ID. Show full reads it in the source cell and sentence, not the Alerts row label.
5. A short named row gains 20 px after Show full. At 1440 × 900, whole Alerts rows fall from 13 to 10 and members from 8 to 5. At 1366 × 768 they fall from 11 to 8 and 3 to 2. Short mode keeps its counts. Phone rows also gain 20 px, with four alerts still visible at 390 × 844.
6. A rename can take up to 30 seconds to appear in Alerts. A newer alert version can show it sooner. A stalled or disconnected console waits for a successful read.

The coordinator checks the revisions against the round-one report. No further review has been requested.

## ADRs

- **In force, constraining this change:** 0014, 0024, 0029, 0032, 0045, 0054 and 0059.
- **To record during apply:** none. This reuses the publisher check and does not change assignment or identity.
