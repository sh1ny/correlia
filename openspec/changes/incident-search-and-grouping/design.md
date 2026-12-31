# Search and group the existing incident window

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Controls, router, controller, both list calls and reader share one query. |
| T2 State | Yes | Draft, invalid, committed, held and frozen states differ. |
| T3 Concurrency | Yes | A late answer can follow a grant change or edit. |
| T4 Boundaries | Yes | Shared links, generated wire fields and errors. |
| T5 Volume | Yes | Historical placements grow beyond the returned window. |
| T6 Risk | Yes | A name, count or missing place could reveal another team's incident. |

TIER: FULL

## Context

Baseline `5815c190`. Scope is in proposal.md. S means `correlia_server/lib/src`, F means `correlia_flutter/lib`, I is `S/console/incident_console_reader.dart`, C is `F/src/incident_feed_controller.dart`, L is `F/src/incident_list_page.dart`. This is a draft. The coordinator runs the independent Opus 5.6 design gate after the drawings, at most two rounds. No review verdict or build approval yet.

- `S/endpoints/incident_console_endpoint.dart:14-47` admits before cursor and budget. `S/console/incident_read_budget.dart:6-34,52-82` owns the two slots and two-second repeatable read. I:49-52,85-103,179-253 scopes activity separately and uses distinct counts, open and ended selections. I:253-303,330-350 projects selected plus changed IDs and reads configurations. I:358-364 drops sub-microsecond precision on display. Never filter on that DTO.
- `S/people/team_access.dart:31-41,134-151` grants by one nullable incident team and stamps current rights. `openspec/specs/teams/spec.md:10-15` allows repeated names. I:267,287,389-404 and `F/src/incident_words.dart:26-45` define the displayed actor and parts. `S/console/incident_member_reader.dart:375-384,424` reads the alert's current summary, not a copy at departure.
- `F/main.dart:111-157,187-216,410-431,815-817,866-928` retains the received URI, separates the return link, starts the pair and uses Alerts for a bad link. `F/src/incident_query.dart:13-70` accepts three keys. C:219-269,333-354,449-476,524-570 resets on a real choice, checks recovery, accepts by generation and stamp, and checks only two counts for a nondefault. `S/generated/console_incident_query.dart:34-48` reads only known keys. A C answer can therefore pass that check while ignoring every new restriction.
- L:144-158,225-254,299-335,398-434 separates placed from current rows. Five seconds applies to pointer activity, not scroll, focus, selection or an open panel. `F/src/incident_controls.dart:11-16,38-111,117-171` provides menus, folding, focus and Clear. `F/src/console_foundation.dart:370-409` uses the browser's local time and offset. `F/src/incident_words.dart:67-74` uses the short clock today and dated time on other days.

## Decisions

### D1: Commit one kind of input at a time

- **Choice:** Search or Enter submits text. Apply or Enter submits both bounds. Menus act at once on committed values. Use SG12 and keep the link through sign-in and sign-out on Incidents.
- **Rejected:** Sending drafts with a menu can publish private text or half an interval. Searching per keystroke also multiplies history scans.
- **Reversal cost:** medium.
- **Important:** yes, visible behavior.
- **Chosen by:** user, planning instructions, including the coordinator's clarification of item 757. "Yes, at once" concerns a committed choice.

### D2: Group the first 500, not the database order

- **Choice:** Use SG5 and SG6. Keep grouping and order on Clear. Warn when groups may be absent.
- **Rejected:** Filling the first group before the cut can evict a more severe match. Counting loaded rows understates larger groups.
- **Reversal cost:** medium.
- **Important:** yes, visible ordering and omissions.
- **Chosen by:** user, planning instructions as clarified by the coordinator, not separate owner approval.

### D3: Keep the live checks

- **Choice:** Use the existing checks even off tab. Retain the same controller, admission and budget. Measure actual pressure before changing the schedule.
- **Rejected:** Wake-ups alone miss grant edits, team renames and summary changes without incident activity. A quiet cursor is not proof of no change.
- **Reversal cost:** medium.
- **Important:** yes, visible freshness and access.
- **Chosen by:** user, coordinator instruction and LV10 to LV13.

### D4: Use one match set and return only window evidence

- **Choice:** Extend the existing generated models and use the summary reason map as the compatibility check. Keep list selection in the existing read. See SG7 to SG11.
- **Rejected:** A separate version call races a rolling upgrade. Requiring simultaneous deployment cannot protect a cached console. A second summary lookup repeats the expensive work.
- **Reversal cost:** medium.
- **Important:** yes, wire contract.
- **Chosen by:** agent, the brief delegates the simplest safe version check. Subject to plan approval.

