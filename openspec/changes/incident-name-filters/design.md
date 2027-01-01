# Filter incidents by team, owner, rule or source

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Controls, controller, two list calls and a lookup share identity rules. |
| T2 State | Yes | Draft, menu results and committed filters have different lifetimes. |
| T3 Concurrency | Yes | Menu requests can race a replacement list or revoked grant. |
| T4 Boundaries | Yes | Links, generated clients and the method allowlist change. |
| T5 Volume | Yes | A source may span a million placements. |
| T6 Risk | Yes | Even a change in menu order can reveal a hidden name. |

TIER: FULL

## Context

Main `c2883077` includes PR 207. S = `correlia_server/lib/src`, F = `correlia_flutter/lib`, I = `S/console/incident_console_reader.dart`, U = `F/src/incident_controls.dart`, C = `F/src/incident_feed_controller.dart`. The coordinator owns the review record. Opus 5.6 reviewed `f6a2a9a8` before the drawings and returned APPROVE_WITH_CHANGES without blockers. This revision applies changes 1 to 6 except where item 757 supersedes the proposed submit interaction and link warning. No plan or build approval yet.

### What changed since the December estimate

- A through D2 are live, not one future six-part build. D split at search and times. Grouping rearranges only the selected open rows. It cannot reach rank 501 or separate ended rows. Search includes displayed owners and rule IDs but also unrelated substrings and member summaries, not team or source names (`openspec/specs/incident-list-query/spec.md:59-90`). A source restriction follows the member, not the namespace on the incident (`S/console/incident_member_reader.dart:379-384`, `S/feed/source_names.dart:1-12`).
- December's address example is invalid on main. `F/src/incident_query.dart:32-123` rejects unknown names, writes st, severity, sort, q, from, until, group and keeps invalid time spelling for correction. SG9 and SG14 already own different wire and link errors. Preserve this order and append names. `S/generated/console_incident_query.dart:42-63` reads known keys only. D2 still silently ignores new ones. C:577-596 cannot detect that with totals, summaryMatches or groupCounts. Add change-feed to the four planned specs.
- `S/people/teams.dart:15-36,52-69,120-142` has permanent keys, not deletions. Names need not be unique. Keys can be mine, contain spaces and differ only in case. A name alone cannot reach the 51st namesake. An exact team key can. `S/endpoints/teams_endpoint.dart:8-46` is admin-only. Opening it to viewers would leak the registry. I:39-41,312-330 distinguishes a resolved person from old text. A row gives the email, not the person's UUID. Displayed owner grouping is not an identity filter.
- I:187-310,435-484 uses separate counts and ranks without text and one statement with text. There is no single old predicate over a loaded page to extend. `S/console/incident_read_budget.dart:16-87` covers two reads per process, not per viewer. The spread change already handles live contention. C:225-256,329-370,451-456 separates edits, stream loss and session replacement. A draft keystroke is not a new list generation. The router already separates visible address and private return target (`F/main.dart:127-157,184-254,428-449,841-845`).
- T1 left space in principle, not four approved buttons. U:366-399,592-632,700-791 spends it on the time, Group, Order and Clear. The built widths below replace the old assumption. The old estimate also missed typing, compatibility and access tests. No F counts, persistence, preloaded names or new periodic timer.

## Decisions

### D1: Follow typing

- **Choice:** Open with one empty-prefix lookup. Narrow up to 50 complete results locally when safe. For longer lists send the latest prefix after a 300 ms pause. Match team keys and source IDs too. Include No team. Keep options independent of the current list so a reader can repair a zero-result combination.
- **Rejected:** An extra button costs a press even on short lists. Browsing thousands of entries costs more calls and controls. Exact keys distinguish namesakes.
- **Reversal cost:** medium for learned behavior.
- **Important:** yes, interaction and visibility.
- **Chosen by:** user, item 757, "Follow typing" (P2) and "Add it" (No team).

### D2: Put exact criteria in the address

- **Choice:** Use NF1 and the same error as D2 grouping for unsupported answers. Preserve the received spelling. Resolve labels under current rights. No shared-link note in the new menus. The existing incident search warning stays.
- **Rejected:** Display names change and collide. Emails expose more than a person ID. Raw team keys collide with mine and none. A version preflight can hit another process.
- **Reversal cost:** high after sharing.
- **Important:** yes, durable links and stable person identifiers. Anyone can correlate two links for the same person. The ID also shows when that person was added to Correlia. UUIDv7 records the creation time to the millisecond (`S/models/person.spy.yaml:3-6`).
- **Chosen by:** user, item 757, "Yes" to sharing the internal owner ID after hearing about the timestamp, and "As drawn" for no note. The planner chose the unambiguous `team=none` spelling requested in the brief.

### D3: Fit the existing frame

- **Choice:** Use E1. Width alone decides placement. Keep the two lines on wide displays, a third line on narrower direct displays and four more rows in Filters otherwise.
- **Rejected:** E2 always costs 40 px on desktop. Another disclosure would hide choices.
- **Reversal cost:** medium.
- **Important:** yes, screen space and speech.
- **Chosen by:** user, item 757, "As drawn". The 1 January addendum supplies No team and short windows.

### D4: Reuse scoped reads and Flutter menus

