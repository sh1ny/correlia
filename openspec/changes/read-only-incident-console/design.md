# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Typed console RPCs, PostgreSQL read projections and Flutter list and expansion controllers. |
| T2 State | Yes | Durable member and reopen facts, separate current and displayed windows, and connection and member paging states. |
| T3 Concurrency | Yes | Commits cross the feed watermark, page reads race writers, and readers can hold rows while new data arrives. |
| T4 Boundaries | Yes | SQL schema step and generated console request, response and cursor formats. |
| T5 Volume | Yes | Incident history and memberships grow; one incident can already hold 10,000 alerts. |
| T6 Risk | Yes | Unauthenticated local reads expose sender values. Notes, credentials, raw evidence and private configuration must not escape. |

TIER: FULL

## Context

Scope and the owner's prior decisions are in [proposal.md](proposal.md). The following describes the starting server and console on `4bd68004`.

| Needed by the screen | Evidence on main |
|---|---|
| Snapshot, page and wake-up policy | `correlia_server/lib/src/feed/feed_reader.dart:14-50` reads a firing-alert snapshot and xmin in one transaction. `correlia_server/lib/src/feed/feed_reader.dart:53-113` pages `activity` below xmin, expands only current alert records and reports held-back activity. `correlia_server/lib/src/feed/feed_watermark_subsystem.dart:88-128` wakes for newly readable entries and measures a held watermark. |
| Local access and separate operator scope | `correlia_server/lib/src/endpoints/alert_console_endpoint.dart:10-28` calls the policy before its three reads. `correlia_server/lib/src/console/console_access_policy.dart:9-18,21-67` checks mode, role, TCP peer, Host and Origin. `correlia_server/lib/src/endpoints/incident_operator_endpoint.dart:15-17` disables session logging for the separate operator endpoint. |
| Identity, policy, timestamps, severity, owner and count | `correlia_server/schema/0023_incidents.sql:13-55` stores the group, display parts, opening snapshot, status, admission, threshold latch, active member count, severities, owner and times. It stores `updated_at`, not a total member count or a last-visible timestamp. `correlia_server/lib/src/incident/incident_store.dart:368-418` writes the existing scalar projection, including the display flags. |
| Last visible time, not note time | `correlia_server/lib/src/incident/incident_batch.dart:184-197` sets the effect version and writer time. `correlia_server/lib/src/incident/incident_store.dart:335-356` writes that time to activity. `correlia_server/lib/src/incident/incident_writer.dart:495-514,528-580` advances the incident on a note, and `correlia_server/lib/src/incident/incident_operator_writer.dart:359-379` advances both sides of a standalone link. |
| Reopen and admission | `correlia_server/lib/src/incident/incident_batch.dart:229-243,299-307` stores the observed clear time but clears it at reopen. `correlia_server/lib/src/incident/incident_decider.dart:240-249,268-319` uses the latest ordinary group and an observed-time comparison with no lower bound. `correlia_server/lib/src/incident/incident_store.dart:175-186` excludes split children in the latest ordinary group lookup. `correlia_server/lib/src/correlation/correlation_policy.dart:77-91` applies the stored observed-time cap. A former alert may rejoin a non-admitting open incident; no time transition runs just because the browser clock moved. |
| Merge, split, manual links and actor | `correlia_server/schema/0025_incident_operator.sql:4-21` stores merge and split provenance and the ledger's related incident, with one link per unordered pair. `correlia_server/lib/src/incident/incident_operator_writer.dart:209-267,341-379` writes both sides and records the actor through the ledger. `correlia_server/lib/src/incident/incident_operator_writer.dart:395-418,468-478` records a non-admitting split and moves rows without a source-row departure kind or destination. `correlia_server/lib/src/incident/incident_operator_writer.dart:147-164` allows a merge into an open incident, including an open split or capped incident. |
| Historical and current membership | `correlia_server/schema/0023_incidents.sql:67-89` keeps one row per incident and alert, join and leave times, severity and `left_after_close`, and at most one active membership per alert and rule. `correlia_server/lib/src/incident/incident_batch.dart:225-244,332-343` records the after-close clear and preserves first join on reactivation. A member can outlive retained event evidence. The FK currently prevents an absent alert row, and `correlia_server/lib/src/state/tombstone_sweep.dart:128-142` requires a silent tombstone with no alert activity before deletion. The read still starts from membership. |
| Rule now, source display and ordering | `correlia_server/lib/src/ingest/config_repository.dart:64-83` reads the active immutable snapshot; `correlia_server/lib/src/correlation/correlation_document.dart:116-133,194-207` bounds and canonicalizes its rules. `correlia_server/lib/src/pipeline/pipeline.dart:729-760` pins on claim, not on initial webhook receipt. `correlia_server/lib/src/correlation/group_key.dart:148-168` includes selector names and the namespace in the exact identity, not just displayed values. `correlia_server/lib/src/state/alert_state_service.dart:30-46` writes the alert summary, source and generator link from source state. The matcher can remap severity (`correlia_server/lib/src/matcher/matcher_evaluation.dart:185-191`); incident values remain those computed by correlation, not an inference about what the sender reported. |
| Existing Flutter behavior | `correlia_flutter/lib/main.dart:32-57` owns an Alerts-only controller and follows system theme. `correlia_flutter/lib/src/alert_feed_controller.dart:57-69,127-186` ranks unknown ahead of info, follows one request at a time and folds all read errors into disconnect; it does not use `heldBack`. `correlia_server/lib/src/runtime/console_subsystem.dart:52-63` mounts the Flutter SPA at `/` without moving ingress. |

## Decisions

### D1: Keep the ledger cursor and read a current window

- **Choice:** Add a typed incident view beside AlertConsole. Read the current window, both count pairs and the cursor in one read-only repeatable-read transaction. Reuse the wake-up stream. Clamp the new feed's page size to 1–1,000, use 200 in the console, and keep the alert RPCs compatible. Take a fresh incident snapshot after reconnect or when a pull finds a multipage backlog. The incident feed still offers lossless paging to clients that follow its cursor.
- **Rejected:** Client-only top-500 merging. An old ended row can enter the window without getting a ledger entry; a result assembled from independent queries can show a resolved hidden group in both counts. A historical projection per ledger entry adds a writer and a second representation of current state.
- **Reversal cost:** medium for the private generated client, low for the query implementation.
- **Important:** yes, the existing owner requirements bind consistency, the window limit and live behavior; the transport and read plan implement them.
- **Chosen by:** user for the live window, consistent counts and one fresh list on reconnect (owner, 2026-12-14, relayed by Ormy). The agent chose the read mechanism.

### D2: Compute list counts and last visible change

- **Choice:** Compute four exact counts in one aggregate over incidents, and count retained memberships only for IDs being hydrated. Use the membership primary key. Select the last visible effect by descending incident version. Use a partial covering index on `(entity_id, entity_version DESC) INCLUDE (occurred_at)` for the explicitly classified visible incident effects: every current incident change kind in `incident-lifecycle` except `note_added`. Index `reopened` entries separately by `(entity_id, entity_version DESC)` because most open incidents have no reopen history. Probe the version-1 `split_opened` entry by exact version in the visible index. Do not copy last-change times to incident rows or backfill them.
- **Rejected:** A single transactional count row would make unrelated writers contend. A stored visible timestamp needs extra writer work and an upgrade backfill. The existing entity index (`correlia_server/schema/0007_icinga2_reconcile.sql:21`) finds one incident's entries but does not choose the latest visible version without examining that incident's history. `MAX(occurred_at)` can choose the wrong version if clocks differ. An inner join to alerts would undercount missing details.
- **Reversal cost:** low for exact aggregates and the index. They do not change the read contract.
- **Important:** no, the choice preserves the same observable counts and timestamps.
- **Chosen by:** agent, based on the workload below; Ormy agreed to the indexed read.

### D3: Read existing facts directly and record new facts at the writer

