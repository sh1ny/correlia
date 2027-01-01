# Find an incident by team, owner, rule or source

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Controls, controller, two list calls and a lookup share identity rules. |
| T2 State | Yes | Draft, submitted page and committed filters have different lifetimes. |
| T3 Concurrency | Yes | Menu requests can race a replacement list or revoked grant. |
| T4 Boundaries | Yes | Links, generated clients and the method allowlist change. |
| T5 Volume | Yes | A source may span a million placements. |
| T6 Risk | Yes | Even a change in page order can reveal a hidden name. |

TIER: FULL

## Context

Main `c2883077` includes PR 207. S = `correlia_server/lib/src`, F = `correlia_flutter/lib`, I = `S/console/incident_console_reader.dart`, U = `F/src/incident_controls.dart`, C = `F/src/incident_feed_controller.dart`. The coordinator runs the independent design review with Opus 5.6, at most two rounds. The task list is a draft for that review, not permission to apply. Record the actual verdict separately. No owner approval yet.

### What changed since the December estimate

- A through D2 are live, not one future six-part build. D split at search and times. Grouping rearranges only the selected open rows. It cannot reach rank 501 or separate ended rows. Search includes displayed owners and rule IDs but also unrelated substrings and member summaries, not team or source names (`openspec/specs/incident-list-query/spec.md:59-90`). A source restriction follows the member, not the namespace on the incident (`S/console/incident_member_reader.dart:379-384`, `S/feed/source_names.dart:1-12`).
- December's address example is invalid on main. `F/src/incident_query.dart:32-123` rejects unknown names, writes st, severity, sort, q, from, until, group and keeps invalid time spelling for correction. SG9 and SG14 already own different wire and link errors. Preserve this order and append names. `S/generated/console_incident_query.dart:42-63` reads known keys only. D2 still silently ignores new ones. C:577-596 cannot detect that with totals, summaryMatches or groupCounts. Add change-feed to the four planned specs.
- `S/people/teams.dart:15-36,52-69,120-142` has permanent keys, not deletions. Names need not be unique. Keys can be mine, contain spaces and differ only in case. The first 50 alone cannot reach the 51st identical name. `S/endpoints/teams_endpoint.dart:8-46` is admin-only. Opening it to viewers would leak the registry. I:39-41,312-330 distinguishes a resolved person from old text. A row gives the email, not the person's UUID. Displayed owner grouping is not an identity filter.
- I:187-310,435-484 uses separate counts and ranks without text and one statement with text. There is no single old predicate over a loaded page to extend. `S/console/incident_read_budget.dart:16-87` covers two reads per process, not per viewer. The spread change already handles live contention. C:225-256,329-370,451-456 separates edits, stream loss and session replacement. A draft keystroke is not a new list generation. The router already separates visible address and private return target (`F/main.dart:127-157,184-254,428-449,841-845`).
- T1 left space in principle, not four approved buttons. U:366-399,592-632,700-791 spends it on the time, Group, Order and Clear. The built widths below replace the old assumption. The old estimate also missed menu paging, compatibility and access tests. No F counts, persistence, preloaded names, or new timer.

## Decisions

### D1: Offer exact choices and a submitted prefix

- **Choice:** Recommend one choice per kind and the shortcuts in S1. Open at the first page, type a literal start, then submit. Offer Next and Previous, not an infinite list. Keep the options independent of the current list so a reader can repair a zero-result combination.
- **Rejected:** A first-50 cap strands namesakes. Every keystroke competes with the live lists. Cascading options disappear when a different choice stops matching. A substring already has a separate meaning in Search.
- **Reversal cost:** medium for learned behavior.
- **Important:** yes, interaction and visibility.
- **Chosen by:** pending owner decision, recommendation only.

### D2: Put exact criteria in the address

- **Choice:** Recommend NF1, including tagged team keys, person and source IDs, plus the same error as D2 for unsupported answers. Show a sharing warning before selection. Use current scope to resolve the selected names. Preserve syntax on receipt, not a local label.
- **Rejected:** Display names change and collide. Emails expose more than a person ID. Raw team keys collide with mine. Not sharing these choices avoids ID disclosure but breaks the existing link promise. A version preflight can hit another process.
- **Reversal cost:** high after sharing.
- **Important:** yes, durable links and new stable person identifiers. A recipient can correlate two links even without list access. Only the owner can accept this trade-off.
- **Chosen by:** pending owner decision, recommendation only.

### D3: Fit the existing frame

