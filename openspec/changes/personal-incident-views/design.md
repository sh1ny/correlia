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

M4 change 3 F1. S means `correlia_server/lib/src`, F means `correlia_flutter/lib/src`. Baseline PR 208. The owner split F on item 757. No view numbers, space for them or API preparation. The existing navigation and list totals stay. The independent coordinator runs up to two design rounds with Opus 5.6. Round one returned REVISE. This revision addresses both blockers. The coordinator owns the review record. The owner has not approved the plan or build.

Defend against a caller without a session, an inactive person, a curious signed-in person including an admin, a forged address or ID, concurrent devices and stale replies. Database and backup administrators already control stored data. Do not promise secrecy from them, from someone using the same signed-in browser or from anyone given the current address. No new incident authority, account settings, sharing, rename, default-on-login choice or activity type. The exclusions in S2 apply.

### Differences from the December plan

- A through E shipped in six PRs before this one because D split. The owner replaced December's tabs and inline save with the V1 button and box. C put the controls on their own line. D1 added explicit text and absolute time bounds, D2 retained grouping through Clear. E added four direct or folded choices. See the six archived proposals, designs and reviews dated December 30 through January 1. Keep A's row keys, B's live names, C's visible return address, D1's submitted drafts and D2's and E's missing-answer checks.
- `F/incident_query.dart:85-191` now owns the strict parser and canonical writer, not the server. `team=storage` is invalid. The real key is `team=key%3Astorage`. `mine` and `none` have distinct meanings. Server and console accept `owner=free|me|UUID`, not email. The UUID may expose when the person was added, already accepted in E. Times retain nanoseconds. Exact filters include historic members, not just currently configured names.
- `S/console/incident_console_reader.dart:297-422` has separate text or source and ordinary paths. Neither needs changing to execute a view. No new team-access rule, saved label, criteria parser, incident scan or extra lookup per name. The old three-count SQL probe gives no cost estimate for this change.
- `People.remove` deactivates rather than deleting the person. A foreign key cascade alone loses privacy on reinvitation. Use the existing removal transaction. Use a composite personal identity rather than a global UUID key, the existing incident address rather than a second query format, and two methods on `incidentConsole` rather than a separate endpoint. A lost reply requires a later read, not a second write.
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
- **Important:** no for the implementation under the requested account and ten-view rules. The owner chose both the built-ins and the ten-place limit.
- **Chosen by:** agent for implementation only.

### D3: Reuse the existing address codec

- **Choice:** Store the address a person can bookmark today. Use the same complete parser for both. Regenerate the address before navigation.
- **Rejected:** A format tag and byte comparison reject equivalent links. A second parser or a permissive JSON decoder risks silently dropping a filter.
- **Reversal cost:** medium. A future meaning change must preserve old links too.
- **Important:** no, internal representation follows the existing link contract.
- **Chosen by:** agent.

### D4: Use one title button and confirm removal

- **Choice:** V1 with the approved wording. Keep all three built-ins, ten personal places and a separate removal list followed by the question.
- **Rejected:** V2 tabs cost 41 px on desktop and 47 px on phones. Immediate deletion loses a query that may not be open. Undo could collide with another save.
- **Reversal cost:** medium for learned behaviour.
- **Important:** yes, user interaction.
- **Chosen by:** user, item 757, "Button, as drawn", "Yes, both" and "Yes, ask first".

### D5: Keep the ordinary list on an earlier server

- **Choice:** Keep IQ8 and the D1, D2 and E query checks. Omit only unsupported personal features.
- **Rejected:** Rejecting the default list would break the existing compatibility promise. A preflight might reach a different server.
- **Reversal cost:** low.
- **Important:** yes, upgrade behaviour.
- **Chosen by:** user, item 757, "The normal list: Built-in views work, saving is missing".

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| D1 | Selection | Applied address | Private link | High | Yes | User, existing rules |
| D2 | Persistence | Personal rows and existing reads | Browser or settings blob | Medium | No | Agent |
| D3 | Encoding | Existing address | Version and byte check | Medium | No | Agent |
| D4 | Controls | V1 and confirmation | Tabs and immediate deletion | Medium | Yes | User |
| D5 | Old server | Ordinary list and built-ins | Refuse ordinary list | Low | Yes | User |

A bookmark can reproduce every result. All incidents also resets grouping and order, Waiting for my teams distinguishes membership from admin visibility, and Acknowledged by me recovers the person's current open work. All three are available before the first save. Saved choices follow the account. Removal frees a place and removes private text from future reads. The cap bounds clutter and transfer size. To rename, save the same choices under another name and remove the old one. At ten, free a place first. No separate rename command.

## Assumptions