### D5: Keep form and placement state local

- **Choice:** Let IncidentControlsState own edits and L own grouped placement. Use the existing router for committed choices and server results for membership.
- **Rejected:** Another controller would have to mirror access loss, revisions and history. Rebuilding the list by group would lose keyed panel focus.
- **Reversal cost:** low.
- **Important:** no, internal ownership only.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Working D | Browser-only filtering | medium | yes | user |
| S2 | Exclusions | Working choices only | Future controls | low | yes | user |
| D1 | Commit | Explicit fields, immediate menus | Send drafts | medium | yes | user |
| D2 | Window | Group after cut | Cut by group | medium | yes | user |
| D3 | Freshness | Keep checks | Wake-ups only | medium | yes | user |
| D4 | Read | One set and evidence | Capability call | medium | yes | agent, delegated |
| D5 | State | Existing owners | Second controller | low | no | agent |

## Assumptions

- **A1:** The proposed single local field and control arrangement will fit. Not checked because D has no approved drawing. Depends on it: tasks 3.1 to 5.3. Obtain the owner's answer, pin the approved files and amend the affected requirements before apply. The input below is a recommendation, not an accepted decision.
- **A2:** Search cost fits a useful number of live readers. The earlier probe timed different work. Do not approve capacity without the full-call figures and the coordinator's decision if they show saturation. Depends on it: D3 and task 5.2.

## Carried constraints

- **C1:** Do not widen a shared query. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Share the incident criteria without widening them
- **C2:** Membership precedes grouping. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Group only the chosen open incidents
- **C3:** Check the window's evidence before using a new criterion. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Return search evidence only for the selected window

## Read and wire contract

Extend `S/models/console_incident_query.spy.yaml:1-10`. Keep the three required enums. Add nullable `q`, `from`, `until` strings and nullable by-name `group` (team, rule, owner). Absence means no restriction or grouping. Normalize URL `none` to absence. Strings preserve a missing zone and all nine fractional digits. A decoded DateTime cannot. Reuse `IncidentConsoleException.code` (`S/models/incident_console_exception.spy.yaml:1-3`) for SG9. No wrapper method or field exception. After `People.admit`, check text then bounds and order before list SQL, even under saturation. Preserve feed cursor rejection for otherwise valid input. Dispatch failures before method entry are distinct from typed business errors. Test the actual HTTP status, not just a thrown Dart object.

Use `S/event/event_timestamp.dart:10-72,81-99` for strict validation and UTC formatting on the server. Translate field failures, never echo input. Bind seconds and nanos separately and compare pairs, never floats or client row clocks. Compare `(seconds,nanos)` lexicographically on the web too. No JS nanosecond epoch integer. Use `S/event/validation.dart:57-80` for scalar checks and the control policy of `S/people/teams.dart:131-141`. Trim outside whitespace first, reject remaining C0, DEL, C1 and unpaired surrogates. No minimum of three, normalization, wildcards or fuzzy matching.

Keep the ordinary path cheap. Without q or grouping use C's selector with optional bound predicates on both status branches, including the match count even when severity is Any. Without text do not touch summary history. With q or grouping replace the selection statements in I:206-252, not the rest of the transaction:

1. Select the readable default tenant through `ReadScope.caller`, `scope.parameters`, `scope.reads('i')` and one `openList`. Keep the four unfiltered totals. Narrow candidates to crossed, chosen status, severity and opening bounds. Materialize the scoped inputs before expensive matching. Do not perform a second rights lookup.
2. Test `strpos(lower(value),lower(@q)) > 0` separately on decimal ID, opening rule, each non-null `display_parts` array element's `value` and `coalesce(owner.email,i.owner_ref)` with I:287's exact reference join. Use database lowercasing like team search. Include the displayed prefix only for a shortened value, never recover a redacted original. No selector, marker, namespace, UI label, JSON serialization or concatenated text. No owner lookup without text or owner grouping until ordinary projection.
3. For non-direct candidates join `incident_alerts` by incident and `alerts` by alert ID. Apply the same literal predicate to summary. Group by incident ID with `bool_or(active)` for current versus past. Use one result per parent. Do not search other placements, movement targets or Also in. A membership under a readable parent is visible by TR14 even when the standalone alert is not. Restrict joins before matching and inspect executed plans for hidden-only work. No rank or error may depend on a hidden hit. Shared database contention is not a constant-time guarantee.
4. Materialize the matched IDs with the needed sort, reason and grouping facts once. Derive both match totals and per-open-key `count(*) over (partition by ...)` before limiting. Use exact key or text with null separate, not a sentinel string. Keep I:25-36,224-250 order and ended fill, including numeric ties. Avoid latest-activity lookup for ended when no places remain. Preserve a totals row even at zero. Join `team` only for selected assigned team-group rows in this selection. No directory lookup, new statement per group or per-row RPC.
5. Keep the protocol rows in C's global rank order. The console makes a stable first-seen partition of at most 500 open rows before L compares placements, then appends the flat ended tail. Preserve I:253-350's one projection and configuration pass. Add nullable `teamKey`, `teamName` to window views only for assigned opens under team grouping. Use the window copy, not a mutation of a shared current update. The key distinguishes duplicate names and survives renames. No extra data on ledger updates.
6. Add nullable `Map<String,bool> summaryMatches` and `Map<String,int> groupCounts` to `console_incident_snapshot.spy.yaml` for older responses. New servers always populate both, empty when unused. Key by returned decimal ID. This avoids a new model, unstable encoded group keys and facts about unseen groups. Repeating a count costs at most 500 integers. Require both C match totals and SG10 evidence for new choices, plus a positive count for each grouped open ID and paired team fields. Check on every response, even zero rows, after generation and stamp but before cursor, update, source or badge effects. Reject the entire incompatible page under C's Error path. Never negotiate down.

