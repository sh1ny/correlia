## MODIFIED Requirements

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

The console SHALL offer Team, Owner, Rule and Source directly from 680 effective list pixels and inside Filters below that. Keep Search outside. Follow the owner-approved E drawing at both scales and in both themes. Every menu offers Any for its own kind. Apply only an explicit selection. Keep the menu search separate from the incident search, opening drafts and address.

#### Scenario: NF15 Find and choose
- **WHEN** Sam opens Team, types St, submits, pages, then chooses Storage or reselects it
- **THEN** load the first page on open. Offer My teams for Team and Me and Not acknowledged for Owner without looking them up. Explain eligibility, past members for Source and shared identifiers. Editing alone clears obsolete hits and sends nothing. Find or Enter starts at zero. Next and Previous replace one page. Show keys for teams, full fallback IDs and the removal marker. A changed choice closes the menu, follows IQ15 once and keeps Filters open. Reselection only closes the menu

#### Scenario: NF16 Read and operate every state
- **WHEN** the reader uses pointer, touch, keyboard and speech at the SG15-G widths, including short windows and 200 percent text
- **THEN** reach all four controls without sideways scrolling. Open with Enter, Space or Down into the labelled field. Keep editing keys local. Tab and reverse Tab follow visible controls, arrows and Home or End move among options, Enter or Space selects, Escape closes the inner menu first. Return to the trigger or its folded counterpart. Row keys keep working
- **AND** expose the kind, full value, checked and expanded states, key for namesakes, removal, help, progress, errors and page availability without relying on color. Long names remain fully readable on opening. No inaccessible focus behind an overlay. A resize across the fold closes the menu

#### Scenario: NF17 Count and clear
- **WHEN** Sam applies Open only, Error and above, full, 14:05 inclusive to 14:11 exclusive, By team, Newest first, Storage, Alex, disk-pressure and monitor-east
- **THEN** show only 1042, Storage 1, Found in a past alert, Filtered: 1 of 4 open, navigation 4 open and Filters, 7 set. Count each name once, never search, group or order. Identify applied kinds in the short summary and expose values on opening and in speech. Hide threshold lines. Use IQ12 and SG16-L instead of ordinary totals when applicable
- **AND** preserve unfinished text and times on a choice. Any clears only its kind. Clear removes all restrictions and drafts, keeping `/incidents?sort=new&group=team` and SG12-G focus. Ended only retains names and hides Group and Order. A bad time link locks names until correction or reset

### Requirement: Keep lists and choices in the same session

The console SHALL isolate each menu visit, submission and page. Apply only current answers under the active list rights. Never cache suggestions across visits. Reuse existing view replacement, refusal, offline and sign-out rules. Do not let a menu request advance the list, change history, interrupt live checks or apply a draft.

#### Scenario: NF18 Slow, empty or failed lookup
- **WHEN** a menu loads slowly, returns no names, receives busy, times out, is missing on an older server or rejects an overlong input
- **THEN** distinguish loading, no matches, busy, failure and local input error. Preserve the current filter and list. Offer explicit retry for busy or failure and correction for bad input. No silent retries or directory fallback. Previous still works on an empty later page. Any remains usable. A valid unavailable selection shows a generic set value, not the supplied key

#### Scenario: NF19 Ignore obsolete pages
- **WHEN** submissions A, B and A, page changes, dismissal, a history visit, loss of transport or a new list generation overtake a request
- **THEN** stale success, error and stamp cannot paint, speak, focus, replace rights or change either list. A current different stamp or refusal takes priority over showing suggestions. Keep list wake, busy retry and safety work independent

#### Scenario: NF20 Read through a change
- **WHEN** Marta acknowledges expanded 1039 under Not acknowledged and By team, or the selected team changes name while a menu is open
- **THEN** keep the menu's existing page and focus until another request or dismissal. Refresh the applied label now. Keep the 1039 details frozen under No team without a group count until collapse or return. Count one of four open and two of two ended. Preserve IQ16 and SG17 for collapsed moves and Show changes. The address stays put

#### Scenario: NF21 Rights and recovery
- **WHEN** the browser goes offline, clears one name, reconnects, loses Storage while browsing choices, faces refusal or signs out with a late request pending
- **THEN** discard suggestions offline. Permit removal without lookup. Keep stale data only for the unchanged query. Resume the last address only after the identity check. Clear both lists, labels, selections, drafts, speech and menus on stamp change before reloading. A lost team and unknown key give the same unavailable choice and zero matches. Refusal leaves Try again without data
- **AND** keep the visible address through sign-out and confirmation. Drop any hidden return address across sessions on Alerts. History restores criteria, not menu state or another person's data
