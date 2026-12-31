# Group the open part of the current window

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Controls, router, controller, reader and list share one query. |
| T2 State | Yes | Current, held and frozen memberships can differ. |
| T3 Concurrency | Yes | A late page can follow a choice or rights change. |
| T4 Boundaries | Yes | Shared links and generated list models change. |
| T5 Volume | Yes | Matches grow beyond the window. |
| T6 Risk | Yes | Even a second identical name can disclose a hidden team. |

TIER: FULL

## Context

Baseline `e5eaecf0`, after PRs #204 and #206. Scope is in proposal.md. S = `correlia_server/lib/src`, F = `correlia_flutter/lib`, I = `S/console/incident_console_reader.dart`, C = `F/src/incident_feed_controller.dart`, L = `F/src/incident_list_page.dart`, U = `F/src/incident_controls.dart`. The coordinator runs the independent Opus 5.6 review, at most two rounds. This is a draft for review, not a verdict or authorization to build.

- `S/endpoints/incident_console_endpoint.dart:21-57` and `S/console/incident_read_budget.dart:6-52` already admit and bound both calls. I:179-290 has **two** paths. Only text uses `_search` (I:400-454). Without text, separate statements count and rank. Both project the union of selected and changed IDs and read configuration once (I:291-395).
- `S/people/team_access.dart:31-41,134-151` decides access by a single nullable team and stamps rights, not names. `correlia_server/schema/0027_team_access.sql:16` references the permanent team key. `S/people/teams.dart:23-48,120-142` permits duplicate names and No team. I:309-339,482-506 supplies rule ID and owner, not the assigned team. `F/src/incident_widgets.dart:572-605,898-916` already distinguishes missing and removed owners.
- `F/src/incident_query.dart:40-124` rejects unknown address terms. `S/generated/console_incident_query.dart:40-57` reads only known JSON fields. Thus D1 rejects a grouped **link** but silently ignores grouping in an otherwise valid **call**. Its answer has both totals and `summaryMatches`, so C:577-595 alone cannot distinguish it.
- `F/main.dart:127-157,184-205,246-255,428-449,841-845,910-975` separates received history, choices, return links and explicit reset. U:102-209,431-449,559-724 already owns draft reset, focus, menu and layout. L:136-158,232-278,307-346,405-455 compares retained ranks, not membership. Its old absolute frozen index can split a block.

## Decisions

### D1: Keep the approved controls and headings

- **Choice:** Use T1, the drawn two lines, static headings, immediate choices, order within groups and the existing Enter action. Clear keeps order and grouping. Use the corrected counts and speech below.
- **Rejected:** Another line hides more rows. Collapsible headings add a second navigation model and hide incidents.
- **Reversal cost:** medium.
- **Important:** yes, visible behavior.
- **Chosen by:** user, item 757, "As drawn", "Two lines, nothing hidden", "Opens and closes the row, as today", "Yes, at once" and "Accept all five". The brief carries forward Clear and the designer corrections. This does not approve any new picture.

### D2: Separate selection from placement

- **Choice:** Keep the ranking SQL and the existing slivers. PostgreSQL counts full groups and resolves authorized team labels. Dart arranges returned IDs and checks coverage.
- **Rejected:** Client-only grouping cannot distinguish the two SG6 windows or supply a team. Reordering the query before the limit breaks IQ4. A separate aggregate call could see another grant or commit. Server-side display sorting still leaves the client to manage frozen rows.
- **Reversal cost:** low.
- **Important:** no, implementation inside the existing boundary.
- **Chosen by:** agent.

### D3: Reuse the list's current and placed copies

- **Choice:** Track the placed identity beside the existing section. Recompute pending moves against the newest accepted answer.
- **Rejected:** Replaying changes misses empty ledger pages and a move that reverses. A nested list loses the current row anchor and focus model.
- **Reversal cost:** low.
- **Important:** no, internal representation.
- **Chosen by:** agent.

### D4: Proposed link and wire contract for owner approval