The existing path still projects displayed owners after selection. The matching join is needed before the cut and uses the same predicate. Check the plan for needless repeated work, especially a scan per candidate. Selection may choose a hash join or indexed probes. No broad access grant, raw SQL fragments from input, unscoped label resolution or extra access query. A hidden-only match and an absent value take the same validation, scheduling and result path. Vary hidden population with fixed public facts in IQ9 and SG8. Do not assert wall time or opaque cursor equality across different commits.

## Entry proposal for the owner

One plain Flutter field per bound. Use the same local date, time and numeric offset as the row's exact tooltip, in a copyable strict spelling, for example `2026-12-30T14:10:00+01:00`. Show a local example with the offset and explain "From includes this time. Until excludes it." Supply the local example from the device, not a fixed offset. Keep the offset in the editable value. Empty means unbounded only in the form. Never infer a missing zone. A positive offset in a link needs `%2B`. On a valid link allow any SG9 offset, convert the instant to the reader's local date and offset for the fields and keep the original URI. New writes and calls use UTC Z with 0, 3, 6 or 9 fractional digits. Preserve nanos separately across local conversion. Use UTC with Z as an exact input for an absolute instant. Label it as such, never silently interpret a bare local value as UTC.

For a local numeric offset, subtract it from the validated calendar components, convert the result back using `toLocal()` and check the same local components and offset at that date. Reject a gap or wrong local offset. Both valid offsets in the repeated hour pass; never guess one. Do not apply a local-zone test to a received absolute link or direct RPC. A time with Z is already absolute. Keep the applied instant unchanged through a device-zone change. For rare instants outside the four-digit local calendar or with historical sub-minute offsets, display the exact UTC spelling rather than round it. Validate the strict form in `incident_query.dart` with the same boundary cases as the server. Dart's parser alone accepts missing offsets and calendar overflow. Use anchored components, UTC construction and round-trip checks, with the original fraction kept apart. Do not introduce a second server parser or a package dependency between server and Flutter.

| Option, estimated hand code for both inputs excluding common address checks | Keyboard and speech | Phone and precision |
|---|---|---|
| Flutter TextFormField, about 120 lines | One stop per value, select, paste, label, error and Enter. Explicit example needed. | More punctuation to type. Handles an offset, repeated hour and fractional seconds in one field. |
| Flutter showDatePicker and showTimePicker, at least 190 lines before exact input | Calendar and time dialogs have input modes and semantics but need focus return and cancellation per bound. | Easier taps. TimeOfDay has minutes, not seconds, fractions or a repeated-hour choice. Would need another input. |
| Browser datetime-local, about 160 lines before offset handling | Native segmented editing and speech vary. Needs Flutter web platform-view focus and theme integration. | Native phone control, but no offset, accepts gap times and cannot preserve nine digits. |

Prefer the first. The others cannot express SG4 and SG13 alone. No custom calendar, browser bridge, new dependency or copied widget. Use Flutter's text controller, focus, validation, error semantics and C menus. Reviewed [forms](https://docs.flutter.dev/cookbook/forms/validation), [time picker](https://api.flutter.dev/flutter/material/showTimePicker.html), [browser input](https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/input/datetime-local), [Dart parse](https://api.dart.dev/dart-core/DateTime/parse.html), [offset](https://api.dart.dev/dart-core/DateTime/timeZoneOffset.html), [Serverpod errors](https://docs.serverpod.dev/concepts/endpoints-and-apis/error-handling-and-exceptions) and [PostgreSQL 16 string operations](https://www.postgresql.org/docs/16/functions-string.html). The existing SDK, generated client, server validation and database cover the work. No third-party parser, fork, licence or transitive dependency change.

