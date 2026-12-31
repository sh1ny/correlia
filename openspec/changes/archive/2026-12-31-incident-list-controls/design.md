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

Baseline `8985601d`. S means `correlia_server/lib/src`, F means `correlia_flutter/lib`, I means `S/console/incident_console_reader.dart`, L means `F/src/incident_list_page.dart`, C means `F/src/incident_feed_controller.dart`. Scope is in proposal.md. The owner approved the drawing and D5 to D9 on 2026-12-30, not the plan or build. The coordinator ran both independent Opus 5.6 rounds. See `review.md` for the findings and corrections.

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
- **Chosen by:** user, planning brief and item 757 for row behavior.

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

### D5: Placement

- **Choice:** "put the controls on their own line above the list, as drawn?" "Own line, as drawn"
- **Rejected:** Beside the title saves height but leaves less room for the choices.
- **Reversal cost:** low.
- **Important:** yes, visible layout.
- **Chosen by:** user, 2026-12-30.

### D6: Control fold

- **Choice:** "show the controls directly in windows about 900 px wide?" "Show them directly"
- **Rejected:** Folding with the rows would require an extra tap at 901 px.
- **Reversal cost:** low.
- **Important:** yes, visible layout.
- **Chosen by:** user, 2026-12-30.

### D7: Session transitions

- **Choice:** "keep the filtered link in the address bar through sign-in and sign-out?" "Keep it through both"
- **Rejected:** Resetting to defaults loses the destination without erasing history.
- **Reversal cost:** medium.
- **Important:** yes, visible behavior and privacy.
- **Chosen by:** user, 2026-12-30.

### D8: Commit a choice

- **Choice:** "apply each choice at once, close open incidents and go back to the top?" "Yes, at once"
- **Rejected:** Keeping old results while loading would mislabel them. No Apply step.
- **Reversal cost:** low.
- **Important:** yes, visible behavior.
- **Chosen by:** user, 2026-12-30.

### D9: Clear restrictions only

- **Choice:** "should Clear filters keep the order you picked?" "Keep the order"
- **Rejected:** A full reset would discard the preferred order.
- **Reversal cost:** low.
- **Important:** yes, visible behavior.
- **Chosen by:** user, 2026-12-30.

### D10: Keep the last authorized open count

- **Choice:** Keep the navigation count across valid edits, including offline edits, within one rights epoch.
- **Rejected:** Hiding it on every edit causes flicker. Retaining the entire old window risks showing stale matches.
- **Reversal cost:** low.
- **Important:** yes, visible behavior.
- **Chosen by:** agent, explicit coordinator instruction on 2026-12-30, not an owner decision.

### D11: Keep order in part C

- **Choice:** "Correlia filters: keep the order menu in this pull request, at about 4,200 lines?" "Keep it here"
- **Rejected:** Moving order to D would split the approved controls and Clear behavior.
- **Reversal cost:** medium.
- **Important:** yes, scope and size. This approves the size, not the plan or build.
- **Chosen by:** user. Stop and report above 4,600 hand-written lines.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Working controls and SQL together | Local filter or split sort | medium | yes | user, brief |
| S2 | Later parts | Exclude | Empty controls | low | yes | user, brief |
| D1 | Window | Match first | Filter rows or ledger later | high | yes | user, brief |
| D2 | Links | Strict criteria | Local preference | medium | yes | user, brief |
| D3 | SQL | Extend existing statements | Union or second read | low | no | agent |
| D4 | Client | Reuse queue and SDK | Restart both lists | low | no | agent |
| D5 | Placement | Own line | Beside title | low | yes | user |
| D6 | Fold | Direct at 680 list px | Follow rows | low | yes | user |
| D7 | Session | Keep address | Reset | medium | yes | user |
| D8 | Choice | Apply immediately at top | Keep old results | low | yes | user |
| D9 | Clear | Keep order | Clear everything | low | yes | user |
| D10 | Badge | Keep across valid edits | Hide on edit | low | yes | agent, coordinator instruction |
| D11 | Size | Keep order here | Move it to D | medium | yes | user |

