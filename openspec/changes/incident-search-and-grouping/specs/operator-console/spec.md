## MODIFIED Requirements

### Requirement: Navigate between live read-only console lists

For a confirmed person the console SHALL open Incidents at `/` and `/incidents` and Alerts at `/alerts`. With a valid address both lists SHALL stay live while either list is hidden. Incidents SHALL expand in place and expose no incident mutation, notes or settings.

#### Scenario: UI1 switch tabs and return to the same place
- **WHEN** a reader opens an incident, pages its alerts, scrolls, uses Alerts and returns by navigation or browser history
- **THEN** the browser title and path identify the selected list, the original scroll and member pages remain, and keyboard focus stays on the selected navigation item or the closed menu button until the reader returns to the list
- **AND** both lists have continued to receive changes; any structural incident change that would disturb the reader waits as if they were still there

#### Scenario: UI2 direct navigation and the existing alert list
- **WHEN** a reader opens or reloads `/`, `/incidents` or `/alerts`, or enters a summary, source or severity value in the existing Alerts filter
- **THEN** the first two paths open Incidents and the third opens Alerts. The Alerts filter sits above the status line after the first successful read. Alerts keeps its filtered live rows, partial count, time fields, selection and source link. Neither list adds an incident action
- **AND** with a filter, the Alerts bar reports loaded matches, for example “1 of 2 loaded alerts matches the filter.” A partial list also gives the full firing total, separate from the loaded match count. Without a filter the bar keeps its firing-alert count.

### Requirement: Show hidden groups without changing list navigation

Without a status, severity, text or opening restriction the console SHALL show separate, noninteractive lines for open and resolved groups that never crossed their thresholds. A group closed by hand or merged before reaching its threshold SHALL appear in neither count. The console SHALL place the lines in the matching sections, or below an empty list in open-then-resolved order. Hide both lines under any restriction, including in speech. Order and grouping are not restrictions.

#### Scenario: UI21 hidden counts have their own placement and grammar
- **WHEN** either hidden count is zero, one or several, including no listed open rows, no listed ended rows, an empty list with or without rules, and a partial ended list
- **THEN** zero hides the line, singular and plural read correctly, “more” appears only when that section has shown rows, the older-incidents line precedes the resolved hidden line, and neither line takes focus or responds to navigation

#### Scenario: UI22 an uncrossed group becomes listed
- **WHEN** one of several or the last open hidden groups crosses while the reader is busy
- **THEN** displayed counts and existing line text update, a zero line says “No more groups are below their rule's threshold.” while held, and the new incident joins at its sorted position with “New” when changes are applied
- **AND** the changed line is highlighted without taking focus

#### Scenario: UI23 first appearance and last removal respect the reader
- **WHEN** the first open hidden line would appear while busy or a displayed hidden line falls to zero without another move
- **THEN** the debut of the open line offers “Show changes,” but a held removal alone shows no banner and waits until idle; a new resolved hidden line can appear immediately at the end

#### Scenario: UI24 resolve and reopen transfer both numbers together
- **WHEN** a hidden group resolves or reopens while the reader is busy, including a transfer from one to zero on either side
- **THEN** both new counts appear in one update, no listed count changes, a retained zero line loses its number without moving the reader, and “Show changes” only appears if another structural change requires it

## ADDED Requirements

### Requirement: Submit a search or range without sending drafts

The console SHALL keep Search visible and apply text on Search or Enter. Apply both opening bounds together on Apply or Enter in either field. Warn that search text appears in links and browser history. Menus commit immediately against applied criteria. Keep drafts visibly distinct from active choices. Clear filters removes restrictions and drafts, keeping order and grouping. Never run a partial query.

#### Scenario: SG12 Draft, submit and clear
- **WHEN** a reader types db over disk, changes severity, submits text, applies two dates, clears the search alone and then clears filters
- **THEN** typing makes no request or history step. The menu uses disk and preserves the marked draft. Search applies db without unsubmitted times. Apply uses the committed text. Clearing and submitting Search removes only q. Clear filters also discards drafts and retains order and group
- **AND** each real change closes panels, starts at the top and follows IQ15 once. A no-op submit normalizes the draft only. Back, Forward and leaving Incidents discard unsent edits and restore only committed values. A live answer never rewrites an edit