- **Choice:** Recommend `group` last, accepting explicit `none` in links. Omit the default on writes. Extend the existing query, snapshot and selected rows as below. Treat an old answer as Error, even without open rows.
- **Rejected:** An upgrade note alone cannot stop a cached client or mixed pool showing a flat answer under By team. A version call can reach a different server. Making grouping implicit on every call charges readers who do not use it.
- **Reversal cost:** medium after links circulate.
- **Important:** yes, shared contract and visible mixed-version behavior.
- **Chosen by:** agent recommendation only, pending owner decision on the plan. No approval inferred from the drawing.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Open rows after the cut | Group-first cut | medium | yes | user |
| S2 | Later work | Omit | Empty choices | low | yes | user |
| D1 | Controls | Approved T1 | More lines and hiding rows | medium | yes | user |
| D2 | Work split | SQL counts, Dart placement | Local-only or second read | low | no | agent |
| D3 | Live placement | Extend placed state | Replay or nest | low | no | agent |
| D4 | Links and wire | Optional fields, reject old answers | Silent downgrade or handshake | medium | yes | agent proposal, owner pending |

## Assumptions

None about current behavior. The cost estimates below are not measurements. Task 5.2 measures the built calls before acceptance.

## Carried constraints

- **C1:** Grouping cannot change membership at the cut. Kind: invariant. Destination: spec: specs/incident-list-query/spec.md → Requirement: Group the selected open rows without changing the cut
- **C2:** A grouped answer proves support even if it is empty. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Return grouping facts only for the readable open window
- **C3:** Held membership is not the basis for omission counts. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Explain the group and the omissions

## Selection, wire and upgrades