- **Choice:** Read opening policy, group display parts, lifecycle and ownership from the incident and public rule snapshots. Use indexed activity lookups for `split_opened` actor and evidence of a past `reopened` when the observed times are missing. Record the observed reopen time and the earlier observed resolve time when the writer reopens, before it clears `resolvedAt`. Record an explicit departure reason and immediate destination for each new clear or move; capture the number moved on a merge before decrementing the source. Store them in the existing write transaction and rows. No reconstruction or rewrite of older facts. The fallback wording distinguishes missing data from zero or a guessed move.
- **Rejected:** Use the ledger's recorded time as the observed time, infer a specific alert from a split link, or follow its current memberships to guess an earlier destination. All can be wrong after a late observation or another move.
- **Reversal cost:** medium. The fields outlive a session, and older facts cannot be regenerated later.
- **Important:** yes, the age and history variants are visible and the writer stores new facts.
- **Chosen by:** user (2026-12-14, relayed by Ormy, option A). Record exact facts going forward. Leave older facts unfilled and show only what can be proved.

### D4: Keep loaded members in place and fence continuation order

- **Choice:** Separate first placement from changes to the sort key of an existing row. New placements above the accepted ceiling do not invalidate continuation. On a stale continuation, rebase once from the start of the admitted cohort, excluding already shown alert IDs in one bounded read. Keep selection, focus and previously loaded rows on failure. “Show them” accepts a separate bounded interval of first placements and does not change order or position of existing rows.
- **Rejected:** Offset paging across a live sort can repeat one alert and miss another. Holding a database transaction or building a server-owned copy per expansion delays cleanup or adds per-session state. Clearing the panel on every join violates the approved reading behavior.
- **Reversal cost:** medium for the private continuation contract.
- **Important:** yes, affects the trustworthiness of a long expansion under load.
- **Chosen by:** user (2026-12-14, relayed by Ormy, option A). Keep loaded rows in place, keep “Show 200 more” usable through new joins, and re-read from the start on a stale page without duplicate rows. The agent chose the reorder fence and bounded rebase.

### D5: Compare the rule, not the configuration revision

- **Choice:** Compare the same rule ID's canonical rule object at opening and now, including priority, matcher, ordered grouping selectors, namespace policy, threshold, cap and reopen window. Treat canonical defaults as their effective values. Distinguish a missing active rule from a changed rule; restoring identical content is unchanged. Read only the fields needed to compare; do not send rule bodies or configuration IDs to the browser. Rule presence and comparison participate in the ordinary safety read even without ledger activity.
- **Rejected:** Compare entire snapshot IDs. An unrelated source, output, or matcher publication would wrongly mark the opening rule edited. Freeze the status at incident creation and it would miss removal and restoration.
- **Reversal cost:** low for comparison code, medium for operator interpretation.
- **Important:** yes, the labels tell the operator which grouping and limits apply.
- **Chosen by:** user (2026-12-14, relayed by Ormy, option A). Compare the rule itself. An exact restoration reads as unchanged.

### D6: Keep route, data and reading state separate

- **Choice:** Keep the existing app and start each view controller once under a two-tab Flutter shell. Change paths through Flutter's path URL strategy and browser history, without introducing a route for individual incidents. Key both lists by decimal IDs. Render approved states from typed display models rather than assigning layout or retry rules to the server.
- **Rejected:** One route instance per tab visit would restart both feeds and drop expansion, selection and scroll state. A new component or third scroll area for members would violate the in-place design.
- **Reversal cost:** low for widget and controller boundaries.
- **Important:** no, implements the approved behavior without altering the paths or look.
- **Chosen by:** agent.

### D7: Bound read admission and failure

- **Choice:** Keep the existing local boundary. A busy read retries promptly without clearing data; a read that exhausts its two-second budget returns a sanitized error instead of partial counts. Use two in-flight incident database requests per API process and serialize them within a tab so first load, paging and refresh can take turns.
- **Rejected:** Queue arbitrary read work or use writer locks to hold the view. A backlog can compete for connections and prolong old snapshots while correlation is busy.
- **Reversal cost:** low for scheduling, medium for operator-visible failure behavior.
- **Important:** yes, affects read success and the displayed error.
- **Chosen by:** user for the busy and deadline treatment (2026-12-14, relayed by Ormy, load option A as refined); agent for the two slots and client scheduling.

### D8: Set load acceptance and tested scale

- **Choice:** At 10,000 retained incidents each final read type must meet 300 ms p95. All 10,000 alerts in the hot-group workload must correlate without charged retries. The one-second drain allowance is measured as specified in D9. At 100,000 retained incidents the first load must succeed during the same correlation workload. Test that as pass/fail on the final server, not just as a query probe. The 100,000 scale is the acceptance ceiling until M10, with no one-million-incident guarantee.
- **Rejected:** Treat isolated SQL timings as end-to-end proof or require a one-million-incident design for M3.
- **Reversal cost:** medium. Extending the ceiling requires a new load qualification.
- **Important:** yes, sets the scale the operator can rely on.
- **Chosen by:** user (2026-12-14, relayed by Ormy, load option A as refined).

### D9: Compare both new-server cases with unchanged main

- **Choice:** Measure the time from the last accepted receipt to correlation drain. For both new-server cases, with and without readers, the median must be at most one second above the median for `4bd68004` without readers. Require zero charged retries in every run. Interleave and repeat the cases on one machine; run the benchmark before opening the PR, outside CI.
- **Rejected:** Use the new server without readers as the only baseline. That would make a regression in the new writer or its indexes invisible to the pass limit. One run per case can mistake host variation for a regression.
- **Reversal cost:** low. This sets how to compare the benchmark cases, not a deployed setting.
- **Important:** no, it changes only the benchmark comparison, not the approved load sizes or what the console does.
- **Chosen by:** agent, at Ormy's direction as coordinator. The owner did not choose the baseline and can change it at design approval.

### D10: Display source IDs without adding source names

- **Choice:** Both lists use the source instance ID they already receive. Above 1,000 px, show its last eight characters in the Source column with the full ID in a tooltip. At 1,000 px or below, put the full ID under the summary; this layout has no Source header or toggle. Full IDs break only at hyphens, independent of the platform's line-breaking rules. Copying one returns the exact received ID without extra characters or line breaks. Row IDs are selectable text, not controls.
- **Mode and reading position:** Show full or Show short changes both lists until reload. Use a 160 px incident Source column at normal text size both in full mode and in short mode when known IDs collide. A mode change or newly discovered collision keeps the first visible row and its offset in both lists, including members and the hidden tab. Keep the toggled control in view and focused. If a separate live update removes the last matching Alerts row and the header, return focus from the control to the Alerts filter.
- **Collision:** Remember the IDs received by either list for this page. Different IDs with the same ending always appear in full, even after a tab switch, a filter change or the originating row leaving its list. Reload forgets the IDs; access denial also clears them with the rest of the console data.
- **Access and search:** An Alerts row uses the short accessible source phrase unless that ending collides; the source itself has an accessible name matching what it shows. Buttons say “Show full source IDs” and “Show short source IDs”. Search still matches the full ID without regard to case. Only a missing alert record shows “Unknown”. Do not infer a source name or kind or change a server read.
- **Rejected:** Invent a name from configuration or show a prefix that can be shared by unrelated sources. Always showing full IDs uses space in the wide list; abbreviating colliding IDs makes distinct sources look alike.
- **Reversal cost:** Low. The lookups and preference belong to this page, not persisted data.
- **Important:** yes, affects the operator's ability to tell sources apart.
- **Chosen by:** The owner approved the behavior on 2026-12-15 (“Yes, as described”). The designer settled the widths, labels, tooltip and screen-reader text. See `approval.md` for the exact approval.

### D11: Show why look-alike incidents stay separate

