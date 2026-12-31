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

Without a status, severity, text or opening restriction the console SHALL show separate, noninteractive lines for open and resolved groups that never crossed their thresholds. A group closed by hand or merged before reaching its threshold SHALL appear in neither count. The console SHALL place the lines in the matching sections, or below an empty list in open-then-resolved order. Hide both lines under any restriction, including in speech. Order is not a restriction.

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

### Requirement: Operate the incident controls at every width

The console SHALL put status, severity and open order on their own line above the list. Show them directly from 680 effective list pixels and behind Filters below that. Keep keyboard, touch and speech access in both themes through 200 percent text. Navigation counts all readable crossed open incidents. Included sections count all matches, even beyond the window.

#### Scenario: IQ11 Choices and clear
- **WHEN** a reader chooses Open only, Error and above and Newest first with four readable open incidents, two of which match, then clears both restrictions
- **THEN** navigation says four open and the summary says "Filtered: 2 of 4 open". No ended section or threshold lines appear. Clear filters restores four and both applicable threshold lines without changing order. Selecting the default order restores the bare address
- **AND** the Severity menu explains current versus peak and says "Unknown counts as below warning." A severity restriction adds "matched by peak severity" to the ended heading, including when a critical match now says None
- **AND** `st=ended&severity=critical&sort=new` has no open section or order button. It explains the fixed latest-change order and keeps newest for when open incidents return

#### Scenario: IQ12 No match or too many
- **WHEN** Critical only leaves neither status with a match, or Ended only and Critical only leave no ended match
- **THEN** "No incident matches the filters" appears with both unfiltered readable totals and Clear filters. The heading is announced without moving focus from the choice
- **AND** with 501 open and 12 ended matches the warning replaces the filtered summary and gives 500 of 513, one open and 12 ended missing. The final line says "1 open and 12 resolved and closed incidents that match are not shown." With 499 open and two ended it says "1 older resolved or closed incident that matches is not shown." With 501 open only it says "1 open incident that matches is not shown."

#### Scenario: IQ13 Fold and use a menu
- **WHEN** a reader at 1440, 1400, 1217, 901, 760, 390 and 320 px operates each choice in light and dark with normal and doubled text
- **THEN** 679 effective list pixels shows Filters and 680 shows direct controls. At 901 normal window pixels the 685-pixel list has direct controls and phone rows. Rows alone change at 760 list pixels. At doubled text only 1440 and 1400 among these windows show direct controls. No text clips or needs sideways scrolling
- **AND** the disclosure names choices and counts restrictions behind it, not visible search text or order. It stays open after a choice. Crossing the fold closes a menu and focuses its matching button or the closed disclosure. Clear returns focus to Status or the closed Filters button
- **AND** Tab reaches Filters and order before the list. Enter, Space or Down opens at the selection. Arrows, Home and End move. Enter or Space commits once. Escape returns focus and Tab moves on. Escape also closes Filters. Speech gives the menu note, value, selection and expanded state. Row keys stay local

## ADDED Requirements

### Requirement: Submit a search or range without sending drafts

The console SHALL keep Search visible and apply text on Search or Enter. Apply both opening bounds together on Apply or Enter in either field. While Search has focus show and speak the warning about browser history and shared links before typing. Menus commit immediately against applied criteria. Keep drafts visibly distinct from active choices. Clear filters removes restrictions and drafts, keeping order. Never run a partial query.

#### Scenario: SG12 Draft, submit and clear
- **WHEN** a reader types db over disk, changes severity, submits text, applies two dates, clears the search alone and then clears filters
- **THEN** typing makes no request or history step. Mark the relevant submit button. Where a status line exists, prefix it with what is pending and what still applies. Keep Show changes usable. Announce the transition once, even offline. On first-read Error only the solid button marks the draft. The menu uses disk and preserves the marked draft. Search applies db without unsubmitted times. Apply uses the committed text. Clear search (x) immediately removes applied and draft text only. Deleting the letters by hand still needs submission. Remove times immediately clears both bounds only. Clear filters also discards drafts and retains order
- **AND** typing text or times neither starts nor cancels a wake or busy wait. Applying changed text or times cancels either wait and requests the latest snapshot at once under SR4, behind any running call and only once connected and checked
- **AND** each real change closes panels, starts at the top and follows IQ15 once. A no-op submit normalizes the draft only. Back, Forward and leaving Incidents discard unsent edits and restore only committed values. A live answer never rewrites an edit