### Errors and drafts

| Condition | Exact proposed text, also spoken |
|---|---|
| Invalid search | Search: use up to 128 characters without control characters. |
| Bad calendar, syntax, precision, zone syntax or invalid_from | From: enter a valid time, for example 2026-12-30T14:10:00+01:00. |
| Same for Until | Until: enter a valid time, for example 2026-12-30T15:10:00+01:00. |
| Missing zone | From: include a UTC offset or Z. / Until: include a UTC offset or Z. |
| Local mismatch or gap | From: this time and offset do not match your local clock. / Until: this time and offset do not match your local clock. |
| Equal or reversed | Until: enter a time after From. |

Use the reader's offset in examples. For a received malformed time use the field error, not a generic bad link. Check structure before values, including decoded duplicate names. A lone empty bound in the address is an invalid time, not an absent restriction. Reuse the parser with one additional invalid-time result carrying the field, other valid criteria and fixable text. Do not display arbitrary untrusted strings outside their editable fields. Keep controls for correction and explicit Clear filters only until fixed. Do not start a default snapshot. Other broken links retain IQ6, including a direct non-UTF-8 request that never reaches Flutter. A typed server rejection stops automatic pulls for that choice and enters correction without a history push. Clear that error when the choice is replaced. A stale refusal never takes focus.

While dirty show "Not applied" and the active search or range, or "No search applied" / "No opening range applied". The separate submit buttons leave the other draft intact. Closing Filters keeps a draft in this view and indicates unapplied edits. Menu changes preserve drafts. Clear discards them even if the applied query is unchanged. History navigation restores the received spelling without pushing, even for an equivalent choice. Track history separately from a local commit. Navigation away disposes edits. Warn beside Search before typing: "Search text stays in browser history and shared links. Do not enter secrets." No extra link, local storage, raw-input logging or analytics. Anyone with the URL can see the text, even after sign-out. Recipients query with their own rights. Do not add a matched name, corrected guess, incident identifier or draft to the address.

## Placement and changes

Use one flat keyed row sequence, not nested lists. Extend `_Placed` (L:39-54) with its placed grouping identity. Keep it separate from live row values. Generate static headers at group boundaries in the existing slivers. Exclude headings from keyboard order, link targets and the row limit. Attribute a change of section or group once before the retained-order calculation in L:299-335. Compare the remaining flattened rows by the existing increasing subsequence. Recompute from the latest window, not a chain of intermediate deltas.

Update section totals, reason and row values immediately, even at equal version. Use live full counts for represented headings when placements agree. While moves wait, label affected old headers "Before changes" with their last full counts and last read time. Never attach a current number to a former grouping. A rename alone updates the name by key with anchor preservation. Count a switch of owner as a move even at unchanged index. Keep a frozen row in its old group by key, not an absolute index that could split another group. If no current member is shown there, keep a single header marked "No current rows shown" and the frozen timestamp. Do not infer a full zero from an absent group. Remove a frozen-only header on last collapse. Re-entry replaces it. Use current returned IDs for links, match counts and omissions, not the painted rows. Do not label every member in an expansion as matching.

Busy follows C:280-287,349-388,531-547 and UI33. A busy reply keeps loading or the last consistent answer, without a new banner. Retry on the existing 500 ms schedule or wake-up. Delayed requires a loaded window and 30 seconds without success, so a first search can remain loading under Live. Keep Error with Try now and the ten-second retry for read failure. Keep the status priority of connection, waiting, limit and summary. When open omissions and grouping coexist, add the group warning to the limit notice and retain it at the end even while another status wins. Never name an omitted group.

## Drawing brief and comparisons

No D drawing exists. Do not build from this inventory. The designer supplies the appearance. Record the approved D file, revision, commit or SHA-256 manifest and each approved difference here before apply. Appearance includes wording, spacing, dimensions, type, icons, colors and placement. The baseline is `5815c190`, `/mnt/f/Dev/study/correlia-list-controls/console.html` Revision 2 (SHA-256 `e5bbd30c1f27de8f1cb2c0f937124031dc905d533dcedcecb4af5ba967a90b70`, `shots.sha256` digest `3b1cc1c003f63ede99f441120a920103eee3d70fc7205d14ea533634f94695d8`) with `correlia-list-controls-build/differences.md` (`12b33961fdbf7e6f4919e9f736fe5937da802d4ac62583c0f179aa65a6fc9283`). Preserve the approved frame and source names from the adjacent `correlia-incident-frame` and `correlia-source-names`. December `correlia-overall-design/final/assets/core.js:189-205` supplies context, not a live-on-type search, new rail, pickers for names, saved views or an incident destination.