- **Choice:** Recommend four directly accessible triggers where the other controls are direct, an additional line if needed and four choices inside Filters elsewhere. Keep the current direct controls and their relative order. The designer determines precise placement, text, shortening and menu geometry. Require approved, pinned drawings before build.
- **Rejected:** A second disclosure at desktop width hides applied choices. Shrinking search without a lower bound loses the text being edited. A fixed wide row cannot fit at 680.
- **Reversal cost:** medium.
- **Important:** yes, screen space and speech.
- **Chosen by:** pending owner decision, recommendation only. The existing fold and immediate application come from item 757, not approval of these additions.

### D4: Reuse scoped reads and Flutter menus

- **Choice:** One additional viewer method, one common choice projection and one transient picker. Keep the list, access gate, controller and their schedules. Use the returned selections as the compatibility signal.
- **Rejected:** A local menu misses unreturned rows. Adding choices to all live reads pays for four searches when no menu is open. Per-kind endpoints duplicate checks. No independent directory, selection store, custom overlay infrastructure or concurrency service.
- **Reversal cost:** low inside the approved behavior, medium for generated clients.
- **Important:** no, implementation of D1 and D2 within the existing boundary.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Four in one PR | Drop or split | medium | yes | owner pending |
| S2 | Limits | Existing behavior, no later work | Empty controls | low | yes | user |
| D1 | Find | Submit and page | First 50 only | medium | yes | owner pending |
| D2 | Links | Share exact IDs | Names or private local state | high | yes | owner pending |
| D3 | Layout | Direct or Filters | More disclosures | medium | yes | owner pending |
| D4 | Implementation | One scoped lookup | Four or eager | medium | no | agent |

## Assumptions

The proposed interaction fits an approved drawing. If it does not, return to the owner before changing behavior. Cost estimates are not measurements. E adds no account lookup for machine strings. A normal viewer may learn the identifier of an eligible owner only if D2 is approved.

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
| `incidentConsole.choices(kind, prefix, offset)` | No existing viewer call reaches all eligible names. Require all inputs, including zero offset. A by-name `ConsoleChoiceKind` enum has team, owner, rule, source. The grouping enum lacks source and must never offer grouping by it. |
| `ConsoleNameChoice(kind, id, label, removed)` | A label alone cannot distinguish keys or carry a rename. Use exact untagged ID, displayed text and a boolean defaulting false, true only for an inactive person. Kind distinguishes selected values across domains. TeamInfo lacks owner removal and cannot represent a mixed answer. |
| `ConsoleNamePage(items, more, accessStamp)` | A bare list cannot detect a lost grant on an empty page or distinguish exactly 50. No total or cursor store. |
| `ConsoleIncidentSnapshot.selectedNames: List<ConsoleNameChoice>?` | Rows need not exist or identify the selected source. Return up to four specific labels in kind order, no shortcuts. Null or absent only without names or from older servers. Empty proves support. No separate version flag. |

Add exactly the unary method to `S/people/sign_in_module.dart:72-84` and `correlia_server/test/e2e/call_access_e2e_test.dart:35-58`. Mirror `S/endpoints/incident_console_endpoint.dart:13-57`: require login, People.admit, validate decoded inputs, OperatorRuntime.readerOf, shared static budget, then `IncidentConsoleReader` using `_list` (I:49-57). Extend `IncidentSearch.of` (`S/console/incident_search.dart:9-34`) with NF2 after existing errors. Use the team key validator, translate its error, keep rule syntax from `S/correlation/correlation_document.dart:152,242` and require exact lowercase 8-4-4-4-12 hex UUID spelling, not a permissive conversion. No trimming of keys or menu prefixes. Reject C0, DEL, C1 and unpaired surrogates. No reflecting inputs, SQL fragments, email, names or options in errors, logging or metrics. Keep framework decoding separate from business errors.

Use the existing `TeamReader.openList`, `ReadScope.caller`, parameters and `reads` (`S/people/team_access.dart:20-41,133-180`). Never call teams.search, enumerate account or configuration rows to the client or add a second access rule. Factor one set of fixed SQL fragments by kind inside I. Use bound values only. Reuse those fragments for a single exact-label statement with only requested branches joined by UNION ALL, filtering IDs at source, and for a single requested menu branch. Skip the label statement for shortcuts alone or no names. Every branch runs under the same repeatable read as its stamp. Never fetch labels via four follow-up calls.