- **Choice:** One additional viewer method, one common choice projection and one transient picker. Keep the list, access gate, controller and their schedules. Use the returned selections as the compatibility signal.
- **Rejected:** A local menu misses unreturned rows. Adding choices to all live reads pays for four searches when no menu is open. Per-kind endpoints duplicate checks. No independent directory, selection store, custom overlay infrastructure or concurrency service.
- **Reversal cost:** low inside the approved behavior, medium for generated clients.
- **Important:** no, implementation of D1 and D2 within the existing boundary.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Four in one PR | Drop or split | medium | yes | user for scope, coordinator for one PR |
| S2 | Limits | Existing behavior, no later work | Empty controls | low | yes | user |
| D1 | Lookup | Follow typing, include No team | Submit or browse | medium | yes | user |
| D2 | Links | Share exact IDs | Names or private local state | high | yes | user for person ID and no note |
| D3 | Layout | E1 | E2 | medium | yes | user |
| D4 | Implementation | One scoped lookup | Four or eager | medium | no | agent |

## Assumptions

Cost estimates are not measurements. E adds no account lookup for machine strings. The approved visual direction does not authorize implementation.

## Carried constraints

- **C1:** A prefix or selected ID is never authority. Kind: invariant. Destination: spec: specs/team-access/spec.md → Requirement: Scope names before disclosing a choice
- **C2:** The labels also prove support on empty windows. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Return evidence for exact filters
- **C3:** Names narrow before the global cut. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Match exact choices before ranking

## Contract and implementation

### Calls and eligibility