The designer must show Search and its button and privacy sentence outside the fold, before C's choices in the existing scrollable top. Keep C's own line intact. The widest combination used 632.3 of 648 px at 680 (`incident-list-controls/evidence/measurements.md:7` in the C archive). Do not squeeze a fourth menu into the remaining 15.7 px. Give Group and the From, Until and Apply controls their own available lines outside that line in direct mode. Let long controls wrap or take another line. In folded mode put them in the existing disclosure, not a second panel. Preserve C's order, clear and status behavior. Only text grows. A field may pan its editable value with the caret, but expose the full applied range as wrapping text. No horizontal page scroll. Short screens must scroll to every action and result.

| Window | Normal navigation, list px, row | Controls | Double text list px, controls |
|---:|---|---|---|
| 1440 | rail, 1224, one line | direct | 720, direct |
| 1400 | rail, 1184, one line | direct | 700, direct |
| 1217 | rail, 1001, two lines | direct | 608.5, folded |
| 901 | rail, 685, phone | direct | 450.5, folded |
| 760 | menu, 760, two lines | direct | 380, folded |
| 680 | menu, 680, phone | direct | 340, folded |
| 390 | menu, 390, phone | folded | 195, folded |
| 320 | menu, 320, phone | folded | 160, folded |

Double text always uses menu navigation and phone rows here. At 300 effective list px and below stack labels over controls per `F/src/incident_controls.dart:191-207`. Preserve both times, peak, status, owner, counts, rule and values. Keep expanded facts in two columns from 1184 and all member columns above 1000. Require visible focus, 44 px phone targets, 2 px keyboard ring, 4.5:1 text and 3:1 boundaries, non-color error text, contrast, grid alignment, count alignment and reduced motion. Keep UI29 to UI31 and IQ13, including Down to open, selection on opening, Home, End, arrows, Escape, Tab and reverse traversal. Move focus to the matching control or disclosure on a fold and bring an invalid field into view. Preserve keyboard editing, selection and IME composition. Speak active versus pending choices, full names, counts, previous state, group and reason. No extra tab stop for a heading or announcement per row. Coalesce ordinary live speech. Error focus must not wait for the polite timer.

### Copyable fixture

At 15:20:00 on 30 December 2026 in Berlin (+01:00), `sam@example.test`, Viewer, reads Storage (`storage`), Network (`net`) and unassigned incidents. All crossed. Each rule groups by host. The owner is the acknowledging person. Use distinct alerts, one source `monitor-east`, no other firing alerts. No hidden threshold groups here. All times below are local that day. Unlisted summaries contain neither full nor db. Show 4 open and 6 firing in navigation, 2 resolved or closed in the list. Times are Opened / Last change. Rows below are in default ungrouped order.

| Number | State, now / peak | Rule, host | Team | Owner | Firing / total | Times | Summary containing full |
|---|---|---|---|---|---|---|---|
| 1042 | open, critical / critical | disk-pressure, web-30 | Storage | alex@example.test | 2 / 3 | 14:10 / 15:17 | departed at 15:12, Disk 95%_full |
| 1041 | open, error / critical | packet-loss, edge-02 | Network | Not acknowledged | 1 / 1 | 14:08 / 15:15 | current, Buffer full |
| 1040 | open, warning / error | disk-pressure, db-01 | Storage | alex@example.test | 2 / 2 | 14:05 / 15:13 | current, Queue full |
| 1039 | open, info / warning | heartbeat, api-04 | No team | Not acknowledged | 1 / 1 | 14:00 / 15:10 | none |
| 1038 | resolved, none / critical | disk-pressure, db-02 | Storage | Not acknowledged | 0 / 2 | 13:55 / 15:16 | departed, Volume full |
| 1037 | resolved, none / warning | heartbeat, api-03 | No team | Not acknowledged | 0 / 1 | 13:50 / 14:59 | none |

For `1042` use two current summaries "Root volume warning" and "Writes stalled", and the past summary above. Acknowledgement at 15:17. A past alert left, not necessarily moved. Use no fabricated links. For `/incidents?q=full&group=team` show "Filtered: 3 of 4 open, 1 of 2 resolved or closed". Storage (storage), 2 open: 1042, 1040. Network (net), 1 open: 1041. Then 1038 under Resolved and closed. For `/incidents?group=rule` show disk-pressure 2, packet-loss 1, heartbeat 1, then both ended. For `/incidents?group=owner` show alex@example.test 2 then Not acknowledged 2, then both ended. For `/incidents?group=team` add No team 1 after Network. No team is not an owner. Distinguish a missing value from a real label by speaking the dimension and key.

