# Incident list choices in the existing read

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The router selects a query for the controller, endpoint and SQL reader. |
| T2 State | Yes | A choice can be invalid, loading, live or stale. |
| T3 Concurrency | Yes | A reply can outlive a choice, grant or sign-in. |
| T4 Boundaries | Yes | Shared links and generated RPC arguments and results. |
| T5 Volume | Yes | Ranking and totals can inspect all retained incidents. |
| T6 Risk | Yes | Even a missing place could reveal another team's incident. |

TIER: FULL

## Context

Baseline `8985601d`. S means `correlia_server/lib/src`, F means `correlia_flutter/lib`, I means `S/console/incident_console_reader.dart`, L means `F/src/incident_list_page.dart`, C means `F/src/incident_feed_controller.dart`. Scope is in proposal.md. The coordinator runs the separate Opus 5.6 review after the drawings, at most two rounds. No review or owner approval has taken place. Tasks describe the proposed build, not permission to start it.

- `S/endpoints/incident_console_endpoint.dart:14-44` admits before the budget. I:37-90 opens one list scope and pages eligible activity separately. I:165-204 already has counts, open IDs and optional ended fill. I:205-280 projects the union with changed IDs and reads configurations. These are several statements in one view, not one statement per call.
- `F/main.dart:103-117,139-155,174-190,664-685` parses paths only, pushes navigation, links bare paths and returns to Incidents on sign-in. `F/main.dart:231-266,302-344,574` keeps forms on list routes, starts both lists and uses the incident window for the badge.
- C:196-237,258-287,336-363,383-446 owns the stream, recovery, serialized work and panels. L:126-161,195-255,267-305 separates the latest answer from placed rows. The five seconds apply to the pointer only. A nonzero scroll offset, open panel, list focus or text selection keeps the reader busy independently.
- L:582-605,673-679,887-923 currently assumes the first open row has highest severity and derives omissions from all crossed totals. `F/src/incident_widgets.dart:1281` attributes every frozen departure to the 500. Both assumptions fail under these choices.

## Decisions

### D1: Match before filling the window

- **Choice:** Apply the query in the existing repeatable read. Keep open before ended and the ledger independent. Use current severity for open and peak for ended. See IQ1 to IQ4 and IQ7.
- **Rejected:** Filtering projections misses off-window matches. Filtering activity skips readable changes and can strand panels.
- **Reversal cost:** high after clients ship.
- **Important:** yes, shared contract.
- **Chosen by:** user, planning brief and the named part C plan of record, subject to approval of this draft.

### D2: Keep one address and one live view

- **Choice:** Use the three specified keys, omit defaults and reject the whole invalid query. Keep existing row keys, waiting rules and phone facts. Show no later controls.
- **Rejected:** Local preferences cannot reproduce a shared link. Ignoring bad terms widens it.
- **Reversal cost:** medium.
- **Important:** yes, visible behavior and durable links.
- **Chosen by:** user, planning brief and item 757 for row behavior. The owner questions below remain open.

### D3: Reuse the count scan and existing order expressions

- **Choice:** Extend the existing aggregate and two bounded ID selections. Bind selected severity sets. Reuse the existing latest-visible expression only where needed.
- **Rejected:** A single sorted union would require ranking ended history even when 500 open rows fill the window. A separate count request can disagree with the rows.
- **Reversal cost:** low.
- **Important:** no, internal SQL shape.
- **Chosen by:** agent.

### D4: Keep the current scheduler and widgets

- **Choice:** Change the input to the existing incident work queue. Use Flutter menus and a disclosure, the existing Router and generated messages.
- **Rejected:** Rebuilding both controllers per edit would lose Alerts and open more streams. A second router or overlay system duplicates history and focus handling.
- **Reversal cost:** low.
- **Important:** no, internal implementation.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Working controls and SQL together | Local filter or split sort | medium | yes | user, brief |
| S2 | Later parts | Exclude | Empty controls | low | yes | user, brief |
| D1 | Window | Match first | Filter rows or ledger later | high | yes | user, brief |
| D2 | Links | Strict criteria | Local preference | medium | yes | user, brief |
| D3 | SQL | Extend existing statements | Union or second read | low | no | agent |
| D4 | Client | Reuse queue and SDK | Restart both lists | low | no | agent |

## Assumptions