| Kind | Eligible identities and labels | Match on an already readable incident |
|---|---|---|
| Team | Project team.key as team_id and team.name, apply scope.reads to that non-null assignment with caller c. This uses the same decision even for a denying override. Include readable empty teams. Always show key in options and full selection details, including real My teams or No team. | Exact i.team_id after removing one `key:`. For mine use EXISTS on team_member for c.id and i.team_id, including for admins. This is a restriction, never a grant. |
| Owner | Start with distinct owner_ref from readable crossed parents, join only complete `person:` plus lowercase person.id as in I:39-41. Label by email, keep inactive flag. Never offer an unresolved machine, invitation or unrelated person. | Free uses IS NULL. Me uses `person:` plus c.id. For a UUID require the exact resolved reference, not merely a string resembling an unresolved person. Use the scoped selected person result or an existence check. Never match the displayed email as an identity. |
| Rule | Distinct original rule_id from the same parents. No catalog lookup. Label is ID. | Exact i.rule_id across namespaces. |
| Source | Distinct available alerts."sourceInstance" via incident_alerts under those parents. Keep departed rows. Left join `sourceNames` for only those IDs. Configured disabled sources keep names. Unnamed or removed use full ID, never ambiguous suffixes. Missing alert gives no option. | EXISTS on the parent and member alert with the exact source ID. No active test, namespace inference or independent Alerts grant. The accessible parent already permits those facts. |