Use [Serverpod generated models](https://docs.serverpod.dev/concepts/data-and-the-database/models) and the existing [endpoint pattern](https://docs.serverpod.dev/concepts/endpoints-and-apis/endpoints). `mise.toml:4-16` pins Flutter 3.47.9 and Serverpod CLI 4.1.0. No new dependency or copied code. Extend the existing YAML, regenerate server, client, dispatch and test helpers. Do not edit generated files by hand.

| Addition | Why the existing value is insufficient |
|---|---|
| `ConsoleIncidentQuery` nullable Strings team, owner, rule, source | Four independent, simultaneous criteria. Same decoded values as NF1. q, group and status mean other things. No second query object or parsing of a free-form expression. |
| `incidentConsole.choices(kind, prefix)` | No existing viewer call reaches all eligible names. Require both inputs. A by-name `ConsoleChoiceKind` enum has team, owner, rule, source. The grouping enum lacks source and must never offer grouping by it. |
| `ConsoleNameChoice(kind, id, label)` | A label alone cannot distinguish keys or carry a rename. Use exact untagged ID and displayed text. Kind distinguishes selected values across domains. TeamInfo cannot represent a mixed answer. Keep Person removed on incident rows only. |
| `ConsoleNameResult(items, more, accessStamp)` | A bare list cannot detect a lost grant on an empty result or distinguish exactly 50. No total or cursor store. |
| `ConsoleIncidentSnapshot.selectedNames: List<ConsoleNameChoice>?` | Rows need not exist or identify the selected source. Return up to four specific labels in kind order, no shortcuts. Null or absent only without names or from older servers. Empty proves support. No separate version flag. |

Add exactly the unary method to `S/people/sign_in_module.dart:72-84` and `correlia_server/test/e2e/call_access_e2e_test.dart:35-58`. Mirror `S/endpoints/incident_console_endpoint.dart:13-57`: require login, People.admit, validate decoded inputs, OperatorRuntime.readerOf, shared static budget, then `IncidentConsoleReader` using `_list` (I:49-57). Extend `IncidentSearch.of` (`S/console/incident_search.dart:9-34`) with NF2 after existing errors. Use the team key validator, translate its error, keep rule syntax from `S/correlation/correlation_document.dart:152,242` and require exact lowercase 8-4-4-4-12 hex UUID spelling, not a permissive conversion. No trimming of keys or menu prefixes. Reject C0, DEL, C1 and unpaired surrogates. No reflecting inputs, SQL fragments, email, names or options in errors, logging or metrics. Keep framework decoding separate from business errors.

Use the existing `TeamReader.openList`, `ReadScope.caller`, parameters and `reads` (`S/people/team_access.dart:20-41,133-180`). Never call teams.search, enumerate account or configuration rows to the client or add a second access rule. Factor one set of fixed SQL fragments by kind inside I. Use bound values only. Reuse those fragments for a single exact-label statement with only requested branches joined by UNION ALL, filtering IDs at source, and for a single requested menu branch. Skip the label statement for shortcuts alone or no names. Every branch runs under the same repeatable read as its stamp. Never fetch labels via four follow-up calls.

| Kind | Eligible identities and labels | Match on an already readable incident |
|---|---|---|
| Team | Project team.key as team_id and team.name, apply scope.reads to that non-null assignment with caller c. This uses the same decision even for a denying override. Include readable empty teams. Follow the key display rule below. | Exact i.team_id after removing one `key:`. For none require i.team_id IS NULL. For mine use EXISTS on team_member for c.id and i.team_id, including for admins. This is a restriction, never a grant. |
| Owner | Start with distinct owner_ref from readable crossed parents, join only complete `person:` plus lowercase person.id as in I:39-41. Label by email including inactive people. Never offer an unresolved machine, invitation or unrelated person. | Free uses IS NULL. Me uses `person:` plus c.id. For a UUID require the exact resolved reference, not merely a string resembling an unresolved person. Use the scoped selected person result or an existence check. Never match the displayed email as an identity. |
| Rule | Distinct original rule_id from the same parents. No catalog lookup. Label is ID. | Exact i.rule_id across namespaces. |
| Source | Distinct available alerts."sourceInstance" via incident_alerts under those parents. Keep departed rows. Left join `sourceNames` for only those IDs. Configured disabled sources keep names. Unnamed or removed use full ID, never ambiguous suffixes. Missing alert gives no option. | EXISTS on the parent and member alert with the exact source ID. No active test, namespace inference or independent Alerts grant. The accessible parent already permits those facts. |

Use [starts_with](https://www.postgresql.org/docs/16/functions-string.html) on folded display text and prefix, plus team key or source UUID. Use literal text, including spaces, rather than LIKE. Do not trim real keys. Put exact, case-sensitive equality of the typed key, source UUID, opening rule ID or email first, then folded equality of that same field, then folded display text and exact ID, both ordered with `COLLATE "C"`. This preserves access even with more than 50 case variants. Use [LIMIT 51](https://www.postgresql.org/docs/16/queries-limit.html). Remove the lookahead before serialization. Set more only for a 51st eligible identity. No total or continuation. Hidden names never affect order or key display.

Case agreement: for an entirely ASCII string use PostgreSQL `lower(value COLLATE "C")` and Dart `toLowerCase()` on ASCII only. For other strings use database lowercasing in the installation locale. Apply this same per-string rule to prefix and candidate fields. Test ASCII by code units in Dart and a C-collated ASCII test in SQL. This avoids locale-dependent ASCII I on a Turkish installation. Reuse the complete opening order in the browser, stably moving literal exact and then folded exact hits first. Only narrow locally when the prefix and every searched field of the complete opening answer are ASCII. For non-ASCII text or candidates ask PostgreSQL under the same pause rule, even for a short list. Do not infer completeness from a later narrow response. No normalization library. Verify mixed case, I/i, accented names, exact case variants and literal punctuation in NF6 and NF19 with shared expected values.

### List and compatibility

Add name predicates to `matching` for open and ended and set `restricted` for any name (I:199-224). Include team_id in the text path's readable CTE when filtering by team even without grouping. Use the supplied callerId inside CTEs without c. Preserve the four unfiltered totals. A source hit and a text hit need not use the same alert. Never multiply incidents by joining placements into rank or counts.

A source without text SHALL use the existing text statement with an empty text. Every candidate is then a direct match and the summary step gets no rows. Never put the source condition into the counts of the path without text: PostgreSQL runs it once per incident there and misses the two-second limit. Team, owner and rule without a source keep the simple path.

Specifically select `_search` when q or source is present. Bind empty text internally only for a missing q, never accept a blank q from a client or invent a summary reason. The source EXISTS belongs in candidate selection. I:445-469 checks the decimal ID first, so an empty substring always matches. The reviewer's simplified PostgreSQL 16.13 probe took 2,311 ms at 1% and 3,253 ms on a miss in the old counts versus 114 and 97 ms in the empty-text statement. These are not end-to-end timings. Inspect the complete plans, including label resolution. With text, one source semijoin plus the existing summary pass may each visit history. Inspect actual plans. For other nontext choices keep the simple counts and bounded selects. Leave the selected plus changed projection, cursor and feed untouched (I:78-122,312-418). No unrelated #207 fixes.

Extend `readIncidentLink` and `incidentAddress`, preserve duplicate detection and strict decoding. Use Uri encoding once. `team=storage` remains invalid, so both existing negative tests (`correlia_flutter/test/console_shell_test.dart:3669,3683`) stay. Unknown valid IDs and hidden ones have exactly the same normal answer. Keep an unresolved trigger generic until accepted data arrives. Never display raw link input as a resolved choice. An eligible selection remains named even if another condition excludes every incident. A shortcut is local wording, not a server label. A shared key or rule can itself contain a name. Anyone with history, logs of URLs or a pasted link can read criteria, including search text. A link neither proves existence nor grants access. Do not put prefixes, display emails, removal facts or permissions in links. Explain the disclosure in the guide, not in a new note.

C:577-596 adds one presence test under the same generation and stamp gates. No extra version check per row. An older client omits the four fields and gets no selectedNames. D2 rejects new links under IQ6 but ignores unknown wire keys. New clients reject such answers under NF13. A missing choices method shows the local menu error, not empty results. If a later filter needs a signal, a monotonically increasing supported query revision on each answer could cover later generations. A present E collection alone cannot prove a later key was honored. Build no such field now. Upgrade every API process first, verify filtered snapshot, feed and lookup, then serve and reload the console. During a mixed pool tolerate explicit errors only. Roll back the console and reload before servers. Links remain intact and fail visibly on the old console. No schema work.

### Interaction and layout

Use `_Menu`, `_ChoiceButton`, `MenuAnchor`, `MenuItemButton`, the existing search icon, Flutter TextField and English ARB. Extend the fold loop, `closeMenus` and `dispose` (U:117-180) for all four new menus. Adapt `_Disclosure` and the existing trigger sizing, not `_SearchLine` or the static choices. Use one transient stateful body for fixed choices, scrolling matches, field and status. `_ChoiceMenu` assumes a synchronous map. [RawAutocomplete](https://api.flutter.dev/flutter/widgets/RawAutocomplete-class.html) hides empty results. DropdownMenu filters local entries and SearchAnchor pushes another view. None supplies the fixed choices and status in every state. [MenuController](https://api.flutter.dev/flutter/widgets/MenuController/close.html) already closes on ancestor scroll and resize. No new dependency, route or custom overlay system.

Add the method to `F/src/console_api.dart:24-84`, its adapter and `correlia_flutter/test/incident_console_fakes.dart`. Keep `_read`, `_answers`, `_accepted`, `_stopFor` and `_lost` gates (C:329-367,451-456,550-596). Check visit and list generation before any stamp, refusal, focus or speech effect. An answer of an older visit is dropped before it has any effect. Invalidate on dismissal, navigation including equivalent history, fold, offline, disposal or identity change. A current rights mismatch or refusal beats any visible results. Offline discard suggestions and keep selection and fixed actions. Busy and ordinary failures stay inside the dialog with Try again. Never move a list retry or reserve a server place.

P2 sends one request on each online opening. While that first request runs, remember only the current field text. On success check rights and use the opening set against the current prefix, never briefly show unfiltered hits for edited text. If complete and safe, narrow locally after the pause. Otherwise, each edit replaces the previous text and restarts a single 300 ms timer. If a call is running when the timer fires, send only the latest valid text when it settles. If the call finishes first, wait the remainder. No overlapping calls in a visit. Keep no queue. An opening failure after typing releases the visit for the newest due prefix. An opening result belongs to the visit, not to an edit. A typed prefix result belongs to both. Closing cancels the timer and forgets the text. Reopening starts independently even if the old call is still running. It may get busy. Ignore superseded prefix results, errors and stamps by edit serial, including A/B/A. Settling one only releases its own visit's in-flight state. An empty field restores the opening set. Invalid text cancels pending work. A retry uses the current prefix. While waiting retain only hits known to match under the same rule, and show "Looking for more names". Never promote a partial result to a complete directory. Use a controllable clock for all timer checks.

In all four dialogs keep the field at the top and the menu inside the viewport. Normally scroll only the names. If less than two lines of names would fit, scroll everything below the field together, including fixed options, selection, names, status, retry and help. Keep focused options in view. Put the first-50 hint at the end but announce it immediately.

Keep the four accessible field labels from the drawing, not a submit button. Use the exact P2 wording in `notes.md` under New text, Screen reader and Keyboard. The dialog bears the kind. Only the options belong inside the named listbox, not the field, help, status or Try again. Keep the drawn accessible field names. `_menuKey` (U:1015-1038) handles Home, End and Tab for options, never wrap the field with it. Wrap the field in `DefaultTextEditingShortcuts`, so that arrows stay in the field. Handle only Down, Tab, Shift+Tab and Escape before that. Prove the cursor movement in the browser test, because a widget test does not use the browser's text field.

Enter, Space or Down opens into the field when direct, or the selected option when folded to avoid raising a phone keyboard. Down from the field goes to the first match or first fixed line on empty text. Field submission moves to the first match, never commits it. Enter again selects. Up from the first line returns to the field. Keep NF16 Tab order, Escape, return focus and row shortcuts. Use full spoken values, visible keys, checked state and live status outside the list. Keep the current menu still during ordinary live reads. An applied label follows the accepted window immediately. Reopening obtains fresh suggestions.

Use Any team first, My teams with "where you are a member" second and No team third with no extra words. Keep "Any team includes incidents without a team." A real team named Any team, My teams or No team always shows its key below the divider and on its button, even with different capitalization. In the closed phone summary distinguish No team from No team net. With No team say "Filtered: 1 of 4 open, 1 of 2 resolved or closed". Otherwise show the grey key only if it differs from the name in lowercase with runs of characters outside `[a-z0-9]` replaced by one dash and edge dashes removed, as in the drawing. Storage needs no storage, Network shows net. Compare real keys exactly, never by that display abbreviation. Use "Acknowledged by me" and "Not acknowledged" for Owner. A named source shows only its name. For unnamed or removed sources show ID and the whole UUID in the menu and keep the beginning on a shortened button. A chosen identity absent from the matches stays pinned once after the fixed options. All remain usable during loading, failure, no match or offline. NF18 gives the four initial and unavailable labels. Do not show Person removed in menus.

Commit against applied criteria (U:102-121,195-215). Clear drops all names and drafts but retains group and order. Keep the existing threshold comparison, hold, omissions and freeze behavior. No team uses `team=none` and counts once. `team=key%3Anone` means a real team. In BASE No team yields 1039 and 1037. A sent `heartbeat` search, Not acknowledged, No team and an opening range of 13:55 to before 14:01 with By team leave only 1039. Lost rights can never be restored by a shortcut. Keep time correction locking and reset focus.

E1 at 1,136 effective list pixels (1352 normal window) puts Team, Owner, Rule and Source after Severity, then Clear and right-aligned Order. At 680 up to 1,136 exclusive put the four on line three. Below 680 put Status, Severity, Opened, Team, Owner, Rule, Source, Order and Group in Filters, subject to Ended only. Width alone decides. Keep short names whole. Shrink the longest direct buttons to one common cap at most 320 px, with dots and full tooltip. Wrap in folded rows and menus. The closed phone line names values in NF17 order, preserving case. Cut after 24 characters with dots, not in speech. Put the summary below Filters when needed. Use Chosen team, Chosen person, Chosen rule and Chosen source while awaiting first resolution. Do not show an unverified key.

Measured the right half of PR 207 `default` and `everything` light PNGs at normal text. Values below are approximate clear horizontal runs between controls, not guaranteed capacity. The second line can lose space to Clear and a longer severity or ended explanation. The first line's gap includes button spacing. U:700-791 caps Search plus submit at 424 and protects a 176 field before shortening time. `F/src/console_foundation.dart:284-288` and U:17-23,579-590 give effective widths, margins and stacking.

| Window | Normal list, rows | Default first / second gap px | Names normal | Double effective list, names |
|---|---|---|---|---|
| 1440 | 1224, single | 440 / 705 | line two | 720 line three |
| 1400 | 1184, single | 400 / 665 | line two | 700 line three |
| 1217 | 1001, two lines | 220 / 482 | line three | 608.5 Filters |
| 901 | 685, phone | 8 / 182 | line three | 450.5 Filters |
| 760 | 760, two lines | 8 / 241 | line three | 380 Filters |
| 680 | 680, phone | 8 / 177 | line three | 340 Filters |
| 390 | 390, phone | folded | Filters | 195 Filters |
| 320 | 320, phone | folded | Filters | 160 Filters |

Normal rail above 900, menu otherwise. All eight use menu navigation and phone rows at double text. At 300 effective pixels or less stack labels as today. Four default buttons at about 49 px overhead each plus text and gaps need roughly 380 px even before selections. In `everything` first-line gaps at the three widest are about 424, 384 and 201. Do not rely on any of them for long labels. The approved placement uses the second line rather than the gap after opening time. Keep vertical access on short windows, phone targets at least 44 px, contrast 4.5:1 text and 3:1 control edges and focus, no side scroll or clipped options. Test both sides of 679/680, 699/700, 759/760, 1183/1184 list widths, 900/901 windows and 1351/1352 normal and 1359/1360 doubled.

### Binding drawings and proof

Reference root `/mnt/f/Dev/study/`. Follow `correlia-overall-design/final/` (17 December) only where not replaced by approved parts A through D2, `correlia-list-controls/` revision 2, `correlia-search-grouping/` T1 only and `correlia-incident-grouping/`. Retain the content pins and amendments in `openspec/changes/archive/2027-01-01-incident-grouping/design.md` and its `evidence/visual-review.md`. Built baseline `correlia-incident-grouping-build/` at PR 207, `pictures.sha256` SHA-256 `4ab75e544499e59865ba665c1f97eab10949a20b36353d66809db89b54812d4b`. Respect only the five and four accepted differences in `correlia-search-times-build/differences.md` and `correlia-incident-grouping-build/differences.md`, including the existing shortened row email, Person removed alignment, line breaks, Admin, date, editing, radios, reset focus and text-only scaling. Those are not permission for new differences.

The owner chose "As drawn" in `correlia-name-filters/`, E1 and P2 only. The drawing is external, not a repository commit. `console.html`, `notes.md`, the assets and `shots.sha256` govern placement, wording, type, colors, spacing, focus and speech. Do not copy drawing code. Exclude rejected and today variants. Use the drawing's synthetic data and Berlin clock, including 14:11 exclusive, equal source suffixes, ties, long labels and the 503 open plus 12 ended cut. Do not infer new exceptions from earlier differences.

Use the 2027-01-01 No team and low-window revision. These SHA-256 pins cover the drawing and all 157 manifest images, including the 64 replaced open-menu pictures. Verify `shots.sha256` from inside `shots/`. The pinned notes list the other asset and font hashes.

```text
ddc3453d1fd6eeb0484d890dfee1f572c4d5f83c95df54dc292e880c317f460c  notes.md
2b35bb37ab14d430b10794810f1756076bf3b12b751aa37f711126c5e6449aec  console.html
f90d36e617d88ff944b5193a7a6af827af820534ad55ee9c5f618947a38c8fa4  overview.png
021c00218b21751b67e84bd0a640ffc48f3b6886cea35c92af6bf392e9c68cc4  shots.sha256
566c80c6593a24e310119ef8d9a877caa772f0feb6c10ecd836adf95488f34a8  assets/console.js
5c9c4ddfd0388746237a2e14ddd46c3dccd4f512e46bd72e03920414f9ea6121  assets/pick.css
fe8ca149d1b822e3be262bb0aea02c8ba4a1c40382ea6a2fccd5156e3cd690f9  assets/pick.js
```

Compare 78 pairs: the 67 below plus the last two rows. The existing dark Team cases already cover the added fixed line.

| State selection (exact state, no variants unless listed) | Pairs |
|---|---:|
| `names-default`, `names-all` at 1440 and 390 both themes, plus `names-filters-open`, `names-all-open` at 390 both themes | 12 |
| `names-all` light at 1400, 1217, 901, 760, 680, 320 | 6 |
| `names-all` light double at all eight table widths | 8 |
| `names-default` light 680 normal and 1440 double | 2 |
| `team-open`, `owner-open`, `rule-open`, `source-open` at 1440 and 390 light, plus `team-open` at both dark | 10 |
| `team-typed`, `menu-none`, `menu-busy`, `menu-too-long`, `menu-offline`, `team-ties`, `team-same-name`, `team-long-open` at 1440 and 390 light | 16 |
| `team-lost`, `rule-ended`, `source-west`, `live-taken`, `cut` at 1440 and 390 light | 10 |
| `team-open` light double at 1440 and 390 and light normal at 390 × 420 | 3 |
| `team-none`, `team-none-open`, `team-none-twin`, `team-none-twin-open` at 1440 and 390 light. Compare fixed versus real selection, open highlight, button and folded summary | 8 |
| `team-ties-320x568-light.png`, `team-ties-844x390-light.png`, `team-ties-390x664-light-text200.png` for low portrait, landscape and double text | 3 |

Normal text unless specified. Use existing shot dimensions. For six missing intermediate double `names-all` pictures and the short `team-open`, capture the approved `console.html?state=STATE&theme=light` with `&text=200` only for doubled states. Use 1400, 1217, 760 and 680 × 900, 901 × 800 and 320 × 700. Record reference hashes separately without changing the original folder. Compare identical theme, size, scale, scroll and data in a headless browser outside Git. Drawing left, build right, no stretching. Reviewer checks all pairs. Fix or obtain individual owner approval for each difference before the walk or PR. Widget coverage supplies the rest. During the walk try a menu once on a real phone because headless browsers cannot show whether the software keyboard covers options.

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Controls --> Router --> Controller
  Controls --> Picker --> Controller
  Controller --> IncidentConsoleApi --> Endpoint
  Endpoint --> Budget --> Reader --> PostgreSQL
  Reader --> TeamReader
```

T2. One menu visit

```mermaid
stateDiagram-v2
  Closed --> Loading: open online
  Loading --> Results: accepted
  Loading --> Retry: busy or failure
  Results --> Draft: edit
  Draft --> Loading: pause and incomplete set
  Draft --> Results: pause and complete safe set
  Retry --> Loading: retry
  Results --> Closed: select
  Loading --> Closed: dismissed or invalidated
  Retry --> Closed: cancel
  Draft --> Closed: cancel
```

T3. Lost grant

```mermaid
sequenceDiagram
  participant P as Picker
  participant C as Controller
  participant S as Server
  P->>C: prefix A
  C->>S: choices
  C->>S: live feed
  S-->>C: changed stamp
  C-->>P: discard visit and both lists
  S-->>C: old result A
  C->>C: ignore before effects
```

T4. Data boundaries

```mermaid
flowchart TD
  Link --> Parse --> Query --> Admission
  Prefix --> Admission --> Scope
  Scope --> Eligible --> Names
  Eligible --> Selections
  Scope --> Matches --> Window
  Selections --> Window
  Window --> Gates
  Names --> Gates
  Gates --> Screen
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Address, applied choices, return link | Existing router | History or choice, drop private return across sessions | Current received or canonical URI |
| Membership, assignment, labels | PostgreSQL | One read view, reopen per request | Active caller, grants, crossed incidents, placements, people and current configuration |
| Query generation, accepted labels and stamp | Incident controller and existing shared stamp gate respectively | Replace on edit or access loss, update on accepted windows | Latest compatible window under accepted rights |
| Menu text, opening set, hits, focus and visit | Open picker | One visit. Drop on close, invalidation or rights change | Current field and eligible results only |
| Pause timer, edit serial and in-flight flag | Same visit | Reset timer on edit, cancel on close. A settled request frees only its own visit | Latest valid text, no work shared across visits |
| Drafts, held rows, detail state | Existing controls, list and controller respectively | Clear, replacement, collapse or grant change as today | Existing applied, placed and frozen copies, never the suggestions |

## Failure & Visibility (FULL)

| Failure | Visible result | Recovery |
|---|---|---|
| Bad syntax | IQ6 or SG14. Local prefix error stays in picker | Correct, clear or reset, no partial read |
| Empty menu or hidden ID | No names or unavailable restriction, not an access error | Change prefix or clear |
| Busy, timeout, unsupported method | Picker status and explicit retry, list unaffected | Retry current prefix. List reads separately follow SR5 or Error |
| Old window or failed feed | Error, only same-query stale rows | Existing snapshot retry, no downgrade |
| Lost transport or server death | Offline with last success, no options | Recheck identity, then latest snapshot. User reopens menu |
| Denial, stamp change or session loss | Discard both lists and menu | Try again, replace pair or sign in at visible address |
| Obsolete request | Nobody sees or hears it by design | No retry on behalf of a former visit |

## Resource Bounds (FULL)

| Resource | Bound and behavior | At 10x and 100x |
|---|---|---|
| Server | Two admitted reads per API process including choices, no wait queue, two seconds total. No admission during overload. Hold slot until settlement | At 250k or 2.5M incidents, 10M or 100M placements, distinct and ranking may spill or expire. Fail closed without partial results |
| Menu | One request per visit at a time, one timer and current text up to 254 valid scalars for lookup. Keep at most 50 opening choices plus 50 current hits, one selected item and fixed options. One SQL lookahead. ID at most 128 scalars, label at most 254 before escaping | Transfer stays fixed. Many visits can briefly overlap until transport settles. Two server places and the same deadline apply. Narrow by typing an exact key, not by downloading more results |
| List | Zero extra requests on refresh. Up to four labels, no menu data copied to rows. One extra SQL statement at most for labels. Existing 500 combined window and feed limits | Same returned bounds. Source may inspect all placements in addition to summary work. No cache or new index without measured need and owner consent |

## Flow & State Gaps (FULL)

Use separate visit and edit identities even for A/B/A. Closing does not cancel a server read. Reject stale work before applying any late stamp. A grant change becomes known on the next accepted read. Returning from Alerts within the same session preserves the previous query and panels, never the open picker. A current access refusal is not an ordinary menu failure. Offline changes commit locally without presenting an old answer for a new query. Empty valid results never broaden.

## Measurement protocol fixed before any run

No load run at planning. The D2 evidence (`../archive/2027-01-01-incident-grouping/evidence/measurements.md:7-28,50-74`) puts the admin ungrouped snapshot median at 52.9 ms without text and 427.0 ms with `db`. It found losses even on a pass. These are comparison points, not predictions. Team, owner and rule add equality or membership work and selected labels. Source can inspect the million placements. Each remote menu request adds one admission, scope and one bounded query. Typing in a complete ASCII set adds none. The reviewer's isolated source menu took 270 to 480 ms. Five people can fill the two slots and get three busy answers even before other reads. Report actual costs, not a capacity claim.

1. Before heavy work run `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. Exit 1 means wait. Check `free -m` before compiling. Copy `/mnt/f/Dev/study/correlia-load-driver/` privately. Leave originals alone. Do not use `eval.py` for verdicts. Adapt only the copy. Save scheduling changes and raw results outside Git. Use made-up data, generated clients through decoded HTTP, both subscriptions, watermark and real admission, private embedded PostgreSQL C.utf8, free ports and isolated child logs. Remove only this run's files and cluster after shutdown. No shared Postgres, Compose changes or speed limits in CI.
2. Use D2 long history only: 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, viewer in 50 teams, admin, 100,000 activities, 2,000 firing, 1,019,804 alerts and 1,000,000 placements. Keep D1 four rule IDs, nullable teams, every third eligible owner, summaries and term frequencies. Check actual cardinalities. The copied driver uses literal `source` (`team_scope_load_test.dart:183-190`), not a selectable UUID. Use 100 deterministic UUIDs, with active names on half. Use identical seeds and ranks in both arms. NF6 separately proves 2,000 teams.
3. Give one source 90% of the alerts and spread the rest over 99. As admin, time ten snapshots each, without text and with `db`, for no names, Team, Owner, Rule, the large source, a small source and an unknown source. As viewer, time only no names and the large source. Time the first page of each of the four menus for both readers.
4. If any of these requests fails or takes more than two seconds, stop. Do not start a live run. Report it to the owner as the result.
5. The live case is the admin's slowest name filter by median, then by maximum. Run it once without text and once with `db`. Also count how many of the 45 menu requests in each comparison return names. Fewer than half is reported to the owner as a separate question. It does not fail the list comparison.

Assign the first nine of each ten alert IDs to the large source and cycle remaining IDs across the 99 others. Record actual cardinalities. Choose the smallest eligible incident ID with a resolved owner and team for Team, Owner and Rule, the lowest represented small UUID and an unused valid UUID for the miss. Choose each once before sampling. Warm each case once then time ten decoded calls, including ten empty-prefix lookups per kind and role. Record matches, omissions, medians, maxima, bytes, plans, spill, history loops and deltas against matching controls. No shortcut, combined-choice or narrow-prefix timing matrix. A failure, including busy, or a call over two seconds in isolation stops the run, not a resample.

Fix the winner separately for each text setting before live work. Use unrounded admin medians (mean of fifth and sixth ordered times), then largest maximum, then Team, Owner, Rule, large source, small source, unknown source in that order. Record the winners before proceeding.

For each setting compare 25 ordinary ungrouped lists without text and five other admin lists. The five use the same text setting in both arms and add that setting's winner only in treatment. Alternate control and treatment minutes for three rounds apiece. In each treatment minute each of the five readers opens Source at second 5 and types two bursts ending at seconds 24.7 and 44.7. Use common UUID starts `0` and `00` for the seeded sources (all 100 share those starts). Each burst is several edits under 300 ms apart, ending at that prefix, so one request is due at 25 and one at 45. Keep the menu open. Confirm over 50 eligible sources before starting. Model the three scheduled calls even on a failed opening by starting a fresh visit at the next scheduled time if necessary. Record such substitutions separately, never add retries. Preserve one outstanding request per visit. If still running, apply the newest-text rule. Record missed attempts, not replacement traffic. This is a fixed typing workload, not an estimate of actual user frequency.

Five readers × three requests × three treatment minutes gives 45 per comparison. Count nonempty successes by the minute boundary, empty replies, busy, failures, skipped or late and latency separately. Under 23 nonempty successes ask the owner about menu usability separately. No menu reply counts as a list answer. The control has no menu traffic. This measures combined contention, not isolated list overhead.

6. Use 30 independent clients with own snapshots and cursors. Commit a readable incident change and activity each second. Spread starts across the first second, 0 to 50 ms seeded request jitter, seeds 4831 + 101 × round plus lane index. Count actual commits, delivered wakes, attempts, busy share, answers, failures, first answer and longest gap by lane and kind. Include startup, never-answered lanes and the trailing gap to second 60. No credit for late completions. Missing lanes, incomplete rounds or no delivered wakes invalidate the measurement. Follow SR1 through SR5: first wake draws 0 to 1,000 ms, later signals share the deadline. Busy draws a fresh independent wait, coalesce without moving it. Explicit choices, recovery and ten-second safety checks do not wait for a wake timer. Alerts reads immediately. The 500 ms watermark poll is not a client delay. Count a failure and resume by snapshot on the next wake or safety tick.

Apply **exactly one** D2 case to each matched comparison:

1. **Control meets both conditions in all three runs.** No ordinary list goes 30 seconds without an answer and each of the other five gets its first answer within ten seconds. Treatment passes if it meets those same two conditions in all three runs. Nothing else decides.
2. **Control misses either condition in any of its three rounds.** Report that separately. Treatment then passes if both are true. The middle one of its three one-minute answer totals for the 25 ordinary lists is at least three quarters of the control's middle total. All 30 incident lists together, over the three rounds, have no more `console_read_failed` than the control has.

If a comparison fails, repeat it once with its control and the same seeds. It passes if the repeat passes. Report both. A second failure stops for the owner. In both cases report absolute and percentage answers lost, including the worst lane. Report a zero denominator as such. Show reductions even on a pass. Count failures on Incidents, not Alerts. Do not change the schedule or turn timings into CI assertions.

Budget at most 25 minutes: up to six for setup and isolated measurements (about five for requests), twelve live, six for one repeat and one for cleanup. Reserve cleanup time. If another repeat is due, setup overruns or any full comparison cannot finish, record it as incomplete, never a pass. Stop and ask the coordinator for time before running more. No shortened rounds or missing outcomes.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Reason | Reconsider when |
|---|---|---|---|
| One bounded viewer lookup and two generated records | Yes | Reach omitted identities without admin access, including ties and empty-result stamps | Another scoped method covers all four |
| Four query fields and selected labels | Yes | Exact simultaneous criteria and evidence on empty answers | Query contract is replaced |
| One transient picker and visit-local lookup state | Yes | The controller protects list rights but cannot distinguish edits or A/B/A visits. The picker owns a short-lived lookup object with the timer, opening set and serial, independently testable before rendering | Existing menu supports submitted remote pages |
| Directory cache, new table, index, service, lock, background timer, reserved slot or feature probe | No | Existing scope, budget, controls and answers cover the request | Measured failure or new owner scope |

## Risks / Trade-offs

At 1440 × 900 the drawing retains 15 rows, at 1366 × 768 eight. At 1217, 760 and 680 the third line costs a row (11 to 10, 10 to 9 and 4 to 3). At 901 three still fit. At 390 × 844 closed Filters still leaves three. Open Filters grows by 208 px, moving the first row from 540 to 748 and leaving no complete row instead of one. At 1366 three values shorten. The list cannot be browsed beyond the first 50 names. Fast reopen can mean Try again. A rename can leave the open options with the old spelling until another remote lookup or reopening. Menu reads may delay other lists. No per-person guarantee.

Known limits, not new work: a past alert alone can explain a source match, and the reader must expand the incident to see it. A removed source can still appear by ID. Only the start matches: backup misses Storage and backup platform. Only the empty-result message explains that. An old rule looks like any other. Links reveal identifiers and search text. Even with identical returned facts, lookup cost can differ. The reviewer's simplified source probe took about 500 ms for a busy source and 100 ms for a miss. Someone already holding an ID might infer traffic from timing. No timing equalization or new infrastructure.

### Size and review boundary

Count additions plus deletions against `c2883077`, not net growth. Count hand-edited YAML, ARB and browser journeys, separate generated models, dispatch, helpers and localization. Count docs in hand totals, planning and evidence separately. C rose from 3,590 to 4,226 (revised 4,210). D1 rose from 3,485 to 4,851, especially controls, times and test fixtures. D2's 2,595 became 2,731: 608 product, 2,073 tests and 50 docs plus 417 generated. Its review cut a separate label store, extra response checks, duplicated proofs and unnecessary load cases. The merged reader changed by 55 lines and controls by 120. It reused rank, menus and list placement. Tests still cost 448 more than planned. E cannot assume a static enum menu or a free lookup.

| Group | Code | Tests | Docs | Basis |
|---|---:|---:|---:|---|
| 1 Lookup | 290 | 420 | 0 | Shared scope SQL, method, YAML, access tables, budget |
| 2 List | 250 | 390 | 0 | Reuse the text path for source, exact choices including No team |
| 3 Address and controller | 220 | 380 | 0 | Parse, write, generation, adapter, session fakes |
| 4 Controls | 675 | 515 | 70 | Shared picker, pause, disclosure, speech, English and guides |
| 5 Evidence | 0 | 110 | 0 | Extend existing browser flow and measurement checks |
| Total | 1,435 | 1,815 | 70 | 3,320 hand-written |

Start with 3,760. Remove 300 for browsing, 90 for the client queue, 60 for a third SQL form, 40 for the menu removal marker, 170 for duplicate proofs and 40 for unnecessary load and browser cases. That gives the reviewed 1,320 code, 1,670 tests and 70 docs. Add 90 code and 110 tests for the typing timer, local comparison, supersession and case agreement, plus 25 code and 35 tests for No team. Reuse fixtures rather than a new load case.

One pull request, 16 tasks, five groups, five changed specs, none new. Allow 1,150 generated and 1,000 planning, review and evidence lines. At 40/30/100 bytes per hand/generated/planning line plus half for diff context, about 401 kB and 154k review tokens at three bytes each plus 20k context. Recount additions and deletions after each group. Report to the coordinator after group 3 if projected hand-written lines exceed 3,700. Stop before exceeding 4,000, 20 tasks, eight groups, three new specs, 1 MB or 250k tokens. No automatic split or waiver.

Review only failures of the brief, concrete harm by an unadmitted caller, curious viewer, stale session or conflicting grant, and regressions on main. Give steps, ask what can be deleted and record other notes once. No new machinery to fix findings without asking the owner. Round two checks fixes and their effects only. Escalate remaining blockers. Neither PR 207 observation requires editing the affected lines.

## ADRs

Keep ADRs 0003, 0017, 0043, 0048, 0050 and 0057 through 0060. No new persistence, authentication mechanism or hosting boundary.

### Archive length check

Counted the text between each MODIFIED heading and its first scenario separately, excluding surrounding whitespace. Exact access list has 458 characters, Admission does not grant every row 479, Choose grouping without applying drafts 364, Explain search results at every width 349 and Share the incident criteria without widening them 476. All five fit 500. Repeat after any amendment because strict change validation alone misses this archive check.

## Open Questions

Keep `No team starts with "zz".` for now, substituting the typed prefix. The owner will decide with the plan whether to use `Nothing starts with "zz".` instead. Recommend the latter because the fixed choice just above also says No team. The coordinator owns the review record and any short text check. The owner still decides whether to approve this plan and build. No earlier answer grants that permission.