For `/incidents?st=open&severity=error&sort=new&q=full&from=2026-12-30T13%3A05%3A00Z&until=2026-12-30T13%3A10%3A00Z&group=team` show 14:05 inclusive and 14:10 exclusive. Only 1041 remains, Network 1, "Filtered: 1 of 4 open", "Filters, 4 set". Clear goes to `/incidents?sort=new&group=team`. The end excludes 1042 and current severity excludes 1040.

### States without drawings

Use light and dark for every state at 1440 and 390, with every applicable folded state open and closed. Repeat the direct, filled, error, waiting, grouped and longest states across the width table at 100% and 200%. Add 679/680, 759/760, 900/901, 975/976, 1216/1217, 1399/1400 and 1359/1360 doubled around folds. Include 420 px height and landscape 844 by 390. Capture the start and end of long screens. The following variants are independent unless a sequence is specified.

1. Default empty fields, privacy line, first load and accepted unfiltered list. Search focused, typed `db` over active `full`, pending badge, clear text, active `db` (1040 and 1038), literal `%_` (1042), 128 letters and overlength error. Show direct `web-30`, current and past matches, expanded 1042 and a past hit beyond the first page. For the latter give 1042 another 50 departed nonmatches and put the match last, 2 of 53 firing. Show a stale expanded reason only with its last read.
2. Both bounds empty, one set on each side, both set, dirty range with changed menu, local and shared UTC examples, and every error in the error table on its field. Use `2026-02-30T14:10:00+01:00`, missing suffix, `+25:00`, ten fractional digits, equal and reversed endpoints, `2026-03-29T02:30:00+01:00`, both `2026-10-25T02:30:00` offsets and a wrong December `+02:00`. Show correction from a bad time link separately from IQ6 and successful return from both.
3. Group menu open with "No groups", "By team", "By rule", "By owner", checked and focused choices and the note "Groups open incidents only." Use each fixture link, zero, one and several in included sections, absent team and owner, same team names with different keys, a renamed team, long key/name, long email, removed owner and rule, same rule across namespaces, threshold lines on grouping alone, and Ended only with retained hidden order and group. For duplicate names rename Network to Storage, not its key. Show peak wording with severity. Show no rule-missing control: an opening rule ID is required by `correlia_server/schema/0023_incidents.sql:15-22`.
4. `q=absent` has no matches, 4 open and 2 ended without filters, Clear filters. For a separate high-volume `q=full&group=team` fixture use SG6 with all rows matching, admin, three teams, 503 open and 12 resolved, one distinct firing alert per open. The first 498 are Storage, the next four Network, last one Support in descending opening order with equal severity. Show 503 open and 503 firing in navigation. Show Storage 498 and Network 4, only two Network rows painted, no Support header. Say "500 of 515 matching incidents shown. 3 open and 12 resolved and closed incidents are missing. Some groups may be missing." End with "3 open and 12 resolved and closed incidents that match are not shown. Some groups may be missing." Also show exactly 500, open-only overflow and 499 open plus two resolved with only the older resolved missing, no group warning.
5. On the small `full` fixture, change 1041's summary to "Recovered buffer" while busy and 1039's to "Pool full". Show one arrival and one departure, unchanged totals, prior groups marked, then applied Storage and No team. Separately use `sort=chg&q=full&group=team` and a new visible change on 1041 at 15:19 to move Network first. Show an owner move without an index change, a rename, a count-only update beyond 500, waiting over a limit, text selection and surviving anchor. For frozen zero use `q=%25_&group=team`, expand 1042, change the past summary to "Disk recovered", retain the timestamp, no live target, then re-entry or collapse to no matches.
6. Show first Connecting, submit under Live with old badge only, busy before and after a result, Delayed with age, failed first and later reads, Try now, incompatible server, Offline with last success, offline edit without old rows, Reconnecting, Catching up, late reply ignored, lost Storage grant and fresh results (1041 and 1039 open, 1037 ended, two firing on the unfiltered list), refusal, Try again, expiry and sign-out at the shared link. Show the sign-in form without old facts and both navigation modes. Use C's strings for unchanged states.
7. For phone Filters show default, dirty, active and error auto-open, Clear and focus return. Include each menu, hover, keyboard focus, touch, scroll, long wrapping values, 200% text and a short screen with the keyboard. Use the same light and dark themes. No mock controls for E or F.