- **Choice:** Interpret the existing `ConsoleIncidentView.namespace`: null means that the rule groups across namespaces, a lowercase `8-4-4-4-12` hexadecimal ID identifies a source, and other values are configured namespace names. Do not fetch a source name or infer the current source of a member from the opening namespace. Early format-1 configurations could use a source-shaped string as a namespace name; the Source column still shows the member's actual source ID.
- **Details:** Append the stored grouping scope to the first explanation in every lifecycle state. For several alerts, use “, and come from source <ID>.” or “, and come from sources in namespace <name>.” For one, use “, and by its source <ID>.” or “, and by the namespace of its source, <name>.” For null, keep the existing sentence. Only the ordinary open admission sentences change: “New matching alerts from this source still join it.” or “New matching alerts from sources in this namespace still join it.” With an unreached opening age limit, insert “ observed before <time>” before “ still join it.” Other status sentences and precedence do not change.
- **Operator moves:** When `splitFrom` is set, start with “This incident keeps the grouping of incident <number>: rule <rule>, <values>”. Add “, source <ID>” or “, namespace <name>” for a non-null scope and end with a period. The number is plain text. This applies to every status and member count and takes precedence over a received merge. Otherwise, when there are several alerts and loaded Related facts identify an incoming merge, use “put these alerts together, except those merged in, because they share” in the usual sentence. Do not qualify it for one alert, an outgoing merge or unknown Related facts.
- **Folded rows:** Group displayed rows in both sections by rule ID and formatted shared-value text before truncation. Exclude split-off incidents from the sets and leave their shared values in place. If a set contains distinct namespaces, counting null as one, label each of its rows: “source <ID>”, “namespace <name>” or “any source”. Add or remove labels with the rows, not their pending changes. Use normal text color for labels.
- **Placement:** Above 1,000 px, a short source or “any source” follows the values after a comma if the values retain 80 px or their full text width, whichever is less. In the one-line layout from 1,440 px, the rule ID keeps the width it uses without a label. Otherwise give the label the full width of its own line and omit the comma. Names and full IDs always have their own line, as do all labels at 1,000 px and below. Moving a label does not change the accessible row name.
- **Reading position:** Keep the first visible row and its offset when folded labels, the Related list or the explanation change, including a member under a pinned incident heading. A frozen expansion is a displayed row for this comparison, not for current counts or links.
- **ID presentation:** Folded rows show the last eight characters at every width, with full ID on hover and no response to the display toggle. The expanded explanation follows D10. A full ID wraps only at hyphens; copying it or the whole sentence introduces no characters or line breaks. The explanation is one accessible sentence. Admit source-shaped namespaces from current-generation snapshot rows and from both the window and updates of accepted feed pages to the shared collision record. Collisions use full IDs everywhere. Accessible text reads “source ending <suffix>” for a short ID, and the full source, namespace name or “any source” otherwise.
- **Boundary:** UI only. Use existing browser data, no additional read or write, no new control. Use one scan of the displayed rows to derive the distinguishing labels. Existing access refusal and generation rules still clear or discard browser data. The admission sentence describes the namespace recorded at opening. If a source is later configured with a different namespace, new alerts from it group separately, and the console does not detect it.
- **Rejected:** Show the scope on every folded row, equate a namespace with all current member sources, or change which alerts the writer groups.
- **Reversal cost:** Low. No stored data change.
- **Important:** yes, an operator needs to tell the incidents apart and know what still joins automatically.
- **Chosen by:** On 2026-12-15 the owner approved the namespace display and separately approved the split, received-merge and per-row placement rules. The designer wrote the sentences and labels. See `approval.md`.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M3 scope and access | Local read-only replay screen | Actions, account work or packaging | Medium | yes | user |
| S2 | Look and navigation | In-place A, Alerts first, shared values only on console | Side-by-side or rule ID alone | Medium | yes | user |
| S3 | Eligibility and limit | First 500 crossed; count open and resolved hidden separately | List hidden groups or count closed hidden groups | Medium | yes | user |
| S4 | Visible history | Links change time; notes do not | Notes update the list | Medium | yes | user |
| D1 | Feed and current list | Exact window in one read; one fresh snapshot on reconnect | Rank from events in the browser or replay every missed page | Medium | yes | user contract; agent mechanism |
| D2 | Count and last change | Read exact counts and index the existing ledger | Shared counters or a persisted timestamp | Low | no | agent |
| D3 | Historical facts | Record exact facts going forward and show only proven older facts | Reconstruct missing history | Medium | yes | user |
| D4 | Member continuation | New placements do not stop paging; rebase without moving loaded rows | Offset paging or a server-side fixed copy | Medium | yes | user behavior; agent mechanism |
| D5 | Rule comparison | Compare canonical per-rule definitions | Compare configuration revisions | Medium | yes | user |
| D6 | Route and UI state | Keep both controllers live in one shell | Recreate controllers on route change | Low | no | agent |
| D7 | Read admission and failure | Retry busy reads; expire over-budget reads without partial counts | Queue arbitrary reads or acquire writer locks | Medium | yes | user behavior; agent scheduling |
| D8 | Load acceptance | 300 ms p95 at 10,000 and successful first load at 100,000 under correlation | SQL-only evidence or a one-million-incident guarantee | Medium | yes | user |
| D9 | Drain baseline | Both new-server medians within one second of unchanged main without readers | Compare only the two new-server cases | Low | no | agent, at Ormy's direction |
| D10 | Source identity | Shared display mode, full IDs on narrow layouts and collisions | Names, kinds or ambiguous abbreviations | Low | yes | user; presentation details by designer |
| D11 | Look-alike incident scope | Explain the opening scope and qualify only identical-looking rows with different namespaces | Label every row or change correlation | Low | yes | user; presentation details by designer |

### Approval boundary

The 2026-12-14 decisions cover S1–S4 and D1–D8 under their recorded attributions. Ormy chose the stricter D9 baseline as coordinator; the owner accepted it with the build on 2026-12-15. The owner separately approved D10, D11 and the 1440 px breakpoint that day. See `approval.md` for the scope of each approval.

### Review scope

Review what operators see and whether it is true, what a client can send to
the reads, consistency and load while correlation runs, which data reaches
the browser, and whether the specs and documentation describe those limits.
The visual direction is settled. Check that the implementation follows it
without reopening the design choice.

## Assumptions

None about existing behavior. The workload below does not measure Flutter, final serialization or 100x history. Those are implementation measurements, not assumed results.

## Carried constraints

- **C1:** The incident console reads do not change local access, operator credentials, note access or incident messages. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Read incidents through the local console boundary
- **C2:** Use a single database view for counts and current rows, and keep the cursor at the safe activity boundary. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Follow incident changes without splitting the current view
- **C3:** Separate observed lifecycle times, recorded activity time and absent legacy evidence. A mover writes its own departure facts, not an inference from later membership. Kind: invariant. Destination: ADR 0043
- **C4:** Member pages do not hold a transaction, lock or list copy between reads. Reject stale order rather than combining two sort generations. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Page current and past incident members
- **C5:** The reading order may lag displayed values; frozen evictions are not current rows and do not enter counts or relation navigation targets. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Hold structural changes while the reader is busy
- **C6:** Use console severity order only for display. Keep source and correlation severity, current and peak, as recorded. Kind: invariant. Destination: spec: specs/change-feed/spec.md → Requirement: Capture the incident window and counts together
- **C7:** Preserve separate open and resolved hidden counts. An uncrossed manual close or merge counts in neither. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Show hidden groups without changing list navigation
- **C8:** Classify every new incident activity kind as console-visible or not. A private or internal effect must not update last change or reorder the incident; the visibility predicate and its index must change together for any new visible effect. Kind: invariant. Destination: ADR 0043

## Diagrams (FULL)

### T1: Readers and writers

```mermaid
flowchart LR
  C[Flutter shell and view controllers] --> E[Local console reads]
  C --> W[Watermark wake-ups]
  E --> R[Incident read projections]
  R --> PG[(PostgreSQL)]
  W --> PG
  P[Correlation and operator writer] --> PG
```

### T2: Connection and reading states

