# Search incidents by text and opening time

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Controls, router, controller, both list calls and reader share one query. |
| T2 State | Yes | Draft, invalid, committed, held and frozen states differ. |
| T3 Concurrency | Yes | A late answer can follow a grant change or edit. |
| T4 Boundaries | Yes | Shared links, generated wire fields and errors. |
| T5 Volume | Yes | Historical placements grow beyond the returned window. |
| T6 Risk | Yes | A reason, count or missing place could reveal another team's incident. |

TIER: FULL

## Context

Baseline `de9c35b4`. Scope is in proposal.md. S means `correlia_server/lib/src`, F means `correlia_flutter/lib`, I is `S/console/incident_console_reader.dart`, C is `F/src/incident_feed_controller.dart`, L is `F/src/incident_list_page.dart`. Round one of the independent Opus 5.6 review requested changes to the load protocol. The second and last review requested the equal-size control and pass rule below. On 2026-12-31 the owner chose "Approve plan and build" on item 757.

- `S/endpoints/incident_console_endpoint.dart:14-47` admits before cursor and budget. `S/console/incident_read_budget.dart:6-34,52-82` owns the two slots and two-second repeatable read. I:49-52,85-103,179-253 scopes activity separately and uses distinct counts, open and ended selections. I:253-303,330-350 projects selected plus changed IDs and reads configurations. I:358-364 drops sub-microsecond precision on display. Never filter on that DTO.
- `S/people/team_access.dart:31-41,134-151` grants by one nullable incident team and stamps current rights. I:267,287,389-404 and `F/src/incident_words.dart:26-45` define the displayed actor and parts. `S/console/incident_member_reader.dart:375-384,424` reads the alert's current summary, not a copy at departure.
- `F/main.dart:111-157,187-216,410-431,815-817,866-928` retains the received URI, separates the return link, starts the pair and uses Alerts for a bad link. `F/src/incident_query.dart:13-70` accepts three keys. C:227-275,350-370,474-497,577-590 resets on a real choice, checks recovery, accepts by generation and stamp, and checks only two counts for a nondefault. `S/generated/console_incident_query.dart:34-48` reads only known keys. A C answer can therefore pass that check while ignoring every new restriction.
- L:144-158,225-254,299-335,398-434 separates placed from current rows. Five seconds applies to pointer activity, not scroll, focus, selection or an open panel. `F/src/incident_controls.dart:11-16,38-111,117-171` provides menus, folding, focus and Clear. `F/src/console_foundation.dart:370-409` uses the browser's local time and offset. `F/src/incident_words.dart:67-74` uses the short clock today and dated time on other days.

## Decisions

### D1: Commit one kind of input at a time

- **Choice:** Search or Enter submits text. Apply or Enter submits both bounds. Menus act at once on committed values. Clear search and Remove times act immediately. Use SG12 and keep the link through sign-in and sign-out on Incidents.
- **Rejected:** Sending drafts with a menu can publish private text or half an interval. Searching per keystroke also multiplies history scans.
- **Reversal cost:** medium.
- **Important:** yes, visible behavior.
- **Chosen by:** user, planning instructions, including the coordinator's clarification of item 757. "Yes, at once" concerns a committed choice.

### D2: Follow the approved drawing and typed time entry

Owner decisions on 2026-12-31, verbatim:

- "build it as drawn, with one new line above the filters?" "As drawn"
- "how should people enter opening times?" "Typed only"
- "build search and grouping as one pull request or two?" "Two: Search and times first, then grouping"

- **Choice:** One new line and T1. Ship this change alone. These answers cover the drawing, T1 and the split. Item 757 records separate plan and build approval.
- **Rejected:** Extra lines hide more rows. T2 adds dialogs but still needs typed precision and a repeated-hour choice. Do not reserve space or add arguments for a later change.
- **Reversal cost:** medium.
- **Important:** yes, user-facing behavior and delivery.
- **Chosen by:** user, the owner on 2026-12-31.

### D3: Keep the live checks

- **Choice:** Use the existing checks even off tab. Retain the same controller, admission and budget. Inherit Spread live reads (SR1 to SR5) from PR #204. Do not change the schedule for search.
- **Rejected:** Wake-ups alone miss grant edits, summary changes without incident activity. A quiet cursor is not proof of no change.
- **Reversal cost:** medium.
- **Important:** yes, visible freshness and access.
- **Chosen by:** user, coordinator instruction and LV10 to LV13.

### D4: Use one match set and return only window evidence

- **Choice:** Extend the existing generated models and use the summary reason map as the compatibility check. Keep list selection in the existing read. See SG7 to SG11.
- **Rejected:** A separate version call races a rolling upgrade. Requiring simultaneous deployment cannot protect a cached console. A second summary lookup repeats the expensive work.
- **Reversal cost:** medium.
- **Important:** yes, wire contract.
- **Chosen by:** agent, the brief delegates the simplest safe version check.

### D5: Keep form and placement state local

- **Choice:** Let IncidentControlsState own edits and L retain placement. Use the existing router for committed choices and server results for membership.
- **Rejected:** Another controller would have to mirror access loss, revisions and history.
- **Reversal cost:** low.
- **Important:** no, internal ownership only.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Search and opening times | Browser-only filtering | medium | yes | user |
| S2 | Exclusions | Working choices only | Future controls | low | yes | user |
| D1 | Commit | Explicit fields, immediate menus | Send drafts | medium | yes | user |
| D2 | Drawing, entry and split | One line, T1, separate delivery | More lines, T2, combined delivery | medium | yes | user |
| D3 | Freshness | Keep checks and the existing random waits | Wake-ups only | medium | yes | user |
| D4 | Read | One set and evidence | Capability call | medium | yes | agent, delegated |
| D5 | State | Existing owners | Second controller | low | no | agent |

## Assumptions

- **A2:** Five active text searches alongside 25 ordinary lists meet the pass rule below. The disposable probe passed before plan approval (measurements below). Only a search failure confirmed on a quiet computer needs the owner's decision. Task 5.2 repeats the measurement on the built calls.

## Carried constraints

- **C1:** Do not widen a shared query. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Share the incident criteria without widening them
- **C3:** Check the window's evidence before using a new criterion. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Return search evidence only for the selected window

## Read and wire contract

Extend `S/models/console_incident_query.spy.yaml:1-10`. Keep the three required enums. Add only nullable `q`, `from`, `until` strings. Absence means no restriction. Strings preserve a missing zone and all nine fractional digits. A decoded DateTime cannot. Reuse `IncidentConsoleException.code` (`S/models/incident_console_exception.spy.yaml:1-3`) for SG9. No wrapper method or field exception. After `People.admit`, check text then bounds and order before calling _budget.run or starting list SQL, including on every retry. Preserve feed cursor rejection for otherwise valid input. Dispatch failures before method entry are distinct from typed business errors. Test the actual HTTP status, not just a thrown Dart object.

Use `S/event/event_timestamp.dart:10-72,81-99` for strict validation and UTC formatting on the server. Translate field failures, never echo input. Bind seconds and nanos separately and compare pairs, never floats or client row clocks. Compare `(seconds,nanos)` lexicographically on the web too. No JS nanosecond epoch integer. Use `S/event/validation.dart:57-80` for scalar checks and the control policy of `S/people/teams.dart:131-141`. Trim outside whitespace first, reject remaining C0, DEL, C1 and unpaired surrogates. No minimum of three, normalization, wildcards or fuzzy matching.

Keep the ordinary path cheap. Without q use C's selector with optional bound predicates on both status branches, including the match count even when severity is Any. Without text do not touch summary history. With q replace the selection statements in I:206-252, not the rest of the transaction:

1. Select the readable default tenant through `ReadScope.caller`, `scope.parameters`, `scope.reads('i')` and one `openList`. Keep the four unfiltered totals. Narrow candidates to crossed, chosen status, severity and opening bounds. Materialize the scoped inputs before expensive matching. Do not perform a second rights lookup.
2. Test `strpos(lower(value),lower(@q)) > 0` separately on decimal ID, opening rule, each non-null `display_parts` array element's `value` and `coalesce(owner.email,i.owner_ref)` with I:287's exact reference join. Use database lowercasing like team search. Include the displayed prefix only for a shortened value, never recover a redacted original. No selector, marker, namespace, UI label, JSON serialization or concatenated text. No owner lookup without text until ordinary projection.
3. For non-direct candidates join `incident_alerts` by incident and `alerts` by alert ID. Apply the same literal predicate to summary. Group by incident ID with `bool_or(active)` for current versus past. Use one result per parent. Do not search other placements, movement targets or Also in. A membership under a readable parent is visible by TR14 even when the standalone alert is not. Restrict joins before matching and inspect executed plans for hidden-only work. No rank or error may depend on a hidden hit. Shared database contention is not a constant-time guarantee.
4. Materialize matched IDs with sort facts and reason once. Derive both match totals before limiting. Keep I:25-36,224-250 order and ended fill, including numeric ties. Avoid latest-activity lookup for ended when no places remain. Preserve a totals row even at zero. Keep the one projection and configuration pass in I:253-350. No changes to the row model.
5. Add nullable `Map<String,bool> summaryMatches` to console_incident_snapshot.spy.yaml. A new server always returns it, even empty. Only returned summary-only decimal IDs appear. True means a current member, false a past one. No facts on independent ledger updates. For text or either bound require both C totals and the map on every snapshot and feed answer, including zero matches. Compare generation and stamp first. Reject an incompatible page before any cursor, update, speech, source or badge effect. Use C's Error path. Never negotiate down. Retain IQ8 for old choices.

The existing path still projects displayed owners after selection. The matching join is needed before the cut and uses the same predicate. Check the plan for needless repeated work, especially a scan per candidate. Selection may choose a hash join or indexed probes. No broad access grant, raw SQL fragments from input, unscoped label resolution or extra access query. A hidden-only match and an absent value take the same validation, scheduling and result path. Vary hidden population with fixed public facts in IQ9 and SG8. Do not assert wall time or opaque cursor equality across different commits.

### Letter case on supported installations

Use plain lower() on both operands, as team search does. Match by the database locale, not a promise of universal Unicode folding. The reviewer found that KÖLN matches köln in the shipped en_US.utf8 database but not in embedded development's C locale. The same issue applies to native C databases. Document that difference and test both spellings against the actual database rule. Report the fixture locale alongside timings. Do not extrapolate C timings to production.