Compare every changed screen against the approved drawing at the same size, state and comparable data, planned left and built right. Keep images outside Git. Pin the manifest, count pairs, index every difference and fix it or get separate owner acceptance before any walk or PR. Require visual inspection, not just tests. Do not infer acceptance from the older C exceptions.

## Review and size

Protect against unauthenticated callers, viewers without the relevant team, revoked rights, forged queries, broken links and late replies in today's installation. Block only a concrete spec failure, harm from those callers or regression against main. Ask what can be deleted. List other findings once. The second design round checks fixes and affected behavior only. Stop for the owner before introducing storage, background work, locks, retries, caches or settings.

Count additions plus deletions including handwritten ARB and browser scripts. C actually changed 720 control lines, 370 list lines, 284 shell lines, 135 controller lines and 70 query lines. Its controller, shell, list, database and access tests changed 358, 457, 764, 410 and 190 lines respectively (`8985601d..5815c190`). Reuse those fixtures and menus. Budget new assertions once per boundary, not one full setup per combination.

| Group | Code | Tests | Basis |
|---|---:|---:|---|
| 1 Read | 395 | 610 | Models and admission 85, bounds 55, selection and evidence 255. Extend DB tables, held-read and HTTP cases. |
| 2 Controller and links | 265 | 405 | Parser and precise formatting 155, route and revision handling 110. Share old-window fixtures and history drivers. |
| 3 Fields | 475 | 485 | Local inputs 120, search and drafts 125, errors and speech 100, layout and menu 130. One responsive matrix. |
| 4 Placement | 405 | 535 | Headers and reasons 155, flattened order and held groups 170, notices and speech 80. Reuse busy, anchor and expansion tests. |
| 5 Integration | 0 | 175 | Extend browser and load drivers. Reuse the existing team fixture and keep scratch capture work outside Git. |
| Total | 1,540 | 2,210 | 3,750 hand-written lines. |

17 tasks, five groups, three changed specs, none new. Allow 610 generated lines (nullable fields in paired models, by-name enum, protocol and English output), 940 planning, evidence and documentation lines including archive deltas. At 40 bytes per hand line, 30 generated and 100 planning plus half for context, allow 394 kB and 152k review tokens at three bytes each plus 20k context. After group 3 expect 2,635 hand lines. Recount at each commit. Above 3,700 flag the split option: ship text and time with their error, link and live behavior first, then grouping with its own wire support check, controls, counts and placement. Both require their own comparisons and approval. Do not split unilaterally. Stop above 4,000 hand lines, 20 tasks, eight groups, three new specs, 1 MB, 250k tokens or at half again the estimate.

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
| Order, anchor, old heading | List page | Placed window | Apply, collapse, replacement | Current window plus held rows |
| Matches and counts | Reader | One transaction | Return or abort | Scoped PostgreSQL rows |

## Failure & Visibility (FULL)

| Failure | Effect | Recovery | Retry safe? | Visible result |
|---|---|---|---|---|
| Bad link or field | No partial call | Correct or reset | Only after edit | IQ6 or SG14 |
| Full slots or deadline | No partial view | Existing drain | Yes, same choice | SG11 and SG18 |
| Old server | Discard answer | Upgrade server first | Same criteria only | SG10 |
| Transport breaks | Mark previous view stale | Recheck identity before any new read, refresh panels and snapshot | Yes | Offline, Reconnecting, Catching up |
| Grant changes | Discard both controllers | Replace pair on same route | Fresh snapshots only | Connecting, no stale names |
| Policy refusal or session ends | Clear both | Try again or confirmation | No automatic retry | Access heading or form |

## Resource Bounds (FULL)

| Resource | Bound | At bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Text and bounds | SG2 to SG4, SG9 | Field error | Before list work | No increase in accepted size |
| Window and maps | 500 IDs each | Exact omissions, no paging | Shared read deadline | Same transfer cap, not same scan cost |
| Drain and slots | One drain, coalesced latest work, two reads per API | Busy, no queue | Two seconds, slot retained through cleanup | More refusals, not more admissions |
| History | No fixed scan bound | Fail rather than truncate | Existing deadline | 10 or 100 million placements may spill or time out |

### Measurement protocol

The prior SQL-only long unassigned probe reported 474.1 ms median and 591.3 ms p95. At six reads per minute, 42 such searches use 119.5 of 120 available slot-seconds per minute, before retries, member reads or wakes. At p95 the arithmetic ceiling is about 33. These are not measurements of this call. C's `evidence/measurements.md:71-77` lengthened activity on 50 incidents, not placement history.

