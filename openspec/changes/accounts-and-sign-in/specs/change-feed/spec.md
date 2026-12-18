# change-feed

## MODIFIED Requirements

### Requirement: Read incidents through the local console boundary

Incident console reads SHALL require a signed-in person with at least the viewer role, judged by the access check before validating incident inputs or reading data. Replies SHALL contain only console display fields and the metadata needed to page and follow changes. They SHALL NOT contain note text, raw or canonical payloads, rule bodies, fingerprints, credentials, or database diagnostics.

#### Scenario: CF1 local reads are separate from operator access
- **WHEN** a signed-in viewer reads the incident console and then tries an operator mutation and a private note read
- **THEN** the reads succeed, and the mutation and the note read are refused as forbidden

#### Scenario: CF2 denied requests do not inspect incidents
- **WHEN** a request has no session, an ended session, a refused origin, a non-loopback Host, an absent request context or the worker role
- **THEN** each new read refuses access before inspecting identifiers or reading any incident, alert or feed row, and returns no incident data; a forwarded address does not change the result

#### Scenario: CF3 sensitive fields stay inside their boundaries
- **WHEN** an incident has shared values, an operator note, associated raw and canonical events, and output subscribers
- **THEN** the signed-in console receives the approved display values but no private or raw content, the values and notes do not appear in transport output, logs or errors, and the change does not add or modify any delivery intent

### Requirement: Operator activity carries attribution without note text

Operator incident entries SHALL identify the authenticated actor, a person or a machine, with effect, incident ID, version and time, and without an alert event or raw delivery. A person and a machine SHALL never share an actor reference. Merge, split and link entries SHALL name the related incident. A `note_added` entry SHALL refer to its note by incident and version, and SHALL NOT store or return its text. Public feed reads SHALL NOT read private note records.

#### Scenario: Operator moves and notes carry metadata only
- **WHEN** an authorized operator adds a note, links two incidents and moves membership by merge or split
- **THEN** the committed ledger records each affected incident's version, change kind, authenticated person or machine and timestamp and identifies the related incidents, without an alert cause or note text

#### Scenario: A rollback leaves no feed marker for private data
- **WHEN** a note or move rolls back after the activity insertion and an independent writer commits an alert change
- **THEN** the subsequent feed has no entry from the failed call and returns the alert change when the watermark passes it

#### Scenario: CF29 a person and a machine with the same name
- **WHEN** a person named `ops` and a machine credential named `ops` each acknowledge an incident
- **THEN** the two ledger entries carry different actor references, and the console shows the person by their name or address marked as a person and the machine by its machine name marked as a machine, also after the person is removed

#### Scenario: CF29b labels after removal, reinvitation and handover
- **WHEN** person A owns incidents X and Y, an incident machine then takes over X, A is removed and A's address is invited again as a new person B, and a console page showing both is already open
- **THEN** X's owner is the machine, labelled as a machine, and the stored activity entry of A's earlier action on X still names A's person id, which the actor projection labels removed; Y's owner is still A, and the open page shows A's removed label on Y after its next safety refresh although Y's version did not change; B appears only on B's own later actions, and each row's accessible name says the owner and their kind

### Requirement: Wake-up stream liveness

The api role SHALL offer a stream that carries only wake-ups, never entries. Each api instance SHALL check the watermark at least every 500 ms. While the stream's access allows delivery (method-access, "Streams stay checked while open"), it SHALL push a wake-up to its connected streams when the watermark passes entries the stream's clients may not have read, coalescing several advances into one wake-up. This includes a watermark released by a transaction that wrote no activity. A wake-up withheld because access no longer allows delivery SHALL NOT be owed later. A client SHALL be able to reconnect and resume from its cursor.

#### Scenario: UI-3b blocker without activity
- **WHEN** a transaction that writes no activity holds the watermark while transaction B commits an activity entry, and the blocker then ends, while the signed-in client's stream is allowed delivery
- **THEN** a connected client receives a wake-up within one watermark poll after the blocker ends, and its next feed read returns B's entry, without any further activity write

#### Scenario: Stream dropped and resumed
- **WHEN** a client's stream disconnects, two changes commit, and the client reconnects and pulls from its last cursor
- **THEN** it receives both changes exactly once from the feed

