# Contract sweep

The test map in `tasks.md` covers 28 change-feed and 39 operator-console
scenarios and the two carried Alerts recovery scenarios. Each named case
ran in the selected database, process, unit or Flutter test files: 27
database tests, eight process tests, one projection unit test and 94
Flutter tests passed. The scoped analyzer reported no errors. Checks
compare scenario IDs and named tests in the map; test code does not read
the spec.

## Mutation checks

Each mutation ran on its own in a disposable copy. The working branch
kept the reviewed implementation. The load checks changed copies of the
measured results, not the recorded observations.

| Decision | Change in the disposable copy | Failing assertion |
| --- | --- | --- |
| S1 local reads only | Classify an actual test endpoint request as production | CF1 expected HTTP 200 on the permitted local request, got 400 |
| S2 show grouping values | Omit the stored grouping value but keep its field name | UI15 cannot find `labels.host = host-1` |
| S3 open-first window | Reduce the window from 500 to 499 | CF4 rejects the ordered window missing one row |
| S4 no notes | Include `note_added` in visible feed effects | CF12 sees three effects instead of the two links |
| D1 rejoin with a fresh window | Reuse the old feed cursor after disconnect if a window is retained | UI25 reports `live` in place of `catchingUp` |
| D2 visible chronology | Order the ledger by its timestamp instead of the incident version | CF12 sees the older effect's later recorded times, rather than the newest effects |
| D3 known observed facts | Save opening time as the prior resolve time | Reopen history expects `1794268840`, gets `1794268800` |
| D4 reorder and cohort | Ignore the member reorder invalidation | CF15 returns a page instead of `stale_member_page` |
| D5 definition comparison | Mark equal definitions as edited | CF7 expects `unchanged`, gets `edited` |
| D6 tab state | Key the view stack by the selected tab | UI1 restores offset `0` in place of `390` |
| D7 read-only admission | Start the admitted transaction in read-write mode | CF25 finds two read-write transactions instead of two read-only ones |
| D8 read acceptance | Use p95 300,001 µs, no overlapping writer at 100,000, or a failed first load | The evaluator rejects all three result sets |
| D9 drain acceptance | Move the reader median 1,000,001 µs above main or add a charged retry | The evaluator rejects both result sets |
| D10 source identity | Discard the same-ending ID collision | UI36 cannot find the second ID's full accessible label |
| D10 reading position | Let expanded member rows reflow without restoring the same row | UI36 expects member offset 173 px, gets 446 px |
| D11 look-alike rows | Omit labels even when the displayed namespaces differ | UI37 expects `source ending 38c6ab27` in the row name; it is absent |
| D11 reading position | Apply a new look-alike row and its labels without restoring the visible member | UI37 expects 152 px, gets 192 px |
| D11 admission scope | Use the unqualified sentence for an incident open to new alerts | UI38 cannot find the separate source and named-namespace sentences |
| D11 shared ID record | Ignore namespaces carried in a feed update outside the visible window | UI39 cannot find the collided ID in full on Alerts |
| D11 split labels | Include split-off incidents in the folded comparison | UI37 finds a source label on the parent before a qualifying look-alike arrives |
| D11 label placement | Reserve no room for the values | UI37 finds the source label at the same height as the values at 1,440 px, where it must be below |
| D11 short values | Always reserve 80 px, even for shorter values | UI37 sees the short label 20 px below `a = b` at 1,510 px instead of on the same line |
| Folded breakpoint | Restore the 1,240 px row breakpoint | UI29 finds no “Opened, changed” header at 1,240 px |
| Large incident counts | Restore the one-line ellipsis for count text | UI29 detects that “10,000 of 10,000 firing” is cut at 1,001 px |
| Older observations | Use only the clock for an observation on the previous local day | UI29 finds no status with the resolve date even though the cutoff is today |
| D11 inherited grouping | Use the ordinary rule opening for a split | UI38 cannot find “This incident keeps the grouping of incident 3” |
| D11 merge direction | Qualify outgoing merges instead of incoming ones | UI38 misses “except those merged in” for the receiver and finds it on the wrong side |
| D11 Related refresh | Update Related without restoring the visible member | UI38 expects 206 px, gets 310 px |
| Status reference order | Let the age-limit link follow the sentence suffix in the accessibility tree | UI12 reads “opened for them” before “Incident 4” |
| Split reference placement | Repeat an open split origin under Related | UI12 finds two links where it expects one |
| Current severity marks | Suppress peak bars when no member fires | UI9 finds no bars beside None at 390 or 1,440 px |
| Compact headers and status | Use the combined “Severity now / peak” heading and let “Merged into 1038” wrap in the narrow status cell | UI29 misses “Severity now” at 700 px and detects a second status line at 1,439 px |
| Departed severity marks | Keep the firing color after a member leaves | UI19 sees warning color on the cleared member |
| Tab traversal | Restore a closed-loop scope around each tab's contents | UI30 cannot return from an incident row to the tab bar |
| Incident tab stop | Keep the list entry point in traversal while a descendant has focus | UI30 cannot move backward from a row to the tab bar |
| Apply held order | Omit the reading anchor when applying an update | UI7 sees the reading row move from 158 px to 207 px |
| Member page focus | Skip the focus request for the first new member | UI16 does not find Alert 51 under the focused node |
| Live-region batching | Never publish the pending announcement | UI31 still sees the initial announcement after the 10-second timer |
| Held-back Alerts | Measure silence since the first held-back reply instead of time covered by successful reads | UI26 sees the held-back notice after only one successful reply |
| Folded incident window | Mount all collapsed rows regardless of the viewport | UI30 counts all 500 row widgets; only the cache, requested focus and reading anchor may mount |
| Expanded panel keyboard focus | Collapse the last focused row instead of the panel handling Escape | With two details open, UI30 closes the wrong one |
| Update during a member refresh | Continue the current sweep without scheduling another | A second incident change leaves the first 200 members and Related stale until the safety pull |
| Below-threshold relation | Replace the rest of the sentence with the threshold note | UI12 loses the recorded split action and time |
| Access refusal | Use autofocus instead of requesting focus after replacing the view | UI27 leaves keyboard focus away from the access heading when a tab, incident row, Show changes or the Alerts filter had focus |
| Frozen incident order | Reinsert frozen rows at their old index without respecting the section boundary | UI8 Down skips a frozen open row or visits a frozen ended row before the remaining open rows |
| Repeated announcements | Keep one live-region node and suppress an identical message across episodes | UI31 sees the same semantic announcement after the next delayed episode |
| Reconnect status | Enter catch-up when starting a request without transport evidence | UI25 sees catch-up on both tabs while the retry is pending and still offline |
| Wake-up during Alerts catch-up | Drop a wake-up until the catch-up read returns | UI25 misses the alert committed after that read took its view |
| Server-error retry | Re-enter catch-up before every recovery snapshot | UI28 sees a new catch-up transition on a safety retry after a confirmed server error |
| Filtered or omitted counts | Keep using the unfiltered Alerts count or pluralize every omitted count | UI2 reports more alerts shown than match, and UI5 misstates single or open-only omissions |