None. The recommendations below need approval, not an assumption that the owner chose them.

## Carried constraints

- **C1:** A list query never narrows ledger eligibility. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Capture the incident window and counts together
- **C2:** Never drop an unsupported criterion. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Share the incident criteria without widening them
- **C3:** Access precedes rank and omissions. Kind: invariant. Destination: spec: specs/team-access/spec.md → Requirement: Scope matches and rank before taking a window

## Recommendations for the owner before approval

These are proposals, not decisions attributed to the owner. Change the draft and map before build if an answer differs.

1. Keep the link through sign-in, expiry and sign-out. The next reader sees only their own matches. Clearing the address on sign-out instead hides the choices on that screen but cannot erase browser history.
2. Apply each selection immediately. An explicit change, including sort, closes incident details and starts at the top. Keeping panels across different queries would put old results under new choices. Ordinary updates still preserve the reader's place.
3. Clear filters keeps the open sort. Reset it through Most severe first. For Ended only keep a supplied sort in the link but explain the fixed order instead of offering a menu that does nothing. Resetting everything costs the reader their preferred order.
4. Approve the C drawing and individual exceptions after comparison with A and B. Do not infer the layout from December. Approval of this plan and permission to build are separate from approval of the split.

## Wire contract and query cost

Use one optional named `ConsoleIncidentQuery? query` on snapshot and feed after their existing arguments. No new method or permission. Generate a non-table model with three required by-name enums: `status` all/open/ended, `severity` any/critical/error/warning, `sort` severity/newest/changed. Map the compact URL tokens in IQ5 explicitly. Missing or null query means defaults. A present object needs all three valid values. Use generated decoding, not a string expression language. Do not substitute defaults for unknown enum values. Test malformed raw requests at dispatch as well as generated calls. The URL allowlist is stricter than a serializer that ignores extra object keys.

Use named enum values rather than ordinal numbers so inserting a later choice cannot reinterpret an old request. Existing person and queue enums describe unrelated domains. Reusing the stored severity order would admit info and unknown as thresholds and would miss the distinct Any choice. The three fields are independent, so combining them into a single enum would require 36 values.

Add only nullable `matchedOpen` and `matchedEnded` to `S/models/console_incident_snapshot.spy.yaml:1-9`. Always populate both on the new server, including zero and sort alone. Existing clients know `openTotal`, `endedTotal`, `hiddenOpen`, `hiddenResolved`. Changing their meanings loses the navigation count. Two numbers also distinguish an old response and give both section totals when all 500 slots are open. No query echo, omitted field, capability call or separate count endpoint. Keep the existing feed envelope. Regenerate server, client, dispatch and test helpers together.

After `People.admit`, keep the cursor checks, `IncidentReadBudget` and lazy `TeamReader.openList` once per read. Use `ReadScope.caller`, `scope.parameters` and `scope.reads('i')` from `S/people/team_access.dart:128-175`. The following describes the statements, not user-supplied SQL. Every selection starts with that caller predicate and `i.tenant=@tenant`. No repeated membership fetch or Dart access test.

| Term | SQL in the existing read |
|---|---|
| O | `crossed_version IS NOT NULL AND status='open'` unless ended only, then false. |
| E | `crossed_version IS NOT NULL AND status<>'open'` unless open only, then false. |
| Severity | For O append `current_severity=ANY(@levels::text[])`, for E use `peak_severity` instead. Omit for any. Bind critical alone, add error, then warning. Do not compare enum ordinals. |
| Counts | Keep all four original aggregates. Add `count(*) FILTER (WHERE O)` and the equivalent for E with severity included. Reuse the original crossed totals without extra aggregates when unrestricted. |
| Open | Skip at zero matches. Select matching IDs with `LIMIT 500`. Severity uses I:23-25 then `opened_seconds DESC, opened_nanos DESC, i.id`. Newest drops only the severity term. Latest uses I:27-29 via left lateral and `v.occurred_at DESC NULLS LAST, i.id`. |
| Ended | If room and matching ended exist, select matching IDs in that same latest order with `LIMIT @take` for the unused places. Never sort ended by peak. |
| Projection | Keep I:205-280. Load selected plus eligible changed IDs together. Keep the existing set-based projection of last change for display, including off-window updates. No new query per ID, source, owner or filter. |