#### Scenario: CF30 a wake-up withheld by the access gate
- **WHEN** a viewer's stream's last allowing check started more than 20 seconds ago by the process clock, the watermark then passes a new entry, and the viewer later signs in again, opens a new stream and reads the feed from the last cursor
- **THEN** the old stream sends no wake-up for that entry, and the feed read returns the entry exactly once

### Requirement: Feed reads only below the watermark

A feed read SHALL return entries after the client's cursor, in (transaction id, sequence id) order. It SHALL include only entries whose transaction id is below the watermark: the oldest transaction still running when the read starts. Under the read scope `all`, a page SHALL hold at most the page limit and report whether more entries follow, and SHALL report `held_back` when entries exist at or above the watermark. Under `none` or another scope (method-access), a page SHALL hold no entries, report neither more entries nor `held_back`, and carry a cursor at the watermark.

#### Scenario: UI-3a a late-committing transaction is never skipped
- **WHEN** transaction A writes an activity entry, transaction B starts after A, writes an entry and commits, a reader pulls the feed, and then A commits
- **THEN** the first pull returns neither entry (A holds the watermark), and after A commits the reader's pulls from its cursor return A's entry and B's entry each exactly once

#### Scenario: Page limit
- **WHEN** more entries are readable than the page limit
- **THEN** the page holds exactly the limit, reports more entries, and its next cursor continues without gaps or repeats

#### Scenario: CF31 a scope that leaves every entry out
- **WHEN** under the scope `none`, and again under a scope from the test double, a caller reads the feed from a cursor with more committed entries than the page limit below the watermark and a committed entry held back above it
- **THEN** each page holds no entries, reports neither more entries nor `held_back`, and carries a cursor at the watermark that a later read accepts; the serialized answer is the same as for an empty ledger with the same watermark

### Requirement: Snapshot and feed handover

A snapshot read SHALL return a cursor at the watermark and, under the read scope `all`, the current alerts, both taken in one repeatable-read transaction; under any other scope it SHALL return no alerts, zero counts and that cursor (method-access MA5b, MA5d). Under the read scope `all`, feed reads from that cursor SHALL return every change committed after the snapshot; under any other scope they SHALL return no entries and a cursor at the watermark; a caller whose scope becomes `all` takes a new snapshot, because that cursor skips the hidden changes; a change already in the snapshot can be returned again. Each returned alert SHALL carry its version, so that a client applying by version is unaffected by repeats.

#### Scenario: Change committed during the snapshot
- **WHEN** a transaction that changes an alert is running while a client takes a snapshot, and commits afterwards
- **THEN** the client's feed reads from the snapshot cursor return that change

#### Scenario: Handover under a scope that allows nothing
- **WHEN** a test check double gives an admin the scope `none`, alerts exist, the admin takes an alert snapshot, an alert then changes, and the admin reads the feed from the snapshot's cursor
- **THEN** the snapshot holds no alerts and zero counts with a cursor at the watermark, the feed read returns no entries and a cursor at the new watermark, and no answer carries an alert id; with the scope `all` the same steps return the alerts and the change, as the scenarios above and MA5b and MA5d require

#### Scenario: Repeated change in snapshot and feed
- **WHEN** an unrelated transaction holds the watermark, alert X's creation commits and is in a snapshot at version 1, X then resolves at version 2, and the blocker ends
- **THEN** the first feed read from the snapshot cursor returns X's creation entry again together with X's current row at version 2 (resolved), every returned alert version is equal to or newer than the snapshot's, and a client applying by version ends with X resolved

### Requirement: Follow incident changes without splitting the current view

The incident feed SHALL follow the durable activity cursor and watermark. It SHALL return current crossed incident views for incident effects on the page and a current ordered window with all four totals from the same database view. Current views are not historical versions. Under the read scope `all`, the response SHALL report whether activity is held back even when no eligible row or total changed; under any other scope it SHALL carry an empty window, zero totals, no held-back report and a cursor at the watermark.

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
- **WHEN** a client sends a malformed or ahead-of-watermark cursor, or a valid cursor with later committed activity held back by another transaction
- **THEN** the malformed or ahead cursor receives a sanitized invalid-cursor failure and no partial page; under the scope `all`, the valid cursor reports held-back activity and does not jump over the blocker