Two browser problems each produced a failing test before the fix:
UI29 found a wrapped grouping value ending 8 px below its folded
row. The pinned row now uses its actual height. The font assertion
expected `Atkinson Hyperlegible Next` but got no family on Alerts
body text. It now checks the rendered body and header styles for both
lists and the member table. The corrected captures are in `real-console.md`.

## Cross-checks

- ADR 0003: the Flutter web console still uses the generated client,
  selectable text, semantics, its own Alerts search and ordinary source
  links. Opening an incident in place adds no endpoint that mutates it.
- ADR 0017: authoritative alert state, relational memberships and the
  watermark are unchanged. A read owns both the incident window and its
  totals. A reconnect uses a fresh window. Member identity does not depend
  on retaining the alert or its events.
- ADR 0035: the read endpoints are separate from protected queue operations.
  The coordinated offline upgrade does not drain accepted work, change the
  retention policy or scan delivery payloads.
- ADR 0039: the console shows the stored current and peak severity. It
  compares rule definitions rather than config snapshot IDs; editing,
  removing or restoring a rule changes the explanation, not the pinned
  opening policy or writer behavior.
- ADR 0024: a source without an explicit namespace uses its UUID. With
  `across_namespaces` off, identical displayed labels in different
  namespaces are different groups. The real fixture confirmed this:
  incidents 1 and 93 had the same tenant, rule and published snapshot,
  but their source UUIDs were distinct stored namespaces.
- ADR 0042: action locks and idempotent receipts remain in the operator
  transaction. Read-only console endpoints expose no note text and do not
  add a remote path or an operator mutation. Notes still update operator
  history but do not move Last change.
- ADR 0043: only newly known observations or actions supply exact facts.
  There is no reconstruction. The old processor and receipt writers are
  refused after cutover. Group values remain within local console reads;
  access denial clears both browser views, and correlation does not wait on
  the read budget.
- `docs/console-feed.md` describes the same cursor limits, member cohorts,
  deadline, data lifetime and held-back behavior as the RPCs and both views.