```mermaid
stateDiagram-v2
  [*] --> Loading
  Loading --> Live: snapshot accepted
  Loading --> Error: server failure
  Loading --> Offline: transport failure before data
  Live --> Offline: transport loss
  Live --> Error: server failure
  Live --> Delayed: missing read or held watermark
  Delayed --> Live: condition clears
  Offline --> Reconnecting: scheduled retry
  Error --> Reconnecting: manual or scheduled retry
  Reconnecting --> CatchingUp: transport restored
  CatchingUp --> Live: apply current batch
  Loading --> Denied: refused
  Live --> Denied: refused
  CatchingUp --> Denied: refused
  Denied --> Loading: explicit retry only
```

### T3: Current rows and durable cursor

```mermaid
sequenceDiagram
  participant UI as Console
  participant R as Read transaction
  participant P as PostgreSQL
  UI->>R: Current cursor
  R->>P: Begin read-only repeatable read and capture xmin
  P-->>R: Safe ledger page, current IDs, counts and views from one snapshot
  R-->>UI: Commit read, then return one complete response
  UI->>UI: Advance cursor, update values and hold structural changes if busy
  UI->>R: Next member page with placement ceiling and reorder watermark
  R-->>UI: Current cohort page or stale continuation
```

### T4: Data boundary