#### Scenario: CF12 visible chronology excludes notes
- **WHEN** an incident receives a manual link followed by a private note and a ledger fixture with an unclassified change kind
- **THEN** the link changes the last-visible time and the other incident's related facts; neither the note nor the unclassified kind moves the list or appears as a console change

#### Scenario: CF13 one read sees both sides of a move
- **WHEN** a feed or snapshot read interleaves with a merge or split on an independent connection
- **THEN** that response sees either the state before the action or the state after it, with matching window, totals and projections, never half of the move

#### Scenario: CF27 projection changes without an incident version step
- **WHEN** a linked hidden peer crosses, a successor is linked without advancing the predecessor's version, or a publication changes the rule status
- **THEN** the next current read reports the changed rule state or relationship for its scope, and an expanded incident's Related list returns the current relationship on its next refresh without waiting for that incident's version to increase

### Requirement: Bound incident read work without blocking correlation

Incident reads SHALL use short read-only database transactions and SHALL NOT acquire incident writer locks. When concurrent read capacity is full, the server SHALL return a retryable busy result without starting another read. The busy check SHALL come after the access lookup on its own pool and before admission to the incident reader's pool. A read that exceeds its request budget SHALL stop issuing database work and return a sanitized error without a partial result.

#### Scenario: CF25 competing reads get a bounded busy result
- **WHEN** both incident reader slots are occupied and another authorized read arrives
- **THEN** it receives a typed busy result after its access lookup and before admission to the incident reader's pool, neither existing read is cancelled, and a fresh request can succeed after a slot becomes available

#### Scenario: CF26 the read deadline closes its transaction
- **WHEN** one incident read exhausts its shared deadline at pool admission or between database steps, with another writer able to commit independently
- **THEN** it returns no partial page, releases any read transaction and slot, and a later read can see the independent writer's commit without changing that writer's outcome

### Requirement: Capture the incident window and counts together

An incident snapshot SHALL return at most 500 crossed incidents, ordered with open first by display severity and newest opening, then ended by latest visible change. Under the read scope `all`, the same read SHALL return the full listed-category and hidden-category totals; under any other scope it SHALL return no rows, zero totals and zero omitted counts (method-access MA5b, MA5d). Every read SHALL return the presence of active correlation rules and a feed cursor. The totals SHALL cover the same committed database view as the rows and exclude closed uncrossed incidents.

#### Scenario: CF4 both sides of the 500 boundary
- **WHEN** under the read scope `all`, 41 crossed incidents are open and 2,269 have ended, including rows tied on severity and time
- **THEN** all 41 open rows precede the 459 most recently changed ended rows, stable incident-number ties are ascending, and totals are 41 open and 2,269 ended
- **AND** if open incidents exceed 500, the window has only the first 500 open rows, and omitted open and ended counts derive from the same totals and window

#### Scenario: CF5 ordering does not recalculate incident severity
- **WHEN** open incidents have current severities critical, error, warning, unknown and info, and the unknown and info rows have different peaks
- **THEN** the rows use that order, but their current and peak values and member counts match stored correlation state

#### Scenario: CF6 hidden groups are not omitted rows
- **WHEN** under the read scope `all`, crossed and uncrossed incidents exist in all three statuses, including an incident that previously crossed but dropped below threshold
- **THEN** only crossed incidents count toward the list and its open and ended totals, only uncrossed open or resolved incidents count in their respective hidden totals, and an uncrossed manually closed or merged incident is in neither

#### Scenario: CF7 publications without incident activity
- **WHEN** an active correlation rule is edited, removed, or restored unchanged without any alert change, and another publication changes only unrelated configuration
- **THEN** a subsequent console safety read sees the current rule presence and each applicable opening rule's edited, removed or unchanged status; only the rule's own canonical definition affects the edited comparison

#### Scenario: CF4b a scope that allows nothing sees no window and no totals
- **WHEN** a test check double gives an admin the scope `none` while 600 crossed incidents are open, 300 have ended and uncrossed open and resolved incidents exist, and the admin takes an incident snapshot and then reads the incident feed from its cursor after an incident changes
- **THEN** the snapshot has no rows, zero listed, hidden and omitted totals, no incident id, and `hasRules` as under `all`, with a cursor at the watermark; the feed read returns an empty window, zero totals and a cursor at the new watermark; a caller whose scope becomes `all` takes a new snapshot

