## MODIFIED Requirements

### Requirement: Feed reads only below the watermark

A feed read SHALL return only entries eligible for this person and feed after the client's cursor, in (transaction id, sequence id) order. It SHALL include only entries whose transaction id is below the watermark: the oldest transaction still running when the read starts. A page SHALL hold at most the page limit and report whether more eligible entries below the watermark follow, and SHALL report `held_back` exactly when eligible committed entries exist at or above the watermark.

#### Scenario: UI-3a a late-committing transaction is never skipped
- **WHEN** transaction A writes an eligible activity entry, transaction B starts after A, writes another eligible entry and commits, a reader pulls the feed, and then A commits
- **THEN** the first pull returns neither entry (A holds the watermark), and after A commits the reader's pulls from its cursor return A's entry and B's entry each exactly once

#### Scenario: Page limit
- **WHEN** more entries are readable than the page limit
- **THEN** the page holds exactly the limit, reports more entries, and its next cursor continues without gaps or repeats

### Requirement: Snapshot and feed handover

A snapshot read SHALL return the current alerts and a cursor at the watermark, both taken in one repeatable-read transaction. Feed reads from that cursor SHALL return every still-readable change committed after the snapshot for a continuing reader; a change already in the snapshot can be returned again. Each returned alert SHALL carry its version, so that a client applying by version is unaffected by repeats.

#### Scenario: Change committed during the snapshot
- **WHEN** a transaction that changes an alert is running while a client takes a snapshot, and commits afterwards
- **THEN** the client's feed reads from the snapshot cursor return that change

#### Scenario: Repeated change in snapshot and feed
- **WHEN** an unrelated transaction holds the watermark, alert X's creation commits and is in a snapshot at version 1, X then resolves at version 2, and the blocker ends
- **THEN** the first feed read from the snapshot cursor returns X's creation entry again together with X's current row at version 2 (resolved), every returned alert version is equal to or newer than the snapshot's, and a client applying by version ends with X resolved

### Requirement: Only readable rows enter snapshots

For snapshot calls, all existing window, ordering, count and handover rules SHALL apply to readable rows only. Apply access before ranking, limiting, resolving displayed actors or counting. Preserve the global watermark and active-rule indicator. The shared incident feed window, totals, updates and entries follow the same scope. Apply the live eligibility rules to both feeds, including related entry IDs and paging.

#### Scenario: TR9 Four incident totals
- **WHEN** inaccessible incidents outrank readable ones and both sets include crossed open and ended incidents and all three uncrossed states
- **THEN** only readable crossed rows fill 500 places in the existing order and determine open and ended totals, only readable uncrossed open and resolved groups count below threshold and no closed uncrossed group counts
- **AND** the incident feed applies the same window and totals, excluding inaccessible incidents from entries and updates even outside the window

#### Scenario: TR10 Empty and partial windows
- **WHEN** a reader has no grants and then gains a team with 501 open incidents and one ended incident, with no public incidents
- **THEN** the first reply has no rows, actors or nonzero counts but keeps rule presence and a cursor, and the second lists 500 open rows with totals 501 and one

#### Scenario: TR11 Omitted alerts
- **WHEN** higher-ranked hidden alerts compete with zero, 499, 500 or 501 readable firing alerts, including ties and several placements per alert
- **THEN** each readable firing alert counts once, the first 500 follow the original order, omittedCount is zero except for one at 501 and the cursor still marks the snapshot view

### Requirement: Follow incident changes without splitting the current view

The incident feed SHALL follow the durable activity cursor and watermark. It SHALL return current crossed incident views for incident effects on the page and a current ordered window with all four totals from the same database view. Current views are not historical versions. The response SHALL report whether eligible incident activity is held back even when no eligible row or total changed.

#### Scenario: CF8 commits during snapshot handover and pagination are not lost
- **WHEN** a pre-snapshot transaction delays the watermark, later writers commit, a client takes a snapshot, and it then follows short feed pages after release
- **THEN** each readable entry follows cursor order, no commit is skipped, a repeated or newer current incident view cannot create a duplicate in the window, and the final rows and totals agree with a fresh snapshot after writers stop

#### Scenario: CF9 count-only changes move together
- **WHEN** a hidden group resolves, reopens, crosses or closes below threshold while no other listed incident changes
- **THEN** the next current read reports the hidden counts together, moves the group between them or removes it as appropriate, and changes the listed totals and rows only when the group crosses

#### Scenario: CF10 boundary replacements need no client guess
- **WHEN** an incident opens, resolves, reopens, changes display rank, or gains a manual link at a full window
- **THEN** the current window identifies the exact entering and leaving rows and the same-view totals, even when the replacement incident has no entry on the page

#### Scenario: CF11 cursor rejection and stopped watermark
- **WHEN** a client sends a malformed or ahead-of-watermark cursor, or a valid cursor with later eligible committed activity held back by another transaction
- **THEN** the malformed or ahead cursor receives a sanitized invalid-cursor failure and no partial page; the valid cursor reports held-back activity and does not jump over the blocker

#### Scenario: CF12 visible chronology excludes notes
- **WHEN** an incident receives a manual link followed by a private note and a ledger fixture with an unclassified change kind
- **THEN** the link changes the last-visible time and the other incident's related facts; neither the note nor the unclassified kind moves the list or appears as a console change