```mermaid
flowchart LR
  I[(Incident and membership facts)] --> Q[Allowlisted read models]
  A[(Incident activity metadata)] --> Q
  S[(Public rule snapshot)] --> Compare[Rule state only]
  Compare --> Q
  Q --> B[Local console browser memory]
  I --> O[Existing bounded incident output projection]
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authoritative copy |
|---|---|---|---|
| Incident and membership facts | Existing incident writer | Same life as their rows; writer overwrites the latest reopen or departure, not the append-only ledger. First placement never changes. | PostgreSQL |
| Last visible time, split actor and relations | Read projection | Calculated in each read. An immutable rule definition cache, if needed, is keyed by snapshot ID; active ID is read in the current transaction. | Activity, links and stored provenance; active configuration row |
| Window, category totals and cursor | Console data controller | One committed response at a time; older requests cannot overwrite newer generations. Clear on denial. | Server read result; cursor is opaque |
| Pending order, screen anchor, focus, selection, expansions and accepted members | List and expansion controllers | Browser session. A held expansion survives tab navigation. Collapse or access denial releases its member state. | Browser memory only |
| Source display mode and encountered IDs | One app-level notifier shared by both lists | Controllers record IDs from accepted alert, member and incident replies in the current generation, whether or not a row is drawn. Denial clears the IDs, but not the mode. Reload clears both. | Browser memory only |
| Folded labels that distinguish otherwise identical incidents | Incident list | Recompute when the displayed order changes, including when a frozen row is removed. Pending rows have no effect. | Displayed rows and their opening namespaces |
| Retry, announcement and tint state | App clock and controllers | Cancellable on disposal, denial or generation change. No retry loop after denial. | Browser memory only |

## Read contracts and data

**Access and input.** Add generated `incidentConsole.snapshot()`, `feed(cursor, limit)`, `members(incidentId, cursor, cohort, exclude)` and a batched refresh of loaded member IDs for one crossed incident. Use the same access policy for all reads before inspecting incident inputs. Bound new cursors to 256 ASCII bytes and reject invalid types, ranges and shapes before SQL. IDs and versions are canonical decimal strings for PostgreSQL `bigint`, not JavaScript numbers. A refresh takes at most 200 distinct positive IDs and returns only memberships of the specified incident.

A member token binds the incident, accepted placement interval, reorder watermark and sort anchor. Check the incident and cohort bounds. Confirm the anchor belongs to the cohort and reject an inconsistent key when there was no reorder within it. A rebase from the start may exclude up to 10,000 validated, distinct alert IDs in one request. A continuation does not take a new exclusion list, so the browser still skips shown IDs on later pages and never advances over an unconsumed row. An exclusion or valid manufactured anchor cannot widen the authorized set. The 500 is a display limit, not a permission rule. Missing and uncrossed IDs both get `not_found` for member and refresh reads.

**Window read.** Scope queries to `default`. Within a short `READ ONLY, REPEATABLE READ` transaction read xmin, four category totals, rule presence, exact window IDs, and the window or page projections. Evaluate a single aggregate for the open/ended crossed and open/resolved uncrossed predicates. Select open candidates ordered by stored current severity mapped to critical, error, warning, unknown, info and none, then observed opening seconds and nanos descending. Select ended candidates only for unused capacity, ordered by recorded last visible time descending. Tie both with ascending incident number. Order and compare with full DB precision, even though the row shows minutes. Hydrate only the selected, changed or previously shown IDs needed by the response, not the full store. For closed-by-hand count, count `active OR left_after_close`: close never reactivates a membership. Read total and close count in the same aggregation. Keep latch-derived eligibility with each related ID, not its display values. Report current rule status from the canonical per-rule comparison, not from stale process configuration.

**Handover.** Reuse `FeedCursor` conventions and `activity_txid_id_idx`. The snapshot cursor starts at xmin with sequence 0, not the greatest allocated sequence. Below xmin, page in `(txid, id)` order and advance by the last scanned entry, even if it is hidden or `note_added`. Compute `more`, `heldBack` and the safe watermark in the same transaction as the current data. An incident projection can already reflect a later committed change because it is current, not the entry's historical payload. Send one current crossed projection per distinct incident with a visible effect on the page, reusing the projection if that incident is in the current window. Omit hidden and note-only details. A page carries the full current bounded window and exact counts without browser-supplied cache stamps. This matters when publication, a new successor link or a peer's threshold crossing changes a fact without changing the displayed incident's own version. An unchanged visible field does not tint simply because the version jumped. A current window never advances the durable cursor beyond readable activity.

On incident reconnect take one snapshot to recover the current window and cursor. Refresh existing panels rather than replaying missed activity. While online use one feed page per pull. If it has `more`, take a snapshot on the next incident read and proceed from there instead of repeatedly hydrating the same 500 rows. Alerts retains its cursor recovery. Test the incident feed's paging contract separately, including late commits.

**Incident projection.** Include number, version, status and provenance, firing and retained-member totals, current and peak severity, stored rule ID and display parts, owner/time, observed opening and resolution, exact last visible recorded change, cap, admission end, observed reopen facts, and relation references needed for the screen. Resolve reopen eligibility from the current status, stored window and admission, ordinary group-latest invariant and absence of an admitting open incident for the group. Do not use device or wall time as a lower bound. Return numbers and display fields only, never raw config, internal group hash or lock keys, full sender payload, credential, note or event cause. Render the `digest` flag as a hashed display value, not as the internal group digest. For a merge into a previously linked pair, derive move facts from `merged_into_id` and `split_from_id` and their timestamps even if `incident_links` retains another reason. Read Related on the first member page, not for every summary. The batched refresh can request Related for one expanded incident with up to 200 loaded member IDs, or no IDs if only Related is due. Queue that refresh on each safety pull, when the current window changes the eligibility of a known related ID, and when a visible link effect names the expanded incident. Bound the relation lookup as for the first page. Include each true relation once. A direct reference to a hidden incident may identify it as hidden but returns no member or group details. A reference outside the displayed current rows is plain text. The shell can use a retained ID to detect a rollback, but a frozen expansion is not a link target.

**Member writes and reads.** Step 0026 adds nullable observed reopen and prior resolve time pairs, merge count, source membership departure kind and destination, first-placement sequence and reorder versions. Mark a later rejoin even if it repeated the exact first observed instant. Leave old fields NULL; a direct `left_after_close` proves an older clear, and a distinct stored first and latest join proves a return. A move records `merge` or `split` and the immediate target in the source row before the transaction commits. A clear records `cleared`. A rejoin clears the current departure fields and preserves first placement. Old rows without direct departure evidence render “Left.” The merge source keeps its own count even if the destination changes later.

Allocate each first-placement sequence from the effect's incident version under the existing lock, not the global join sequence. Several moved memberships can share the destination's effect version. A new placement never changes reorder state. A move onto a departed destination row is a rejoin. Preserve first join and first placement, including NULL, clear the departure fields, and set the row's last reorder and destination's reorder watermark to the move version. Determine insert versus rejoin in the destination write's conflict branch, not from the in-memory replacement. Return the resulting reorder version from the write so the destination watermark advances in the same transaction. For any other change between firing and departed or to displayed severity, stamp the effect's version the same way. A split uses the initial child version and the next source version. A merge uses each incident's next move version. Neither uses a following threshold-crossing version. Update the row mappers and `json_populate_recordset` writes together.

For a continuation, if the incident's reorder watermark advanced, look for a row in the token's placement interval whose last reorder exceeds the token's watermark. Use a partial index on `(incident_id, last_reorder_version)` for non-NULL reorder versions. Refuse the old order on a match. Otherwise the continuation still works, including when a member outside its cohort changed. Give the next token the current reorder watermark. The first page captures the placement ceiling, reorder watermark, members and counts in one PostgreSQL view, not from an earlier row summary.

Use a membership-first keyset on `(departed, display rank, first join seconds, first join nanos, alert ID)`. Select up to 50 at first and up to 200 on continuation or rebase, then left join to `alerts`. Use the membership's severity, including its severity at departure. A retained row with no alert details keeps its ID, state, time and severity. For “Also in,” batch active membership lookups by page alert IDs and read current crossed peers. Show numbers outside the window as plain text. Use only a valid HTTP(S) source link and no link for absent details. Return exact retained, firing and current-cohort counts, the reorder watermark, and the next anchor from that transaction. The cohort count lets the browser stop once it has loaded every accepted ID, even after a rebase moved duplicates to the end of the sort. A note, host-only mutation and rule edit do not affect member order. An alert summary may change without advancing an incident version; refresh the member projection from alert state and peer memberships.

**Members while reading.** A NULL first placement predates the feature and belongs to the initial cohort, not a new-join interval. Ordinary pages use the accepted placement ceiling. “Show them” captures a new upper ceiling in its first read and opens the interval above the previous one. Keep that interval and its continuation until all its pages succeed, including after a retry. Later joins wait for the next acceptance. Count unique new memberships, not observation or firing-count changes. Already loaded reactivations update in place. Retain an unconsumed tail from a successful page rather than advancing over it.

On a stale continuation, rebase once automatically from the start of the same interval. Send up to 10,000 shown alert IDs so PostgreSQL can skip them and return the first unseen batch in one read, even during frequent reorders. Refresh visible member facts by ID without moving them. If more than 10,000 are shown, send the first 10,000 IDs and skip the rest in the browser as it follows the fresh keyset. That path may need more requests. If it goes stale again, discard only unfinished staging and keep the visible rows and anchor. “Try again” restarts from the first page, never the rejected cursor. Merge by alert ID and keep the new continuation when a coherent page succeeds. A plain transport failure can retry a cursor that is still valid. Discard results from an older panel generation or order after accepting a newer one.

Refresh loaded rows in batched ID reads on pertinent incident or alert effects and at the safety pull for summary and cross-membership changes that did not touch this incident. Apply Related changes through the same panel generation as the loaded rows. Prioritize visible panels and defer invisible refreshes. Do not fetch member or relation details for collapsed or frozen incidents. A member response must not overwrite a newer accepted member state or the list's current window and totals.

## Screen contract

A split explanation uses the full grouping selectors joined by “and”, like
the standard expansion. Folded rows use short labels and commas.

The shell has “Correlia”, both list tabs with counts, “Development only” and the connection word. Status is above a sticky header and does not displace rows during updates. Use the current view's highest open severity in first-load and catch-up announcements. The incident section totals update before applying structural changes. The partial status states both the 500-row count and whether all open incidents fit; its omission line distinguishes open and ended omissions and precedes the resolved hidden line. An expanded row outside the window is marked with its last good detail timestamp until collapse. Its frozen members do not count toward current totals.

On an incident row use the nine columns in this order: Severity now, Peak, Status, No., Rule and what the alerts share, Acknowledged by, Alerts, Opened, Last change. Keep the rule ID and bounded stored display parts; use short selector labels in the row, full paths in the expansion, and “(hashed)” or “… (shortened)” when appropriate. Keep current and peak separate, include “None” with no firing members, show the person symbol and owner or “Not acknowledged,” and emphasize the unowned open case. Use device-local short times with exact tooltips and exact dated times with seconds and UTC offset in expanded facts. Count firing of total, including departed memberships in the denominator. Cap row labels at display width, not accessible or expanded text.

Lead with the rule explanation if the rule is edited or removed, but put the frozen-window notice first if there is one. Then give the grouping explanation in D11 and show Status, Severity, optional Related, Acknowledged by, Opened, Last change and the member count. Wrap the full alert summary and show the source ID as in D10. Show first join and “again” for a return, and the recorded left time and destination. Treat an absent alert record as “Details of this alert have expired” with “Unknown” source and no source link.

Link the incident reference in the Status sentence for a merge target,
open split origin or age-limit successor. Do not repeat that reference
under Related. When a split incident ends, its origin moves to Related.
Use one space around an in-sentence link and the surrounding text's size
and weight. Start a sentence with “Incident” when the link comes first.
On phones a sentence with one link uses the width of the line as its
touch target, without padding the inline text or pushing Related rows
apart. Do not link to an incident outside the current list.

Compose status in two steps. The first match among merged, manual close and resolved supplies the whole status for an ended incident. If a resolved incident cannot reopen, that finality takes precedence over any rule condition. Otherwise give the observed-time cutoff and the applicable rule condition. A past wall time alone does not change it. For an open incident, put “Open.” first, then split history, reopen history or neither. Append exactly one admission condition, in this order: split, cap refused, removed rule, edited rule with the opening cap if set, unchanged rule with a cap, ordinary admission. A split cannot reopen, and a merge or manual close cannot become open again. Row status follows merged, manual close, resolved, split, reopened and open; it does not inherit the rule warning. Explanation of an edited or removed rule, ownership, severity, threshold and related incident facts remain independent.

| State | Confirmed wording and substitutions |
|---|---|
| INC2, INC48, INC55 | “An incident appears here by itself when firing alerts match a correlation rule and reach its threshold.” |
| INC13 | Start “Resolved at 14:22:41, when its last alert cleared.” If reopening is impossible, add “It does not reopen.” Otherwise use “It reopens only for a matching alert observed before 14:37:41.” For an edited rule end that sentence with “and still grouped by the same values.” For a removed rule end it with “that was already being processed when its rule was removed.” The time is the same before and after the wall clock passes it. |
| INC14 | “Closed by oncall-bridge at 13:26:04. 2 alerts were still firing. They stay here, and new alerts do not join it.” Use singular “1 alert was still firing. It stays here, and new alerts do not join it.” or “No alert was firing.” |
| INC15 | “Merged into incident 1038 by oncall-bridge at 13:44:19. The 4 alerts that were firing moved there.” Singular: “The alert that was firing moved there.” Unknown count: “The alerts that were firing moved there.” |
| INC17 | “Open. Split off from incident 1038 by oncall-bridge at 14:24:50. New alerts do not join it automatically.” Omit “by oncall-bridge” if the actor is absent. |
| INC18 | “Open. It reached the age limit in its rule, so new alerts no longer join it automatically. Incident 1055 opened for them at 14:29:12.” Name the successor only when present. |
| INC19 | Start “Open. It had resolved at 14:25:02 and reopened for an alert observed at 14:27:33.” Without the resolve: “Open. It reopened for an alert observed at 14:27:33.” Without the firing observation: “Open. It had resolved at 14:25:02 and reopened.” With evidence but neither time: “Open. It had resolved and reopened.” With no evidence, omit reopen history. Append the winning admission condition. If no other condition applies, use the sentence for its opening scope under “Still admitting” below. |
| INC22 | “Unknown. No firing alert has a known severity in this incident.” Do not infer what the source sent. |
| INC28 | “The next alerts did not load. The 50 above loaded earlier and may have changed since.” Substitute the number already shown, across any number of pages. |
| INC32 | Introduction for every status: “This incident opened with a different version of this rule. It keeps the grouping and limits of that version.” Open condition: “Its rule was edited, so a new alert joins automatically only if it is still grouped by the same values.” With a cap, add “and was observed before 16:31:08” to that condition. |
| INC33 | Open introduction: “This rule was removed. The incident still resolves when its alerts clear.” Ended introduction: “This rule was removed.” Open condition: “Its rule was removed. Only alerts already being processed at that moment can still join automatically.” This refers to work pinned before removal, including a retry on that pin, not a received receipt not yet pinned. |
| Still admitting | With no opening namespace: “Open. New matching alerts observed before 16:31:08 still join it.” Without an age limit: “Open. New matching alerts still join it.” With an opening source: “Open. New matching alerts from this source observed before 16:31:08 still join it.” Without an age limit: “Open. New matching alerts from this source still join it.” With an opening namespace name: “Open. New matching alerts from sources in this namespace observed before 16:31:08 still join it.” Without an age limit: “Open. New matching alerts from sources in this namespace still join it.” |
| Unavailable departure evidence | “Left” and time without an icon if the kind is absent. If the move is known without its destination, show “Moved” and the time without a link. |

Render two separate hidden lines. Use singular and plural with comma-separated counts from 1,000. Open: “1 more group is below its rule's threshold and not listed.” Resolved: “1 more group resolved below its rule's threshold and is not listed.” Omit “more” when the corresponding listed section is empty, including an empty configuration with hidden history. Keep plain paragraphs outside the roving focus order. Show counts in place immediately. The first line's appearance waits when busy; if it is the only pending insertion, show the count and “Show changes” without the “not listed” clause. The second can appear immediately at the end. Removal of either waits when busy and displays “No more groups are below their rule's threshold.” or “No more groups resolved below their rule's threshold.” An isolated removal has no action or announcement. If both counts move, publish one widget state.

Preserve Alerts' filter and links. Use one scroll area per active route and virtualize the incident and member rows together. Keep the wide expanded incident row and shared column headers sticky as approved, except the phone row and headers. A row is a roving-focus button with an expanded flag and complete label, and its content is a named region with a named table. Section headings are level 2; the alert count is level 3. Up and Down, Home and End skip all prose; Enter and Space toggle, Escape collapses, and a linked listed number jumps, expands and focuses. Pointer release after selection cannot toggle a row. At 200 percent text move down to the next layout and grow the reserved status and row heights without clipping. Polite announcements coalesce to the latest at most once per 10 seconds; only errors interrupt, and ordinary cell or hidden-count changes are silent.

Claude wording decision, 2026-12-16: In Status and Related, keep the
relationship sentence and its recorded time when the referenced incident is
below its threshold. Leave the number unlinked and place “(below its rule's
threshold and not listed)” after it instead of “(not in this list)”. A manual
link keeps “Linked by hand at 14:26 to incident 1050, which is below its rule's
threshold and not listed.” Screen readers get the same sentence. If the
referenced incident reaches its threshold and is listed, drop the note and show
the link without closing the details or moving focus.

Claude wording decision, 2026-12-16: The filtered Alerts status counts
matches among loaded rows and adds the firing total when some alerts
were omitted. The unfiltered status is unchanged. The incident status
uses “1 open incident is missing.” when one is missing. The final line
omits any category with no missing incidents and uses the singular for
one, including when exactly one ended incident is omitted alongside
open incidents. The approved plural examples still apply.

### Shared foundation

| Measurement | Use |
|---|---|
| 48 px shell, 44 px status (60 px on phones), 32 px headers | Reserve space before data arrives. Do not show headers on phones. |
| ≥1440 px, 1001–1439 px, 700–1000 px, <700 px | One-line 40 px incident rows from 1440 px. Two-line 56 px rows below that: peak and last change move underneath the current severity and opened time. At 1000 px and below, the number and owner also move under status and count. Phones have five stacked lines and two wide tabs. No lateral scroll. |
| Expanded incident at 1240 px | Facts use two columns from 1240 px and one below. The member table shows all columns above 1000 px. Both are unchanged. |
| Incident counts and ownership | Always show the full alert count and “Not acknowledged”. Wrap them if they do not fit. Owner names may still be shortened. |
| Expanded times | Resolve, reopen, cutoff, successor, acknowledgement, join and departure times from a different local day include the date and UTC offset. The quoted status examples use times from today unless they show a date. |
| 24 px page margin, 16 px on phone; steps 4/8/12/16/20/24/32/48 px | Member lines ≥34 px; Alert list rows and hidden lines 40 px at normal size and grow when they wrap. Buttons 32 px high with 6 px radius, critical label 4 px radius, no shadows. Phone targets ≥44 px. |
| Atkinson Hyperlegible Next with tabular digits | Bundle the publicly licensed font and OFL, not a private design asset or runtime download. Font styles are 22/28–700 headings, 17/24–700 shell name, 16/24–400 empty prose, 15/20–700 section and alert headings, 15/20–650 rule/severity/unowned/active tab, 15/20–400 body, 14/20–400 second lines, 13/16–400 headers and 650 “New.” |
| 160 ms arrow, two-second tint, two-pixel inset focus line | System light/dark and reduced motion. Remove the turn, not the tint, for reduced motion. |

| Token | Light | Dark | Token | Light | Dark |
|---|---|---|---|---|---|
| ground | `#EEF3F3` | `#0D1719` | surface | `#FFFFFF` | `#132124` |
| panel | `#F5F9F9` | `#182A2E` | hover | `#E9F1F1` | `#1D3236` |
| held | `#DCEDEF` | `#17404A` | line | `#D3DEDF` | `#294045` |
| line strong | `#7B9093` | `#6C868B` | ink | `#10262A` | `#E4EEEE` |
| muted | `#4A6064` | `#A2B7BA` | link/focus | `#0A6370` | `#7ACBD6` |
| shell | `#0F3A42` | `#0A2B32` | shell ink | `#F1F8F8` | `#EDF6F6` |
| shell muted | `#B4CDD0` | `#A6C2C6` | shell active | `#1D525C` | `#174650` |
| critical | `#B0121B` | `#FF9089` | critical fill | `#B0121B` | `#C9252B` |
| error | `#A8410A` | `#FFA468` | warning | `#785600` | `#E8C255` |
| info | `#2C5C8A` | `#94BFEA` | unknown | `#516568` | `#A9BBBE` |
| warning ground/ink | `#FFF1CF` / `#4E3800` | `#3B2F10` / `#F6DD9B` | error ground/ink | `#FCE4E2` / `#7C0E14` | `#481D1E` / `#FFC9C5` |
| skeleton | `#DCE6E7` | `#22373C` | critical label ink | `#FFFFFF` | `#FFFFFF` |