#### Scenario: SG13 Local time and correction
- **WHEN** a reader in Europe/Berlin types 14:05 on 30 December 2026, enters a skipped or repeated local time, or pastes an absolute instant
- **THEN** a time alone means today. Show the date on blur, the offset beside each field and the applied range on its button. From includes 13:05Z. Before excludes its instant. Empty fields leave that side unbounded. Preserve untouched instants and up to nine fractional digits
- **AND** reject local 2026-03-29 02:30 with the skipped interval. Give dates for gap boundaries across midnight. With no offset transition use the ordinary date error. Pasted 2026-03-29T02:30:00+01:00 becomes 03:30. Accept a valid foreign offset even in December. For local 2026-10-25 02:30 in either field require a choice of first (00:30Z) or second (01:30Z). Never guess
- **AND** invalid text, an impossible date, malformed offset, excess precision, missing choice or equal or reversed range leaves the prior address and view untouched. Reveal and focus the first bad field. Give the error and correction visually and in speech. For a bad range say "Before must be later than From." Allow keyboard correction

#### Scenario: SG14 A broken time link
- **WHEN** a signed-out reader opens a structurally valid link with an invalid time or range on a phone and signs in
- **THEN** keep the address and other criteria. Show "This link has a wrong opening time" and the correction instructions. Open Filters and the time fields, focus the first error and disable unrelated choices. Keep correction, Apply, Clear filters and Show all incidents available. A closed disclosure says "Correct the opening time". Use the Alerts connection with no incident answer, count or read until correction or explicit reset
- **AND** Back returns to the error once. Structural errors take priority under IQ6.

### Requirement: Explain search results at every width

The console SHALL place Search and the opening-time button on one new line above the existing choices in direct mode. In folded mode keep Search outside Filters and open the time fields inside it. Explain a summary-only hit without loading member pages. Preserve the existing busy, connection, selection, focus and access rules when a match changes.

#### Scenario: SG15 Operate the controls
- **WHEN** a reader uses keyboard, touch and speech at the IQ13 widths and 680 px in both themes and scales
- **THEN** the disclosure counts status, severity and one range, never order or the visible text. Open only, Error and above, full, a range and Newest first give "Filters, 3 set". Name the applied choices behind it. The time box opens under its button in direct mode. Provide the full applied range even when the button must shorten
- **AND** keep editing keys local. Tab reaches each action and then one list stop. Escape closes the innermost box without discarding drafts and returns focus. Preserve focus and reading order across folds. Speak each field with its help or error and each repeated-time choice under its question

#### Scenario: SG16 Reasons and changing matches
- **WHEN** an incident matches only a current or departed summary, then a summary changes at equal incident version during selection or expansion
- **THEN** show and speak "Found in a current alert" or "Found in a past alert" under the rule even before expansion. A direct hit has no such line. Refresh reasons and totals now. Preserve held positions, anchors, frozen expansions, re-entry and collapse under IQ16. Keep IQ12 empty and partial answers, including both omission counts

#### Scenario: SG18 Busy, offline and lost access
- **WHEN** a search gets busy, loses transport, changes offline and recovers during an identity check, then loses a grant or signs out with a late reply pending
- **THEN** busy keeps loading or the same stale result and retries under UI33 and SR5, not Error. A timeout or current typed validation rejection uses UI28. A rejected first read shows Error without another query's rows. Try now and the ordinary automatic retry use the same criteria. Preserve IQ15 phases and badge. Offline shows the last success only for unchanged criteria. An offline choice changes the address but cannot start a read before identity succeeds. Resume only the latest query under IQ17
- **AND** a changed stamp discards both lists, reasons, drafts, selections and announcements before replacement. Reapply the same address for current rights. Refusal clears both until Try again. Sign-out on Incidents shows the form at that address without results. Returning from Alerts cannot restore another session's hidden address. A stale response changes nothing
