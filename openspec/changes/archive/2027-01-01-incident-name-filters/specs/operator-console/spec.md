## MODIFIED Requirements

### Requirement: Explain search results at every width

The console SHALL place Search and the opening-time button on one new line above the existing choices in direct mode. In folded mode keep Search outside Filters and open the time fields inside it. Explain a summary-only hit without loading member pages. Preserve the existing busy, connection, selection, focus and access rules when a match changes.

#### Scenario: SG15 Operate the controls
- **WHEN** a reader uses keyboard, touch and speech at the IQ13 widths and 680 px in both themes and scales
- **THEN** the disclosure counts status, severity, one range and each chosen name, never order, group or the visible text. Open only, Error and above, full, a range and Newest first give "Filters, 3 set". Name the applied choices behind it. The time box opens under its button in direct mode. Provide the full applied range even when the button must shorten
- **AND** keep editing keys local. Tab reaches each action and then one list stop. Escape closes the innermost box without discarding drafts and returns focus. Preserve focus and reading order across folds. Speak each field with its help or error and each repeated-time choice under its question

#### Scenario: SG16 Reasons and changing matches
- **WHEN** an incident matches only a current or departed summary, then a summary changes at equal incident version during selection or expansion
- **THEN** show and speak "Found in a current alert" or "Found in a past alert" under the rule even before expansion. A direct hit has no such line. Refresh reasons and totals now. Preserve held positions, anchors, frozen expansions, re-entry and collapse under IQ16. Keep IQ12 empty and partial answers, including both omission counts

#### Scenario: SG18 Busy, offline and lost access
- **WHEN** a search gets busy, loses transport, changes offline and recovers during an identity check, then loses a grant or signs out with a late reply pending
- **THEN** busy keeps loading or the same stale result and retries under UI33 and SR5, not Error. A timeout or current typed validation rejection uses UI28. A rejected first read shows Error without another query's rows. Try now and the ordinary automatic retry use the same criteria. Preserve IQ15 phases and badge. Offline shows the last success only for unchanged criteria. An offline choice changes the address but cannot start a read before identity succeeds. Resume only the latest query under IQ17
- **AND** a changed stamp discards both lists, reasons, drafts, selections and announcements before replacement. Reapply the same address for current rights. Refusal clears both until Try again. Sign-out on Incidents shows the form at that address without results. Returning from Alerts cannot restore another session's hidden address. A stale response changes nothing

### Requirement: Choose grouping without applying drafts

The console SHALL follow the approved grouping drawing in both themes through 200% text. Put Group beside opening time above Order in direct mode and after Order inside Filters otherwise. Apply changes immediately against committed criteria. Grouping and order are not restrictions. Clear filters keeps both. Ended only hides both choices and retains their values.

#### Scenario: SG12-G Choose and clear
- **WHEN** a reader types db over full, edits a time, chooses By team, then clears filters with Newest first selected
- **THEN** the choice uses full and the prior applied range, preserves both drafts and follows IQ15 once, closing panels and starting at the top. Reselecting adds no read or history. Blur does not change a pasted instant. Clear removes drafts and restrictions and leaves `/incidents?sort=new&group=team`. Grouping alone keeps both applicable below-threshold lines
- **AND** Ended only shows the fixed ended order, no Group or open order choice. Returning to all restores both choices. A wrong time link disables Group until correction or reset
- **AND** Clear leaves Filters open and moves focus to Status. If Filters is closed, focus goes to Filters. With only full and By team at default order, open Filters says "Keeps the group" before Clear and shows no Clear button or note afterwards

#### Scenario: SG15-G Reach the menu across folds
- **WHEN** a reader uses keyboard, touch and speech at 1440, 1400, 1217, 901, 760, 680, 390 and 320 px at normal and double text in both themes
- **THEN** from 680 effective list pixels keep the two existing direct lines and show name choices directly as well. Below that keep Search visible and fold the rest. Open only, Error and above, full, a range, By team and Newest first give "Filters, 3 set". Name the group and order without counting either. Keep the drawn Clear note. Nothing clips or scrolls sideways
- **AND** offer Not grouped, By team, By rule and By owner in order. Speak the value, selection, expanded state and both sentences of the note. Follow IQ13 for opening, movement, commit, Escape, Tab, focus across folds and Clear. A choice leaves the disclosure open. Enter and Space on a row still toggle its details

## ADDED Requirements

### Requirement: Choose one exact name at a time

The console SHALL offer Team, Owner, Rule and Source as drawn in E1. Place them after Severity at 1,136 effective list pixels and above, on their own line from 680 to below 1,136 and inside Filters below 680. Keep Search outside. Follow typing under P2 without submitting a form. Apply only an explicit selection. Keep the menu text separate from the incident search, opening drafts and address.