Use solid one-to-four bars beside the current severity for info through
critical and a question mark for unknown. Outline the remaining bars up to
the recorded peak, including beside “None” when nothing is firing. Peak
is text only. In table layouts its value is bold when it differs from
current severity. On phones the bars and current severity precede the peak text.
The rule ID is regular weight on ended rows. The red critical label
belongs only to incident rows. Status marks use text color: ring,
ring-arrow, split arrows, ring-tick, barred square, merged arrows.
Firing, cleared and moved use a dot, tick and arrow. Departed members
show their last severity in muted text and bars. Check AA contrast,
the focus outline and control borders in both themes.

### State coverage

The scenario IDs below refer to the change's two delta specs. Instance labels INC1–INC63 also identify cases in the screen acceptance task. No mockup file belongs in the repository.

| Screen states | Scenario or task |
|---|---|
| INC1, INC2, INC3 | UI3, CF7. Loading, empty with rules and empty without rules. |
| INC4, INC5, INC6 | UI4, UI5, CF4, CF5. Totals, no open rows and both partial window cases. |
| INC7, INC8, INC9, INC10 | UI6, UI7, UI17, UI8 respectively. Held ordering, apply and focus, existing members changing, frozen eviction. |
| INC11, INC12, INC13, INC14, INC15 | UI9 for INC11–12, UI10 for INC13, UI11 for INC14–15. |
| INC16, INC17, INC18, INC19, INC20 | UI12 for INC16–18 and INC20, UI13 for INC19; CF6, CF18–20 prove the data. |
| INC21, INC22, INC23, INC24, INC25 | UI9 for INC21–22, UI15 for INC23–24, UI16 and CF14 for INC25. |
| INC26, INC27, INC28, INC29, INC30, INC31 | UI18 and UI33–35 for INC26–28, UI19, UI36 and CF17 for INC29, UI20 for INC30–31 and UI36 for source layout and copying. |
| INC32, INC33 | UI14, CF7. Edit, removal, restoration and old pinned work. |
| INC34, INC35, INC36, INC37, INC38 | UI25 and UI32 for INC34–36; UI26 for no successful read on either tab (INC37) and the quiet held-back warning only on Alerts (INC38). CF8 and CF11 cover the cursor and watermark. |
| INC39, INC40, INC41, INC42, INC43, INC44 | UI27, UI28, UI28, UI2 and UI36 for INC42, UI1, and UI30 respectively. |
| INC45, INC46, INC47, INC48 | UI21. Open-line several, one, no listed open, and no listed incidents. |
| INC49, INC50, INC51 | UI22 for INC49 and INC51; UI23 for INC50. |
| INC52, INC53, INC54, INC55, INC56, INC57 | UI21. Resolved-line several, one, no ended, both with empty or populated list, and after omitted older rows. |
| INC58, INC59, INC60 | UI24 for combined update; UI23 for waiting and immediate line actions in INC59–60. |
| INC61 | UI37–UI39 and the browser comparison. Opening namespace, matching open/ended rows, held order and source display. |
| INC62, INC63 | UI37–UI39 and the browser comparison. A split inherits its grouping, and a receiving incident distinguishes the alerts merged into it. |
| All widths, themes and input modes | UI29–31 and the real-browser screenshot and accessibility comparison. |