Use the same predicate fragments for counts and IDs. Bind only parameters consumed by each statement. `correlia_console_visible` and highest entity version then activity ID define public last change, not maximum timestamp or `updated_at`. Use the readable parent's existing public value, including the LV7 rule on a local change. Do not join a hidden peer to rank it or reveal a hidden link event. Keep `ActivityPage` lookahead, held probe and peer checks unchanged (`S/feed/activity_page.dart:38-82`). Nonmatching but readable entries and updates are intentional. Never insert them into the list. A query is not a security boundary.

For a test of the public ordering rule, hold the readable parent's public facts fixed and vary hidden competitors, including their numbers, activity times and severities. Compare the returned order and totals, not opaque watermark bytes. Keep the existing single `linked elsewhere` indication. Do not infer the existence of another team from a zero result or disclose SQL, supplied values or identifiers in the error.

### Local measurement, not a CI assertion

PostgreSQL 16.14, isolated Linux container, no network, JIT off, 4 MB work memory. Used the temporary setup through `caller` in `openspec/changes/archive/2026-12-28-team-scoped-live-views/probe.sql`. There were 25,000 incidents, 20,000 people, 100,000 activities, 120,000 alerts and 100,196 placements. Every third incident resolved, every eleventh uncrossed. Cycle critical, error, warning, unknown and info by ID modulo five for peak and for current on open rows. Analyze after updates. Teams has 1,000 teams and 100,045 grants, 50 for this viewer. None clears assignments and both team tables.

Each cell sums execution times of counts and applicable ID statements within a repeatable read, one warm-up and 30 samples, `EXPLAIN (ANALYZE, TIMING OFF, FORMAT JSON)`, p50/p95 milliseconds. Used constant severity lists equivalent to the bound sets. Today and defaults ran identical SQL independently. No projection, admission, transport, planning, rendering or contention in these numbers. The previous probe's projection timings are not comparable. Long alert history does not enter these statements.

| Status, severity, order | None | Teams | Teams rows |
|---|---:|---:|---:|
| Today | 13.3/13.8 | 12.0/12.6 | 500 |
| Defaults | 15.1/17.4 | 12.6/46.6 | 500 |
| Open | 13.8/16.1 | 12.1/13.0 | 500 |
| Ended | 17.2/20.3 | 12.2/13.9 | 449 |
| All, critical | 13.1/13.9 | 17.3/18.9 | 267 |
| All, error | 14.8/18.9 | 17.1/18.3 | 500 |
| All, warning | 15.0/16.5 | 12.4/13.0 | 500 |
| All, any, newest | 12.9/14.2 | 13.7/16.4 | 500 |
| All, any, latest | 21.3/23.2 | 14.6/15.8 | 500 |
| Open, error, newest | 12.9/14.0 | 13.0/15.6 | 359 |
| All, critical, latest | 15.4/18.4 | 17.2/19.0 | 267 |

The identical default runs show tail noise. Latest adds an indexed activity probe for qualifying open candidates before limiting. The largest median increase without teams was 8.0 ms. No evidence for another index or migration. At build compare real bound statements and full reads with the baseline, including empty, ended fill, long history and concurrent clients. Record waits and busy responses separately. Never make speed a CI verdict.

## Client behavior