#### Scenario: NF15 Type and choose
- **WHEN** Sam opens Team, types St, selects Storage, then reselects it
- **THEN** keep Any and the fixed choices available. Offer My teams and No team apart from actual teams and Acknowledged by me and Not acknowledged apart from people. Put No team third after Any team and My teams, with no extra words. A real No team in any capitalization shows its key in the menu, on the button and in the phone summary. Show Network with net and Storage without the redundant storage key. Show a source ID only in place of a missing name. Rows, not menus, mark removed people
- **AND** keep matching suggestions visible while looking for more. Pin an absent selection once below the fixed choices. Choosing closes the menu, follows IQ15 once and keeps Filters open. Reselection only closes the menu. No link warning appears in these menus

#### Scenario: NF16 Read and operate every state
- **WHEN** the reader uses pointer, touch, keyboard and speech at the SG15-G widths, including short windows and 200 percent text
- **THEN** Enter, Space or Down opens the named dialog. Focus the field in direct mode and the chosen option in Filters. Down from the field reaches the first match or, when empty, the first option. Enter in the field moves to the first match and a second Enter chooses it. Up from the first line returns to the field. Arrows, Home and End move among options. Tab traverses the field, Try again if present, options and next control. Reverse Tab reverses this. Leaving closes the menu. Escape and selection return to the button. Crossing the fold closes the menu. Row keys stay local
- **AND** expose full values, visible keys, checked and expanded states, help, status and field errors. Only choices belong inside the list. Keep labels readable on opening without sideways scrolling. Direct buttons shorten the longest names to a common cap at most 320 px with dots and full tooltips. Folded values wrap
- **AND** in all four menus, if fewer than two lines of names would fit, keep the field at the top and scroll everything below it together within the window. Announce the first-50 hint immediately even at the bottom. Otherwise scroll only the names

#### Scenario: NF17 Count and clear
- **WHEN** Sam applies Open only, Error and above, full, 14:05 inclusive to 14:11 exclusive, By team, Newest first, Storage, Alex, disk-pressure and monitor-east
- **THEN** show only 1042, Storage 1, Found in a past alert, Filtered: 1 of 4 open, navigation 4 open and Filters, 7 set. Say "Open only, error and above, opened 14:05 to 14:11, Storage, alex@example.test, disk-pressure, monitor-east, by team, newest first". Shorten names over 24 characters in the closed summary only. Give full values in speech and expanded rows. Count No team once. Hide threshold lines. Use IQ12 and SG16-L when applicable
- **AND** preserve unfinished text and times on a choice. Any clears only its kind. Clear removes all restrictions and drafts, keeping `/incidents?sort=new&group=team` and SG12-G focus. Ended only retains names and hides Group and Order. A bad time link locks names until correction or reset

### Requirement: Keep lists and choices in the same session

The console SHALL isolate each menu visit and typed prefix. Apply only current answers under the active list rights. Never cache suggestions across visits. Reuse existing view replacement, refusal, offline and sign-out rules. Do not let a menu request advance the list, change history, interrupt live checks or apply a draft.

#### Scenario: NF18 Slow, empty or failed lookup
- **WHEN** a menu loads slowly, returns no names, receives busy, times out, is missing on an older server or rejects an overlong input
- **THEN** distinguish loading, narrowing, more than 50, no names, no matches, busy, offline, failure and local input error as drawn. For zz say `Nothing starts with "zz".` in all four menus. Keep fixed choices and the chosen name usable. Offer Try again for busy or failure. No silent retries. Before a link resolves show Chosen team, Chosen person, Chosen rule or Chosen source. Afterwards use Team not available, Person not available, Rule not available or Source not available for absent or hidden IDs alike. Never reflect an unverified identifier

#### Scenario: NF19 Ignore obsolete lookups
- **WHEN** the reader opens a menu and types A, B and A, then closes and reopens it, visits history, goes offline or changes the list while requests are outstanding
- **THEN** request the empty prefix once per online opening. Narrow a complete opening result locally when matching is equivalent. Otherwise request only the newest valid text after 300 ms without edits and after any outstanding request of this visit finishes. Never overlap within a visit or queue across visits. Local and remote capital matching agree. A new visit can start immediately
- **AND** stale success, error and stamp cannot paint, speak, focus, replace rights or change either list. A current different stamp or refusal takes priority over showing suggestions. Keep list wake, busy retry and safety work independent

#### Scenario: NF20 Read through a change
- **WHEN** Marta acknowledges expanded 1039 under Not acknowledged and By team, or the selected team changes name while a menu is open
- **THEN** keep the menu's existing options and focus until another request or dismissal. Refresh the applied label now. Keep the 1039 details frozen under No team without a group count until collapse or return. Count one of four open and two of two ended. Preserve IQ16 and SG17 for collapsed moves and Show changes. The address stays put

#### Scenario: NF21 Rights and recovery
- **WHEN** the browser goes offline, clears one name, reconnects, loses Storage while browsing choices, faces refusal or signs out with a late request pending
- **THEN** discard suggestions offline. Permit removal without lookup. Keep stale data only for the unchanged query. Resume the last address only after the identity check. Clear both lists, labels, selections, drafts, speech and menus on stamp change before reloading. A lost team and unknown key give the same unavailable choice and zero matches. Refusal leaves Try again without data
- **AND** keep the visible address through sign-out and confirmation. Drop any hidden return address across sessions on Alerts. History restores criteria, not menu state or another person's data