## Failure & Visibility (FULL)

| Failure | Recovery and visibility |
|---|---|
| Transport closes or connection is unavailable | Keep received rows and counts dated by their last update. Before the first result show Offline with no invented time or counts. Retry at 1, 2, 4 and then 10 seconds. On reconnect hydrate one fresh incident snapshot and apply it as one batch. |
| Temporary read slots busy | Return `console_read_busy` without opening a DB transaction. Coalesce on the client and retry on the next wake-up or a single 500 ms fallback timer. Keep first-load skeletons or previous data without an Error banner. |
| Server error before or after a list | Keep the distinction between Error and Offline, use “Try now” on first load, and try every 10 seconds. With rows, keep the dated view. Page errors show “Try again” in the panel and keep earlier pages. |
| No successful list read with an open stream | After 30 seconds, the affected list says “Delayed” and “This list may be out of date. Last update 14:32:10.” End the episode on a successful read. |
| Successful reads with held activity | Only Alerts shows “Delayed” and “Recent changes may be missing from this list. The server cannot send them yet.” after 30 seconds of successful reads that all report `heldBack` with no cursor advance, new change or snapshot reload. Any of those or a false flag ends the episode. Incidents stays Live on successful reads and continues its 10-second safety pull because every reply has current rows and counts. |
| Access refused on either view or a member read | Invalidate both controllers and their stream, timers and in-flight generations; erase data and put focus on the access heading. Only a manual retry may start a fresh read. |
| Cursor malformed, invalidated after restart, or ahead of watermark | Refuse without partial state. The console takes a fresh snapshot; old results cannot be applied after its generation changes. |
| Member continuation stale or over work budget | Rebase once; if no coherent page can be fetched, leave prior results and the approved retry/collapse controls. Authoritative totals and status remain independent of expansion paging. |
| Unexpected SQL/driver error | Return a fixed, typed failure without a query, supplied values or SQL details. Avoid session data logging on these methods; operational logs record only a fixed failure class. Do not read private `incident_notes` or operator receipts in a console request. |

## Resource Bounds (FULL)

| Work | Bound and behavior |
|---|---|
| Window and feed | 500 window IDs, at most 1,000 scanned ledger entries per request (200 in the browser), one current projection per distinct changed ID. Reuse rows shared by the window and page. Compute category counts and ordering in PostgreSQL. The browser requests one coalesced refresh per 500 ms wake interval plus its 10-second safety pull. It does not drain a backlog through repeated full-window reads. |
| Member reads and related IDs | 50 then up to 200 rows, one extra key to detect more; at most 200 targeted IDs per refresh or 10,000 excluded IDs for a rebase. Fetch summaries after keyset selection. Find links in both directions through predecessor and successor indexes and read provenance to distinguish a move from a prior manual link. Cap a detail response at 16,384 relation references using a limit plus one; return a sanitized page error rather than silently truncate. |
| Read resources | At most two incident DB reads per API process without a server wait queue. A two-second request budget covers pool entry and SQL. Use server statement and idle-in-transaction limits within that budget, and no new SQL after cancellation. One incident RPC is in flight per browser: coalesce a pending list pull, give a requested member page the next turn after a due list read, and refresh already loaded rows only after those. A busy read retries promptly without clearing data. No writer row locks, remote I/O or database snapshots spanning browser actions. |
| Browser data | One current and one shown window, referenced by keys rather than copied per change. Keep at most one staged member page and a bounded tail per open panel. Member rows already requested by the reader are retained only for an open panel, rendered lazily and freed on collapse, access denial or navigation out of the app. The source record needs at most one entry per distinct encountered ID and holds no alert or incident data. No background prefetch of incident history. |
| Retained scale | Counts scan incident history and ended ordering probes the ledger for the eligible ended rows. Sorting a member page can visit the selected incident's memberships, not another incident's history. Use the same deadline at 100,000 and prove an exact first load succeeds during writes. That is the tested ceiling until M10 once the final benchmark passes; above it a read can fail within the budget. Retention stays M10 work. |

### Planning measurements

The isolated PostgreSQL 16 query probe used the incident, membership and activity table definitions, 10,000 incidents, 60,000 memberships including 10,000 in one incident, and about 140,000 activity rows. Individual elapsed times were 1.98 ms for the four exact counts and 0.74 ms for 10,000 member rows. A last-visible lookup took 10.21 ms with only the initial activity indexes and 0.05 ms with the covering index; that isolated fixture did not include `activity_entity_idx`. Top-500 selection and hydration took 40.45 ms with the indexed ledger lookup versus 17.46 ms with a copied timestamp. Sorting and hydrating 201 hot member rows took 4.35 ms with the membership primary key and 0.34 ms with an additional order index. These are single isolated SQL samples. Do not add a member sort index before measuring the cost of writing it.

The second probe used a disposable checkout, the real Alertmanager intake, two correlation workers and the embedded PostgreSQL from the existing COR-6 harness. Each case offered two 20-alert receipts every 240 ms for 250 waves, with a subscription and 10,000 retained synthetic incident rows. The read variants offered one transaction every 250 ms, each capturing xmin and four counts, hydrating 500 rows including membership totals, then reading 201 rows of the hot group. The computed variant used the ledger index; the stored variant used a prototype timestamp set by a trigger and an ended-only index. Neither prototype entered the branch.