None outstanding. A1 is settled by the V1 references below. Approval of those drawings does not approve the plan or build.

## Carried constraints

- **C1:** Private IDs have meaning only with the authenticated person. Kind: invariant. Destination: doc comment on `S/endpoints/incident_console_endpoint.dart` `removeView`.
- **C2:** Use the existing complete link parser and navigate only to the rebuilt address. Kind: invariant. Destination: doc comment on the saved address reader in `F/incident_query.dart`.

## Storage and calls

Use `correlia_server/schema/0031_incident_view.sql` after step 30 in `S/schema/schema_steps.dart:145`. Add `incident_view` to the endpoint ownership row and SQL exceptions in `openspec/architecture.md`. Record step 0031 in `docs/ingest-pipeline.md`. Require person_id uuid referencing person(id), id uuid generated by PostgreSQL `gen_random_uuid()` on insertion, name text and description text. Primary key `(person_id,id)` scopes removals and gives a left-prefix index for reads. No separate name index. The person lock serializes changes. Duplicate key diagnostics must not expose private names.

The composite owner key prevents global lookup and makes random IDs local. [Serverpod models](https://docs.serverpod.dev/concepts/data-and-the-database/models) support scalar IDs, not this key. The server-only option still generates ORM and full schema snapshots. The last managed migration contains 10,590 lines. Size alone is not the reason for the exception. `schema/0027_team_access.sql` already handles composite personal keys. No managed table points back. Do not edit generated migration SQL or add a new migration runner.

Extend `S/endpoints/incident_console_endpoint.dart`, `S/people/sign_in_module.dart:_calls`, `test/support/approved_calls.dart`, the protected e2e inventory and generated clients and test tools. Use `Future<void> saveView(String name, String description)` and `Future<void> removeView(String id)` after the framework Session. Separate methods avoid nullable command fields and ambiguous intent. No caller-supplied person or creation ID. Require login and `People.admit` before business validation. Writes touch personal settings only and do not enter the read-only incident budget. No role shortcut. Use existing `IncidentConsoleException.code`, no new exception class.

Trim the name once, require 1 to 64 Unicode scalars and reject controls in the submitted name before trimming, malformed scalars and blank trimmed text. Follow `searchFault` for controls. Reject zero-length, control-bearing or over 4096 byte UTF-8 descriptions. Unsupported descriptions can take a place but never open by default. Use bound values, never treat names or descriptions as SQL, HTML or authority. Return `invalid_view_name`, `invalid_view_description`, `duplicate_view_name` or `view_limit`, in that order. Treat malformed removal IDs like absent ones without casting invalid strings. A repeated delete is harmless.

Use a normal read-committed write transaction. Select the caller's row with `active` in the same `FOR UPDATE` statement. No row means not signed in. Lock only the admitted person's row. Wait like `People._asAdmin`, without another session lookup or a special lock deadline. Read that person's rows in a subsequent statement so a previous commit is visible. Compare trimmed names with Dart `toLowerCase()` against the three reserved English names and all saved names before checking capacity. Sort the projection by the same Dart lowercase key, then ID. Never ask the database locale to fold names. Insert once or delete by both keys. Saving built-in criteria directly is harmless and needs no server check. The console does not offer it.

Delete by person in `People.remove` beside team membership deletion at lines 148-172. No event, incident mutation, separate lock, cleanup job, retry token or new log of names, queries or IDs. Production session logging stays off. PostgreSQL logging of parameter values can expose names and searches to the operator who enables it. Keep values out of application errors and evidence.

Use one immutable `ConsoleSavedView` with String id, name and description. A map by name loses delete identity. `ConsoleIncidentView` already means an incident row. Add nullable `List<ConsoleSavedView>? savedViews` to `ConsoleIncidentSnapshot`. Return a non-null list including `[]` for every snapshot and feed window. Fetch once in `IncidentConsoleReader._view` using `ListScope.parameters` and `person_id=@callerId::uuid`, within the same `IncidentReadSql` transaction. No `ReadScope.reads` shortcut for admins. Never resolve a saved criterion during projection. Neither the active query's two SQL paths nor the ledger, `heldBack`, panel replies, Alerts or wake-ups change. A second device learns an edit on the next successful incident read, usually by the existing ten-second safety check, not by an extra timer.

## Applied criteria and write lifecycle

Store `incidentAddress(query).toString()`. To open it, parse it with `Uri.tryParse`, require the path `/incidents`, and read it with `readIncidentLink`. Require a valid link. Navigate only to the address written anew from the resulting query, never to the stored text. Anything else cannot open and stays removable.

Compare typed queries, as in `IncidentFeedController.show`. Equivalent spellings keep working. Unknown identities in valid links stay active. Present E's Chosen wording until the server resolves them, then E's unavailable wording for hidden or missing values. A removed person can still own a readable incident. A retired rule or past source may still match. No cached label or fallback to a broader search.

Construct the built-ins from `defaultIncidentQuery` and `copyWith`: defaults, `st=open&team=mine&owner=free`, `st=open&owner=me`. Use the real membership predicate at `S/console/incident_console_reader.dart:317-339`, not admin visibility. Equal names by criteria use PV15. No personal selection field, storage for built-ins, query parameter or redirect. Through `F/incident_controls.dart:127-272` reset all drafts to the incoming query even when only order changed, close menus and call the existing `onChoose` once for a different query. Keep `main.dart:127-157,252-254,437-449,896-976` in charge of parsing and history. Reselect is a no-op. No write changes history. Keep IQ6 and SG14 recovery exclusive on invalid links. Saving and removing need saved views from an accepted answer and a live connection. They do not need the current list to have loaded.

Extend `F/console_api.dart` and the existing controller. Keep the saved views of the last accepted answer beside `_openTotal`. A new choice, a loading list and a failed read keep them. A lost session, other rights and disposal clear them. Choosing a view works whenever the other filters work. Do not clear the collection in `_forget` just because `_window` is cleared. Distinguish no answer yet, an accepted older server and an accepted list including `[]`. Never restore values from a previous server after accepting a window without support. Preserve `_usable` generation and stamp checks and current refusal handling before applying anything. An invalid link hides the control. Offline, a changed choice clears the list until reconnection, like other filters. Unchanged rows retain the existing stale indication.

Keep one outstanding submission in the controller. Capture the applied address and name or immutable personal ID, never a menu index. Follow PV19. Use `pull()` once after success, a quota refusal or an uncertain result. Invalid name, duplicate and invalid description need no refresh. Session refusal takes precedence. Do not add a checking phase, optimistic insert, new timer or retry. A successful response closes the form and announces the action. An uncertain reply leaves the draft and the appropriate V1 warning. A late commit can arrive even after the read. A manual retry may find the same name taken. Removing twice cannot affect a replacement. On navigation dismiss the box. Never focus or announce from an obsolete visit. A still-current controller refreshes the then-current list. A changed identity or access replacement disposes all private UI and ignores old callbacks.

## Controls and binding references

Reference root `/mnt/f/Dev/study/`. Bind the 17 December `correlia-overall-design/final/` only where still current, `correlia-list-controls/` revision 2, `correlia-search-grouping/` T1, `correlia-incident-grouping/`, `correlia-name-filters/` E1/P2 with No team. Preserve the hashes in archived E design lines 159-192 and its upstream references. The current build is `correlia-name-filters-build/` at `4a41a130`, `pictures.sha256` SHA-256 `d6585c8cb34d38bf2e51dd27b2a7f3eb89c5b498be8cf8de83fd75d2fdb9a07b`. Preserve only accepted exceptions in the search-times, incident-grouping and name-filters build `differences.md` files, including real text metrics, cursor at end, unchanged margins at double text, shortened row email, Admin, offline focus, low-menu scrolling, Search incidents and the singular heartbeat sentence. These do not excuse new differences.

### Approved V1

Item 757 binds `/mnt/f/Dev/study/correlia-personal-views/` V1 only, including wording, spacing, colours, type, marks, focus and speech in `notes.md`, `console.html` and the pinned assets. The owner's answers supersede the notes' approval status. No V2, before variant, new icon or space for numbers. The external files have no repo commit. Their SHA-256 pins and exact comparison hashes follow. Check both manifests from the drawing root. Do not copy drawing code.

Use `_head` in `correlia_flutter/lib/main.dart:1043` for the title placement, not the filter line. Keep its normal 52 px height with the drawn reduced padding. One 32 px button beside Incidents, 44 px on phones, stays outside Filters. Fill it for a match other than All incidents. Use dots and a tooltip where necessary, full name in speech, menu and question. Follow the notes for first load: "Views" and "Loading your views." Once known, show the first matching name, built-ins first, or "No view". A later twin says "Same choices as Heartbeats" for that example. The two built-in hints are "not acknowledged" and "open only". Show no view button on invalid links or Alerts.

With no match put "Save as view" beside the button, shortened to "Save" below 360 effective window pixels. For a saved match offer it inside the chooser. A built-in match never offers Save. Use V1's limit text instead of submitting an eleventh. From a full form, let the person pick a view to remove, then return to the form with the name intact. Only enable writes under the connection and support rules above. Use the exact V1 messages for pending edits, fixed opening dates, a twin and server storage of search text. A saved time never moves to today. Keep the name after outside dismissal until Cancel, successful save, changed choices or leaving the page.

The form and the question are boxes inside the controls, not routes. Use one anchored box for choosing, saving, "Remove which view?" and "Remove this view?". Keep the field and the actions outside the menu rows. Use the existing `_ChoiceButton`, `_ChoiceMenu`, `_Option`, `_Below`, `_Submit`, Flutter text editing, focus and Semantics and English ARB where they fit. `showDialog` would outlive the private page on the shared Navigator. A TabBar requires selection even when nothing matches. No new package, copied renderer or browser storage. Use `criticalFill` with the lighter critical edge in dark mode. The fill alone has 2.98 contrast against the box. Keep 4.5:1 text, 3:1 control and focus contrast, 44 px phone targets, reduced motion and vertical scrolling. All ten fit at 1440×900 and 390×844, scroll at 320×700.

Tab through view, optional Save as view, then Search and today's controls. Enter, Space or Down opens at the selection or first choice. Arrows wrap, Home and End reach the extremes. Tab reaches offered actions then leaves and closes the box. Reverse Tab works in reverse. Escape backs up from confirmation and removal list, otherwise closes. Preserve editing keys. Enter in the name field saves. Keep errors attached to that field with focus. Start confirmation on Cancel, including the low window where the name shows first and Tab reveals the buttons. Return focus to the view button after selection, save or removal except on return to a suspended save. If the focused view disappears on refresh, move to the next view, wrapping to the first, or the trigger if the list empties. Keep the target ID of an open confirmation.

Use the nonmodal dialog names, radio menu items, checked or disabled states, button names and announcements in the drawing notes. Announce success once, not every refresh. Keep Enter on a row local. Preserve the existing frame:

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

All eight use menu and phone rows at double text. At normal text the drawing retains 15, 15, 10, 3, 9, 3, 3 and 2 whole rows respectively. With Filters open at 390 and 320 it retains zero. At double text on 390 the button wraps and costs six effective pixels. The drawing's 20 px gain at 1440 double comes from halved spacing, not a promised build gain. Keep the approved E text scaling exceptions.

### Drawing pins

```text
71a7e1674a900589ed03abe2f7e73874dea007c9d61934e234635cc4ed84bf18  notes.md
580357297c2be60ad3ef9db9b5d14ac65ea4bdf4388242a6dd927f1e003487a3  shots.sha256
b0edb0bd50983c7fc50c620ef045289c0aa28f6918cb72bbc3df5833f2722c29  console.html
b63b807f37825be569cfc074fc7eb45697a6d60857a7e008067c1f80786452c5  overview.png
ba87e0006b4b2446d25c5f7d5a4876d28bebd4ae37f06f058a062d10c872e79d  assets/approved.css
0b81b208fec3126c5b3a195a8d0bbdbd0edfe193468152a988835a9a16bfd155  assets/console.js
e84b53da7d8135677ef37d17ad0be6b8eb0ba9408ad201e675c5c311f7514b58  assets/controls.css
503245de2efe05a61e0423acb3b035b55a7c427ac9e650265abc4fb7f01ea0e2  assets/data.js
05327050630a640eb824c8fcb7de8b2e605600d8863e4f531ca7c348239916c6  assets/fonts/OFL-AtkinsonHyperlegibleMono.txt
474a034e99845062f661855caaa505880d0e9009deddc2727a92795eab374955  assets/fonts/OFL-AtkinsonHyperlegibleNext.txt
2706b1ee4f452e744ea91f7e4908cbde9c5d35521bf5ffffc71a382a2de89613  assets/fonts/atkinson-hyperlegible-mono-latin-wght-normal.woff2
7dae0c6c66af1aec82e096186aeb1f0e6fa36ab8061ed65422f2b7daf4dd93f3  assets/fonts/atkinson-hyperlegible-next-latin-ext-wght-normal.woff2
18b2a1a39a2fa298b0ba5390aca68462669826c90925656f1c1f6796e0e1bbaf  assets/fonts/atkinson-hyperlegible-next-latin-wght-normal.woff2
21140620d25a749b4df391404be5d91e4962afada88d9160dd5f3ce6d598a678  assets/frame.css
0668b33fc45d8afb926daeabeddff8f27da96da2e077bd1d9c84528a56ee677c  assets/marks.js
44952c7a39b95234b0deddbf8db8b45a5cbfe2875c50fb33f47df53cf5db4dcc  assets/names.css
5c9c4ddfd0388746237a2e14ddd46c3dccd4f512e46bd72e03920414f9ea6121  assets/pick.css
fe8ca149d1b822e3be262bb0aea02c8ba4a1c40382ea6a2fccd5156e3cd690f9  assets/pick.js
b63f5dacdd6a744636ec8e88dc20fc140a9d6a0a17dc7f361a134ee1bd33d4dc  assets/search.css
3ddfcb2a1a54934da1286ee23a9769a06031fe06dc9703a0910628f2c583b341  assets/views.css
012165817c51ce6e129b7653a356626653f0ef49bf4caa71a50ad18f3c6b6847  assets/views.js
```

### Deterministic picture set

Compare exactly these 54 files. The first 44 are the review matrix in order: eight principal states at desktop and phone, four dark variants at both, two width-sensitive states at six intermediate or narrow sizes, double text, short windows, a keyboard and an uncertain save. Add only the distinct removal list, older-server chooser and failed-list layout at desktop and phone, then the four scrolled ends where a screenshot of the top hides actions. Other message, selected and disabled variants use widget tests. No additional cross product. Use each file's actual dimensions, theme, scale, scroll and focus with the matching V1 state, Berlin 2026-12-30 15:20, Sam and the exact `assets/data.js` and `assets/views.js` fixtures. Drawing left, build right without stretching, outside Git. Record hashes, alignment, contrast, rows visible versus E and differences. Have the reviewer inspect the pairs. Fix each difference or obtain individual owner acceptance before any walk or PR. Record untested speech and phone coverage.

```text
7d13751d7bfc626d6465cbb7eb19b755adea35232ce5a2d5726544609c92ded3  shots/first-1440-light.png
cc2e559126c68fa536350c022fb9941a33de1ca428b68b40226d09fff714d3c5  shots/first-390-light.png
e6f2dabb6c8b1219449a483d943f709adb5280d07d3254f79575f0507338e3d4  shots/saved-1440-light.png
7f6cfb850b163964ffd632398206bcbcaed627907362ce077c47860cec488708  shots/saved-390-light.png
83cd144c3695453c230a5a2b92f86d84e67332d0d30c7e3dd127f62b5e2ae133  shots/edited-1440-light.png
b418bc7c5058b20321b3aa390861cdb030357d6a3dfdeb611a839bd4dc5ec517  shots/edited-390-light.png
a357173c7154241291781e61cc5de162c7ea8fc53f767975fdce6436644ae215  shots/choose-1440-light.png
75646a747b420e1bf019c54a963e7dbaa793595eb8ae308e87ee1c8c4faa93f5  shots/choose-390-light.png
d21f5cd10055d510f71ef9bc4470ac096c78f5589402ee648cbd50902486802e  shots/save-1440-light.png
de75cedea4781bfd99ed3399aebb90aebdce9907fafba0894793e84f510d44ff  shots/save-390-light.png
48139947b51550097ef056e630bfb5f0da6c0c5512c45656fa94cf99bac4c4da  shots/duplicate-1440-light.png
7ec4163626e51b5cb5f4d2678685955c94d11d3d28736acb8a521612366144eb  shots/duplicate-390-light.png
9183879846b8cb25ebd4b7283265619705f7969c687a6ad00f5da2bbd28a2aa5  shots/confirm-1440-light.png
c54448febce68b64c4c6241f9f81d7bb8e9420bbaf247e20fedfd55e2b1a45d9  shots/confirm-390-light.png
7f76d35f89843882ad6c6c12a063916dd890f3af74f2cd73b1b558351f72831b  shots/incompatible-1440-light.png
300a2b4c299b3e7a9eee2766f1acea4091bbd5a6bcd0b62e916754c7867f08ba  shots/incompatible-390-light.png
5f72199b076aa1046cc489a00d1067ded8fab50425c4a3ae0e9a1373805cc27e  shots/saved-1440-dark.png
a03b3ae51602afadd6270177afcce23ce59a80dad3b0a58e7c0f149b0dc3a689  shots/saved-390-dark.png
eb4b1274179dc6347416a62f1897481e758e306c46bb3a88910060a649549b41  shots/choose-1440-dark.png
24eb4f39df92d6650c62f6f3226208fc8a283c601c701e8cc902d5ed17e0a914  shots/choose-390-dark.png
bd060d0db3085f85c49e301cf537716acdb2bf610965bb1fb160aeda2b36e83b  shots/save-1440-dark.png
d24af35f98dbd7a9af41dde6ab5ad1a812cc45a55fa73eeb0dd96ef42a8b426f  shots/save-390-dark.png
ad7e84ca735ad38ef95e9bcad562d4969cb5094049de51d102402f062243828c  shots/confirm-1440-dark.png
9324d9715fca74cc50047a82896583e01d29a36cfeb76be630f73627014e2dee  shots/confirm-390-dark.png
be3740363bac8fe10d09b751a15a920f283d6a3a5aaf983a354d3317880597a1  shots/saved-1400-light.png
e07f15dacd9bed03c8559715da2b7d4ef10df99ef2801db97987fa823b239c4e  shots/saved-1217-light.png
ed08f640da00b7436b2e6f7110f18acd53e69fc0652757ce1dd72a0604c5db8c  shots/saved-901-light.png
b7ea357e6c01698b39277a6376b3ff8816762634d41255665db988b0911f91ce  shots/saved-760-light.png
11c3acbce355c60d0ba4733ee1c59366cc02f11e2375020a41fb13b60fa6f7b1  shots/saved-680-light.png
5e9366e922f9105d080d89c78b892d8e6a8c283ff85654553f81315d7f460b6e  shots/saved-320-light.png
f2aa7065d1a5c39587befb3651a71873b1b6838bfe08432bc6f87673e9c776ae  shots/choose-1400-light.png
1bbbe985952c06dfe7764317a821aace647397c6ec1c1c68c6c822ac3e83c277  shots/choose-1217-light.png
cdaf7ec4d3425c2f261fb1c4a7cb62f9c5b4a479957fd82d7c1209c3b94ad17b  shots/choose-901-light.png
6202e11b6ffb2308c528e21310c9816609cb31d2648414b0d277aafa0ecddf8f  shots/choose-760-light.png
331aa6128e04bf798c070dcaacd75e73d5d9e74ae6bae5a2efdd276e40a092ec  shots/choose-680-light.png
73c67ed2844ca382d0c513853f015a3ca9f9431a8912a99fb548c0857dd5bb98  shots/choose-320-light.png
9fbe1387ac0a2ea29039ef294c04e33e47ad71dacef7762b802d13b69198ac9e  shots/choose-1440-light-text200.png
7d10689eeafb1051de724f1977c69e75f42377855100098c8b6f8bcb62aebb9e  shots/choose-390-light-text200.png
e993532ba6ddea910ccb6d19f7c7d82979ab813c72978e0a501bb2429a292ace  shots/choose-320-light-text200.png
22069012a63df2c8408424327d4878d3b8283da1f06f5824899d172626962666  shots/save-320x568-light-text200.png
98c9e5286e314b7045a4c356b6ea0bf3381fce4a5d82b3d65cf26a16b5352e2c  shots/save-844x390-light-text200.png
321bc37dcdfea2151efa3c28b55a8e5dcbb94ca31ec4d60d9e86d61c4394a057  shots/confirm-320x568-light-text200.png
e2a6fe3ea44564bd5865198d2eb8889977672600c9631b26410ebe82ff477b6c  shots/save-390x420-light.png
503310b4beab02575f914bd826ea7025968fe634f2c0635adf520da2f7c551b6  shots/unknown-390-light.png
eb7c260d88a319aaa2a921d2cbf174fb9007c4f9586b74b0bb579c04cd8b5ee4  shots/remove-list-1440-light.png
4cd4afd8216821620f7d968f77ef42489a068e961c865f9310c616872d60d176  shots/remove-list-390-light.png
0f2b40f6ef5409a3caaebdf28c0d3a4c9dc28d228095e7b21c75684671a99a4d  shots/old-1440-light.png
4a047261cb56548cd0cebb22d722c1350f0f6dd577941cded48415dcb64174c7  shots/old-390-light.png
baf519b187b3922b1f1dbdeb3a33d6f133d76aa05188850cb4ae0ce4f1e4aec8  shots/failed-1440-light.png
a8e86c0bd0cfa9e1016860b6a4f1d30734b36b8995e853db4680903eac2f8e8a  shots/failed-390-light.png
0bc33d9ef76c11a43d4365ce87a9ab62b7220af905c05bfc6c77146c0cb09c04  shots/choose-320-light-text200-end.png
b7304a95f9ea2550d06191b6cf657dd93e616a3c1b00272c7e98d451f7cea179  shots/save-320x568-light-text200-end.png
dce85d660df6ff32080f7de51475a040615937419d3bda9e518d11b6091054cf  shots/save-844x390-light-text200-end.png
5d25eacdad0d87b3969d237a2d6b5f9a05fe61d414c40a0bd78d3f5b10b4eb29  shots/confirm-320x568-light-text200-end.png
```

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
  Pending --> Ready: success and pull
  Pending --> Editing: unknown and pull
  Pending --> Disposed: session replaced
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
  Window --> Description --> LinkReader
  LinkReader -->|valid| AppliedQuery --> ScopedReader
  LinkReader -->|other| Unavailable --> Removal
  AppliedQuery --> CanonicalAddress --> PrivateSave
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Private copies | PostgreSQL transaction | Until removal | Explicit delete or account removal | Personal primary key |
| Applied choices | Router | Current history entry | Choice or history | Parsed address |
| Collection and match | Incident controller | Current list controller | Accepted answer or access replacement | Database and applied choices, derive match |
| Pending write | Same controller | One call | Reply, failure or disposal | Server outcome |
| Field, focus and confirmation target | Current controls | Current choices | Cancel, navigation, success or access loss | Draft and immutable ID |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Safe retry | Who sees it |
|---|---|---|---|---|
| Schema | Lock or DDL failure | Roll back, release blocker, restart | Yes | Operator, sanitized step and class |
| Write | Name, description or quota refusal | Correct or free a place | Explicit submission | Caller, form |
| Transport | Lost response | Keep draft and request list | No automatic retry | Caller, uncertainty message |
| Reader | Query fails | Existing Error and retry, keep choices | Read only | Reader, controls still work |
| Session | Revocation or replacement | Dispose private state and recheck | New session only | Sign-in or existing refusal |
| Codec | Unsupported | Keep removable, never apply | No | Reader, named unavailable view |

## Resource Bounds (FULL)

| Work | Bound | At bound | Timeout | At 10x or 100x |
|---|---|---|---|---|
| Storage | Ten rows per person | Refuse new name | Normal row lock wait | 20,000 people can have 200,000 rows, 2 or 20 million at scale. No global collection read |
| Window | Ten descriptions of 4096 bytes plus 64 scalars and UUID each | No paging or truncation | Existing two seconds and two incident readers per process | Same personal index range. More traffic and possible busy replies |
| Client | One write per controller, existing pull queue | No submission queue | Existing client transport failure | Independent devices serialize at their person, not globally |
| UI | Three built-ins, ten saved and one form | Scroll and explain limit | No draft timer | Unchanged |

The 4096 byte bound covers two worst-case 128-scalar UTF-8 percent-encoded terms (3072 ASCII bytes together), two exact IDs, rule and normalized times plus syntax. Measure actual serialized bytes including JSON escaping. Canonical addresses are ASCII. Names can still need escaping. A full account adds up to 40 KiB of descriptions alone per answer. At six quiet reads a minute that is 240 KiB per minute per full account before framing. No new timer or history join. More bytes and an extra statement may extend the two busy slots. No claim about throughput and no load run in F1. PV12 checks statement counts in group 2. PV8 covers the restored upgrade once in group 1. The existing E contention remains a risk.

## Flow & State Gaps (FULL)

No local optimistic insert. Deletion by immutable personal ID survives concurrent name reuse. A save never changes if the person edits the list elsewhere. A lost request can commit after the next read. Never infer success from the name. A later read shows the current set. A second explicit attempt may get duplicate. Ordinary live reads update choices even while incident movements wait. Preserve confirmation target by ID. If it has vanished, a confirmed delete still does nothing. Discard pending state on browser restart. The next list is authoritative.

A save locks one person. Team changes and removal may briefly wait. Sign-in uses `LockBehavior.noWait` at `S/people/code_sign_in.dart:115-125`. A sign-in in those same few milliseconds can be refused. Accept this existing behaviour: rollback keeps the code valid, so try it again. A save admitted before sign-out can still finish. If removal and immediate reinvitation both finish before an admitted save obtains the active row, that same person can receive the save they just requested. New calls still require a valid session.

### Upgrade and rollback

Before any compile or large database work run `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. On exit 1 wait. Check `free -m` before compiling. Run one Flutter process, a few targeted test files and only headless browsers. Use a private embedded cluster on free ports with invented data and file logs. Never touch another Postgres, existing Compose data or the reference folders. Remove only this run's scratch files and private cluster after shutdown. No timing gates in CI.

Stop all old processes, take and test an offline backup including schema versions, people and views. Run normal managed migrations then SQL steps on one upgraded server. Wait for readiness before other upgraded roles, then reload the console. No backfill. The FK takes a SHARE ROW EXCLUSIVE lock on the referenced person table during creation, conflicting with writers. Check the [PostgreSQL 16 lock table](https://www.postgresql.org/docs/16/explicit-locking.html) and [foreign key rules](https://www.postgresql.org/docs/16/sql-createtable.html). Rehearse with synthetic restored step 30 data and an actual held person writer, inspect the waiting lock, then release and record time and row preservation. Keep `defaultSchemaLockTimeout` at 30 seconds. Inject a short lock budget only for the blocked test. Never kill another session. Older backups can restore deleted private queries. Protect and expire backups as account data. Never print their contents in evidence.

Old clients omit the new calls and ignore the nullable addition. A new console treats a window without the collection as a server without saved views. It shows the list by the existing rules and leaves out saved views, saving and removal. Show "This server does not keep saved views." Keep the three built-ins. An unsupported grouped, searched or named query still follows its existing error rule. Missing methods fail without fallback or a replay. Existing access checks win. Old processes cannot erase views on account removal, so mixed writers are unsupported even though old clients can read the upgraded API. On rollback stop everything and restore matching pre-upgrade data, binaries and console. Explain loss of all intervening writes. Do not down-migrate, run old writers against new data or remove address terms. Existing E links still work on E.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Reconsider when |
|---|---|---|---|
| Personal table, FK, composite key and existing row lock | Yes | Atomic quota, erase and stale delete identity | Different account lifecycle |
| One record, optional window field and two methods | Yes | Typed private copies and exact support signal | Demonstrated cost of whole collection |
| Incident address and existing link check | Yes | Unknown criteria could widen results | Meaning of shared links changes |
| Pending guard and post-write pull | Yes | Double submission and late read races | Existing controller gains equivalent support |
| Separate endpoint, new poll, cache, event, retry log, alias, undo or global view ID | No | No requirement beyond existing queue and fresh read | Changed scope or measured failure |

## Risks / Trade-offs

Changing a view takes two clicks rather than one on a visible tab. The box covers part of the list. Long names can require scrolling. A long personal name can misdescribe a valid query. Keep applied filters visible. Duplicate criteria can select an earlier name. A second device can show an old set until its next read. Every window now carries private text, old servers omit personal choices and installation requires downtime. Use the new server first and treat backups like account data.

### Size and review boundary

Count additions plus deletions including YAML, ARB, browser drivers and guides. E against its first parent cost 1,987 product, 2,717 tests and 98 guides versus 1,435, 1,815 and 70. Of its 1,482 excess lines, 552 were code, 902 tests and 28 guides. Flutter alone changed 1,671 product lines including 1,286 in controls and 254 in lookup. Flutter tests changed 1,410, database tests 656, e2e 478 and other tests 173. The plan's 515 control test lines missed much of the keyboard, fold and async coverage. C went 3,590 to 4,226, D1 3,485 to 4,851 and D2 2,595 to 2,731. Do not project E's ratio onto only server work.

Round one removed 845 hand-written lines from 3,430. No second session check, special busy deadline, checking phase, version comparison, default-list error, database folding or unique name index. Use a single in-page box, normal offline selection, database race tests and one upgrade proof. Do not duplicate every interaction at every width or time the disk.

| Group | Code | Tests | Guides | Basis |
|---|---:|---:|---:|---|
| 1 | 90 | 210 | 35 | One step, explicit erasure, upgrade and affected fixtures |
| 2 | 250 | 395 | 20 | Two methods, one lock, inventory, projection and database races |
| 3 | 190 | 260 | 0 | Existing address parser, adapter, retained choices and write guard |
| 4 | 640 | 365 | 20 | V1 title button, shared box, English, navigation and widget cases |
| 5 | 0 | 95 | 15 | Existing browser journey, release note and guides |
| Total | 1170 | 1325 | 90 | 2585 hand-written |

One PR, 15 tasks, five groups, five specs including one new. Allow 1,050 generated lines for the record pair, dispatch, helpers and messages. Allow 1,000 planning, review and evidence lines including archive copies and hashes. At 40/30/100 bytes per hand/generated/planning line and 50% context, about 352 kB and 138k review tokens at three bytes each plus 20k context. At 27% growth expect about 3,283 hand lines, at 45% about 3,748. Recount each group. Report to the coordinator after group 3 if projected above 3,400. Stop before exceeding 4,000 hand lines, 20 tasks, eight groups, three new specs, 1 MB or 250k tokens. First remove duplicated fixture setup. Cutting the built-ins would save about 210 lines but would reverse an owner decision and needs explicit approval. Do not weaken privacy or race tests.

Reviewers name concrete steps that break the brief, harm a caller in today's installation or regress main. Ask what can be deleted. List other findings once. No new machinery to fix findings without owner direction. Round two checks fixes and their effects. Stop on unresolved blockers. No build before the coordinator's review and owner approval.

## ADRs

- **In force, constraining this change:** 0017, 0039, 0046, 0048, 0055, 0057 and 0058. Extend the existing composite identity convention in the architecture index.
- **To record during apply:** none. No new schema mechanism or access policy.

### Archive length check

Manually counted the only MODIFIED body, Exact access list, between its heading and first scenario after trimming: 458 characters, below 500. Repeat on amendment. Strict change validation alone misses this archive check.

## Open Questions

The coordinator owns the second review round. The owner still decides whether to approve the revised plan and build. No earlier answer grants either approval.