Use `correlia_server/test/load/team_scope_load_test.dart:14-73,166-230,306-332,598-681` in an isolated synthetic run. Keep 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, viewer in 50 teams and 100,000 activities. Compare broad admin and viewer with 120,000 alerts / 100,196 placements and 1,019,804 / 1,000,000. Seed owners and host values, `disk full` every eleventh, `rare-9973` every 9,973rd with precedence and `db` every remaining third. Include present and past members. Warm each call once, then time at least ten HTTP snapshot and quiet feed calls per term and scope through decoding. Report sample size, p50, p95, maxima, successes, bytes, matches, busy and failures. Compare group by team, ordinary list and empty terms in the build. Inspect actual plans and selection work. Exercise 25 and 100 reads spread across ten seconds and together. Separate immediate refusals from retry and competing Alerts load. Report saturation, never a CI timing gate. Remove the disposable database, not the shared test cluster.

Planning numbers remain open until the game closes. A disposable copy of the HTTP harness passed a small functional check on PostgreSQL 16.13 with 700 incidents and 8,504 placements. It ran all three terms through authenticated snapshot and quiet feed for both scopes, including a 544-match answer with 500 rows. It exercised the proposed SQL, team grouping metadata and generated serialization, not the finished validation or UI. Do not use this run for timings. Repeat against the final implementation before merge. If normal use saturates the two slots, stop for the coordinator. Compare accepting a documented limit with narrowing the expensive work based on measured plans. A trigram index needs a measured win including common and two-letter terms and separate approval. No new timer, cache, queue or index here.

## Flow & State Gaps (FULL)

- Commit A, B, A invalidates both older revisions, not just different values. Preserve the running identity check. Discard old errors and panel results before stamp, retry, namespace, focus and speech changes. Do not issue a request per draft or group.
- Use IQ15 exactly during edits, including Live after Error or Delayed, the existing Offline, Reconnecting or Catching up phase during recovery and Connecting for a fresh pair. Bad links use Alerts, the first valid query uses Incidents. Preserve only the last authorized open badge on a valid edit. Error and loading never borrow another query's rows.
- An offline commit changes the address immediately. Clear old results and wait for confirmation. Unchanged offline queries keep rows with their last successful time. On recovery recheck identity, take a fresh incident snapshot and refresh panels, not missed pages. Alerts resumes unless replacement is due or its cursor fails. Rights and live changes never edit the address. On Alerts keep `/alerts` and the session's return link through a grant reset, not through a different identity or sign-out. Restart reads only the confirmed route.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason | Reconsider when |
|---|---|---|---|
| Existing nullable generated fields and two maps | Yes | Summary-only hits and counts beyond the cut cannot be inferred. The empty map prevents silent widening. | A supported protocol already proves exact criteria. |
| Strict local component checks | Proposed | SDK parse accepts overflow. Server event code is not a Flutter dependency (`correlia_flutter/pubspec.yaml:34-40`, `correlia_server/pubspec.yaml:31-35`). | An existing shared strict nanosecond parser covers both. |
| Shared scoped match relation | Yes | Multiple scans of departed members can consume the read budget. | Plans show cheaper equivalent work. |
| Capability endpoint, team lookup per header, summary fetch per row, new polling or search index | No | Existing response and schedule suffice for semantics. | Measured need and owner approval. |

## Risks / Trade-offs

Extra controls take space. Local offsets are harder to type than minutes. An applied search can differ from a pending draft. A past alert need not appear on the first member page. Group order obscures global severity, stale headings can disagree with current owners and full counts can exceed painted rows. A whole group can be absent. Filtering hides threshold context. An edit closes panels. Links can disclose sensitive text to other people and installations that log URLs. Busy may look like an ordinary wait. See SG12 to SG18 and the drawing inventory for the mitigations.

At build update `correlia_flutter/README.md:7-22`, `docs/console-feed.md:265-298,338-395`, `docs/sign-in.md` and `changes/0.2.0.md:40,55-63,100-105`. Include a copied link, local versus UTC, error codes, grouping cut, current versus historical summary, exposure through history and shared links even after logout, measured limits and recovery. Warn strict decoders about additive keys. Regenerate clients, upgrade all servers before using D, stop and back up first, bring one ready server up before the rest, reload the web console and verify a distinguishing search. Restore matching binaries, console and backup together if needed. C ignores new nested keys even with match totals. A D client must check SG10, not infer support from totals. Older clients omit the additions. No D migration, release, VERSION or 0.1.0 edit.

## ADRs

ADRs 0003, 0017, 0043, 0048, 0050 and 0057 through 0060 constrain the work. No new architecture decision. The query stays inside the existing boundary, with no change to access, storage or ledger semantics.