#### Scenario: CF13 one read sees both sides of a move
- **WHEN** a feed or snapshot read interleaves with a merge or split on an independent connection
- **THEN** that response sees either the state before the action or the state after it, with matching window, totals and projections, never half of the move

#### Scenario: CF27 projection changes without an incident version step
- **WHEN** a linked hidden peer crosses, a successor is linked without advancing the predecessor's version, or a publication changes the rule status
- **THEN** the next current read reports the changed rule state or relationship for its scope, and an expanded incident's Related list returns the current relationship on its next refresh without waiting for that incident's version to increase

## ADDED Requirements

### Requirement: Page only eligible activity

Each feed SHALL decide eligibility against current rows, before ordering, the page limit, lookahead and held probe. The limit stays clamped to 1 through 1,000. The client receives no position for an excluded entry. Exactly full pages use the last returned position even without another entry. Short and empty pages use the watermark with sequence zero. The server SHALL keep the global watermark and the data-free stream. Neither is evidence of access.

#### Scenario: LV3 Hidden gaps and a full final page
- **WHEN** either feed has hidden entries before, between and after eligible entries, including in the same transaction, and the client requests limits 0, 1, 200 and 1,001
- **THEN** only eligible entries use places in transaction and sequence order, `more` means another eligible entry below the watermark, and any full page continues after its last returned entry without loss or repetition
- **AND** a shorter page, including one with only excluded activity to scan, returns the watermark and zero, and the next pull skips that scanned prefix

#### Scenario: LV4 A blocker and a quiet team
- **WHEN** a transaction holds the watermark, only excluded activity has committed at or above it, then eligible activity commits there and the blocker ends last
- **THEN** both feeds first report `heldBack` false and then true for their eligible entries, without returning those entries early or advancing past the blocker
- **AND** after release the entries arrive in order, even when the blocker wrote activity itself. A global wake-up for excluded activity carries no kind, key, count or identifier

### Requirement: Live projections respect the parent and peer

Alerts SHALL return only existing readable alert activity, one current row per distinct returned alert ID, readable incident summaries and, for installation admins only, operational entries. Incidents SHALL return only classified visible effects of readable crossed incidents in the current tenant. Both feeds SHALL omit links to hidden peers and mask those peers on local moves. Only note readers receive note markers on Alerts. Neither feed reads private notes.

#### Scenario: LV5 Historical alert, current rights
- **WHEN** an alert changes repeatedly, resolves and refires, with past and present crossed team placements, an unassigned placement and a conflicting label, and another alert has only an uncrossed team placement
- **THEN** the first follows any qualifying team and the second follows its registered label or is public for a missing or unknown key, just as in snapshots
- **AND** each readable page gives current versions once per alert even after resolution. An absent alert, a hidden alert and the lookahead alone contribute no current row

#### Scenario: LV6 Incident activity and private notes
- **WHEN** a readable crossed parent, an uncrossed parent and a hidden parent each have lifecycle activity and a note marker, and a readable incident outside the 500 changes
- **THEN** Alerts returns readable parent summaries without note text, note author or related ID. Only a person with operator rights on the parent or an admin receives `note_added`, including its incident number, version and time
- **AND** a team operator who is an installation viewer receives the team marker. An installation operator who only views that team gets no team marker, not even through `more` or `heldBack`, but can receive an unassigned marker. A viewer with no operator rights gets neither
- **AND** Incidents includes the off-window update but no notes, unknown kinds, uncrossed effects, alert activity or notices. Both feeds omit missing and hidden parents. All four window counts still follow the snapshot rule

#### Scenario: LV7 A hidden end of a link or move
- **WHEN** an incident has several links to unreadable peers, one readable link and a merge, split or crossing with an inaccessible related incident
- **THEN** neither feed returns a hidden link event, its direction, time or count. The expansion still has one `linked elsewhere` line. The readable link remains, with its peer ID only on Incidents
- **AND** a readable local move or crossing remains with no inaccessible related ID in the entry, window or update. The hidden side supplies no entry or update. Public last-change and actor facts keep their existing rules

#### Scenario: LV8 Operational notices without teams
- **WHEN** a viewer, an installation operator and an admin read the same replay, reconciliation, expiry, overflow, discard, matcher failure and plugin status activity with an empty registry
- **THEN** only the admin gets these entries on Alerts, including matcher snapshot, rule and failure count. None appears on Incidents. Ordinary alert and incident entries remain available
- **AND** a team operator gains no notice rights and a demoted admin loses them on the next call

### Requirement: List responses identify the rights used

Both snapshots and both feeds SHALL include the same opaque `accessStamp` for the same active person and grants, even for empty results. The stamp SHALL reflect the person, installation role and all team keys and roles in the data view. It grants no rights and contains no readable grant list.

#### Scenario: LV9 Stable across calls and processes
- **WHEN** the same person reads both empty and populated lists and feeds on different processes, with reordered memberships, a renamed team or a newly registered key without a grant
- **THEN** the stamp is identical, including inside the incident feed window. The next read after joining, leaving, changing either role or switching person has a different stamp even when the returned data is identical
