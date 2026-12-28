## MODIFIED Requirements

### Requirement: Distinguish stale data, denied access and server failures

The console SHALL distinguish a lost connection, retry, catch-up, a stalled read, access denial and a server error. It SHALL keep the last consistent view where access remains permitted, clear all console data on denial, and reject late results from an older request generation.

#### Scenario: UI25 connection loss and recovery preserve the view
- **WHEN** the stream drops or transport fails, then reconnects while rows and hidden counts are on screen
- **THEN** the console shows Offline, Reconnecting and Catching up with the appropriate last update and retains readable rows until a refusal or changed rights invalidate them
- **AND** Incidents applies one fresh current snapshot without replaying the missed ledger pages, preserves the reader's place and refreshes the panels already open when rights are unchanged; a rejected feed cursor also triggers a snapshot

#### Scenario: UI26 show held-back delay only for quiet Alerts reads
- **WHEN** either list has an open stream and no successful read for 30 seconds
- **THEN** that list says “Delayed” with “This list may be out of date.” and its last update time
- **AND** successful current reads keep both lists Live even when every page reports `heldBack` for more than 30 seconds. Neither list displays or announces a held-back warning

#### Scenario: UI27 refusal clears the whole console session
- **WHEN** the local policy denies access to a list, member or stream request while a previous reply is still in flight
- **THEN** rows, expansions, counts and selections clear, focus goes to the access heading, late replies cannot restore the data, and no retry is attempted until “Try again” is pressed

#### Scenario: UI28 server errors do not look like denied access
- **WHEN** the server fails the first snapshot or a later list read, other than a busy result or access denial
- **THEN** the first case shows the empty Error state with “Try now,” the later case marks the retained list by its last update, and retries occur every 10 seconds without repeated interrupting announcements

#### Scenario: UI32 a first transport failure is offline rather than a server error
- **WHEN** transport fails before the incident snapshot arrives
- **THEN** the console says Offline and retries with backoff, without manufacturing an “as of” time, counts, or an authorization refusal; it takes the initial snapshot once transport returns

#### Scenario: UI33 busy incident reads do not clear a list
- **WHEN** the server temporarily returns busy on a list or member read while the tab also has another read queued
- **THEN** the console keeps its current data and reading place, coalesces outstanding reads and retries promptly without displaying the server-error banner for busy

#### Scenario: CS16 Session ends during use
- **WHEN** either list, a panel or live recovery establishes that the session has ended
- **THEN** both lists clear, including hidden state and the person's identity, sign-in appears, and late responses, Back, pending retries and wake-ups cannot restart either list without a new confirmation
- **AND** an interrupted stream by itself does not establish that the session ended

## ADDED Requirements

### Requirement: Replace both lists when rights change

The console SHALL check each connected list every ten seconds, even off tab and without a wake-up. Compare rights before applying a reply. A change SHALL override retention, frozen expansions, busy reading, cursor recovery and normal ordering rules. Discard both views and obtain fresh snapshots without replay. With a working connection and responsive reads the console SHALL reflect changed rights within a minute. A session failure or policy refusal still clears both lists.

#### Scenario: LV10 Old cursors cannot hide a grant
- **WHEN** a person joins a team whose activity precedes both cursors, or changes installation or team role with no new activity, and either list reports new rights
- **THEN** discard that reply and both cursors, take both snapshots and refresh the signed-in role alongside them. Newly readable rows appear up to the normal limits without a sign-in, wake-up or history replay, including on the other tab

#### Scenario: LV11 No frozen exception
- **WHEN** a person loses membership while reading a focused open incident, with a frozen expansion, a collapsed failed panel, selected text, alerts and changes waiting for Show changes
- **THEN** the next changed stamp clears both lists, badges, counts, held rows, selections, old source collisions and every panel before loading. No hidden row remains in text, semantics, focus or queued announcements. The person stays signed in on the same tab
- **AND** even a still-readable expansion closes. When rights do not change, ordinary window eviction still freezes an open row

#### Scenario: LV12 Late replies, refusals and a lost identity check
- **WHEN** a snapshot, feed, member continuation, refresh, reconnect check or retry from an earlier view finishes after replacement, including a second simultaneous mismatch
- **THEN** no old result, error, wake-up or timer can change the new view or start another reset. A refusal in the current view clears both tabs under the session and local access rules
- **AND** A lost identity check after a reset leaves the new lists running. They start empty without an identity check page or a manual reload. The header keeps the last confirmed role until the next successful check. A different confirmed person replaces the pair again
#### Scenario: LV13 Reconnect after a change
- **WHEN** transport fails for longer than a minute and a membership or the whole session ends before recovery
- **THEN** offline rows stay marked possibly out of date until a definite answer. Recheck a broken stream before reopening. A changed stamp on recovery replaces both views before showing Live, and a refused session returns to sign-in
- **AND** with unchanged rights Alerts resumes its cursor unless a snapshot is due or the cursor is rejected. Incidents takes its usual snapshot and refreshes open panels

### Requirement: Recheck the firing set without an alert event

The console SHALL replace even a complete connected Alerts list every third ten-second safety tick. Keep earlier refills of partial lists. A feed reply or a busy reader SHALL NOT postpone a due replacement. With responsive reads, update the displayed set within a minute even without a new stamp or a wake-up.

#### Scenario: LV14 Silent gains and losses
- **WHEN** a registered key takes an alert away, a threshold crossing changes the qualifying teams without an alert version step, or a label update changes visibility without a visible alert effect
- **THEN** a timed snapshot removes lost rows and adds newly readable rows with accurate order, filter results, omitted count and cursor, even for an empty or complete list. A partial list still refills on the next ten-second pull
- **AND** a long feed drain or a wake-up during replacement cannot let an older page restore a removed alert. After one failed replacement the next working tick still takes a snapshot within the minute