#### Scenario: SG13 Local time and correction
- **WHEN** a reader whose zone is Europe/Berlin opens a link starting at 2026-12-30T13:10:00Z, enters a skipped time or chooses either occurrence of 02:30 on 25 October 2026
- **THEN** show 14:10:00 with +01:00 for December. Reject 29 March 2026 at 02:30 with either local offset. Accept October +02:00 and +01:00 as 00:30Z and 01:30Z respectively. Share the same instants with other zones and preserve fractional seconds through edits
- **AND** an impossible date, absent offset, bad offset, equal or reversed range or invalid text leaves the prior address and view untouched. Reveal and focus the first bad field and give its name, error and correction in speech and text. A rejected range names Until. Correction works without clicking

#### Scenario: SG14 A broken time link
- **WHEN** a signed-out reader opens a structurally valid link with an invalid time or range on a phone and signs in
- **THEN** retain the received address and other criteria. Open Filters at the named field. Show no incident answer, count or controls that could silently drop the error. Use the Alerts connection and start no incident read until explicit correction or reset. Back returns to the error once. A structural error still follows IQ6
- **AND** a current server field rejection names and focuses the same control and stops retries. Obsolete errors never reopen it

### Requirement: Read grouped live results at every width

The console SHALL keep the approved frame, row facts and control fold. Offer grouping with open order and hide both for Ended only without dropping them. Show named, noninteractive open group headings with full counts. Explain a summary-only hit without loading member pages. Preserve the existing busy, connection, selection, focus and access rules when a match, group or count changes.

#### Scenario: SG15 Operate the controls
- **WHEN** a reader uses keyboard, touch and speech at 1440, 1400, 1217, 901, 760, 680, 390 and 320 px at normal and double text in both themes
- **THEN** Search stays outside Filters. Group and range follow the 680 effective list pixel fold. The disclosure counts applied restrictions including text and one range, never order or grouping. It names active choices. No clipped label, inaccessible action or sideways page scroll occurs
- **AND** menus follow IQ13. Fields retain editing keys. Tab reaches each action and then one list stop. Escape closes the innermost open control. Ring, reading order, error and expanded state survive resizing. Row navigation skips headings and speaks the group, count and match reason with row facts. Enter and Space still toggle a row

#### Scenario: SG16 Empty and partial groups
- **WHEN** an incident matches only a current or departed summary, then the search has no matches, then SG6 applies
- **THEN** show and speak "Matched a current alert summary" or "Matched a past alert summary" on the row even before expansion. With no matches use IQ12 and no groups. With SG6 show full counts, the exact IQ12 omissions at both ends and "Some groups may be missing." beside the limit notice
- **AND** do not add that warning for ended omissions alone or when grouping is off. Keep the final omissions when waiting or disconnected. Group alone keeps both applicable threshold lines

#### Scenario: SG17 Groups change while reading
- **WHEN** a busy reader sees a new match, a departure, a change of owner with unchanged rank and a change of first group, then accepts changes or becomes idle
- **THEN** update row facts and section totals now. Hold positions and group boundaries together, mark old group counts as previous while placement differs and count a changed group assignment as a move even at unchanged rank. Count each moving incident once. Apply the latest groups in one step with the surviving focus and anchor
- **AND** a departed expansion freezes under its old heading with its last read time and IQ16 explanation, never as a match or link target. A heading kept only for a frozen row reports no current rows shown, not a false zero for all history. Collapse removes it. Re-entry refreshes it. None changes the address

#### Scenario: SG18 Busy, offline and lost access
- **WHEN** a search gets busy, loses transport, changes offline and recovers during an identity check, then loses a grant or signs out with a late reply pending
- **THEN** busy keeps loading or the same stale result and retries under UI33, not Error. A timeout uses UI28. Preserve IQ15 phases and badge. Offline shows the last success only for unchanged criteria. An offline choice changes the address but cannot start a read before identity succeeds. Resume only the latest query under IQ17
- **AND** a changed stamp discards both lists, reasons, headings, drafts, selections and announcements before replacement. Reapply the same address for current rights. Refusal clears both until Try again. Sign-out on Incidents shows the form at that address without results. Returning from Alerts cannot restore another session's hidden address. A stale response changes nothing