ADR 0014 and config/development.yaml and test.yaml use embedded PostgreSQL on Linux. Local Ubuntu 24.04 has C.utf8 in libc-bin and the reviewer confirmed the embedded catalog entry. The CI database job runs Ubuntu 24.04 (.github/workflows/ci.yml:101-113). The Ubuntu 22.04 packaging job tests the bundle, not another embedded target. The only shipped image, postgres:16-bookworm (tool/evaluation/bundle/compose.yaml:19), uses Debian 12 on x86-64 and arm64. Both [amd64](https://packages.debian.org/bookworm/amd64/libc-bin/filelist) and [arm64](https://packages.debian.org/bookworm/arm64/libc-bin/filelist) include C.utf8. The reviewer verified the image collation. CI also packages on Ubuntu 24.04 arm64.

The native guide (docs/systemd.md:9-10,80-95) accepts PostgreSQL 16 clusters on Debian 12+, Ubuntu 24.04+ and RHEL 9 or clones. Even where libc ships the locale, as in [AlmaLinux 9](https://pkgdex.org/almalinux/9/x86_64/baseos/glibc-common-2.34-290.el9_9.rpm.html), an existing catalog need not contain that spelling. [PostgreSQL 16 §24.2.2.2](https://www.postgresql.org/docs/16/collation.html) imports available libc names at initdb. ICU names also depend on build support. Neither C.utf8 nor und-x-icu is a portable requirement. Naming a missing collation would break every text query. Do not change settings or add a migration.

## T1 entry and validation (D2)

Use the approved controls, wording, error examples, range shortening and semantics in notes.md, sections "How the time fields behave", "Exact wording" and "What a screen reader gets". The label Before maps to until. The form accepts a one- or two-digit hour with two minute digits and optional seconds for today, or YYYY-MM-DD and HH:mm separated by space or T, optionally with seconds and one to nine fractional digits after seconds. A dated paste with Z or a signed HH:MM offset identifies an instant. Follow the drawing's 14-hour offset limit for typed paste. Do not narrow the existing EventTimestamp domain for links and calls. Do not reinterpret a bad wire value as a valid local draft until the reader corrects it. Keep the received spelling in history.

- Capture the reader's date from the controller clock converted to local time on blur or submit. Expand a short value once, so midnight does not silently change a dated draft. On blur show local date and time for a paste. Empty means unbounded in the form only. Validate syntax and component ranges, construct DateTime.utc and compare calendar components back to reject overflow. Keep fractional digits apart from whole seconds. Reuse an unchanged bound's exact instant and occurrence even when the other field changes. Never infer an instant from the short button label.
- Absolute input: subtract the supplied offset from the whole-second calendar value, then call DateTime.toLocal() on that UTC instant. A foreign offset is valid even in a gap. Accept December +02:00 in Berlin. Derive the offset beside the field from the result's timeZoneOffset. Format calls and new links as UTC with Z and 0, 3, 6 or 9 fractional digits. If conversion crosses the four-digit local calendar, keep the exact absolute spelling.
- Local input: treat the components as a provisional UTC value W, not an instant to submit. Get distinct local offsets at W and 24 hours either side via toLocal().timeZoneOffset. For each offset try W minus that offset and convert back. Keep only instants reproducing all local components. Sort by instant. One passes. Two require the radio choice in that field, even for Before. Reset a stale choice when the wall value changes. With zero candidates, first check for a change between adjacent sampled offsets. If none exists, use the normal "Enter a real date and time" error, not a fictitious gap. Historical offsets can have seconds that the browser's minute offset does not represent. Otherwise bisect the bracket to the second. Use the offsets on both sides to identify the actual skipped interval. Only report a gap if the input falls inside it. Include dates on both boundaries when it crosses midnight or skips a day, as in Apia on 30 December 2011. Never assume a one-hour jump, whole-hour offset or the drawing's fixed Berlin clock. Do not rely on a local DateTime constructor to resolve ambiguity.
- Checked [toLocal](https://api.dart.dev/dart-core/DateTime/toLocal.html) and [timeZoneOffset](https://api.dart.dev/dart-core/DateTime/timeZoneOffset.html) in the pinned SDK (core/date_time.dart:581 and _internal/js_runtime/lib/js_helper.dart:740-750). The web implementation uses the browser Date.getTimezoneOffset with reversed sign. In headless Chromium with an explicit zone, the round trip yielded zero Berlin candidates for 29 March 2026 02:30, 00:30Z and 01:30Z for 25 October 02:30, and 03:30 local for the spring +01:00 paste. Lord Howe 5 April 01:45 yielded two instants 30 minutes apart. New York 1 November 01:30 yielded 05:30Z and 06:30Z. This checked the browser primitive, not a Flutter build.
- Inject the clock and a UTC-to-local components and offset function for table and widget cases. Use explicit Playwright timezoneId contexts for Berlin, UTC, New York and Lord Howe in the final browser group. Freeze today for short inputs. Cover midnight, both occurrences in either field, non-hour changes, date overflow, an offset paste during a gap, out-of-range values and nine digits. Never read the test host's zone as a fixture. The Dart timezone package needs a shipped zone database and the browser's zone name. The browser already converts the reader's own instants, so neither the package nor a bridge is needed.

### Drafts, errors and privacy

Use one applied query and two independent edits, not a second controller. The focused search field displays the warning before input. Speak it with the field, after any error. Dirty buttons and the status prefix in the drawing identify pending text, times or both and the previous applied values. Keep the underlying connection or waiting notice. Announce a transition once, not every keystroke. Preserve drafts across menu changes, submission of the other field set, Escape, closing Filters and live updates. On history navigation or leaving Incidents discard edits even for equivalent criteria. Preserve IME and field selection. Clear search immediately resets text alone. Manual deletion requires submission. Remove times immediately resets both times alone. Clear filters resets all restrictions and drafts, retaining order. No change of applied values means no read or push.

Distinguish browser history at _ConsoleRouter.setNewRoutePath (F/main.dart:176-179) from the local onChoose → _go path (195-201,234-236), before both reach _open. Pass the history change through the existing list entry and shell to reset the controls, including when the parsed choices compare equal. Do not infer the origin from _Shell.didUpdateWidget:538-549, which closes menus on either path. Leaving Incidents removes the controls. At F/main.dart:884-918 the shell already owns both siblings. Have the controls report only the changed pending summary to that parent. Pass it to IncidentListPage for ConsoleStatusLine (L:1048), never into the query or feed. Clear it on navigation, reset or pair replacement. Preserve Show changes and its action beside the prefix. When the first read fails, L:783-805,1048 hides the entire status line. Only the solid submit button marks the draft there.

Check duplicate decoded names and structural errors before interpreting times. As in F/src/incident_query.dart:13-48, an unknown key, including group= or group=team, invokes IQ6 even alongside a bad bound. No partial parse or incident read. An otherwise valid link with bad bounds gets SG14. Keep its valid criteria and editable bad values, not arbitrary echoes elsewhere. Show the correction page even on direct sign-in. Disable unrelated choices and provide the drawn correction and reset actions. Clear filters keeps order. Show all incidents opens defaults. Only local validation and link errors focus fields. A current typed HTTP 400 follows the unchanged UI28 Error path (C:554-574,594-599). Never show rows from a different query. Keep Try now on first failure, the normal ten-second retry and existing wakes. A still-invalid request fails after admission but takes no list slot and runs no list SQL. A compatible server can recover on the next attempt. Obsolete rejections do nothing. Never log raw input or store drafts. Shared text remains visible in history and links even after logout. Recipients query with their own rights.

## Results and changes

Use the current accepted map for the reason line and speech even at equal incident version. Retain the last accepted reason with a held or frozen row until replacement. Do not fetch extra members. Preserve L's flat keyed row sequence and existing movement accounting. A summary edit can add or remove a match at equal version. Keep UI6 to UI8 and IQ16, including frozen zero, collapse and re-entry. Use the same restriction check for totals, empty states, omission notices, threshold lines and speech. Do not borrow unfiltered counts for a range without a severity choice.

Applying changed text or opening times follows the filter path. Cancel the incident wake or busy wait and request the latest snapshot immediately, behind any running call and only once connected and checked. Typing a draft neither starts nor cancels a wait. Reuse show() at C:227-249 (SR4). Leave Alerts and connection recovery alone.

Busy follows C:297-314,375-415,554-574, UI33 and SR5. A busy reply keeps loading or the last consistent answer, without a new banner. Retry after a fresh 0 to 1,000 ms draw. A signal during that wait marks one list read due without changing the deadline. Delayed requires a loaded window and 30 seconds without success, so a first search can remain loading under Live. Keep Error with Try now and the ten-second retry for read failure. Keep the status priority of connection, waiting, limit and summary.

## Binding drawing and comparisons

The drawing in /mnt/f/Dev/study/correlia-search-grouping/ was approved by the owner on 2026-12-31. The dated answers above supersede the pending approval line in notes.md. Use T1 only. Use index.html to locate states, console.html for interaction, notes.md for wording, sizes, accessibility and unchanged states, assets/data.js for fixture values and shots.sha256 for individual captures. The overview is a contact sheet. Do not copy drawing code. Preserve the accepted part C differences and main at 5815c190 for unchanged behavior.

Verified SHA-256 values, including the manifest covering all 448 pictures:

```
c5862c1ce576a2208e57441b915289c02d9af97a55c721767ca74a41dcd93d9f  notes.md
fef3b58c1c1dcfe8aa76c8757fde8088b12e1073687a8ed3dadfff78e1e7567f  console.html
bb46c439483ab90dc97837fff0367aa29495dc3b2f43765b74a6cfb3dc6ad8a9  index.html
f8c38dcd53469e420dfad4eb621185df7bd2267b5ecd7d734919d2a64ada2829  overview.png
ab254833192865642ec3c83d0eb5415d0962fb0d587a784a764523b96f0270ba  shots.sha256
ba87e0006b4b2446d25c5f7d5a4876d28bebd4ae37f06f058a062d10c872e79d  assets/approved.css
ceeb192851715ecee1f45fafb14bb0ad5e601465b17c96f33b5f632355ff4a35  assets/console.js
e84b53da7d8135677ef37d17ad0be6b8eb0ba9408ad201e675c5c311f7514b58  assets/controls.css
b3807c420ea28624e281feacd884c298a65095b1b14ff9752779ee8fe8ef6242  assets/data.js
05327050630a640eb824c8fcb7de8b2e605600d8863e4f531ca7c348239916c6  assets/fonts/OFL-AtkinsonHyperlegibleMono.txt
474a034e99845062f661855caaa505880d0e9009deddc2727a92795eab374955  assets/fonts/OFL-AtkinsonHyperlegibleNext.txt
2706b1ee4f452e744ea91f7e4908cbde9c5d35521bf5ffffc71a382a2de89613  assets/fonts/atkinson-hyperlegible-mono-latin-wght-normal.woff2
7dae0c6c66af1aec82e096186aeb1f0e6fa36ab8061ed65422f2b7daf4dd93f3  assets/fonts/atkinson-hyperlegible-next-latin-ext-wght-normal.woff2
18b2a1a39a2fa298b0ba5390aca68462669826c90925656f1c1f6796e0e1bbaf  assets/fonts/atkinson-hyperlegible-next-latin-wght-normal.woff2
21140620d25a749b4df391404be5d91e4962afada88d9160dd5f3ce6d598a678  assets/frame.css
0668b33fc45d8afb926daeabeddff8f27da96da2e077bd1d9c84528a56ee677c  assets/marks.js
44952c7a39b95234b0deddbf8db8b45a5cbfe2875c50fb33f47df53cf5db4dcc  assets/names.css
b63f5dacdd6a744636ec8e88dc20fc140a9d6a0a17dc7f361a134ee1bd33d4dc  assets/search.css
```

### Which pictures bind

Apply these rules to all sizes and themes by state name, before the width suffix. Direct means at least 680 effective list pixels after navigation and text scale. Use the actual window width for short screens and halve it for text200 before the navigation calculation. The sets are disjoint.

- **As drawn, 62:** folded default, both-left, filters-ended, offline-typed, offline-search, all folded search-* (including 128 and 129), times-set, times-from-set, times-before-set, times-days, times-years, times-left and twice-set.
- **With omissions, 226:** direct versions of those states, plus every size of bad-time-link, error-*, times-empty, times-from, times-before, times-both, times-short, times-exact, twice-ask, twice-before, twice-chosen, twice-missed, everything, filters-open, filters-set, filters-navigation, offline, lost-team and held-kept. For held-kept retain the frozen expansion under the zero section count without the extra heading. Omit only the Group control, its headings, order suffix and words in the summary, speech and Clear note. For offline use search-full row order, not the pictured partition. For lost-team keep the surviving 1041, 1039 and 1037. For everything and filters-set keep 1041 alone and the drawn count of three. No empty panel row or focus stop.
- **Second change only, 120:** group-*, menu-group*, limit-group* and held-* except held-kept. These are not acceptance pictures for this change. Existing IQ16 still applies.
- **Reference only, 40:** today-* shows the starting point. The owner rejected t2-*.

The right end of the new line stays empty. Remove the last item and its gap. Do not keep a spacer or make the remaining controls fill the row. Use the drawing's natural flex limit and range fallback (assets/search.css:8-14 and assets/console.js:155-162,231-232). At 680 in headless Chromium, choosing Ended only removed the last item. The default field grew from 241.83 to 338.84 px and field plus Search reached 424 px. The opening-time button followed it. The same rule frees room in constrained direct layouts, including the narrow rail and doubled direct widths. Where already at the cap nothing grows. Recheck long range and hint fit with the freed space, not the old width. In folded layouts the search line is unchanged. The open panel loses a row and summaries can wrap less. No second placement decision is needed.

Also capture an unsent draft together with Show changes, including the pending prefix, held rows and working action. There is no matching drawing for this combination. Label it as a supplementary build capture for review, not a drawn pair.

Check IQ13 and the drawing's folds, both themes, 200% text and short heights. Use the existing scrollable top and field keyboard behavior. Keep the approved shell, row and member breakpoints. Compare changed screens outside Git at matching viewport, data and state, drawing left and build right. Include the missing-control deductions above in the index. Pin hashes and record every other difference. Fix it or get the owner's individual acceptance before a walk or PR. Do not infer acceptance from the older C exceptions.

## Review and size

Protect against unauthenticated callers, viewers without the relevant team, revoked rights, forged queries, broken links and late replies in today's installation. Block only a concrete spec failure, harm from those callers or regression against main. Ask what can be deleted. List other findings once. The second design round checks fixes and affected behavior only. Stop for the owner before introducing storage, background work, locks, retries, caches or settings.

Count additions plus deletions including handwritten ARB and browser scripts. C actually changed 720 control lines, 370 list lines, 284 shell lines, 135 controller lines and 70 query lines. Its controller, shell, list, database and access tests changed 358, 457, 764, 410 and 190 lines respectively (`8985601d..5815c190`). Reuse those fixtures and menus. Use one synthetic table of raw text and absolute time cases with expected normalization, instants and failure codes under correlia_server/test/fixtures. Read it from server and Flutter tests, as the server already reads sibling fixtures. Keep form-only cases such as blank removal and zone-free local entry separate from invalid wire values. Test layout on both sides of each applicable fold rather than crossing every width with every state. The visual comparisons still cover all approved widths. Sharing cases and reducing duplicate layout checks saves about 250 test lines. Reusing UI28 saves another 40 code and 35 test lines. Allow 45 extra load-driver lines and 20 for held-state checks.

| Task group | Code | Tests | Basis |
|---|---:|---:|---|
| 1 Read | 310 | 450 | Models and admission 70, bounds 50, scoped match and reason 190. Extend IQ and access tables. |
| 2 History and controller | 212 | 305 | Wire parsing and formatting 120, route handling 60 and compatibility 30. Reuse UI28 for rejections. Reuse shell and late-reply fixtures. Allow two comment lines and 20 test lines for SR5. |
| 3 Fields | 580 | 480 | Local conversion and validation 195, T1 box and radios 170, search and drafts 125, layout, English and speech 90. Share the fold and zone cases. Allow ten lines for SG12 during waits. |
| 4 Results | 160 | 260 | Row layouts and speech 95, restriction and status changes 65. Keep the existing placement algorithm. |
| 5 Integration | 0 | 195 | Extend browser and load drivers, including wake-driven reads and per-console gaps. |
| Total | 1,262 | 1,690 | 2,952 hand-written lines before contingency. |

18 tasks in five groups. Three changed capabilities, none new. C used 4,226 hand lines against 3,590 estimated. Reserve another 18% on both columns: 1,490 code and 1,995 tests, 3,485 total. Allow 360 generated lines for two paired models and localization and 900 planning, evidence and documentation lines. At 40 bytes per hand line, 30 generated and 100 planning plus half for context, allow 361 kB and 141k review tokens at three bytes each plus 20k context. Count the net branch diff against main, not the superseded draft twice. Recount additions plus deletions at each commit. Stop and report above 4,000 hand lines, 20 tasks, eight groups, three new specs, 1 MB, 250k tokens or at half again the estimate. If the count passes 4,000, the separate time-link correction page is the first cut to put to the owner, not an authorized deletion. Keep T1's 14-hour typed offset limit, exact gap boundaries, full fractions and correction page. Do not trade away access, precision or browser evidence to fit.

## Diagrams (FULL)

```mermaid
flowchart LR
  Fields --> Router --> Controller --> RPC --> Reader --> PostgreSQL
  Reader --> Window --> Placement
```

```mermaid
stateDiagram-v2
  Applied --> Draft: type
  Draft --> Draft: invalid submit
  Draft --> Loading: valid change
  Loading --> Applied: accepted
  Applied --> Held: busy reader
  Held --> Applied: idle or Show changes
  Held --> Empty: access change
  Empty --> Loading: new pair
```

```mermaid
sequenceDiagram
  participant UI
  participant Drain
  participant API
  Drain->>API: A
  UI->>Drain: commit B, invalidate A
  API-->>Drain: discard A before side effects
  Drain->>API: B after recovery check
  API-->>Drain: compare stamp then evidence
  Drain-->>UI: current answer or reset
```

```mermaid
flowchart TD
  URI --> Structure
  Structure -->|unknown| BadLink
  Structure -->|known| Bounds
  Bounds -->|invalid| Correction
  Bounds -->|valid| Query
  Query --> Admission --> Validation --> Scope --> Selection --> Window
```

## State & Ownership (FULL)

| State | Sole writer | Lifetime | Invalidation / rebuild | Authority |
|---|---|---|---|---|
| Draft and errors | Controls | Current page | Clear, navigation, replacement | Text controllers, not URI |
| Applied address | Router delegate | History entry | Explicit commit or history | Received URI, parsed once per choice |
| Window, stamp, reasons, data age | Incident controller | Accepted revision | Edit, access or session change | Current same-view answer |
| Order and anchor | List page | Placed window | Apply, collapse, replacement | Current window plus held rows |
| Matches and counts | Reader | One transaction | Return or abort | Scoped PostgreSQL rows |

## Failure & Visibility (FULL)

| Failure | Effect | Recovery | Retry safe? | Visible result |
|---|---|---|---|---|
| Bad link or local draft | No partial call | Correct or reset | Only after edit | IQ6, SG13 or SG14 |
| Typed HTTP 400 | No list SQL or slot | Existing automatic retry or Try now | Yes, same query | UI28 Error |
| Full slots or deadline | No partial view | Existing drain | Yes, same choice | SG11 and SG18 |
| Old server | Discard answer | Upgrade server first | Same criteria only | SG10 |
| Transport breaks | Mark previous view stale | Recheck identity before any new read, refresh panels and snapshot | Yes | Offline, Reconnecting, Catching up |
| Grant changes | Discard both controllers | Replace pair on same route | Fresh snapshots only | Connecting, no stale names |
| Policy refusal or session ends | Clear both | Try again or confirmation | No automatic retry | Access heading or form |

## Resource Bounds (FULL)

| Resource | Bound | At bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Text and bounds | SG2 to SG4, SG9 | Typed HTTP 400 | Before list work | No increase in accepted size |
| Window and reason map | 500 IDs each | Exact omissions, no paging | Shared read deadline | Same transfer cap, not same scan cost |
| Drain and slots | One drain, coalesced latest work, two reads per API | Busy, no queue | Two seconds, slot retained through cleanup | More refusals, not more admissions |
| History | No fixed scan bound | Fail rather than truncate | Existing deadline | 10 or 100 million placements may spill or time out |

### Measurement protocol

The prior SQL-only long unassigned probe reported 474.1 ms median and 591.3 ms p95. In quiet times a list reads six times a minute, and 42 such searches would use 119.5 of 120 available slot-seconds per minute, before retries, member reads or wakes. At p95 the quiet arithmetic ceiling is about 33. These are not measurements of this call. C's measurements lengthened activity on 50 incidents, not placement history.

The number of incident reads per change depends on overlapping signals, retries and earlier reads. Measure it rather than extrapolating from a single query. S/feed/feed_watermark_subsystem.dart:18,90-139 polls after 500 ms while subscribers exist and wakes them when the readable watermark advances. C:133-136,282-314,375-445 implements SR1 to SR5. The ten-second safety tick continues off tab. S/endpoints/incident_console_endpoint.dart:12-78 shares the two slots with member reads. For the schedule and earlier comparison see `openspec/changes/archive/2026-12-31-spread-console-reads/evidence/load.md`.

Task 5.2 repeats the probe on the built calls. Rerun both control and search with the current schedule in the same session. Compare only these new runs, not the historical results below or the archive. Exercise the wire fields, validation, selection and map through the authenticated server and generated clients. Keep the real read budget, watermark subsystem and serialization. No browser fleet. Use one generated client per simulated console and its two real alertConsole.wakeUps() subscriptions. Change the load harness's callbacks from counting signals alone to driving the corresponding list lanes. Use a separate fixture writer to update a readable incident version and insert its corresponding activity in the same committed transaction once each second (team_scope_load_test.dart:408-435). Do not fake wake-ups, hold a transaction across ticks or poll the watermark from the writer. Record committed changes and delivered signals. No delivered wakes means an invalid run.

Use `correlia_server/test/load/team_scope_load_test.dart:14-73,166-230,306-332,598-681` in an isolated synthetic run. Keep 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, viewer in 50 teams and 100,000 activities. Compare broad admin and viewer with 120,000 alerts / 100,196 placements and 1,019,804 / 1,000,000. Seed owners and host values, `disk full` every eleventh, `rare-9973` every 9,973rd with precedence and `db` every remaining third. Include present and past members. Warm each call once, then time at least ten HTTP snapshot and quiet feed calls per term and scope through decoding. Report sample size, p50, p95, maxima, successes, bytes, matches, busy and failures. Compare the ordinary list, bounds alone, text alone and text with bounds. Use absent q, not an invalid blank string, as the baseline. Inspect actual plans and selection work. Exercise 25 and 100 reads spread across ten seconds and together.

Run each case for one minute with 30 consoles, 25 of which keep the ordinary list. In the control the other five also keep the ordinary list. In the search case the other five use the text `db`. Run both cases three times for each history size and scope, in turns. Run 0, 1 and 10 searches once each, with the long history and the admin, for comparison only. Start every console at a random point in the first second. Delay every incident request by a random 0 to 50 ms, with a fixed seed, so that the order of the test program does not choose the winners. Create the disposable database from `template0` with `LC_CTYPE 'C.utf8'`, so that lowercasing costs about the same as in the shipped image. This applies to the load runs only, not to the product or the other tests. Use the usual level (2,000 firing alerts out of 120,000 candidates) for these runs. Add one five-search run at the heavy level (120,000 firing alerts) for comparison only, with the long history and admin. Commit one incident change every second. Start each console with its own snapshot and use its own cursor thereafter, not the harness's shared starting cursor. The 0 to 50 ms spread models transport, not a controller wait. On the first wake, Incidents draws a wait from 0 through 1,000 ms. Later signals share that deadline. A busy reply gets a fresh independent draw from the same range, with no fixed delay. A pending wake becomes one due read. Signals and safety checks during a busy wait can mark one list read due but cannot move or duplicate the retry. First loads, Try now, recovery, changed filters or order and ten-second checks never wait for a wake timer. An earlier pull consumes the wake. Never overlap reads on a list. Count each console_read_failed. On the next wake-up or ten-second tick take a fresh snapshot instead of repeating the failed feed. Keep one pending read, not a backlog. Keep Alerts active in parallel as on main: pull immediately on wake, with its own ten-second check and snapshot rule (F/src/alert_feed_controller.dart:118-148). Run both history sizes and both scopes, recording database locale and lowercasing behavior. Separate busy refusals from failures and ordinary Alerts traffic.

Report attempts, busy share (refusals divided by attempts), time to first success and longest time without a successful answer by kind. Measure per console from start, between successes and through the end, including never-answered lanes. Stop scheduling at one minute. Do not lose the trailing gap by waiting for a late success. The coordinator fixed five searches beside 25 ordinary lists and the three-quarters threshold before the run. First look at the control. If in all its runs no ordinary list goes 30 seconds without an answer and each of the five other lists gets its first answer within ten seconds, the search case must meet the same two conditions. If the control misses a condition, main already misses it without a search. Report that to the coordinator as a separate finding and do not count it against the search. The search case then passes when the 25 ordinary lists together get at least three quarters of the answers they get in the control, comparing the middle one of three runs, and no search ends in `console_read_failed`. Apply this to each history size and scope. The other counts are comparisons. No CI timing gate.

The coordinator cleared the disposable run on 2026-12-31. Check for gaming before each history. Run one low-priority job at a time with an isolated disposable database on embedded test PostgreSQL only. A disposable copy of the HTTP harness passed a small functional check on PostgreSQL 16.13 with 700 incidents and 8,504 placements. It ran all three terms through authenticated snapshot and quiet feed for both scopes, including a 544-match answer with 500 rows. This earlier, broader probe is functional evidence only. Remove all superseded query and projection work before timing the three optional fields. Do not use this run for timings. Drop each disposable database and leave the shared cluster running. Keep the copy and results until the coordinator releases them. Repeat a failed run once on a quiet computer. If the five-search case still fails the pass rule, stop for the owner to choose between "a list with text ignores wake-ups" and "accept a documented limit". Neither is selected here. Do not add a timer, queue, cache or index.

### Historical disposable probe, 2026-12-31 (before PR #204)

These measurements used fixed 500 ms incident wake and busy waits. A wake could replace a busy retry. They record the pre-approval check, not the control for task 5.2.

**A2 passed in all four cases.** In every control and every five-search run at the usual level, none of the 25 ordinary lists waited 30 seconds for an answer. Each of the other five lists got its first answer within ten seconds. No search returned `console_read_failed` in these 24 minutes. No deciding run needed a repeat. The three-quarters rule never applied: even the long admin control passed both conditions. Its search case retained only 74.2% of ordinary answers. That loss still matters to readers.

Gap is the longest wait among the 25. First is the slowest first answer among the other five. Both are in milliseconds across all three runs. Answers are the middle total of the 25 ordinary lists per minute. C means control and S means five searches.

| History and scope | C gap | C first | C answers | S gap | S first | S answers | S/C | C / S |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Short viewer | 28011 | 4224 | 495 | 29692 | 7589 | 425 | 85.9% | Pass / pass |
| Short admin | 17598 | 9344 | 476 | 18127 | 8722 | 429 | 90.1% | Pass / pass |
| Long viewer | 22798 | 7472 | 441 | 22524 | 6219 | 352 | 79.8% | Pass / pass |
| Long admin | 20416 | 5033 | 450 | 22401 | 5534 | 334 | 74.2% | Pass / pass |

**Ordinary lists without search (issue 190).** In the 12 controls the server refused 23,036 of 29,747 incident attempts as busy (77.4%), counting all 30 lists. The worst gap was 28.011 seconds. With the fixed random spread this probe saw contention but did not reproduce a 30-second gap without search. It does not rule one out. The control used the ordinary path in the disposable copy, not a separate checkout of main.

**Failures outside the pass rule.** With long history and admin access, one of ten timed quiet feeds with `db` and both bounds failed. The repeat succeeded ten times. With 120,000 firing alerts, five search requests failed in the comparison minute and three failed on repeat. The slowest first search answer took 28.126 then 15.688 seconds. Ordinary gaps reached 44.603 then 32.926 seconds. These are failed requests, not counts of distinct people. The extra ten-search comparison also had a search gap of 34.129 seconds. Do not infer a heavy-load guarantee from A2. Task 5.2 still has to measure the built calls. The probe grants no plan or build approval.

#### Conditions

The probe used the changed calls in a disposable copy based on 2690527e. Both histories had 25,000 incidents. Short means 120,000 alerts and 100,196 placements. Long means 1,019,804 alerts and 1,000,000 placements. Embedded PostgreSQL 16.13 used C.utf8 and returned köln for lower('KÖLN'). Each minute had 60 committed changes. The two subscriptions per console delivered 42,821 signals in the short runs and 55,978 in the long runs. The repeat used a fresh long fixture and delivered 3,187 signals. Test teardown dropped each database and left the shared test cluster running.

One low-priority job ran at a time. Windows at 11:26:38 and 12:00:54 (+02:00) reported 28% then 6% CPU and 30.58 then 29.59 GiB free. UnrealEditor-Cmd used about one core at both samples. No competing heavy WSL job was apparent. Before the isolated repeat the Windows process sample showed 2,058 of 2,404 units idle, down to 42 units for UnrealEditor-Cmd after a spike to 630. The CPU readings around the repeat were 42% and 32%, with 35.14 GiB free at the launch check and 32.92 at the end. These are samples, not continuous monitoring. No gaming or memory check stopped a run.

#### One-minute runs

Each row reports one kind of list in one minute. Rounds 1 to 3 used seeds 4831, 4932 and 5033, control before search. Extra used 5134 and Heavy used 5235. Other means the additional ordinary lists, separate from the comparison cohort. First and gap are the worst per-list values in milliseconds, including the final wait to cutoff. Every list got at least one answer. A request still in flight at cutoff need not count as an answer. Failed counts `console_read_failed`, not busy replies.

| History | Scope | Round | Searches | Lists | Wakes | Attempts | Busy | Answers | First | Gap | Failed |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Short | Viewer | 1 | 0 | ordinary × 25 | 1491 | 1908 | 1447 (75.8%) | 461 | 17959 | 28011 | 0 |
| Short | Viewer | 1 | 0 | alerts × 30 | 1789 | 1969 | 0 (0.0%) | 1969 | 186 | 1150 | 0 |
| Short | Viewer | 1 | 0 | other × 5 | 298 | 377 | 292 (77.5%) | 85 | 3153 | 14330 | 0 |
| Short | Viewer | 1 | 5 | ordinary × 25 | 1491 | 2069 | 1617 (78.2%) | 452 | 8028 | 21675 | 0 |
| Short | Viewer | 1 | 5 | alerts × 30 | 1788 | 1968 | 0 (0.0%) | 1968 | 66 | 1135 | 0 |
| Short | Viewer | 1 | 5 | search × 5 | 297 | 405 | 305 (75.3%) | 100 | 700 | 14706 | 0 |
| Short | Viewer | 2 | 0 | ordinary × 25 | 1492 | 2025 | 1530 (75.6%) | 495 | 4351 | 16922 | 0 |
| Short | Viewer | 2 | 0 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 30 | 1120 | 0 |
| Short | Viewer | 2 | 0 | other × 5 | 298 | 413 | 313 (75.8%) | 100 | 564 | 16238 | 0 |
| Short | Viewer | 2 | 5 | ordinary × 25 | 1492 | 2019 | 1621 (80.3%) | 398 | 6548 | 29692 | 0 |
| Short | Viewer | 2 | 5 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 28 | 1505 | 0 |
| Short | Viewer | 2 | 5 | search × 5 | 298 | 412 | 322 (78.2%) | 90 | 677 | 14146 | 0 |
| Short | Viewer | 3 | 0 | ordinary × 25 | 1478 | 2046 | 1543 (75.4%) | 501 | 13216 | 18946 | 0 |
| Short | Viewer | 3 | 0 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 40 | 1273 | 0 |
| Short | Viewer | 3 | 0 | other × 5 | 295 | 409 | 322 (78.7%) | 87 | 4224 | 19177 | 0 |
| Short | Viewer | 3 | 5 | ordinary × 25 | 1478 | 2076 | 1651 (79.5%) | 425 | 9182 | 17913 | 0 |
| Short | Viewer | 3 | 5 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 83 | 1390 | 0 |
| Short | Viewer | 3 | 5 | search × 5 | 295 | 423 | 329 (77.8%) | 94 | 7589 | 12333 | 0 |
| Short | Admin | 1 | 0 | ordinary × 25 | 1498 | 2074 | 1575 (75.9%) | 499 | 8000 | 15324 | 0 |
| Short | Admin | 1 | 0 | alerts × 30 | 1791 | 1971 | 0 (0.0%) | 1971 | 674 | 1383 | 0 |
| Short | Admin | 1 | 0 | other × 5 | 300 | 403 | 305 (75.7%) | 98 | 9344 | 15243 | 0 |
| Short | Admin | 1 | 5 | ordinary × 25 | 1491 | 2089 | 1643 (78.7%) | 446 | 5851 | 17591 | 0 |
| Short | Admin | 1 | 5 | alerts × 30 | 1787 | 1967 | 0 (0.0%) | 1967 | 38 | 1325 | 0 |
| Short | Admin | 1 | 5 | search × 5 | 296 | 406 | 315 (77.6%) | 91 | 3988 | 17133 | 0 |
| Short | Admin | 2 | 0 | ordinary × 25 | 1492 | 1990 | 1528 (76.8%) | 462 | 12606 | 16438 | 0 |
| Short | Admin | 2 | 0 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 57 | 1136 | 0 |
| Short | Admin | 2 | 0 | other × 5 | 298 | 423 | 306 (72.3%) | 117 | 2143 | 10547 | 0 |
| Short | Admin | 2 | 5 | ordinary × 25 | 1492 | 2050 | 1621 (79.1%) | 429 | 10058 | 17106 | 0 |
| Short | Admin | 2 | 5 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 56 | 1141 | 0 |
| Short | Admin | 2 | 5 | search × 5 | 298 | 422 | 338 (80.1%) | 82 | 8722 | 12232 | 0 |
| Short | Admin | 3 | 0 | ordinary × 25 | 1478 | 2016 | 1540 (76.4%) | 476 | 17598 | 17598 | 0 |
| Short | Admin | 3 | 0 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 73 | 1138 | 0 |
| Short | Admin | 3 | 0 | other × 5 | 295 | 411 | 317 (77.1%) | 94 | 7443 | 13319 | 0 |
| Short | Admin | 3 | 5 | ordinary × 25 | 1478 | 2074 | 1650 (79.6%) | 424 | 12786 | 18127 | 0 |
| Short | Admin | 3 | 5 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 70 | 1117 | 0 |
| Short | Admin | 3 | 5 | search × 5 | 295 | 412 | 324 (78.6%) | 88 | 7538 | 11304 | 0 |
| Long | Viewer | 1 | 0 | ordinary × 25 | 1491 | 2037 | 1605 (78.8%) | 432 | 8865 | 14300 | 0 |
| Long | Viewer | 1 | 0 | alerts × 30 | 1789 | 1969 | 0 (0.0%) | 1969 | 311 | 1191 | 0 |
| Long | Viewer | 1 | 0 | other × 5 | 298 | 406 | 316 (77.8%) | 90 | 4855 | 12690 | 0 |
| Long | Viewer | 1 | 5 | ordinary × 25 | 1491 | 2129 | 1775 (83.4%) | 352 | 13533 | 22524 | 0 |
| Long | Viewer | 1 | 5 | alerts × 30 | 1788 | 1968 | 0 (0.0%) | 1968 | 336 | 1191 | 0 |
| Long | Viewer | 1 | 5 | search × 5 | 297 | 418 | 338 (80.9%) | 80 | 2493 | 16627 | 0 |
| Long | Viewer | 2 | 0 | ordinary × 25 | 1493 | 2138 | 1692 (79.1%) | 446 | 4748 | 21187 | 0 |
| Long | Viewer | 2 | 0 | alerts × 30 | 1791 | 1971 | 0 (0.0%) | 1971 | 57 | 1220 | 0 |
| Long | Viewer | 2 | 0 | other × 5 | 298 | 438 | 350 (79.9%) | 88 | 5421 | 17168 | 0 |
| Long | Viewer | 2 | 5 | ordinary × 25 | 1492 | 2124 | 1781 (83.9%) | 343 | 14148 | 17351 | 0 |
| Long | Viewer | 2 | 5 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 198 | 1175 | 0 |
| Long | Viewer | 2 | 5 | search × 5 | 298 | 440 | 354 (80.5%) | 84 | 6219 | 14348 | 0 |
| Long | Viewer | 3 | 0 | ordinary × 25 | 1478 | 2112 | 1671 (79.1%) | 441 | 14813 | 22798 | 0 |
| Long | Viewer | 3 | 0 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 95 | 1175 | 0 |
| Long | Viewer | 3 | 0 | other × 5 | 295 | 427 | 339 (79.4%) | 88 | 7472 | 13981 | 0 |
| Long | Viewer | 3 | 5 | ordinary × 25 | 1478 | 2147 | 1722 (80.2%) | 425 | 6905 | 17090 | 0 |
| Long | Viewer | 3 | 5 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 50 | 1103 | 0 |
| Long | Viewer | 3 | 5 | search × 5 | 295 | 426 | 337 (79.1%) | 89 | 6130 | 15788 | 0 |
| Long | Admin | 1 | 0 | ordinary × 25 | 1491 | 2133 | 1628 (76.3%) | 502 | 8346 | 14243 | 0 |
| Long | Admin | 1 | 0 | alerts × 30 | 1787 | 1967 | 0 (0.0%) | 1967 | 40 | 1094 | 0 |
| Long | Admin | 1 | 0 | other × 5 | 296 | 426 | 325 (76.3%) | 100 | 3607 | 11591 | 0 |
| Long | Admin | 1 | 5 | ordinary × 25 | 1491 | 2153 | 1767 (82.1%) | 386 | 5195 | 21979 | 0 |
| Long | Admin | 1 | 5 | alerts × 30 | 1787 | 1967 | 0 (0.0%) | 1967 | 47 | 1290 | 0 |
| Long | Admin | 1 | 5 | search × 5 | 296 | 428 | 353 (82.5%) | 75 | 5534 | 26498 | 0 |
| Long | Admin | 2 | 0 | ordinary × 25 | 1492 | 2127 | 1677 (78.8%) | 450 | 10117 | 18132 | 0 |
| Long | Admin | 2 | 0 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 66 | 1271 | 0 |
| Long | Admin | 2 | 0 | other × 5 | 298 | 431 | 333 (77.3%) | 98 | 596 | 11771 | 0 |
| Long | Admin | 2 | 5 | ordinary × 25 | 1492 | 2106 | 1783 (84.7%) | 322 | 14610 | 18321 | 0 |
| Long | Admin | 2 | 5 | alerts × 30 | 1790 | 1970 | 0 (0.0%) | 1970 | 163 | 1222 | 0 |
| Long | Admin | 2 | 5 | search × 5 | 298 | 425 | 353 (83.1%) | 71 | 2115 | 24659 | 0 |
| Long | Admin | 3 | 0 | ordinary × 25 | 1479 | 2143 | 1729 (80.7%) | 414 | 11167 | 20416 | 0 |
| Long | Admin | 3 | 0 | alerts × 30 | 1774 | 1954 | 0 (0.0%) | 1954 | 135 | 1180 | 0 |
| Long | Admin | 3 | 0 | other × 5 | 295 | 434 | 353 (81.3%) | 81 | 5033 | 12134 | 0 |
| Long | Admin | 3 | 5 | ordinary × 25 | 1478 | 2163 | 1829 (84.6%) | 334 | 17956 | 22401 | 0 |
| Long | Admin | 3 | 5 | alerts × 30 | 1773 | 1953 | 0 (0.0%) | 1953 | 165 | 1233 | 0 |
| Long | Admin | 3 | 5 | search × 5 | 295 | 434 | 363 (83.6%) | 71 | 3888 | 12301 | 0 |
| Long | Admin | Extra | 0 | ordinary × 25 | 1497 | 2138 | 1697 (79.4%) | 441 | 7233 | 20948 | 0 |
| Long | Admin | Extra | 0 | alerts × 30 | 1796 | 1976 | 0 (0.0%) | 1976 | 69 | 1186 | 0 |
| Long | Admin | Extra | 0 | other × 5 | 299 | 425 | 337 (79.3%) | 88 | 4098 | 16500 | 0 |
| Long | Admin | Extra | 1 | ordinary × 25 | 1497 | 2128 | 1717 (80.7%) | 411 | 10614 | 19731 | 0 |
| Long | Admin | Extra | 1 | alerts × 30 | 1796 | 1976 | 0 (0.0%) | 1976 | 83 | 1140 | 0 |
| Long | Admin | Extra | 1 | other × 4 | 239 | 344 | 280 (81.4%) | 64 | 143 | 19674 | 0 |
| Long | Admin | Extra | 1 | search × 1 | 60 | 92 | 73 (79.3%) | 19 | 4443 | 10135 | 0 |
| Long | Admin | Extra | 10 | search × 10 | 598 | 848 | 730 (86.1%) | 117 | 12968 | 34129 | 0 |
| Long | Admin | Extra | 10 | alerts × 30 | 1797 | 1977 | 0 (0.0%) | 1977 | 96 | 1195 | 0 |
| Long | Admin | Extra | 10 | ordinary × 20 | 1199 | 1716 | 1498 (87.3%) | 217 | 15730 | 26680 | 0 |
| Long | Admin | Heavy | 5 | ordinary × 25 | 1002 | 1033 | 871 (84.3%) | 162 | 36370 | 44603 | 0 |
| Long | Admin | Heavy | 5 | alerts × 30 | 1188 | 1159 | 0 (0.0%) | 1159 | 6474 | 7424 | 0 |
| Long | Admin | Heavy | 5 | search × 5 | 200 | 209 | 174 (83.3%) | 30 | 28126 | 31368 | 5 |
| Repeat | Admin | Heavy | 5 | ordinary × 25 | 1329 | 1333 | 1097 (82.3%) | 236 | 25495 | 32926 | 0 |
| Repeat | Admin | Heavy | 5 | alerts × 30 | 1593 | 1539 | 0 (0.0%) | 1539 | 4821 | 4821 | 0 |
| Repeat | Admin | Heavy | 5 | search × 5 | 265 | 266 | 204 (76.7%) | 59 | 15688 | 21625 | 3 |

#### Single calls and selection work

Each cell for snapshot or quiet feed gives successes out of ten / p50 / p95 / max in ms / last response model bytes (UTF-8 JSON, not transport overhead). Each call had one warm-up. No busy replies. The missing long bounded feed answer was `console_read_failed`. Both bounds select the newer half of the fixture. Repeat shows the independent rerun, not a replacement sample.

| History | Scope | Text | Bounds | Matches | Rows | Snapshot | Feed |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Short | viewer | None | No | 1349 | 500 | 10 / 39.7 / 52.95 / 56.17 / 265094 | 10 / 40.71 / 47.29 / 50.76 / 265199 |
| Short | viewer | None | Yes | 697 | 500 | 10 / 36.06 / 39.39 / 39.74 / 265312 | 10 / 37.44 / 40.29 / 40.97 / 265417 |
| Short | viewer | disk full | No | 481 | 481 | 10 / 87.69 / 88.72 / 88.84 / 260534 | 10 / 89.38 / 90.41 / 90.7 / 260639 |
| Short | viewer | disk full | Yes | 249 | 249 | 10 / 84.54 / 86.26 / 86.81 / 135145 | 10 / 86.5 / 87.4 / 87.95 / 135250 |
| Short | viewer | rare-9973 | No | 0 | 0 | 10 / 65.7 / 73.04 / 73.21 / 261 | 10 / 64.42 / 72.93 / 74.23 / 366 |
| Short | viewer | rare-9973 | Yes | 0 | 0 | 10 / 62.22 / 63.23 / 63.51 / 261 | 10 / 64.06 / 65.49 / 66.24 / 366 |
| Short | viewer | db | No | 953 | 500 | 10 / 94.46 / 96.69 / 96.79 / 271148 | 10 / 97.55 / 103.87 / 104.41 / 271253 |
| Short | viewer | db | Yes | 480 | 480 | 10 / 93.92 / 97.71 / 97.97 / 260128 | 10 / 93.01 / 95.53 / 96.85 / 260233 |
| Short | admin | None | No | 22728 | 500 | 10 / 33.18 / 35.44 / 35.64 / 266144 | 10 / 36.5 / 39.62 / 40.73 / 266249 |
| Short | admin | None | Yes | 11364 | 500 | 10 / 34.62 / 38.92 / 39.75 / 266144 | 10 / 35 / 38.68 / 39.92 / 266249 |
| Short | admin | disk full | No | 8262 | 500 | 10 / 137.52 / 144.1 / 145.54 / 272497 | 10 / 136.53 / 141.25 / 142.42 / 272602 |
| Short | admin | disk full | Yes | 4139 | 500 | 10 / 110.65 / 114.54 / 116.25 / 272497 | 10 / 112.3 / 116.5 / 118.01 / 272602 |
| Short | admin | rare-9973 | No | 10 | 10 | 10 / 116.49 / 120.27 / 121.16 / 5715 | 10 / 114.92 / 116.11 / 116.2 / 5820 |
| Short | admin | rare-9973 | Yes | 4 | 4 | 10 / 95.82 / 98.15 / 98.55 / 2447 | 10 / 99.23 / 173.35 / 177.68 / 2552 |
| Short | admin | db | No | 15837 | 500 | 10 / 155.45 / 169.98 / 171.48 / 272156 | 10 / 155.17 / 167.02 / 168.43 / 272261 |
| Short | admin | db | Yes | 7727 | 500 | 10 / 126.04 / 130.41 / 131.02 / 272155 | 10 / 126.11 / 127.74 / 128.01 / 272260 |
| Long | viewer | None | No | 1349 | 500 | 10 / 61.9 / 84.17 / 92.37 / 265595 | 10 / 67 / 73.55 / 77.06 / 265700 |
| Long | viewer | None | Yes | 697 | 500 | 10 / 58.87 / 66.03 / 68.38 / 265813 | 10 / 57.78 / 60.33 / 61.34 / 265918 |
| Long | viewer | disk full | No | 1349 | 500 | 10 / 290.88 / 330.24 / 341.91 / 272229 | 10 / 306.43 / 384.36 / 395.51 / 272334 |
| Long | viewer | disk full | Yes | 697 | 500 | 10 / 296.99 / 502.06 / 507.21 / 272214 | 10 / 291.74 / 299.12 / 300.66 / 272319 |
| Long | viewer | rare-9973 | No | 6 | 6 | 10 / 257.95 / 282.19 / 291.13 / 3460 | 10 / 242.96 / 253.39 / 254.36 / 3565 |
| Long | viewer | rare-9973 | Yes | 3 | 3 | 10 / 236.89 / 254.9 / 257.92 / 1855 | 10 / 232.36 / 236.4 / 236.66 / 1960 |
| Long | viewer | db | No | 1349 | 500 | 10 / 419.91 / 433.19 / 440.51 / 272021 | 10 / 381.2 / 413.97 / 423.36 / 272126 |
| Long | viewer | db | Yes | 697 | 500 | 10 / 342.88 / 380.83 / 392.87 / 272006 | 10 / 346.6 / 379.86 / 383.11 / 272111 |
| Long | admin | None | No | 22728 | 500 | 10 / 53.65 / 57.2 / 59.12 / 266645 | 10 / 54.89 / 62.72 / 65.12 / 266750 |
| Long | admin | None | Yes | 11364 | 500 | 10 / 51.14 / 52.77 / 52.92 / 266645 | 10 / 54.58 / 60.9 / 63.82 / 266750 |
| Long | admin | disk full | No | 22728 | 500 | 10 / 360.93 / 397.74 / 412.09 / 272833 | 10 / 366.75 / 388.38 / 393.94 / 272938 |
| Long | admin | disk full | Yes | 11364 | 500 | 10 / 345.44 / 366.38 / 373.6 / 272833 | 10 / 345.33 / 363.84 / 364.41 / 272938 |
| Long | admin | rare-9973 | No | 87 | 87 | 10 / 285.22 / 311.9 / 323.9 / 47466 | 10 / 296.76 / 326.17 / 331.97 / 47571 |
| Long | admin | rare-9973 | Yes | 45 | 45 | 10 / 245.52 / 277.73 / 283.25 / 24696 | 10 / 242.55 / 247.09 / 247.43 / 24801 |
| Long | admin | db | No | 22728 | 500 | 10 / 446.9 / 479.37 / 492.7 / 272623 | 10 / 453.26 / 468.92 / 471.41 / 272728 |
| Long | admin | db | Yes | 11364 | 500 | 10 / 426.48 / 439.89 / 445.31 / 272623 | 9 / 447.3 / 492.08 / 496.69 / 272728 |
| Repeat | admin | db | Yes | 11364 | 500 | 10 / 305.73 / 416.45 / 485.52 / 272624 | 10 / 310.03 / 361.64 / 387.16 / 272729 |

The viewer's executed `db` plan admitted 1,349 candidates, or 697 with bounds. PostgreSQL still scanned all placements and alerts before joining the summary hits to those candidates. It used sequential scans for short history and parallel sequential scans for long history. Fewer visible incidents did not isolate the cost of hidden history. The unbounded viewer snapshot median rose from 94.46 to 419.91 ms. Admin rose from 155.45 to 446.90 ms. These are HTTP measurements through decoding, not SQL timings.

#### Concurrent admin feeds for disk full

Spread means starts across ten seconds. Times are milliseconds for successes. No failures other than busy refusals.

| History | Attempts | Start | Answers | Busy | p50 | p95 | Max |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Short | 25 | Spread | 25 | 0 | 137.47 | 169.96 | 191.03 |
| Short | 25 | Together | 2 | 23 | 289.8 | 295.88 | 296.56 |
| Short | 100 | Spread | 100 | 0 | 160.12 | 177.67 | 198.18 |
| Short | 100 | Together | 2 | 98 | 368.45 | 371.67 | 372.03 |
| Long | 25 | Spread | 25 | 0 | 349.07 | 380.91 | 396.68 |
| Long | 25 | Together | 2 | 23 | 464.58 | 473.06 | 474 |
| Long | 100 | Spread | 49 | 51 | 389.15 | 432.24 | 469.93 |
| Long | 100 | Together | 2 | 98 | 556.05 | 574.95 | 577.05 |

## Flow & State Gaps (FULL)

- Commit A, B, A invalidates both older revisions, not just different values. Preserve the running identity check. Discard old errors and panel results before stamp, retry, namespace, focus and speech changes. Do not issue a request per draft.
- Use IQ15 exactly during edits, including Live after Error or Delayed, the existing Offline, Reconnecting or Catching up phase during recovery and Connecting for a fresh pair. Bad links use Alerts, the first valid query uses Incidents. Preserve only the last authorized open badge on a valid edit. Error and loading never borrow another query's rows.
- An offline commit changes the address immediately. Clear old results and wait for confirmation. Unchanged offline queries keep rows with their last successful time. On recovery recheck identity, take a fresh incident snapshot and refresh panels, not missed pages. Alerts resumes unless replacement is due or its cursor fails. Rights and live changes never edit the address. On Alerts keep `/alerts` and the session's return link through a grant reset, not through a different identity or sign-out. Restart reads only the confirmed route.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason | Reconsider when |
|---|---|---|---|
| Existing nullable generated fields and one map | Yes | Summary-only hits cannot be inferred. The empty map prevents silent widening. | A supported protocol already proves exact criteria. |
| Strict local component checks | Yes | SDK parse accepts overflow. Server event code is not a Flutter dependency (`correlia_flutter/pubspec.yaml:34-40`, `correlia_server/pubspec.yaml:31-35`). | An existing shared strict nanosecond parser covers both. |
| Shared scoped match relation | Yes | Multiple scans of departed members can consume the read budget. | Plans show cheaper equivalent work. |
| Capability endpoint, summary fetch per row, new polling or search index | No | Existing response and schedule suffice for semantics. | Measured need and owner approval. |

## Risks / Trade-offs

Extra controls take space. Typing a colon can require switching phone keyboards. The focus warning covers controls below it. An applied search can differ from a pending draft. A past alert need not appear on the first member page. Filtering hides threshold context. An edit closes panels. Links can disclose sensitive text to other people and installations that log URLs. Busy may look like an ordinary wait. See SG12 to SG16, SG18 and the approved drawing for the mitigations.

At build update `correlia_flutter/README.md:7-22`, `docs/console-feed.md:265-298,338-395`, `docs/sign-in.md` and `changes/0.2.0.md:40,55-64,101-106`. Include a copied link, database-dependent letter case, local versus UTC, error codes and ordinary retries, current versus historical summary, exposure through history and shared links even after logout, measured limits and recovery. Warn strict decoders about additive keys. Regenerate clients, upgrade all servers before using D, stop and back up first, bring one ready server up before the rest, reload the web console and verify a distinguishing search. Restore matching binaries, console and backup together if needed. C ignores new nested keys even with match totals. A D client must check SG10, not infer support from totals. Older clients omit the additions. No D migration, release, VERSION or 0.1.0 edit.

## ADRs

ADRs 0003, 0017, 0043, 0048, 0050 and 0057 through 0060 constrain the work. No new architecture decision. The query stays inside the existing boundary, with no change to access, storage or ledger semantics.