## Assumptions

None. The fit check below is a stop condition, not permission to change the fold.

## Carried constraints

- **C1:** A list query never narrows ledger eligibility. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Capture the incident window and counts together
- **C2:** Never drop an unsupported criterion. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Share the incident criteria without widening them
- **C3:** Access precedes rank and omissions. Kind: invariant. Destination: spec: specs/team-access/spec.md → Requirement: Scope matches and rank before taking a window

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

Keep the page enum, received URI and parsed choice or error in the route record. Compare choices by their three values. Read [Uri.queryParametersAll](https://api.dart.dev/dart-core/Uri/queryParametersAll.html) inside a `FormatException` guard. Require known decoded names, each with exactly one recognized value. Reject the entire query otherwise. Dart's `_splitQueryStringAll` skips gaps but retains empty names, missing values and duplicate values. No raw separator pass. `st=%ZZ` can appear as `st=%25ZZ` and still fails. A bare path or empty query means defaults. Fragments are not choices. Never echo bad input in copy or logs.

On entry and Back or Forward return the received URI unchanged from `restoreRouteInformation`, even for decodable errors. Flutter 3.47.9 `widgets/router.dart:1519-1541` compares path, fragment and unordered decoded query maps. Changing `/` to `/incidents` or stripping defaults can push a new entry and trap Back. Reordering alone need not. If decoding fails (`st=%FF`), return null so Flutter never compares those bytes and the browser keeps its address. Use [Router.navigate](https://api.flutter.dev/flutter/widgets/Router/navigate.html) only for deliberate navigation. Emit canonical form only on an actual choice or valid list link. Do not rewrite on sign-in or a live update.

The router delegate, not the keyed shell, remembers the Incidents and brand destination on Alerts across rights changes. Preserve decodable errors. Never remember undecodable input for links: the link then opens `/incidents`, though Back still reaches the error. A cold `/alerts` starts background defaults. During invalid input keep Alerts and identity checks alive but suppress all incident reads including wakes and safety pulls. Show all incidents explicitly opens `/incidents`. Bind form completions to the entire route. No external return URL. Preserve direct `/sign-in`, first-admin and Alerts sign-in destinations.

Each changed choice immediately closes incident panels and returns the list to the top. Clear its cursor, window, last success, queued work, selection, pending changes, tints and speech. Keep the controls mounted and focused. Preserve Alerts and the shared source collision set (`F/src/console_source_ids.dart:5-35`). If offline, show no invented time. For a first failure show Try now. For a failed refresh retain only the last answer to the same query with its time. Existing busy retry and delayed states still apply.

The header describes the connection, not the query (`F/main.dart:721-726`, C:165,267-272,377-378,446,481). On an invalid link follow Alerts, including recovery, because no incident read can finish. On an edit retain Live, Offline, Reconnecting or Catching up. Clear the previous query's Error or Delayed to Live until the new read settles. A failed choice then shows Error. Connecting applies only while awaiting the first answer from a new pair. Denial still overrides both lists. The first valid choice after a bad link uses the incident list's own state, so it can say Connecting or Catching up until that read settles.

For D10 use the accepted window's `openTotal`, never `matchedOpen`. Keep only one nullable count in the incident controller when the window clears on an edit. No additional read or shared cache. Update it only after the current revision, stamp and response checks, never from an obsolete success or failure. Zero is a real answer. Before the first answer and on an invalid address it is absent. On invalidation forget the old count rather than restoring it on Clear. Remove it synchronously with the lists on replacement, refusal, expiry or sign-out. `F/main.dart:245,340-351,574` keys the pair by session epoch and replaces it on either stamp mismatch. C:806-834 clears both through shared access. This keeps FR2's last known count without an exception to LV11, LV12 or FR4. A change of rights discovered during loading wins before any paint or announcement.

Keep one running drain and one coalesced latest request. Invalidate old list and member completions before any stamp, error, namespace or speech side effect. Capture a query revision in addition to the connection epoch where necessary: changing the connection epoch during a pending reconnect check at C:275-285 would strand recovery. Keep the same stream and safety schedule. Wait for in-flight work to finish before the next drain request. Across replacement of the list pair an old request can still finish after a new successful snapshot. Test that order with barriers. Check a current stamp before interpreting the result, including missing counts. A changed stamp outranks frozen rows and busy reading. Follow LV10 to LV13. Discard both controllers on session replacement and never carry private state between people.

For the same query use the current window as the only membership authority. Calculate each omission as its match total minus returned rows in that category, not painted rows. Do not assume a first row is the most severe under newest or latest. Omit the highest claim there. Do not call an excluded category empty. Hide the two threshold lines in the display, placement calculation, tint, waiting banner and speech, not just paint. Filtered zero uses the no-match state, even without rules. Unfiltered zero retains UI3. Never replace a held row or frozen panel with an empty state while the reader is still in it.

Keep UI6 to UI8. A collapsed departure waits in its old place without a live target. Do not open it as current. A frozen expansion retains the last readable details, not a new update from outside the window. Explain that it is no longer in these results and give the last read time, not an inferred reason. Re-entry refreshes it. Collapse restores nearby focus or, if nothing survives, the controls. Removal of the final match must still allow Show changes where needed. Current totals can reach zero before the screen clears. Keep the address unchanged for all such events.

## Binding drawing and build checks

Use `/mnt/f/Dev/study/correlia-list-controls/`, Revision 2. `index.html` lists the states, `console.html` is the working drawing and `notes.md` explains them. Use the approved own-line version only. The drawing governs placement, spacing, dimensions, type, colors, icons, wording and visible states. Use `choice-failed` for a failed read without loss of access. Keep numbers together with their nouns, including at enlarged text. Use today's sign-in, failure, refusal, sign-out and Alerts screens where the drawing lists no picture. Recovery returns to the current filtered view. Do not ship mock controls, simulated data or drawing code. For unchanged states compare main `8985601d`, including the accepted A and B exceptions in `/mnt/f/Dev/study/correlia-incident-frame-build/differences.md` and `/mnt/f/Dev/study/correlia-source-names-build/differences.md`. No other visible difference is preapproved.

First measure the widest valid combination of labels, icons, padding, Clear filters and order at 680 effective list px in Flutter's actual fonts. Check the available width after margins. If it wraps, shortens or clips, stop and ask the owner. Never move the fold. Use `ConsoleTopAndRest.top` after the title on Incidents, not L's fixed column (`F/main.dart:729-757`, `F/src/console_foundation.dart:444-469`). The outer page can scroll when enlarged controls would crowd out the list. Keep the controls visible during ordinary row scrolling. Use one control group with shared menus in both layouts.

Use `consoleLayoutWidth` (`F/src/console_foundation.dart:252-256`) independently for window navigation and available list width. Rows still fold at 1184 and 760 (`F/src/incident_widgets.dart:18-38`). At 200% text all these windows have menu navigation and phone rows. Controls remain direct at 1440 and 1400 only.

| Window | Navigation | List | Normal controls and rows | 200% list | 200% controls |
|---:|---|---:|---|---:|---|
| 1440 | rail | 1224 | Direct, one line | 720 | Direct |
| 1400 | rail | 1184 | Direct, one line | 700 | Direct |
| 1217 | rail | 1001 | Direct, two lines | 608.5 | Filters |
| 901 | rail | 685 | Direct, phone rows | 450.5 | Filters |
| 760 | menu | 760 | Direct, two lines | 380 | Filters |
| 390 | menu | 390 | Filters, phone rows | 195 | Filters |
| 320 | menu | 320 | Filters, phone rows | 160 | Filters |

Check both sides of 679/680, 699/700 and 759/760 list px, and 900/901, 975/976, 1216/1217 and 1399/1400 window px. Compare every changed screen in both themes with matching data, drawing left and build right. Include 1440 and 390 where applicable, the widths above and real 200% text, not mockup zoom. Check short windows, UI29 to UI31, contrast, alignment, keyboard focus, touch targets, accessible names and reduced motion. Verify the menu closes on a fold and focus follows its control or the closed disclosure. Keep Filters open after a choice. On Clear focus Status or the closed Filters button. Announce the accepted result once through the existing polite channel, never on re-selection.

### Cases that need more than a picture

- L:751-780 currently prints unconditional empty sections. Use UI4 for an included empty section, IQ12 for an empty list and IQ6 for a bad link. `no-match-all` uses Critical only across both statuses. Also test two restrictions with no ended match. For `ended-critical` retain `sort=new` in history but display fixed ended order. Show the peak explanation on the ended heading whenever severity restricts matches.
- L:886-923 attaches the omission line to ended rows and always mentions open incidents. Attach it once to the last included section, even when that section has no loaded rows. Count missing categories once for both the status and the final line. Keep connection, waiting, limit and ordinary summary in that priority order (L:929-979). The final omission line remains when the notice changes.
- L:267-304 combines removals and moves. Keep the removal count separately, exclude frozen expansions and retain the existing order comparison. Include departures in the waiting condition, message, speech and resets (L:136,316,406,639-658). In `held-leave`, show one departure and zero moves. If a current readable update supplies the departed row's changed severity, show it in place without making it a target. Do not fetch it separately or infer a new value when absent.
- L:206-211 and `F/src/incident_widgets.dart:1281` need the same reason-neutral frozen message, with the last read time. `frozen-none` keeps the expansion under a zero heading until collapse. Only then show the empty result if still empty. A held or frozen row can make the painted count higher than the heading. A waiting arrival can make it lower.

### Differences and one limit, accepted by the owner

The owner accepted the differences below with the plan on 2026-12-30. On 2026-12-31 the owner also accepted five small differences found in the build, which `evidence/visual-review.md` lists, and one limit of IQ6: the web server answers a direct load of an address that is not UTF-8, such as `st=%FF`, with a plain "Bad Request" (400) before the console loads. `evidence/browser.md` has the question and answer.

The coordinator chose Connecting for `rights-changed` rather than the drawing's Live. A fresh pair has neither answer yet (UI3). All other phase examples agree: `loading` stays Live, `bad-link` follows live Alerts, `choice-failed` shows Error, `offline-edit` stays Offline and `catching-up` stays Catching up.

After leaving a bad link the header can briefly change from Live on Alerts to Connecting or Catching up on Incidents. The drawing does not show that transition.

The drawing has no mixed notice: "1 new incident, highest critical. 1 other would move. 1 would leave the list." Keep L:639-658's new and moved sentences, then append the count leaving as in IQ16. Omit empty parts. Use the same message for speech. For a held collapsed exit consume the accepted page's readable update only for the already placed row (C:394-405, L:202-212). Keep it out of `_current` and never refresh a frozen expansion from that update. Clear this transient input on the next answer or invalidation.

### Revision 2 SHA-256

The last entry binds all 337 captures by relative path. Check these files from the drawing folder, then run `sha256sum -c shots.sha256`.

```text
ba87e0006b4b2446d25c5f7d5a4876d28bebd4ae37f06f058a062d10c872e79d  assets/approved.css
ba3f7d0009a6912f4cd1c6b1ef6265c7f67527839d9884784146567404553e12  assets/console.js
e84b53da7d8135677ef37d17ad0be6b8eb0ba9408ad201e675c5c311f7514b58  assets/controls.css
f9ce2db4db37e1a3360192bf185fedf5f613ea33748b256af75e2e8ccebc275e  assets/data.js
21140620d25a749b4df391404be5d91e4962afada88d9160dd5f3ce6d598a678  assets/frame.css
0668b33fc45d8afb926daeabeddff8f27da96da2e077bd1d9c84528a56ee677c  assets/marks.js
44952c7a39b95234b0deddbf8db8b45a5cbfe2875c50fb33f47df53cf5db4dcc  assets/names.css
05327050630a640eb824c8fcb7de8b2e605600d8863e4f531ca7c348239916c6  assets/fonts/OFL-AtkinsonHyperlegibleMono.txt
474a034e99845062f661855caaa505880d0e9009deddc2727a92795eab374955  assets/fonts/OFL-AtkinsonHyperlegibleNext.txt
2706b1ee4f452e744ea91f7e4908cbde9c5d35521bf5ffffc71a382a2de89613  assets/fonts/atkinson-hyperlegible-mono-latin-wght-normal.woff2
7dae0c6c66af1aec82e096186aeb1f0e6fa36ab8061ed65422f2b7daf4dd93f3  assets/fonts/atkinson-hyperlegible-next-latin-ext-wght-normal.woff2
18b2a1a39a2fa298b0ba5390aca68462669826c90925656f1c1f6796e0e1bbaf  assets/fonts/atkinson-hyperlegible-next-latin-wght-normal.woff2
e5bbd30c1f27de8f1cb2c0f937124031dc905d533dcedcecb4af5ba967a90b70  console.html
164b950f89429719971a3e94d1d907025b0a18d9d010f0882dfbf813ef7f0cdd  index.html
e209aa28ac132279f2244334ff8884b8e528c223e600e6e4eb236226f5e2bc39  overview.html
f56230b07ad140205e5946bb13233f97f0f86f3acc622f11e7824e41d44b3839  notes.md
b0ac4f32faf84ff330e66442847cb9844736252ba536f171c9c9afd4b79a60b6  overview.png
3b1cc1c003f63ede99f441120a920103eee3d70fc7205d14ea533634f94695d8  shots.sha256
```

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
  Invalid --> Loading: Show all incidents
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
| Address and last incident link | Router delegate | Current history entry and in-memory return link. Drop the hidden link on sign-out, on expiry and when the confirmed person changes, not on a rights change. Keep the visible address. | Browser on history, router on edit |
| Open menu and focus | Controls | Until dismissal, fold or replacement | Widget |
| Rights and list epoch | Session and its keyed list pair | Replace both on new stamp or identity | Server grants |
| Query revision, cursor, snapshot, panels and retry | Incident controller | Reset view on edit, stop on disposal | Accepted reply for this generation |
| Last readable open count | Incident controller | Survives valid edits only in the same access epoch, subject to D10 | Last accepted openTotal |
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

Flutter 3.47.9 `widgets/app.dart:1265-1324` supplies button activation. `material/menu_anchor.dart:72-79,1305` supplies arrow traversal, Escape dismissal, Tab traversal and close on activation. Use [childFocusNode](https://api.flutter.dev/flutter/material/MenuAnchor/childFocusNode.html) for the trigger and item focus nodes for selection. [MenuItemButton.shortcut](https://api.flutter.dev/flutter/material/MenuItemButton/shortcut.html) displays a hint only. Share one local shortcut and focus implementation: Down opens from the trigger, opening focuses the selected item after mount, Home and End reach the endpoints, Tab and Shift-Tab close then traverse from the trigger. Put the menu's shortcuts inside `menuChildren`, because Flutter's own Tab binding wins over one placed around the anchor. Restore focus after dismissal or resize. Do not intercept list keys or replace Flutter's activation and arrow handling.

All are existing dependencies or platform features. No library fork, new license, configuration, privilege or process. Reconsider only if the approved drawing or measured reads expose a specific gap.

## Risks / Trade-offs

After a choice, Live can remain above loading rows for more than 30 seconds if the server stays busy because Delayed requires a loaded list (C:304-318).

Controls cost vertical space. Warning and above excludes Unknown. Ended matches can say None now. The badge can exceed the open section and remain stale during loading. A waiting or limit notice replaces the filtered comparison. Threshold context disappears and retained rows can outnumber current matches. Edits lose the incident reading position. History, copied links and request logs can disclose choices even after sign-out. They carry no incident data, identity or grant. Recipients can see different results. Older consoles cannot enforce these link semantics.

## Upgrade and documentation

At build update `docs/console-feed.md:198-271`, `docs/sign-in.md:116-149`, the routes in `correlia_flutter/README.md` and `changes/0.2.0.md`. Document IQ1 to IQ8, examples, omissions, current versus peak, waiting, signing in, history exposure and the two counts. Older clients omit the argument and ignore extra fields. Strict decoders must allow them. New defaults can read old fields if accepted and the existing stamp is present. For any requested nondefault, rejection or missing match fields means no usable answer. Never silently retry without criteria. Test both directions with wire fixtures. Rebuild generated clients and web. Preserve the existing stop, backup, all-role upgrade, one ready instance first, reload, verify and matching restore instructions. No mixed deployment, new migration, publisher change, VERSION edit or release.

## Review scope and estimate

Defend against unadmitted callers, viewers without a team, revoked grants, stale responses and malformed shared links in today's installation. A blocker must demonstrate a requirement failure, harm from those callers or a regression on main. Ask what can be deleted. List other findings once. Stop for owner input before adding storage, jobs, locks, retries, caches or flags. Round two checks fixes and affected behavior only. See proposal.md for exclusions.

Count additions plus deletions, including hand-written messages and browser tests. Exclude generated protocol, localization output and Markdown from hand work. Against first-parent merges, A (`9e9c1cd1`) cost 2,219 code and 1,624 tests versus 2,600 estimated. B (`8985601d`) cost 512 and 2,303 versus 2,490. A changed 952 lines in main.dart alone. B's namespace suite changed 445. Allow for replacing assertions and existing layout code, not just adding new widgets. No across-the-board multiplier.

| Group | Code | Tests | Basis |
|---|---:|---:|---|
| Contract and matching | 250 | 435 | 70 models and call changes, 180 SQL and projection edits. One match table plus ties, limits and handover. |
| Access and compatibility | 0 | 225 | Group 1 already scopes the read. Extend existing grants and raw request tables. |
| Controller | 275 | 395 | 65 API and adapters, 155 revision, drain and phase changes, 55 badge and held update delivery. Include obsolete replies and two old fixtures. |
| Router | 265 | 410 | 105 parsing and reporting, 160 navigation, gate and sign-in changes. Include provider messages, invalid bytes and session transitions. |
| Controls and results | 945 | 895 | 325 shared controls and layout, 115 keyboard and focus, 180 messages and semantics, 190 counts and empty states, 135 departures and frozen rows. Allow 360 layout and keyboard, 300 results and 235 live and shell test lines. |
| Integration | 0 | 115 | Extend the existing headless journey. Keep captures outside Git. |
| Total | 1,735 | 2,475 | 4,210 hand-written lines. |

18 tasks, six groups, four specs including one new. Allow 940 generated lines for models, dispatch, clients, tests and localization, and 1,000 planning and documentation lines including evidence. At 70 bytes per changed line including context, about 431 kB and 166k review tokens at three bytes per token plus 22k context. Keep order here under D11. The builder counts cumulative hand-written additions and deletions after group 4 (2,255 expected) and reports above 2,450 before starting group 5. At any point above 4,600 hand-written lines, stop and report. Other limits still apply.

## ADRs

ADRs 0003, 0017, 0043, 0048, 0057 and 0058 constrain the work. No new architecture decision. The new query contract belongs in its spec and does not change the access boundary, ledger or storage.