For menus use [starts_with](https://www.postgresql.org/docs/16/functions-string.html) on lower(label) and lower(bound prefix), not wildcard LIKE. Apply database case folding before `COLLATE "C"` ordering, then exact ID with C, then [LIMIT 51 OFFSET](https://www.postgresql.org/docs/16/queries-limit.html). Drop the lookahead before serialization. No collision decision based on hidden names. Registered email and source name uniqueness and exact rule IDs avoid same-label people or rules. Show source ID with a name in the menu so even a name resembling an ID is distinct. Offset is not a snapshot. A rename between pages can repeat or skip an item. Find again resets the page. No retry loop. At the maximum offset do not offer a next request outside the supported range.

### List and compatibility

Append the same conjunction to `matching` for open and ended and set `restricted` for any name (I:199-224). Include team_id in the text path's readable CTE whenever needed even without grouping. Use the supplied callerId inside CTEs without c. Preserve the four unfiltered totals. Keep text candidates before their summary join. A source hit and a text hit need not use the same alert. Never multiply rows by joining placements into rank or counts. For source with no text, prefer one matching-ID relation in the existing single-statement text path, omitting direct text and summary work when q is absent, rather than scan history in counts and again in each rank. Keep summaryMatches as required by SG7 and SG10 for bounds. With text, one source semijoin plus the existing summary pass may each visit history. Inspect actual plans. For other nontext choices keep the simple counts and bounded selects. Leave the selected plus changed projection, cursor and feed untouched (I:78-122,312-418). No unrelated #207 fixes.

Extend `readIncidentLink` and `incidentAddress`, preserve duplicate detection and strict decoding. Use Uri encoding once. `team=storage` remains invalid, so both existing negative tests (`correlia_flutter/test/console_shell_test.dart:3669,3683`) stay. Unknown valid IDs and hidden ones have exactly the same normal answer. Keep an unresolved trigger generic until accepted data arrives. Never display raw link input as a resolved choice. An eligible selection remains named even if another condition excludes every incident. A shortcut is local wording, not a server label. A shared key or rule can itself contain a name. Anyone with history, logs of URLs or a pasted link can read criteria, including search text. A link neither proves existence nor grants access. Do not put prefixes, display emails, removal facts or permissions in links. Use the current privacy hint pattern before selecting.

C:577-596 adds one presence test under the same generation and stamp gates. No extra version check per row. An older client omits the four fields and gets no selectedNames. D2 rejects new links under IQ6 but ignores unknown wire keys. New clients reject such answers under NF13. A missing choices method shows the local menu error, not empty results. If a later filter needs a signal, a monotonically increasing supported query revision on each answer could cover later generations. A present E collection alone cannot prove a later key was honored. Build no such field now. Upgrade every API process first, verify filtered snapshot, feed and lookup, then serve and reload the console. During a mixed pool tolerate explicit errors only. Roll back the console and reload before servers. Links remain intact and fail visibly on the old console. No schema work.

### Interaction and layout

Use existing `_Menu`, trigger, `MenuAnchor`, `MenuItemButton`, note and focus shortcuts (U:795-992), Flutter TextField and the existing English ARB. Put the submitted field, actions, status and bounded scrollable choices in one transient stateful menu body reused for each kind. `_ChoiceMenu` alone assumes all values arrive in a synchronous map. Share the trigger and frame instead of changing the four static menus' semantics. [RawAutocomplete](https://api.flutter.dev/flutter/widgets/RawAutocomplete-class.html) handles highlights but its floating option list follows edits and disappears without options. It would still need a separate persistent panel for empty, failure, paging and shortcuts. DropdownMenu filters local entries. SearchAnchor pushes a search view rather than reusing the existing focus and fold behavior. [MenuController](https://api.flutter.dev/flutter/widgets/MenuController/close.html) already closes on ancestor scroll and resize. Keep key handling inside menuChildren as in C's review. No package, new route, HTML or fork. Verify field focus and scrolling first with the scoped widget case. Do not copy drawing code.

Add the method to `F/src/console_api.dart:24-84`, its adapter and `correlia_flutter/test/incident_console_fakes.dart`. Keep the request under C's existing `_read`, `_answers`, `_accepted`, `_stopFor` and `_lost` gates (C:329-367,451-456,550-596). Have the picker supply a current-visit check including submission serial and open state. Test both checks before **any** stamp, error or focus effect. Invalidate synchronously on edit, dismissal, supersession, fold, navigation including equivalent history, offline, disposal or identity change. A stale refusal cannot clear a new session. Close on lost transport and discard options. Reopening offline offers local choices and removal only. A server-side busy or ordinary picker failure is local and explicitly retried. Never route it through the list busy timer. Keep at most one outstanding lookup per controller, with only the newest still-current requested page waiting behind it. Clear that pending request on invalidation. Do not cancel list work or reserve a server place. This coalescing has no timer. A disabled session never starts a lookup.

Open with an empty prefix and focus in the field. Show Any and the kind's shortcuts independently of hits. Do not prefetch on list load. A typed prefix never changes history. Suppress old hits immediately. Show progress on submit, a text error for invalid characters or length, and distinct no matches, busy, offline and failed states. Find submits page zero, even for an empty prefix. Previous and Next replace that page under the same submitted prefix. Return focus to the field after paging and announce the new range without a total. Preserve editing arrows and spaces. Down enters results, then Up, Down, Home and End move there. Tab and Shift-Tab follow visual order through field, actions and results and leave the menu in the corresponding direction. Keep Escape, outside dismissal and selection local to the innermost menu, restoring focus under IQ13. Enter in a field submits only its own form. Preserve Enter and Space on a row. Mark the selected option by ID, never by label. Use checked and expanded semantics, full accessible names, help and polite status. Do not speak obsolete results or bypass the existing list announcement rules.

A changed selection uses U:102-121,195-215 against applied values, not drafts. Include all four fields in `clear`, `filters` and the disclosure, not in the visible q count. Keep the existing default comparison in `F/src/incident_list_page.dart` for threshold suppression. Keep the current menu page still during normal live work, including a rename. On choice use the ID and let the next window resolve it. A renamed or vanished choice cannot restore a stale label. A list reading hold defers movement, not facts, subject to IQ16 freezes. Do not edit frozen placement or rearrange the flat list. Clear keeps the disclosure state, Status or closed Filters focus and the existing order/group note. Show all incidents is a full reset. Time correction locks name triggers too.

Use the T1 wording for existing criteria and append selected kinds to the brief summary, not a series of clipped IDs. For NF17 the proposed collapsed text is "Open only, error and above, opened 14:05 to 14:11, by team, newest first, team, owner, rule, source". Speech and expanded controls identify Storage (storage), alex@example.test, disk-pressure and monitor-east. Show "Filters, 7 set", "Filtered: 1 of 4 open" and no ended section. In the unmodified six-row fixture Storage alone gives "Filtered: 2 of 4 open, 1 of 2 resolved or closed". Ended only with disk-pressure gives "Filtered: 1 of 2 resolved or closed". With a held move or omissions keep IQ12 and SG16-L priority and the footer. A hidden or invented ID gives the normal empty explanation, not a special denial. Owner-approved wording supersedes proposed wording only after the plan records it.

Measured the right half of PR 207 `default` and `everything` light PNGs at normal text. Values below are approximate clear horizontal runs between controls, not guaranteed capacity. The second line can lose space to Clear and a longer severity or ended explanation. The first line's gap includes button spacing. U:700-791 caps Search plus submit at 424 and protects a 176 field before shortening time. `F/src/console_foundation.dart:284-288` and U:17-23,579-590 give effective widths, margins and stacking.

| Window | Normal list, rows | Default first / second gap px | Names normal | Double effective list, names |
|---|---|---|---|---|
| 1440 | 1224, single | 440 / 705 | direct | 720 direct |
| 1400 | 1184, single | 400 / 665 | direct | 700 direct |
| 1217 | 1001, two lines | 220 / 482 | direct | 608.5 Filters |
| 901 | 685, phone | 8 / 182 | direct | 450.5 Filters |
| 760 | 760, two lines | 8 / 241 | direct | 380 Filters |
| 680 | 680, phone | 8 / 177 | direct | 340 Filters |
| 390 | 390, phone | folded | Filters | 195 Filters |
| 320 | 320, phone | folded | Filters | 160 Filters |

Normal rail above 900, menu otherwise. All eight use menu navigation and phone rows at double text. At 300 effective pixels or less stack labels as today. Four default buttons at about 49 px overhead each plus text and gaps need roughly 380 px even before selections. In `everything` first-line gaps at the three widest are about 424, 384 and 201. Do not rely on any of them for long labels. Preserve both current lines and allow another direct line where needed. Keep vertical access on short windows, phone targets at least 44 px, contrast 4.5:1 text and 3:1 control edges and focus, no side scroll or clipped options. Test both sides of 679/680, 699/700, 759/760, 1183/1184 list widths, 900/901 windows and 1359/1360 doubled.

### Binding drawings and proof

Reference root `/mnt/f/Dev/study/`. Follow `correlia-overall-design/final/` (17 December) only where not replaced by approved parts A through D2, `correlia-list-controls/` revision 2, `correlia-search-grouping/` T1 only and `correlia-incident-grouping/`. Retain the content pins and amendments in `openspec/changes/archive/2027-01-01-incident-grouping/design.md` and its `evidence/visual-review.md`. Built baseline `correlia-incident-grouping-build/` at PR 207, `pictures.sha256` SHA-256 `4ab75e544499e59865ba665c1f97eab10949a20b36353d66809db89b54812d4b`. Respect only the five and four accepted differences in `correlia-search-times-build/differences.md` and `correlia-incident-grouping-build/differences.md`, including the existing shortened row email, Person removed alignment, line breaks, Admin, date, editing, radios, reset focus and text-only scaling. Those are not permission for new differences.

E has no approved drawing yet. The coordinator has the state list in `/mnt/f/Dev/Orca/Workspace/Mastermind/projects/correlia-name-filters-drawing-list.md`. Before approval add the new folder, revision or commit, manifest and asset hashes, wording, layout and actual count to this section. All placement, size, spacing, colors, glyphs, type, text and states in the approved set bind the build. Do not infer them from this brief. Take **every** E manifest entry once, including all scroll positions and variants. Require at least the following coverage before freezing it. Add a missing reference before build, never select by eye after seeing results.

- Every state 1 through 11 and named variant at 1440 × 900 and 390 × 844 normal, both themes. Include closed and open Filters as applicable, all four menus, empty, busy, slow, retry, refusal, unsupported, offline, long, removed, duplicate, unavailable, zero, held, renewed and cut states. Capture both ends when the action is offscreen.
- For 1, 2, 4 and 7 add light normal at 1400 × 900, 1217 × 900, 901 × 800, 760 × 900, 680 × 900 and 320 × 700 and light double text at all eight. For 1 and 2 add 679 × 900 normal and 1359 and 1360 × 900 double light. For 4 and 7 add short 390 and 1440 × 420 light. Use the `fit` row count at both main sizes. Widget coverage supplies the full theme and scale cross product. Include any further changed screen in the approved manifest before acceptance.
- Use D2's six incidents 1042 to 1037, sam@example.test, 30 December 2026 15:20 Berlin, `sameName`, `longTeam`, `longOwner`, `taken`, `noStorage`, `fit` and `sg6` from its design. monitor-east `3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` supplies all alerts except state 7. There only the departed Disk 95%_full of 1042 uses monitor-west `0a863152-7a4e-4b09-9c61-2de84e5c91d7` in a shared namespace. Remove both names to expose the equal suffix. For Support use 51 keys support-01 through support-51. For the combined choice use 14:11 exclusive, not 14:10. For lost Storage retain 1041, 1039 and 1037. For the cut use disk-pressure over 503 open and 12 ended.
- Capture headlessly outside Git at identical viewport, scale, theme, position, clock and synthetic data. Pair drawing left, build right without stretching. Record hashes, row counts, focus, contrast and discrepancies. Have the reviewer inspect each pair. Fix or obtain individual owner acceptance before a walk or PR. No test reads drawings, plans or guides.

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
  Loading --> Page: accepted
  Loading --> Retry: busy or failure
  Page --> Draft: edit
  Draft --> Loading: Find
  Page --> Loading: next or previous
  Retry --> Loading: retry
  Page --> Closed: select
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
  P->>C: Find A
  C->>S: choices
  C->>S: live feed
  S-->>C: changed stamp
  C-->>P: discard visit and both lists
  S-->>C: old page A
  C->>C: ignore before effects
```

T4. Data boundaries

```mermaid
flowchart TD
  Link --> Parse --> Query --> Admission
  Prefix --> Admission --> Scope
  Scope --> Eligible --> Page
  Eligible --> Selections
  Scope --> Matches --> Window
  Selections --> Window
  Window --> Gates
  Page --> Gates
  Gates --> Screen
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Address, applied choices, return link | Existing router | History or choice, drop private return across sessions | Current received or canonical URI |
| Membership, assignment, labels | PostgreSQL | One read view, reopen per request | Active caller, grants, crossed incidents, placements, people and current configuration |
| Query generation, accepted labels and stamp | Incident controller and existing shared stamp gate respectively | Replace on edit or access loss, update on accepted windows | Latest compatible window under accepted rights |
| Menu text, page, highlight and visit number | Open picker | One visit, invalidate on edit or close | Current submitted prefix, offset and accepted page |
| In-flight and pending page | Controller | Settle once, forget obsolete pending work | Latest current request only |
| Drafts, held rows, detail state | Existing controls, list and controller respectively | Clear, replacement, collapse or grant change as today | Existing applied, placed and frozen copies, never the suggestions |

## Failure & Visibility (FULL)

| Failure | Visible result | Recovery |
|---|---|---|
| Bad syntax | IQ6 or SG14. Local prefix error stays in picker | Correct, clear or reset, no partial read |
| Empty menu or hidden ID | No names or unavailable restriction, not an access error | Change prefix, go back a page or clear |
| Busy, timeout, unsupported method | Picker status and explicit retry, list unaffected | Retry same page. List reads separately follow SR5 or Error |
| Old window or failed feed | Error, only same-query stale rows | Existing snapshot retry, no downgrade |
| Lost transport or server death | Offline with last success, no options | Recheck identity, then latest snapshot. User reopens menu |
| Denial, stamp change or session loss | Discard both lists and menu | Try again, replace pair or sign in at visible address |
| Obsolete request | Nobody sees or hears it by design | No retry on behalf of a former visit |

## Resource Bounds (FULL)

| Resource | Bound and behavior | At 10x and 100x |
|---|---|---|
| Server | Two admitted reads per API process including choices, no wait queue, two seconds total. No admission during overload. Hold slot until settlement | At 250k or 2.5M incidents, 10M or 100M placements, distinct and ranking may spill or expire. Fail closed without partial results |
| Menu | One open visit, one in flight and one pending per controller. Prefix 254 scalars, page 50 plus one SQL lookahead, no client accumulation. At most 50 labels and IDs of up to 254 and 128 scalars, respectively, before escaping | Transfer stays fixed. Late OFFSET pages may scan most eligible names. Up to 40 pages for 2,000 teams or 400 for 20,000 eligible people, ten or a hundred times more at scale |
| List | Zero extra requests on refresh. Up to four labels, no menu data copied to rows. One extra SQL statement at most for labels. Existing 500 combined window and feed limits | Same returned bounds. Source may inspect all placements in addition to summary work. No cache or new index without measured need and owner consent |

## Flow & State Gaps (FULL)

Make a new visit even for A after A/B/A. Closing the menu does not stop a submitted server read. Invalidate local work before applying any late stamp. A grant change becomes known on the next accepted read, not at the instant of revocation. Returning from Alerts within the same session preserves the previous query and panels, never the open picker. A current access refusal is not an ordinary menu failure. Offline changes commit locally without presenting an old answer for a new query. Empty valid results never broaden. Prefix paging is current per request, not across pages.

## Measurement protocol fixed before any run

No load run at planning. The D2 evidence (`../archive/2027-01-01-incident-grouping/evidence/measurements.md:7-28,50-74`) puts the admin ungrouped snapshot median at 52.9 ms without text and 427.0 ms with `db`. It found losses even on a pass. These are comparison points, not predictions. Team, owner and rule add equality or membership work and selected labels. Source can inspect the million placements. A menu adds one admission, scope and one paged SQL query per open, Find, page or retry, none per keystroke or live refresh. Five people can fill the two slots and get three busy answers even before other reads. Report actual costs, not a capacity claim.

1. Before heavy work run `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. Exit 1 means wait. Check `free -m` before compiling. Copy `/mnt/f/Dev/study/correlia-load-driver/` privately. Leave originals alone. Do not use `eval.py` for verdicts. Adapt only the copy. Save scheduling changes and raw results outside Git. Use made-up data, generated clients through decoded HTTP, both subscriptions, watermark and real admission, private embedded PostgreSQL C.utf8, free ports and isolated child logs. Remove only this run's files and cluster after shutdown. No shared Postgres, Compose changes or speed limits in CI.
2. Use D2 long history only: 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, viewer in 50 teams, admin, 100,000 activities, 2,000 firing, 1,019,804 alerts and 1,000,000 placements. Keep D1 four rule IDs, nullable teams, every third eligible owner, summaries and term frequencies. Check actual cardinalities. The copied driver uses literal `source` (`team_scope_load_test.dart:183-190`), not a selectable UUID. Substitute 100 deterministic valid source UUIDs by alert ID modulo 100, half with active names, before seeding both sides. Use the same seed, data and starting ranks. The separate NF6 test proves 2,000 teams. Do not change the live baseline for that test.
3. For viewer and admin separately, both without text and with `db`, warm once and time ten decoded snapshots each for no names, Team, Owner, Rule, Source and all four. Keep grouping off. Choose an eligible tuple from the lowest numbered readable crossed incident with a team, resolved owner and available source that matches `db`, taking the smallest source ID there. Use its team and owner for exact singles, its rule and source for the other singles, and all four together. Record IDs and cardinalities. If no tuple exists stop and correct the fixture before measuring either side. Also sample My teams, Me and Free in isolation. For each kind and scope time an empty prefix and a narrowing prefix (first three characters of that tuple's label), first page. Record query plans, spill, joins, history loops, full matches, omissions, response bytes, p50, p95, max, successes, busy and failures. Compare lists to the same scope and text without names. Record additional SQL and wall time, not just totals.
4. Fix winners in writing before live work. Within each scope and text setting rank all named cases, including shortcuts and the intersection, by greatest unrounded median (mean of fifth and sixth sorted times), then greatest maximum, then Team, Owner, Rule, Source, all four, mine, me, free in this order. Rank menu requests per scope the same way, ties Team, Owner, Rule, Source, empty before narrow. Require ten successful samples per candidate. Report any failure, never treat it as fast or choose a survivor from incomplete samples. Warm and measure ten quiet feeds for each winning list and matched control. For each text setting use the slower winning scope by that same median then maximum, admin first on a tie. This bounds live work to two comparisons instead of D2's possible four. Publish both scopes' isolated results and state which scope did not run live.
5. For each setting compare 25 ordinary ungrouped lists without text and five other lists, no names in control versus that setting's winner on the five. The five search `db` in **both** arms of the text comparison only. In the treatment each of the five also submits its scope's slowest menu request at seconds 5, 25 and 45, independent of list work, skipping and recording an outstanding lookup rather than stacking calls. No automatic menu retries. Measure menu attempts, successes, failures, busy, skipped and latency separately. This measures combined contention, not list-only overhead. Do not count a menu as an incident list answer. Report unusable menus even if lists pass. Alternate control and treatment minutes for three rounds apiece per setting.
6. Use 30 independent clients with own snapshots and cursors. Commit a readable incident change and activity each second. Spread starts across the first second, 0 to 50 ms seeded request jitter, seeds 4831 + 101 × round plus lane index. Count actual commits, delivered wakes, attempts, busy share, answers, failures, first answer and longest gap by lane and kind. Include startup, never-answered lanes and the trailing gap to second 60. No credit for late completions. Missing lanes, incomplete rounds or no delivered wakes invalidate the measurement. Follow SR1 through SR5: first wake draws 0 to 1,000 ms, later signals share the deadline. Busy draws a fresh independent wait, coalesce without moving it. Explicit choices, recovery and ten-second safety checks do not wait for a wake timer. Alerts reads immediately. The 500 ms watermark poll is not a client delay. Count a failure and resume by snapshot on the next wake or safety tick.

Apply **exactly one** D2 case to each matched comparison:

1. **Control meets both conditions in all three runs.** No ordinary list goes 30 seconds without an answer and each of the other five gets its first answer within ten seconds. Treatment passes if it meets those same two conditions in all three runs. Nothing else decides.
2. **Control misses either condition in any of its three rounds.** Report that separately. Treatment then passes if both are true. The middle one of its three one-minute answer totals for the 25 ordinary lists is at least three quarters of the control's middle total. All 30 incident lists together, over the three rounds, have no more `console_read_failed` than the control has.

If a comparison fails, repeat it once with its control and the same seeds. It passes if the repeat passes. Report both. A second failure stops for the owner. In both cases report absolute and percentage answers lost, including the worst lane. Report a zero denominator as such. Show reductions even on a pass. Count failures on Incidents, not Alerts. Do not change the schedule or turn timings into CI assertions.

Budget at most 25 minutes: up to six for setup and isolated measurements, twelve live, six for one repeat and one for cleanup. Reserve cleanup time. If another repeat is due, setup overruns or any full comparison cannot finish, record it as incomplete, never a pass. Stop and ask the coordinator for time before running more. No shortened rounds or missing outcomes.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Reason | Reconsider when |
|---|---|---|---|
| One paged viewer lookup and two generated records | Yes | Reach omitted identities without admin access, including ties and empty-page stamps | Another scoped method covers all four |
| Four query fields and selected labels | Yes | Exact simultaneous criteria and evidence on empty answers | Query contract is replaced |
| One transient picker and current-request check | Yes | Search inside menus and stale A/B/A answers | Existing menu supports submitted remote pages |
| Directory cache, new table, index, service, lock, background timer, reserved slot or feature probe | No | Existing scope, budget, controls and answers cover the request | Measured failure or new owner scope |

## Risks / Trade-offs

Another control line can hide an incident. Long names and duplicate keys take space. Phone readers scroll farther and must open Filters for full values. A prefix requires the beginning of a name and a submit action. Next can move after a rename. A frozen page can show an old spelling. A group and an owner filter need not mean the same thing for legacy text. The user may see an unavailable filter rather than an explanation of what was removed. A copied ID can be correlated outside Correlia. Busy menus need manual retry and may delay unrelated reads. No per-person guarantee.

### Size and review boundary

Count additions plus deletions against `c2883077`, not net growth. Count hand-edited YAML, ARB and browser journeys, separate generated models, dispatch, helpers and localization. Count docs in hand totals, planning and evidence separately. C rose from 3,590 to 4,226 (revised 4,210). D1 rose from 3,485 to 4,851, especially controls, times and test fixtures. D2's 2,595 became 2,731: 608 product, 2,073 tests and 50 docs plus 417 generated. Its review cut a separate label store, extra response checks, duplicated proofs and unnecessary load cases. The merged reader changed by 55 lines and controls by 120. It reused rank, menus and list placement. Tests still cost 448 more than planned. E cannot assume a static enum menu or a free lookup.

| Group | Code | Tests | Docs | Basis |
|---|---:|---:|---:|---|
| 1 Lookup | 340 | 520 | 0 | Shared scope SQL, method, YAML, access tables, budget |
| 2 List | 300 | 455 | 0 | Both match paths, selected labels, joins and cut |
| 3 Address and controller | 240 | 435 | 0 | Parse, write, generation, adapter, session fakes |
| 4 Controls | 670 | 590 | 70 | One remote menu, disclosure, speech, English and operator guides |
| 5 Evidence | 0 | 140 | 0 | Extend existing browser flow and measurement checks |
| Total | 1,550 | 2,140 | 70 | 3,760 hand-written |

16 tasks, five groups, five changed specs, none new. December proposed 16/5, 1,340 + 1,820, 1,050 generated, 760 plan, 351 kB, 137k tokens. Allow 1,200 generated and 1,000 planning, review and evidence lines. At 40/30/100 bytes per hand/generated/planning line plus half for diff context, 429.6 kB, about 164k review tokens at three bytes each plus 20k context. Recount after each group. Stop before exceeding 20 tasks, eight groups, three new specs, 4,000 hand lines, 1 MB or 250k tokens, or reaching half again the original estimate (4,740 hand). Escalate predicted overruns, not just actuals.

Alternative standalone split: Team and Owner including the shared menu and recovery first, roughly 12 tasks, five groups, 1,100 code, 1,450 tests, 50 docs, 900 generated and 750 planning (309 kB, 123k tokens). Then Rule and Source including departed members, about nine tasks, four groups, 600 code, 920 tests, 30 docs, 400 generated and 550 planning (194 kB, 85k tokens). Each would ship its own complete links, compatible answers, pictures and measurements. Do not build reserved kinds. The split repeats verification and needs a fresh proof of support in part two. Owner decides before any split.

Review only failures of the brief, concrete harm by an unadmitted caller, curious viewer, stale session or conflicting grant, and regressions on main. Give steps, ask what can be deleted and record other notes once. No new machinery to fix findings without asking the owner. Round two checks fixes and their effects only. Escalate remaining blockers. Neither PR 207 observation requires editing the affected lines.

## ADRs

Keep ADRs 0003, 0017, 0043, 0048, 0050 and 0057 through 0060. No new persistence, authentication mechanism or hosting boundary.

### Archive length check

Counted the text between each MODIFIED heading and its first scenario separately, excluding surrounding whitespace. Exact access list has 458 characters, Admission does not grant every row 479, Choose grouping without applying drafts 364 and Share the incident criteria without widening them 476. All four fit 500. Repeat this check after any amendment because strict change validation alone misses this archive check.

## Open Questions

Owner decisions S1 and D1 through D3 remain open, particularly disclosure of stable person IDs. The designer supplies the missing drawings. The coordinator owns review and the approval request. Do not build on the strength of earlier approvals.