Use a route record with the existing page enum and incident URI. Compare normalized criteria by their three values, not generated object identity. Use Dart [Uri.queryParametersAll](https://api.dart.dev/dart-core/Uri/queryParametersAll.html), not the single-value map. Check raw separators and missing keys before decoding because empty terms can disappear. Reject bad escapes, decoding failures, whitespace, wrong case, empty keys, trailing separators and decoded duplicate names. A bare path or empty query means defaults. Do not interpret fragments as criteria. Preserve an invalid URI for correction, never echo it in copy or logs. Other page paths retain their existing handling.

Use [Router.navigate and Router.neglect](https://api.flutter.dev/flutter/widgets/Router/neglect.html) for deliberate pushes and replacements respectively. `setNewRoutePath` consumes history without pushing. The Incidents link and brand use the current incident address even from Alerts. Keep it in the mounted shell while on `/alerts`, not storage. A cold `/alerts` starts background defaults. An explicit bare incident link restores defaults. During invalid input keep Alerts and identity checks alive but suppress incident reads, including wake and safety pulls, until a valid destination. Preserve the bad link on return from Alerts. The error offers Clear to `/incidents`. No external return URL. Bind form completions to the entire route, including the query, so an abandoned form cannot navigate. Preserve the existing direct `/sign-in`, first-admin and Alerts sign-in destinations.

A query change clears the incident cursor, window, last success, panels, queued member work, reading position, selection, pending changes, tints and speech. Do not clear the shared source collision set on an edit (`F/src/console_source_ids.dart:5-35`). Keep the controls mounted and focus on the active trigger. Reset only the list body. No incident badge until its answer. If offline, show no invented time. For a first failure show Try now. For a failed refresh retain only the last answer to the same query with its time. Existing busy retry and delayed states still apply.

Keep one running drain and one coalesced latest request. Invalidate old list and member completions before any stamp, error, namespace or speech side effect. Capture a query revision in addition to the connection epoch where necessary: changing the connection epoch during a pending reconnect check at C:275-285 would strand recovery. Keep the same stream and safety schedule. Wait for in-flight work to finish before the next drain request. Across replacement of the list pair an old request can still finish after a new successful snapshot. Test that order with barriers. Check a current stamp before interpreting the result, including missing counts. A changed stamp outranks frozen rows and busy reading. Follow LV10 to LV13. Discard both controllers on session replacement and never carry private state between people.

For the same query use the current window as the only membership authority. Calculate each omission as its match total minus returned rows in that category, not painted rows. Do not assume a first row is the most severe under newest or latest. Omit the highest claim there. Do not call an excluded category empty. Hide the two threshold lines in the display, placement calculation, tint, waiting banner and speech, not just paint. Filtered zero uses the no-match state, even without rules. Unfiltered zero retains UI3. Never replace a held row or frozen panel with an empty state while the reader is still in it.

Keep UI6 to UI8. A collapsed departure waits in its old place without a live target. Do not open it as current. A frozen expansion retains the last readable details, not a new update from outside the window. Explain that it is no longer in these results and give the last read time, not an inferred reason. Re-entry refreshes it. Collapse restores nearby focus or, if nothing survives, the controls. Removal of the final match must still allow Show changes where needed. Current totals can reach zero before the screen clears. Keep the address unchanged for all such events.

## Drawing brief, not a new layout

Use the built baseline `8985601d`. The binding references are `/mnt/f/Dev/study/correlia-incident-frame/console.html` Revision 2 B with Keep at `9e9c1cd1` and `/mnt/f/Dev/study/correlia-source-names/console.html` Revision 2 at `8985601d`, pinned by the archived A and B design manifests. Apply the accepted exceptions in the corresponding `-build/differences.md` files dated 2026-12-30. December `correlia-overall-design/final/console.html` shows later controls and cannot bind C. Before approval record the C file, revision, commit or content hashes and exceptions here. Its placement, dimensions, spacing, colors, type, icons, marks, wording and states then bind the build. Do not copy drawing code. No new visible difference is preapproved.

`F/main.dart:373,458-478`, `F/src/console_foundation.dart:252-256` and `F/src/incident_widgets.dart:18-38` govern effective widths. All sizes below are window pixels at normal scale. Direct means status, severity and open sort without opening Filters. Folded means Filters opens and closes those choices. Every row keeps severity and differing peak, status, number, rule and values, owner, alert count and both times. Keep source names, ID access and normal expansion.

| Window | Navigation | List | Controls and rows | At 200% text, effective list |
|---:|---|---:|---|---:|
| 1440 | rail | 1224 | Direct, one line, two fact columns | 720 |
| 1400 | rail | 1184 | Direct, one line, two fact columns | 700 |
| 1217 | rail | 1001 | Direct, two lines, full member columns | 608.5 |
| 901 | rail | 685 | Folded, phone rows and members, 16 px edge | 450.5 |
| 760 | menu | 760 | Direct, two lines | 380 |
| 390 | menu | 390 | Folded, phone rows | 195 |
| 320 | menu | 320 | Folded, phone rows | 160 |

At doubled text every listed window has menu navigation and folded controls. Use real text scaling, not zoom. Keep all actions reachable on short screens, wrap long labels and counts, preserve 44 px phone targets, 2 px keyboard focus, 4.5:1 text and 3:1 control and focus contrast. Use the existing two palettes and reduced motion. Do not let menus or tall controls trap the list outside the viewport. Test Tab and reverse Tab, menu arrows, Enter, Space, Escape, outside dismissal, pointer selection, Home and End and the row arrows. Give the disclosure its state, each choice its name and selection, and counts their units. Announce results through the existing polite channel at most once in ten seconds. Focus a bad-address heading once. Return focus to a surviving trigger after clear, resize or dismissal. Close menus on history, route or rights changes.

### Missing states for the designer

Draw every state in light and dark. Use 1440 and 390 for every applicable state and supply the same states at the other widths above and 200% via the drawing. Include both sides of 759/760, 900/901, 975/976, 1216/1217 and 1399/1400. Use the fixture below. These are content requirements, not placement directions.

- Default and active controls alone, focused, hovered, selected and dismissed. Open each menu with the current option marked. Status has Open and ended, Open only, Ended only. Severity has Any severity, Critical only, Error and above, Warning and above. Explain current for open and peak for ended. Open order has Most severe first, Newest first, Last change first. Include ended-only fixed order and return to all.
- Phone Filters closed and open for zero, one and two restrictions and sort alone. Give the count and nondefault order when closed. Show clearing each choice, Clear filters keeping order, and default order restored. Include the phone navigation count while filtered. No search, dates, group menu, views or empty control.
- First load, loading after an edit, only Alerts loaded, initial transport loss, initial read error, failed refresh, stale offline, reconnecting, catching up, delayed and recovered. Show last success only where there is one. Include offline edit with no old results, bad link, sign-in over a link, changed rights with both counts gone, refusal and sign-out. Use existing unchanged screens for comparison where appropriate.
- All, open only, ended only, one empty included section, no matches with clear, ordinary empty with and without rules, both threshold lines and neither. Show 500 exactly, one omission in each category separately, both omitted, and no open slot left for ended. Include singular, plural and wrapped counts.
- Expanded matching row, loaded and unlisted references, collapsed exit, expanded departure, zero current matches behind a frozen panel, replacement at 500, re-entry and collapse. Show pending arrivals and a move, Show changes applied with New before the time, focus after removal and the idle result. Include the status and omission line while waiting.

### One possible read for the drawings

Use local time 14:40, last successful read 14:39:50, viewer `alex@example.test`, one rule `host-down` grouping by host with threshold two distinct active alerts. Use `icinga-fra`, ID `3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7`. Each member is a separate alert. All rows crossed. Unowned means Not acknowledged. No implicit links.

| No. | Host | Status | Current / peak | Firing / total | Opened | Changed |
|---|---|---|---|---:|---|---|
| 1042 | db-02 | Open | critical / critical | 2 / 2 | 14:10 | 14:26 |
| 1044 | db-04 | Open | error / error | 2 / 2 | 14:20 | 14:35 |
| 1045 | db-05 | Open | warning / critical | 1 / 2 | 14:25 | 14:31 |
| 1046 | db-06 | Open | info / info | 2 / 2 | 14:30 | 14:32 |
| 1043 | db-03 | Closed | warning / error | 1 / 2 | 14:15 | 14:38 |
| 1041 | db-01 | Resolved | none / critical | 0 / 2 | 14:05 | 14:28 |

Use two other uncrossed open hosts with one firing each and one uncrossed resolved host. With no other firing alerts the badges are 4 and 10. Only 1042 and 1044 have a reciprocal manual link at 14:26. On 1042 show `Disk full` critical and `CPU high` warning, both firing by 14:12. Acknowledge 1044 at 14:35 by `marta@example.test`. Close 1043 at 14:38 by `lee@example.test` with one firing. No invented links to unloaded numbers. The table gives default order. Newest open is 1046, 1045, 1044, 1042. Latest is 1044, 1046, 1045, 1042. Error and above yields 1042, 1044 then 1043, 1041. Critical only leaves 1042 and 1041, with 1044 plain text. Open only plus error and newest gives 1044, 1042. For zero use a later read after both drop to warning and select open error. For a held change instead let 1045 rise to critical, 1044 rise to critical and expanded 1042 resolve at 14:41. Open error now has 1045 and 1044 in severity order, navigation three, 1042 frozen. For a separate reorder keep 1042 open and raise only 1044. For overflow use separate populations as in IQ12 and UI5, not these six rows with inflated totals. Use distinct hosts and a consistent firing count or an independently pending Alerts badge.

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Router --> Controls --> Router
  Router --> IncidentFeedController --> IncidentConsoleEndpoint --> IncidentConsoleReader
  IncidentConsoleReader --> TeamReader
  IncidentConsoleReader --> PostgreSQL
```

T2. View state

```mermaid
stateDiagram-v2
  [*] --> Checking
  Checking --> Invalid: confirmed with bad link
  Checking --> Loading: confirmed with valid link
  Invalid --> Loading: clear
  Loading --> Live: accepted
  Live --> Loading: edit or changed rights
  Live --> Stale: disconnected
  Stale --> Loading: edited or reconnecting
  Live --> Checking: session ends
```

T3. An answer overtaken by an edit

```mermaid
sequenceDiagram
  participant UI
  participant Queue
  participant API
  Queue->>API: feed A
  UI->>Queue: choose B then C
  Queue-->>UI: clear A
  API-->>Queue: discard A before side effects
  Queue->>API: snapshot C
  API-->>Queue: current stamp and window
  Queue-->>UI: show C
```

T4. Data boundaries

```mermaid
flowchart TD
  URL -->|valid| Query --> Window
  Grants --> Readable --> Window --> TotalsAndIDs
  Readable --> EligibleActivity --> Cursor
  EligibleActivity --> Updates
  TotalsAndIDs --> Response
  Cursor --> Response
  Updates --> Response
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Address and last incident link | Router delegate | Current history entry and mounted shell. Replace on navigation, drop hidden memory on sign-out. | Browser on history, router on edit |
| Open menu and focus | Controls | Until dismissal, fold or replacement | Widget |
| Rights and list epoch | Session and its keyed list pair | Replace both on new stamp or identity | Server grants |
| Query revision, cursor, snapshot, panels and retry | Incident controller | Reset view on edit, stop on disposal | Accepted reply for this generation |
| Placed rows, anchor and speech | Incident page | Reconcile on apply, discard on edit or access loss | Current window for facts, placed rows for position |
| Counts, eligible page and IDs | Reader | One transaction, discard on failure | PostgreSQL snapshot |

## Failure & Visibility (FULL)

| Failure | Recovery and who sees it |
|---|---|
| Invalid link or unsupported reply | Reader sees an error. Correct or clear the link, or upgrade and retry. Never retry as defaults. |
| Busy, timeout or lost server | Existing coalesced retry for busy. Show read error for failure and time for retained results. Retrying reads changes no records. |
| Broken stream or transport | Reader sees offline and recovery. Recheck session, take current incident snapshot and refresh panels, resume Alerts unless refill due or cursor rejected. |
| Rights or session failure | Clear first. Current refusal shows access heading, expired proof shows sign-in. Do not replay sign-out. |
| Browser closes | In-memory panels vanish. Reload confirms identity and reads the URL again. |

## Resource Bounds (FULL)

Three recognized keys, at most four options each. Reject unknown or duplicate terms at the first error. No retained arbitrary criteria or history cache. Existing browser history owns past links. One incident drain, one latest choice, existing wake and ten-second safety pull. No timer per edit. Keep existing bounded member paging and user-opened panels, not copies per query. At most 500 window rows plus distinct updates from at most 1,000 entries, 200 requested by the browser. Preserve `S/console/incident_read_budget.dart:7,26-29,72-77,104-111`, two admitted reads per process, third busy and a two-second production budget.

Counts must cover retained history. At 250k and 2.5m incidents, 10 and 100 times the rows can need inspection, especially latest activity probes. No latency guarantee follows from 25k. At 25 and 100 quiet consoles the incident safety reads alone are 150 and 600 per minute. At 21.3 ms median that is about 3.2 and 12.8 SQL seconds per minute for selection alone. Bursts can still fill both slots. Keep existing errors rather than partial numbers. Revisit indexing with full-read plans if real workloads repeatedly hit budget.

## Flow & State Gaps (FULL)

A concurrent write belongs wholly before or after a read. No partial commit to recover. Feed `more` still requests a current snapshot at C:399-400. A newer query supersedes even the same criteria reached through A, B, A. Lost access takes precedence over all held state. An offline reader cannot know about revocation until a server answer. An invalid link has no incident data to refresh. Alerts still detects changed rights.

## Mechanism Ledger (FULL)

| Need | Use instead of adding machinery |
|---|---|
| Typed choices | [Serverpod optional named parameters](https://github.com/serverpod/serverpod/blob/4.1.2/packages/serverpod/skills/serverpod-endpoints/SKILL.md) and generated models. Three finite domains prevent arbitrary SQL. No new parser package, RPC or migration. |
| Match counts | [PostgreSQL FILTER](https://www.postgresql.org/docs/16/sql-expressions.html) and [ordered LIMIT](https://www.postgresql.org/docs/16/queries-limit.html). A window count over returned rows loses the empty result and excluded categories. |
| Address | SDK URI and Router. Only Correlia knows valid terms and defaults. No routing package, persistent preference, clipboard API or redirect parameter. |
| Controls | [MenuAnchor](https://api.flutter.dev/flutter/material/MenuAnchor-class.html), MenuItemButton, existing buttons, Semantics, LayoutBuilder and English ARB. A text dropdown would permit free input. No custom popup, picker package or second localization system. |
| Stale answers | Existing queue plus query revision. No cancellation service, parallel drain, cache or new retry loop. |

All are existing dependencies or platform features. No library fork, new license, configuration, privilege or process. Reconsider only if the approved drawing or measured reads expose a specific gap.

## Risks / Trade-offs

Controls cost vertical space. At 901 px opening Filters takes a step that 760 px does not. A matching ended incident can say None now. The badge can exceed the open section, threshold context disappears, and frozen rows can outnumber current matches. Explicit edits lose the incident reading position. A shared URL discloses choices to anyone seeing history, a copied link or request logs. It carries no data, identity or grant. A recipient can see different rows. Sharing is not a snapshot. Older consoles cannot enforce these link semantics.

## Upgrade and documentation

At build update `docs/console-feed.md:198-271`, `docs/sign-in.md:116-149` and `changes/0.2.0.md`. Document IQ1 to IQ8, examples, omissions, current versus peak, waiting, signing in, history exposure and the two counts. Older clients omit the argument and ignore extra fields. Strict decoders must allow them. New defaults can read old fields if accepted and the existing stamp is present. For any requested nondefault, rejection or missing match fields means no usable answer. Never silently retry without criteria. Test both directions with wire fixtures. Rebuild generated clients and web. Preserve the existing stop, backup, all-role upgrade, one ready instance first, reload, verify and matching restore instructions. No mixed deployment, new migration, publisher change, VERSION edit or release.

## Review scope and estimate

Defend against unadmitted callers, viewers without a team, revoked grants, stale responses and malformed shared links in today's installation. A blocker must demonstrate a requirement failure, harm from those callers or a regression on main. Ask what can be deleted. List other findings once. Stop for owner input before adding storage, jobs, locks, retries, caches or flags. Round two checks fixes and affected behavior only. See proposal.md for exclusions.

| Group | Code churn | Test churn | Basis on main |
|---|---:|---:|---|
| Contract and matching | 235 | 390 | Extend the existing ID statements, not another reader. |
| Access and compatibility | 45 | 285 | Reuse team fixtures and endpoint cases. |
| Controller | 210 | 320 | C has 854 lines. Reuse FakeIncidentApi and the 548-line controller suite. |
| Router | 235 | 350 | Extend the parser, delegate, links and form in 1,136 lines of main.dart. |
| Controls and results | 685 | 650 | L has 1,076 lines and incident_widgets has 2,265. Reuse the 3,900-line widget suite. |
| Integration | 0 | 80 | Extend existing browser flow. Keep images outside Git. |
| Total | 1,410 | 2,075 | 3,485 hand-written lines including deletions. |

17 tasks in six groups. Four specs, one new. Allow 940 generated lines for three enum pairs, one model pair, two snapshot edits, dispatch and clients. The current snapshot pair has 340 lines. Allow 820 planning and documentation lines including review and evidence. At about 70 bytes per changed line including diff context, 367 kB and about 145k review tokens at three bytes per token plus 22k instructions and context. Recount before build and after review. Above 3,700 hand lines propose moving sort to D. Stop for any limit or half-again growth. No new tests that duplicate the same combinations at every layer.

## ADRs

ADRs 0003, 0017, 0043, 0048, 0057 and 0058 constrain the work. No new architecture decision. The new query contract belongs in its spec and does not change the access boundary, ledger or storage.