Keep `ConsoleIncidentQuery` immutable. Add one nullable Serverpod by-name enum field `group` with team, rule and owner. Use null for no grouping. The address parser accepts none and normalizes it to null. The RPC has no fourth enum value. Prefer [Serverpod's model generator](https://docs.serverpod.dev/concepts/models) over hand parsing or independent client types. Regenerate equality, copyWith, both protocols and English output. Keep the existing endpoint signatures. `group` carries no name or ID. Do not overload sort, which still selects global rank.

Extend I in place. Select the expression only by exhaustive enum, never user SQL. Use exact `i.team_id`, `i.rule_id` or `COALESCE(owner.email,i.owner_ref)` with the existing complete person-reference join. Preserve null as a partition, not a sentinel, and exact case and whitespace. Use deterministic equality matching Dart, not search lowercasing. The removed marker is a row fact, not a second owner ID. Keep old machine references as displayed. Never expose a person's underlying ID to disambiguate. Use Person removed on a named removed owner, not as the group name.

1. Without text, add `count(*) OVER (PARTITION BY identity)` to the scoped open selection only. Join person there only for By owner. Keep its explicit rank and numeric tie after counting. No placement history scan for grouping. Skip when no opens match.
2. With text, carry only the needed identity through readable, candidates and matches. Reuse the candidates owner join. Count in `first` over open matches before its limit, not in candidates or after summary joins that can multiply rows. Keep `row_number` and final place order independent. Align `last` with a null count and allow the totals-only null ID. [PostgreSQL window aggregates](https://www.postgresql.org/docs/current/functions-window.html) without window order give the full partition, not a running count. No second summary scan. Keep ungrouped SQL free of extra partitions and joins.
3. On team reads only, use the existing final projection to resolve `team.key = i.team_id` and `team.name` for selected opens. Constrain the join to open window IDs, not all changed IDs. Build ordinary `current` views once. Put nullable `teamKey` and `teamName` on assigned open **window copies only**, never on `current` used by updates. No team directory, per-row call, duplicate configuration pass or new model for labels. A name alone would merge distinct teams. A key alone would show internal names instead of the drawing.
4. Add nullable `groupCounts: Map<String,int>` to `ConsoleIncidentSnapshot`, also the feed window. The map uses the same decimal ID convention as `summaryMatches`. It carries one count per returned open ID, not arbitrary team or owner strings as JSON keys. Repetition costs bytes but needs neither a missing-key sentinel nor a separate capability flag. No field on ungrouped replies. An empty grouped answer sends `{}`. Derive a single identity-to-count table from returned opens. No separate total-group or missing-group field.
5. In C `_usable`, after revision and stamp and before either path can mutate state, keep the totals and SG10 checks. Require the exact open ID set, paired team values or neither, consistent names per key and counts per identity at least as large as returned membership. Reject impossible coverage above matchedOpen or incomplete coverage when all opens fit. Never consume a rejected page. Reuse the existing snapshot retry and stale Error path. Cover raw unknown enums and wrong types without promising typed ID-5 validation before model decoding.

Upgrade all servers first. Confirm the SG6 distinction on snapshot and feed, then serve and reload the console. Old requests omit grouping. On rollback restore the prior console, reload and remove the group term from shared links before reverting servers. D1 will not silently widen a grouped address. A still-open new console against D1 must fail closed. No migration or backfill.

## Placement and reading

Use [Dart's insertion-ordered map](https://api.dart.dev/dart-core/Map/Map.html) of nullable identity to open rows. Flatten once in first-appearance order, then append the ended tail. Keep the wire list untouched. No extra sort, second controller or package. Retain `SliverMainAxisGroup` keyed by incident ID, `ConsoleReadingRow` and its pinned details (L:947-983). A grouped ListView can draw separators but cannot own the separate live and frozen orders, member slivers and existing anchor. Use a static `SliverToBoxAdapter` with Flutter `Semantics` heading, wrapping text and the existing person glyph before each block. `IncidentLine` already takes the Open remark (L:882-895). No new focus node for headings. Keep the row-only navigation list, not header indices.

- Put the placed key and its last authorized label beside `_Placed.open`. Refresh row facts, search reasons, section totals and same-key labels at each accepted window, even at equal version. Compare painted ID sets per key against returned open sets, not full counts or just lengths. Hide a mismatched heading's number visually and in speech. A change only beyond the cut updates a valid partial count immediately. Recompute name collisions among painted keys only, including retained ones. Use the last label for a key no longer returned until its retained rows leave. Never look it up.
- In `_calculate`, first count new IDs and collapsed exits as now. Exclude frozen-only rows. Count each retained section or open key switch once, not again in the rank comparison. Run the existing longest increasing subsequence on the remaining retained **grouped** order. A block reversal moves the minimum number of retained rows, not a header. A reversal back before apply cancels the pending move. Identity changes at an unchanged index still count. During the wait speak the placed group first and the live row facts next.
- Preserve the existing busy predicates, including selected text, list focus, scroll, expansion and the five-second pointer rule. Show changes or idle applies the latest blocks once. Keep frozen rows within their old group at a clamped former group-relative slot. Insert a frozen-only block at its former clamped block position, never inside another block. Keep relative order of multiple frozen rows. Ended freezes stay in their section. Retain the incident key, last read time and details. A frozen ID is not a current link target. Collapse removes its last orphan heading and follows UI8. Re-entry refreshes it without a second copy. Respect UI7 explicit focus versus idle, first new or last-used ID, and the surviving top anchor through height changes.
- Keep IQ12 notice priority and the footer. Compute coverage from one count per distinct returned open key, including null. Append the approved sentence iff coverage is less than matchedOpen. Never infer absence from an ended omission, a frozen block or a partial count alone. Use the same result for speech. No group heading for empty results. Keep below-threshold groups separate from these headings.

## Binding drawing and comparison

Use `/mnt/f/Dev/study/correlia-search-grouping/`, owner-approved 2026-12-31, T1 only. This external drawing has content pins rather than a repository commit. The full SHA-256 list in `../archive/2026-12-31-incident-search-and-times/design.md:148-169` is binding. Rechecked every asset, notes (`c5862c1ce576a2208e57441b915289c02d9af97a55c721767ca74a41dcd93d9f`), manifest (`ab254833192865642ec3c83d0eb5415d0962fb0d587a784a764523b96f0270ba`) and all 448 pictures. `index.html` locates states, `console.html` shows behavior, `notes.md` governs wording and speech, `assets/data.js` supplies synthetic values. Do not copy drawing code. Preserve layout, spacing, sizes, glyphs, type, colors, focus and wording, including the corrected notes 4, 6, 7 and 10 through 13.

The built baseline is `/mnt/f/Dev/study/correlia-search-times-build/` at PR #206. Its overview, manifest and differences match the pins in the archived `evidence/visual-review.md:7-13`. Keep only the accepted differences in `differences.md`: font line breaks and edge rounding, intact date phrases, cursor end in long inputs, unfilled dark repeated-hour radios and Status or Filters focus on reset. Keep the earlier text-only enlargement, finer type and row rounding. Restore all deliberate grouping omissions. No other variance is approved.

| Window px | Navigation | Normal list px | Controls and incident rows | Double text effective list px | Double controls |
|---:|---|---:|---|---:|---|
| 1440 | rail | 1224 | direct, one line | 720 | direct |
| 1400 | rail | 1184 | direct, one line | 700 | direct |
| 1217 | rail | 1001 | direct, two lines | 608.5 | Filters |
| 901 | rail | 685 | direct, phone | 450.5 | Filters |
| 760 | menu | 760 | direct, two lines | 380 | Filters |
| 680 | menu | 680 | direct, phone | 340 | Filters |
| 390 | menu | 390 | Filters, phone | 195 | Filters |
| 320 | menu | 320 | Filters, phone | 160 | Filters |

At double text all eight have menu navigation and phone rows. Use actual Flutter text scaling and `consoleLayoutWidth`, first for navigation then available list width. Check both sides of 679/680, 699/700, 759/760 and 1183/1184 list pixels, 900/901 window and doubled 1359/1360. Keep vertical access on short screens. No horizontal scrolling or clipped labels.

- Direct: use U's `_Menu` and `_ChoiceMenu` at the right edge of line one above Order. Its generic requires a non-null value. Use the enum names and `none` as menu strings, convert once at selection. Include it in closing, disposal, focus transfer and invalid-time locking. Subtract the actual button and gap from `_roomBeside`. Keep 8 px gaps and Search plus button capped at 424 effective px. If a range leaves under 176 for the field, use "Opening times set" with full hint, panel and speech. Shorten the placeholder to "Search incidents" only when needed. Ended only removes the button and gap. Line two stays Status, Severity, optional Clear and Order or fixed ended text.
- Folded: Search stays above Filters. Inside, Status, Severity, Opened and its fields, Order, Group, then optional Clear. Tint for nondefault visible group or order even without restrictions. Count status, severity and range only. Say "Open only, error and above, opened 14:05 to 14:10, by team, newest first" for the combined case. Suppress default order beside a chosen group. Use "Keeps the order", "Keeps the group" or "Keeps order and group" for the nondefaults that remain, none for ended-only. A choice closes the menu, not Filters. Clear closes Filters. Show all incidents is a separate full reset.
- Tab follows visual order into one row stop. Reverse Tab reverses it. Enter, Space or Down opens at the checked choice. Arrows, Home and End move, Enter or Space commits once, Escape returns to the trigger, Tab continues. Close the innermost menu before the disclosure. On fold move focus to the counterpart or closed Filters. Keep text editing local. Use the existing English region, "Group: By team", selected and expanded semantics, and "Groups open incidents. The group of the incident that comes first in the chosen order is at the top."
- Use the drawn panel tint, edge inset, 8 px top and 7 px bottom, border and 15/20 semibold name, regular missing name and muted count. Use "most severe first within each group", "newest first within each group" or "last change first within each group". Speak "Team Storage, 2 open" or "Owner alex@example.test, 2 open" per notes, partial numbers as drawn. Show the key on the heading and speak it there and in each affected row for duplicate displayed names or a real No team. No extra row column. Read "Group team Storage. Incident 1042, Open." before the row facts and "Found in a past alert." last.

### Fixtures and pictures

Use 30 December 2026 at 15:20 Europe/Berlin, sam@example.test, Storage (storage), Network (net) and unassigned access. Four open, six firing, two resolved. Preserve the drawing's member texts, severities and times. Alex is alex@example.test. Times below are opening and last change. Alex acknowledged at the corresponding last change.

| ID | Rule and host | Team | Owner | Current / peak | Firing / total | Times | Summary hit for full |
|---|---|---|---|---|---|---|---|
| 1042 | disk-pressure web-30 | Storage | Alex | critical / critical | 2 / 3 | 14:10 / 15:17 | Disk 95%_full left 15:12 |
| 1041 | packet-loss edge-02 | Network | none | error / critical | 1 / 1 | 14:08 / 15:15 | Buffer full |
| 1040 | disk-pressure db-01 | Storage | Alex | warning / error | 2 / 2 | 14:05 / 15:13 | Queue full |
| 1039 | heartbeat api-04 | none | none | info / warning | 1 / 1 | 14:00 / 15:10 | none |
| 1038 | disk-pressure db-02 | Storage | none | none / critical | 0 / 2 | 13:55 / 15:16 | Volume full, past |
| 1037 | heartbeat api-03 | none | none | none / warning | 0 / 1 | 13:50 / 14:59 | none |

With full, the wire gives 1042, 1041, 1040, 1038. The combined Open only, Error and above, full, newest, 14:05 inclusive to 14:10 exclusive case leaves Network 1041. Use `sameName`, `longTeam`, `longOwner`, `threshold`, `swap`, `taken`, `gone`, `noStorage`, `sg6` and `sg6all` unchanged. The large samples start at 3000 with app-0001, error, Disk full and 45-second opening intervals. Use administrator for those samples. Capture both ends.

Pair all 408 applicable originals at their own viewport, scale, theme and data: the 120 `group-*`, `menu-group*`, `limit-group*` and `held-*` except `held-kept`, the 226 formerly adapted shots including all four `held-kept`, and the 62 folded checks. Use the disjoint D1 manifest rules at archived design lines 171-180. Exclude the 40 `today-*` and `t2-*`. Check alignment, 4.5:1 text and 3:1 control contrast, touch targets, wrapping, keyboard rings, reduced motion and semantic order. Store images outside Git, drawing left and build right, one pair per screen. Record hashes and every discrepancy. Fix or ask individually before a walk or PR. Reviewer must inspect pairs.

### Missing combined states for the designer

These are requests for references, not new layouts. Supply 1440 and 390, light and dark, plus 320 and real 200% for wrapping. Use the same clock, viewer and data. Bind the new files by hash after owner approval. Do not infer approval from existing combinations.

1. Real No team: rename Network to No team, keep key net and 1039 unassigned. Show both headings, the real key, and the two different rows 1041 and 1039. No collision with Storage.
2. Moving block: under By team change 1041 to critical at 15:20 and use Last change first. Hold the former Storage block first while 1040 is open, then show Network first with the same expansion. Keep counts 2, 1, 1 and the unchanged ended order. Show the pending move and the applied state.
3. Draft with changes: `?q=full&group=team`, type db without applying while Buffer full becomes Recovered buffer and 1039 gains Pool full. Show the pending prefix, applied full, solid Search, held Storage and Network, one arrival and one exit and working Show changes. Also rerun the D1 ungrouped `draft-with-changes` capture.
4. Group only retained on Clear: `?q=full&group=team`, default order, open phone Filters. Show the group choice, Clear and "Keeps the group". After Clear show By team with four open, no restriction count. The existing all-set picture covers both retained choices, not this note.
5. Grouped partial result during a wait: use `sg6`, exchange one returned Network ID with the next Network ID by rank while reading. Show the held IDs, no Network count, unchanged Storage 498, pending arrival and exit, and the footer with three open and twelve ended missing plus the group sentence. Capture the bottom as well as the top.
6. Grouped failure and empty results: reuse D1 Error and Try now for `?q=full&group=team` without an accepted window, then with the stale 15:19:50 window. Also show `?q=absent&group=team` with zero matches, both base totals and Clear. No new error copy. Keep the existing broken-link and sign-in screens unchanged.

## Diagrams (FULL)

T1. The controller does not own the painted order.

```mermaid
flowchart LR
  Controls --> Router --> Controller
  Controller --> Calls[Snapshot or feed] --> Reader --> PostgreSQL
  Controller --> List --> Slivers
```

T2. One row can have old placement and new facts.

```mermaid
stateDiagram-v2
  [*] --> Current
  Current --> Held: busy and placement changes
  Held --> Current: apply or reversal
  Current --> Frozen: expanded exit
  Held --> Frozen: expanded exit
  Frozen --> Current: returns and placed
  Frozen --> [*]: collapse
  Current --> [*]: reset
  Held --> [*]: reset
```

T3. A change of rights overrides even a valid window.

```mermaid
sequenceDiagram
  participant U as Reader
  participant C as Controller
  participant S as Server
  C->>S: Feed A
  U->>C: Choose B then A
  S-->>C: Old A
  C->>C: Ignore obsolete revision
  C->>S: Latest snapshot A
  S-->>C: Different rights stamp
  C->>C: Drop both views and recheck
  C->>S: Fresh pair at current address
```

T4. Only returned open IDs receive counts.

```mermaid
flowchart LR
  Rights --> Matches --> Opens --> Counts[Partition counts] --> Rank
  Rank --> Window
  Matches --> Ended --> Window
  Window --> Projection --> Evidence --> Placement
  Activity --> Updates
```

## State & Ownership (FULL)

| State | Sole writer | Lifetime and invalidation | Authority |
|---|---|---|---|
| Received URI and remembered return | Router delegate | History, local choice or session reset | Browser entry, applied query only |
| Text, times, menu and focus | Controls state | Local choice preserves drafts. History, reset, leaving or replacement clears them | Current controllers, never the RPC |
| Counts, labels and rank | Reader | One repeatable read | Scoped matches in PostgreSQL |
| Revision, cursor, results, panels and waits | Incident controller | Replace on changed criteria. Discard both lists on stamp loss | Latest accepted window, not updates |
| Placed keys, labels, pending moves and speech | List state | Apply, collapse, reversal or view disposal | Painted order for navigation only |
| Access epoch | Existing signed-in gate | Recheck before recovery, replace on refusal, stamp or session loss | Current server identity and rights |

## Failure & Visibility (FULL)

| Failure | Visible effect | Recovery and retry |
|---|---|---|
| Parser rejects a link | IQ6 or SG14, no incident badge or request | Correct bounds or reset. No fallback, even after sign-in |
| Reader busy or over deadline | Busy preserves the view. Failure uses existing Error behavior | SR5 on busy, snapshot after failed feed, no partial effects |
| Old server or inconsistent grouping | Error, at most stale same-query rows | Same criteria on Try now or scheduled retry. Upgrade the pool |
| Transport or process loss | IQ17 Offline or reconnecting with last success if available | Verify identity first. Fresh snapshot, no missed-page replay |
| Changed rights, denial or sign-out | Empty both views before replacement, Try again or sign-in | Keep the current address. A hidden Alerts return target cannot cross sessions |
| Late answers or disposed page | No visible effect, intentional | No retry on behalf of an obsolete query |

## Resource Bounds (FULL)

| Work | Bound and behavior | At 10x and 100x |
|---|---|---|
| RPC and SQL | Existing two shared slots, two-second deadline, no admission queue. One scoped partition over matching opens, up to 25,000 in the fixture. May sort or spill | At 250k and 2.5M incidents the partition, owner join and D1 search can exhaust the deadline. Fail without partial data |
| Transfer | Up to 500 map entries, at most 500 team pairs. Keys and names each up to 128 scalar values, up to 512,000 raw UTF-8 bytes together before JSON escaping and framing. Same feed page of 200 in the console | Same returned cap. No labels added to activity or members |
| Client | One serialized read, one coalesced follow-up, existing wake and retry timers. Linear grouping and membership sets, retained rank comparison O(n log n) | At most 500 current opens and 500 current headings. Retained expansions add one placement per existing frozen panel, not per past answer. No extra history |
| Retention | Existing expanded details stay until collapse, replacement or access loss. No new independent cap or cache | Repeated displacement can accumulate user-opened panels. Do not retain orphan headings or previous windows |

### Measurement protocol fixed before the build

No product or database run during planning. D1's `evidence/measurements.md:7-55,127` reports 56.9 to 65.2 percent of ordinary answers with five searches on long history. Its first long admin run missed the ten-second condition at 11.8 seconds and the repeat took 7.8. Those are not D2 results. The copied D1 `eval.py` combines two independent branches with an unconditional share test. Do not use its verdict.

Use the D1 temporary driver on a private copy only, or adapt `correlia_server/test/load/team_scope_load_test.dart` as in D1. No test depends on a temporary path. Use generated clients, real admission, both subscriptions, watermark and decoded HTTP replies on disposable embedded PostgreSQL C.utf8, made-up data and free ports. Keep 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, viewer in 50 teams, admin and 100,000 activities. Short means 120,000 alerts and 100,196 placements. Long means 1,019,804 alerts and 1,000,000 placements. Keep D1's four rule IDs, nullable teams, assigned owners on every third eligible ID, past and current hits and fixture term frequencies. Confirm actual cardinalities. Compare identical seeds and ranks, not results from different machines.

For each history and scope, measure ungrouped, team, rule and owner with no text and with `db`. Warm once then collect ten snapshots and ten quiet feeds apiece, through decoding. Report sample sizes, success and busy counts, failures, p50, p95, max, response bytes, full matches, distinct groups, shown IDs and omissions. Give deltas against the same ungrouped query. Inspect executed plans and buffers for partition sort, spill, person join, membership checks and summary loops. No new history pass. Check one selective `disk full` query with bounds and one empty result. Check both occupied slots and a competing member read. Keep correctness tests on barriers and injected clocks, not timing.

For concurrency, use two matched sets per history and scope. In every minute 25 ordinary lists stay ungrouped without text. In set A the other five have no text. In set B all five search `db`, **including the control**. Within each set compare group off against five By team, five By rule and five By owner separately. Use the same control for the three comparisons within a round. Run three rounds, alternating the control with grouped cases and rotating the order of the three choices. This isolates the cost of each partition from D1's search cost. Also compare A and B controls and show each grouped search against A for the total loss, never as its pass test.

Keep 2,000 firing alerts and commit a readable incident change and activity each second. Use 30 independent clients, their own snapshots and cursors, starts spread over the first second, 0 to 50 ms seeded request jitter and round seeds 4831 + 101 × round plus lane index. Count actual commits, wakes, attempts, busy share, answers, failures, first answer and longest gap by lane and kind. Include startup, never-answered lanes and the trailing gap up to second 60. No credit for late completions. Missing lanes, incomplete rounds or no delivered wakes invalidate the measurement.

Follow SR1 to SR5: first wake draws 0 to 1,000 ms, further signals share the deadline. Busy draws a fresh independent wait. Coalesce pending work without moving the retry. Explicit choices, recovery and ten-second safety checks do not wait for a wake timer. Alerts reads immediately. The server's 500 ms watermark poll is not a client delay. On failure count it and resume with a snapshot at the next wake or safety tick.

Apply exactly one case per matched comparison:

1. **Control meets both conditions in all three runs.** No ordinary list goes 30 seconds without an answer and each of the other five gets its first answer within ten seconds. The grouped case passes if it meets those same two conditions in all three runs. Nothing else decides.
2. **Control misses either condition.** Report the control failure separately. Only in this case, the grouped case passes if the median of the three one-minute answer totals for the 25 ordinary lists is at least three quarters of the corresponding control median and there is no `console_read_failed` in the changed case.

In both cases report absolute and percentage answers lost, including the worst lane. Report a zero denominator as such. Show reductions to the owner even on a pass. Repeat a failed comparison once on a quiet machine with its control and identical seeds. Retain both results. A second failure stops for the owner, not a change to the rule or schedule. Keep the long admin 120,000-firing five-search comparison with grouping off and the slowest grouped search by measured p95, for context only. D1's 0/1/10 search sweep tests search concurrency, not grouping. Do not repeat it.

Allow 96 live minutes (2 histories × 2 scopes × 2 text settings × 4 variants × 3 rounds), two heavy comparison minutes and about 20 to 35 minutes for setup, isolated calls, plans and cleanup, excluding repeats. Use the gaming check before heavy work, one history at a time. Never reuse another cluster or make timing a CI assertion.

## Flow & State Gaps (FULL)

- Commit choices against applied values only. Keep the exact received spelling through history. Back to an equivalent URI discards edits without a second history step. Recheck `console_shell_test.dart:2761,3345`, where `group=team` currently means an error. Use another bad value in both places. Preserve D1's reset, bad-link focus transition and pasted-offset blur fixes.
- No partial page applies. The generation check precedes the stamp check, which precedes compatibility and cursor advancement. Reject A after A/B/A even when the criteria compare equal. A same-version rename or changed search reason is not a duplicate page.
- If an offline edit occurs during access recovery, only the last committed address may restart. A grant replacement clears both lists before reload, even while on Alerts. An ordinary visit to Alerts retains the applied return address and unchanged panels. Sign-out on Alerts leaves that route, never the old person's private return link.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Why | Reconsider when |
|---|---|---|---|
| Optional query enum and ID evidence | Yes | D1 ignores new fields and the cut hides group sizes | A different versioned window contract exists |
| Group key on placed rows | Yes | Same-index ownership changes evade rank comparison | Positions no longer wait |
| Extra service, cache, index or poller | No | The current read owns scope and refresh. Extra reads can disagree | Measured failures require an owner decision |
| Directory, persisted grouping or new dependency | No | Selected team labels, shared links, Flutter menus and Dart maps suffice | Scope changes |
| New rights logic, retry or fairness queue | No | Existing admission, stamp replacement and SR5 already apply | Separate security work |

## Risks / Trade-offs

Headings replace visible rows. At 1440 × 900 the drawing's 45-open sample drops from 15 complete D1 rows to 14. A warning can precede another group's error. The order suffix explains local order but only the menu explains group order. Search shrinks and the range may shorten. Phone readers open Filters and travel farther. Names and duplicate keys wrap. A heading can lose its count, an owner can disagree temporarily with placement and a whole team can be absent. More SQL and bytes can delay unrelated lists sharing the slots. Compare losses even when timing passes.

### Review scope and estimate

Defend against unadmitted callers, readers guessing hidden facts or sending malformed choices, lost grants, stale sessions and replies racing a change. Check regressions on main. A blocker must identify a broken requirement, concrete harm by one of those actors or a regression, with steps. Ask what can be deleted. Record other notes once. No new infrastructure to close a finding without the owner's decision. Round two checks fixes and their effects only. Escalate unresolved blockers at the cap.

Count additions plus deletions including English input and browser work. D1 estimated 1,490 code and 1,995 tests. Against `f7c1fceb`, it used 2,265 and 2,586. Controls alone changed 968 lines, fields 484 and time conversion 237 against a 580-line fields allowance before reserve. Shell tests changed 821, list tests 357 and time tests 192. Server feed, budget, access and fixtures used 886 against 450. C's early 3,590 became 4,226. Its revised plan allowed 4,210 including 945 code for controls and results. Controls, list and row widgets alone changed 1,156. The owner kept sorting. Do not mistake the early estimate for the final one.

| Work | Code | Tests | Basis after reuse, including reserve |
|---|---:|---:|---|
| Reader and wire | 245 | 485 | Two SQL paths, window copies, count consistency, grants and raw calls |
| Links and compatibility | 145 | 300 | Existing query parser, reset, both response gates and A/B/A fixtures |
| Controls | 225 | 315 | Existing menu, width calculation, focus, disclosure and English |
| Placement and headings | 625 | 665 | Block order, frozen slots, move accounting, speech, omissions and anchor tests |
| Browser and measurement | 0 | 205 | Extend journeys and copied driver, no new framework |
| Total | 1,240 | 1,970 | 3,210 hand-written lines, 36% above the draft |

13 tasks, five groups, three changed specs, none new. Allow 640 generated and 900 planning, review, guides and evidence lines. At 40/30/100 bytes per line plus half for diff context, about 356.4 kB and 139k review tokens at three bytes each plus 20k context. Recount against the base after each complete group. Stop at 3,540 hand lines (half again the draft), or earlier if any limit would break: 20 tasks, eight groups, 4,000 hand lines, 1 MB or 250k tokens. Ask the coordinator before any split or waiver.

## ADRs

ADRs 0003, 0017, 0043, 0048, 0050 and 0057 through 0060 remain in force. No new ADR. This extends the list contract within existing access, history and storage decisions.
