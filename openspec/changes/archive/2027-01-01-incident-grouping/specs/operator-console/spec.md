## ADDED Requirements

### Requirement: Choose grouping without applying drafts

The console SHALL follow the approved grouping drawing in both themes through 200% text. Put Group beside opening time above Order in direct mode and after Order inside Filters otherwise. Apply changes immediately against committed criteria. Grouping and order are not restrictions. Clear filters keeps both. Ended only hides both choices and retains their values.

#### Scenario: SG12-G Choose and clear
- **WHEN** a reader types db over full, edits a time, chooses By team, then clears filters with Newest first selected
- **THEN** the choice uses full and the prior applied range, preserves both drafts and follows IQ15 once, closing panels and starting at the top. Reselecting adds no read or history. Blur does not change a pasted instant. Clear removes drafts and restrictions and leaves `/incidents?sort=new&group=team`. Grouping alone keeps both applicable below-threshold lines
- **AND** Ended only shows the fixed ended order, no Group or open order choice. Returning to all restores both choices. A wrong time link disables Group until correction or reset
- **AND** Clear leaves Filters open and moves focus to Status. If Filters is closed, focus goes to Filters. With only full and By team at default order, open Filters says "Keeps the group" before Clear and shows no Clear button or note afterwards

#### Scenario: SG15-G Reach the menu across folds
- **WHEN** a reader uses keyboard, touch and speech at 1440, 1400, 1217, 901, 760, 680, 390 and 320 px at normal and double text in both themes
- **THEN** from 680 effective list pixels show the two direct lines. Below that keep Search visible and fold the rest. Open only, Error and above, full, a range, By team and Newest first give "Filters, 3 set". Name the group and order without counting either. Keep the drawn Clear note. Nothing clips or scrolls sideways
- **AND** offer Not grouped, By team, By rule and By owner in order. Speak the value, selection, expanded state and both sentences of the note. Follow IQ13 for opening, movement, commit, Escape, Tab, focus across folds and Clear. A choice leaves the disclosure open. Enter and Space on a row still toggle its details

### Requirement: Explain the group and the omissions

The console SHALL qualify the Open heading with the order within each group. Give each painted open group a static heading and speak the group before each row, with any search reason last. Show and speak counts only for membership that agrees with the current returned window. Use the latest returned identities for coverage, never held positions. No heading is a row or a link target.

#### Scenario: SG16-G Names and counts
- **WHEN** two visible teams named Storage have keys storage and net, a real team is named No team, or the viewer groups by rule or owner
- **THEN** distinguish the namesakes and the real No team by visible key in the heading and spoken key there and on each affected row. Otherwise omit keys. Wrap long names. Distinguish missing assignments, retain Person removed and read the complete heading with the count and kind. Tab, arrows, Home and End skip headings
- **AND** for the base four opens, By rule gives disk-pressure 2, packet-loss 1 and heartbeat 1. By owner gives alex@example.test 2 and Not acknowledged 2. A section with no open rows gets no invented group

#### Scenario: SG16-L Partial and absent groups
- **WHEN** the two SG6 windows arrive
- **THEN** show and speak 500 of 515 with three open and twelve ended missing at the established notice and footer positions. Network says "2 of 4 shown" then "2 of 5 shown". Append "At least one group is missing." at both ends only in the first case, where 498 plus four is less than 503
- **AND** sum each represented full count once. Ended omissions alone never trigger that sentence. Preserve the final omission line when a connection or waiting notice replaces the top one
- **AND** one team with 501 matching opens says "500 of 501 shown" without a missing-group sentence. When 3499 drops to warning and 3500 takes place 500 in the first SG6 case, hide Network's count until the swap, even though its shown size stays two

### Requirement: Hold grouped positions until the reader is ready

The console SHALL refresh facts and section totals now but defer structural changes under IQ16. Count each changed section or group once even at the same index. Preserve focus and reading position across group movement. Losing access overrides retention. Live changes never rewrite the address.

#### Scenario: SG17 Groups change while reading
- **WHEN** 1041 loses its full hit and 1039 gains one, or 1039 gains owner marta@example.test without changing position, while the reader is busy
- **THEN** the first case holds one arrival and one exit. The second shows the owner now under the old placement and counts one move. Omit counts and their speech only where painted membership differs. A rename alone updates the heading, not placement. Show changes or idle applies just the latest order with surviving anchor, focus and details, even when whole blocks change rank
- **AND** with the only match 1042 expanded under Storage for `%_`, losing the hit freezes it under a count-free heading with its last read time and zero open matches. It is not a departure or live target. Collapse removes the empty heading. Re-entry refreshes details. Never split another group around a frozen row
- **AND** a row that waits to leave shows and speaks no match reason, unless its details are open. Under full, if expanded 1042 loses its hit while 1040 stays, keep 1042's frozen details and reason. Show Open 2. Announce the freeze, then "1 incident would move." The retained order changes from 1040, 1041 to 1041, 1040. Do not count 1042 as leaving. Show changes places Network 1 first, then Storage without a count, with 1042 above 1040. Collapse leaves Storage 1

#### Scenario: SG18-G Recovery and replacement
- **WHEN** a grouped reader disconnects, changes choices offline or leaves them alone, then reconnects, loses Storage or signs out with a late answer pending
- **THEN** unchanged choices retain stale headings and last success. An edit replaces the address and clears results under IQ15. Verify identity before the fresh snapshot of the latest criteria. Discard obsolete work before effects, including A to B to A
- **AND** a stamp change removes both views, old names, counts, drafts, selections, focus targets and queued speech before reloading the same address. Without Storage the base team view has only 1041, 1039 and 1037. Refusal clears both until Try again. Sign-out or expiry leaves the form at the current address without identity or results. History cannot restore data without confirmation