| Case | Run elapsed through drain | Drain after final acceptance | Accepted and correlated | Read count / missed offers | Begin and counts p95 | Top-500 hydration p95 | Members p95 |
|---|---:|---:|---:|---:|---:|---:|---:|
| No reads | 60.014 s | 111.2 ms | 10,000 / 10,000 | — | — | — | — |
| Computed last change | 59.882 s | 108.9 ms | 10,000 / 10,000 | 236 / 3 | 14.8 ms | 184.8 ms | 10.9 ms |
| Stored last change | 59.878 s | 101.0 ms | 10,000 / 10,000 | 228 / 11 | 7.7 ms | 227.4 ms | 12.4 ms |

All three committed 500 receipts, 10,000 hot memberships, one crossing and 10,001 verified output intents. No refusals, charged retries, deadlocks or unfinished receipts were reported. The control's elapsed time includes the drain after the last offer at 59.797 seconds. Neither read run raised elapsed correlation time in this experiment; the computed and stored runs were 132 ms and 135 ms shorter than control. A single run per case with host variation cannot attribute that difference or prove zero CPU cost. The measured groups still serialized; there was no new console writer lock. Select computed because it met this workload, had the lower concurrent p95 for top-500 hydration, and needs neither a copied timestamp nor a backfill.

A separate unloaded PostgreSQL 16 query probe seeded 100,000 retained incidents and 300,000 incident entries, three per retained incident. Exact counts took 14.0 ms; forced ended-only top-500 selection took 85.0 ms. That did not exercise generated replies or correlation. A one-million-incident fixture exhausted its disposable 1,800 MiB volume before producing a query plan. It does not establish a timing result or a support ceiling.

Before the PR, run the three benchmark cases on the same machine and input outside CI: `4bd68004` without readers, the new server without readers, and the new server serving generated console replies during correlation. Run at least three rounds of all three cases, rotating the order in each round and resetting the case data. Seed 10,000 retained incidents with at least three history entries each and several distinct opening snapshots in the window. Exercise first snapshots, steady feed, member pages through new joins, rebases, relationships and loaded-row refresh. Record calls, query plans, buffers, reply bytes, end-to-end p50 and p95 per read type, and offer, acceptance and drain times separately. Keep the COR-6 crossing and output checks. Use D9's median comparison for both new-server cases and D8's per-read limit. Require no refused or unfinished alerts and zero charged retries in every run.

For the 100,000 pass/fail case, seed enough crossed ended incidents and fewer than 500 crossed open incidents so the first read must rank ended history. Start the generated snapshot RPC while the two real correlation workers are processing the hot group, and verify overlap from receipt and commit events. The case fails if the fresh client gets no exact 500-row snapshot with same-view totals and cursor within the read budget, or the workload fails its correctness checks. The unloaded planning probe is not a pass. Do not claim a one-million-incident guarantee.

A miss requires correcting reader work or reviewing the design, not reducing the alert-input limit or returning approximate counts. Timing belongs in the opt-in benchmark, not in correctness assertions on CI.

## Flow & State Gaps (FULL)

- **Commit order:** version-order the current rows and serialize list response application. Do not page from the largest committed sequence or move the cursor past withheld activity. A reconnect, a rejected cursor or an already large incident backlog selects the normal snapshot from a new watermark. Apply the recovered current window as one batch, with no intervening alert or member reads overwriting it.
- **Eviction and re-entry:** maintain current canonical IDs separately from the reader's accepted placements. A held row's latest status may differ from its visual section. A non-expanded eviction disappears on applying changes; an expanded eviction freezes immediately, retains its place until collapse, and is excluded from window counts and navigation targets. A re-entry rejoins by ID without duplicating the pinned row. A displaced incident cannot be reported as a new threshold crossing merely because the limit refills.
- **Busy state:** scrolled, any incident expanded, a row focused, text selected, or a pointer that moved in the last five seconds. Coalesce to the latest desired order and compare IDs, rather than enqueueing moves. “New” persists until a later structural batch and at least 60 seconds; apply focus only for deliberate navigation or a removed target.
- **Member revisions:** authorize every read. Tie response acceptance to the incident's current expansion generation. A collapse, eviction, replacement or denial cancels or supersedes in-flight work. If the member sort changed while loading a batch, do not append guessed keysets. Track loaded IDs, keep initial order and rebase against current rows. No server transaction spans a click or window of reader attention.
- **Time and tests:** use one injected UTC clock through every writer, page/read clock, safety pull, retention and expiry that participates in a correctness test; use controllable durations for retry, focus quiet period and announcements. Independent connections and barriers establish order; elapsed wall time is a generous hang guard only. Tests read fixtures or shipped files, never prose or private design materials.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Consequence or evidence that would change the choice |
|---|---|---|
| Indexed visible effect and reopen evidence | Yes | The existing entity index alone can visit an incident's full activity history. Bound latest visible and reopen probes and include both in the final benchmark. |
| Short MVCC view, safe cursor and member version | Yes | Separate reads can disagree on counts or show half a move; an old sort anchor otherwise silently loses a member. |
| Additional persistent exact facts, no legacy fill | Yes | Older resolve times and exact move targets disappear from state the current writer keeps; do not create false history. |
| Global counters, writer-side last-change field, dedicated sort index for members | No | The measured hot workload did not need these writes. Revisit only against measured read and write plans at larger retained sizes. |
| Bounded request admission and cancellation | Yes | Multiple slow console sessions can contend for database connections and hold MVCC snapshots. Reject before queue growth. |
| Durable read copies, realtime push of rows or new config scope | No | Existing wake-ups and current reads suffice. No new server-owned state per console session. |
| Cache parsed opening rules across reads | No initially | Read immutable, bounded correlation sections keyed by distinct opening snapshot in one request. A bounded cache is justified only if final projection measurements show repeated parsing dominates. |

## Risks / Trade-offs

- The concurrent planning measurements used 10,000 retained incidents. The unloaded query probe reached 100,000. Reproduce the load with final query and transport work, record `EXPLAIN (ANALYZE, BUFFERS)`, and report timeouts rather than returning partial or estimated counts. Very large, unretained history can still exceed the work budget.
- The general alert feed retains its existing metadata contract. Incident reads and UI must neither read nor render note text or infer note changes from a version jump. Check real serialized RPCs, both logs and subscriber copies with distinct canary values.
- The SQL-owned additions use a forward schema step with all writers stopped and no mixed versions. Bump the existing pending-row processor fence (`correlia_server/schema/0024_incident_pipeline.sql:13-23`, `correlia_server/lib/src/pipeline/pipeline.dart:500-506`) and extend the deferred operator receipt commit check (`correlia_server/schema/0025_incident_operator.sql:44-59`) to reject a new mutation without the current operator writer marker. This prevents a restarted old writer from silently creating unversioned new history; it does not replace the stopped-writer upgrade. Do not add a per-member trigger or backfill older data.
- Flutter semantics, keyboard focus, sticky rows and text scaling must be verified in the real browser as well as widgets. Use synthetic Alertmanager traffic through the real API and PostgreSQL for screenshots at 1,440 and 390 px in both themes, plus 820 px and the intermediate column breakpoints; cover expanded, partial, hidden, frozen and error states. Compare private mockups locally, record outcomes and any approved differences without copying private files or paths into the repo.

## ADRs

- **In force:** 0003 for the Flutter console and accessibility. D34's M3 boundary takes precedence here: incident rows expand in place and the incident list adds no search. Alerts retains its current filter and source links. 0017 defines authoritative state and the xmin feed; 0024 defines source identity and the default namespace; 0035 keeps machine operations separate; 0037 and 0039 govern opening policy, thresholds, cap, membership and lifecycle; 0040 governs atomic correlation and writer resource limits; 0042 governs operator moves, attribution, private notes and messages.
- **During apply:** ADR 0043 records prospective member/reopen facts, clock meanings and continued single writer ownership without changing automatic correlation. Update the in-force index and the SQL-owned schema notes in `openspec/architecture.md`. Update `docs/console-feed.md` to document the local read limits, coherent counts, versioned paging, held-back reporting and privacy boundary.

## Open Questions

None. M4 owns authorization and actions. M10 owns incident retention and larger-store planning.
