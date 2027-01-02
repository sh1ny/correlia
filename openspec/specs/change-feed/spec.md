# change-feed Specification

## Purpose

Record every visible state change in an append-only activity ledger, and let clients follow it through a cursor feed that never skips a committed change, whatever order concurrent transactions commit in.

## Requirements

### Requirement: Append-only activity ledger

Each visible change SHALL write one activity entry in the same transaction: alert creation, status, severity and display-field changes, and incident-lifecycle's incident changes. An entry SHALL hold its feed position (transaction id, sequence id), change time, entity kind, id and version after the change, change kind, and actor: the pipeline with its causing raw delivery and event, or an operator with an authentication reference and no causing event.

Entries SHALL never be updated or deleted.

#### Scenario: Firing then resolved writes two entries
- **WHEN** an alert is created firing and later resolved by a newer observation
- **THEN** two activity entries exist for it, with versions 1 and 2, kinds created and resolved, and each names its causing event id

#### Scenario: Rolled-back change leaves no entry
- **WHEN** a raw row's transaction applies a state change and then rolls back
- **THEN** no activity entry from that transaction exists, and the retry that commits writes exactly one entry per visible change

#### Scenario: An operator action names its actor
- **WHEN** an operator acknowledges an incident
- **THEN** one activity entry exists with entity kind `incident`, change kind `acknowledged`, actor kind operator and the operator's reference, and no causing event id

#### Scenario: An operator action without an actor is refused
- **WHEN** an operator action is submitted with an empty operator reference
- **THEN** it fails with `actor_required` and writes no entry

### Requirement: Feed reads only below the watermark

A feed read SHALL return only entries eligible for this person and feed after the client's cursor, in (transaction id, sequence id) order. It SHALL include only entries whose transaction id is below the watermark: the oldest transaction still running when the read starts. A page SHALL hold at most the page limit and report whether more eligible entries below the watermark follow, and SHALL report `held_back` exactly when eligible committed entries exist at or above the watermark.

#### Scenario: UI-3a a late-committing transaction is never skipped
- **WHEN** transaction A writes an eligible activity entry, transaction B starts after A, writes another eligible entry and commits, a reader pulls the feed, and then A commits
- **THEN** the first pull returns neither entry (A holds the watermark), and after A commits the reader's pulls from its cursor return A's entry and B's entry each exactly once

#### Scenario: Page limit
- **WHEN** more entries are readable than the page limit
- **THEN** the page holds exactly the limit, reports more entries, and its next cursor continues without gaps or repeats

### Requirement: Opaque feed cursors

Cursors SHALL be opaque strings. A cursor whose transaction id is at or below the current watermark, including a snapshot cursor, SHALL be accepted. A cursor that does not parse, or whose transaction id is above the current watermark, SHALL be rejected with an invalid-cursor error.

#### Scenario: Malformed cursor
- **WHEN** a client sends a cursor that does not parse, or whose transaction id is above the current watermark
- **THEN** the read fails with an invalid-cursor error and returns no entries

#### Scenario: Snapshot cursor on an empty ledger
- **WHEN** a client takes a snapshot while no activity exists, unrelated transactions that write no activity then commit, and the client reads the feed from the snapshot cursor
- **THEN** the read returns an empty page with no error and a cursor that later reads accept

### Requirement: Snapshot and feed handover

A snapshot read SHALL return the current alerts and a cursor at the watermark, both taken in one repeatable-read transaction. Feed reads from that cursor SHALL return every still-readable change committed after the snapshot for a continuing reader; a change already in the snapshot can be returned again. Each returned alert SHALL carry its version, so that a client applying by version is unaffected by repeats.

#### Scenario: Change committed during the snapshot
- **WHEN** a transaction that changes an alert is running while a client takes a snapshot, and commits afterwards
- **THEN** the client's feed reads from the snapshot cursor return that change

#### Scenario: Repeated change in snapshot and feed
- **WHEN** an unrelated transaction holds the watermark, alert X's creation commits and is in a snapshot at version 1, X then resolves at version 2, and the blocker ends
- **THEN** the first feed read from the snapshot cursor returns X's creation entry again together with X's current row at version 2 (resolved), every returned alert version is equal to or newer than the snapshot's, and a client applying by version ends with X resolved

### Requirement: Wake-up stream liveness

The api role SHALL offer a viewer stream that carries only wake-ups, never entries. Each api instance SHALL check the watermark at least every 500 ms. It SHALL push a wake-up to its authorized connected streams when the watermark passes entries the stream's clients may not have read. This includes a watermark released by a transaction that wrote no activity. A client SHALL be able to reconnect and resume from its cursor.

#### Scenario: UI-3b blocker without activity
- **WHEN** a transaction that writes no activity holds the watermark while transaction B commits an activity entry, and the blocker then ends
- **THEN** a connected client receives a wake-up within one watermark poll after the blocker ends, and its next feed read returns B's entry, without any further activity write

#### Scenario: Stream dropped and resumed
- **WHEN** a client's stream disconnects, two changes commit, and the client reconnects and pulls from its last cursor
- **THEN** it receives both changes exactly once from the feed

#### Scenario: AC7 A quiet stream loses authority
- **WHEN** an open subscription loses authority while the watermark is unchanged or a read is stalled
- **THEN** the server ends that subscription within the call-access deadline and no subsequent advance reaches it

### Requirement: Operator activity carries attribution without note text

Operator incident entries SHALL identify the authenticated actor, effect, incident ID, version and time without an alert event or raw delivery. Merge, split and link entries SHALL name the related incident. A `note_added` entry SHALL refer to its note by incident and version, and SHALL NOT store or return its text. Public feed reads SHALL NOT read private note records.

#### Scenario: Operator moves and notes carry metadata only
- **WHEN** an authorized operator adds a note, links two incidents and moves membership by merge or split
- **THEN** the committed ledger records each affected incident's version, change kind, authenticated person ID and timestamp and identifies the related incidents, without an alert cause or note text

#### Scenario: A rollback leaves no feed marker for private data
- **WHEN** a note or move rolls back after the activity insertion and an independent writer commits an alert change
- **THEN** the subsequent feed has no entry from the failed call and returns the alert change when the watermark passes it

### Requirement: Read incidents through the local console boundary
Incident console reads SHALL follow the installation rules in `call-access` and require a current viewer before validating incident inputs or reading data. Replies SHALL contain only console display fields and the metadata needed to page and follow changes. They SHALL NOT contain note text, raw or canonical payloads, rule bodies, fingerprints, credentials, or database diagnostics.
#### Scenario: CF1 local reads are separate from operator access
- **WHEN** a signed-in viewer uses an admitted local `api` or `all` process, including production
- **THEN** it can read the incident console and cannot use that read access for an operator mutation or a private note read
#### Scenario: CF2 denied requests do not inspect incidents
- **WHEN** the installation policy refuses a request or the caller lacks a current viewer session
- **THEN** each new read refuses access before inspecting identifiers or reading incident data, and returns no incident data; a forwarded address does not change the result
#### Scenario: CF3 sensitive fields stay inside their boundaries
- **WHEN** an incident has shared values, an operator note, associated raw and canonical events, and output subscribers
- **THEN** the authorized console receives the approved display values but no private or raw content, the values and notes do not appear in transport output, logs or errors, and the change does not add or modify any delivery intent

### Requirement: Capture the incident window and counts together

An incident snapshot SHALL return at most 500 crossed incidents, matching the optional incident list query in its order. Without a query use the default order and all crossed rows up to that limit. The same read SHALL return the full listed-category and hidden-category totals, the presence of active correlation rules, and a feed cursor. The totals SHALL cover the same committed database view as the rows and exclude closed uncrossed incidents.

#### Scenario: CF4 both sides of the 500 boundary
- **WHEN** 41 crossed incidents are open and 2,269 have ended, including rows tied on severity and time
- **THEN** all 41 open rows precede the 459 most recently changed ended rows, stable incident-number ties are ascending, and totals are 41 open and 2,269 ended
- **AND** if open incidents exceed 500, the window has only the first 500 open rows, and omitted open and ended counts derive from the same totals and window

#### Scenario: CF5 ordering does not recalculate incident severity
- **WHEN** open incidents have current severities critical, error, warning, unknown and info, and the unknown and info rows have different peaks
- **THEN** the rows use that order, but their current and peak values and member counts match stored correlation state

#### Scenario: CF6 hidden groups are not omitted rows
- **WHEN** crossed and uncrossed incidents exist in all three statuses, including an incident that previously crossed but dropped below threshold
- **THEN** only crossed incidents count toward the list and its open and ended totals, only uncrossed open or resolved incidents count in their respective hidden totals, and an uncrossed manually closed or merged incident is in neither

#### Scenario: CF7 publications without incident activity
- **WHEN** an active correlation rule is edited, removed, or restored unchanged without any alert change, and another publication changes only unrelated configuration
- **THEN** a subsequent console safety read sees the current rule presence and each applicable opening rule's edited, removed or unchanged status; only the rule's own canonical definition affects the edited comparison

#### Scenario: IQ7 The window changes but the ledger does not
- **WHEN** a caller supplies the same query to `incidentConsole.snapshot` and `incidentConsole.feed` across a delayed watermark, a readable nonmatch, a match leaving and another entering, with a concurrent commit
- **THEN** each snapshot or feed window gives `matchedOpen` and `matchedEnded` before limiting from its own view. `openTotal`, `endedTotal`, `hiddenOpen`, `hiddenResolved`, rule presence and access stamp keep their unfiltered scope
- **AND** entries, current updates, cursor, lookahead and held status agree with an unfiltered feed at the same position in that view. No entry is required for a replacement row. The window never mixes precommit rows with postcommit counts

#### Scenario: IQ8 Mixed versions and invalid input
- **WHEN** an old caller omits the optional query or a new caller sends defaults
- **THEN** the original fields and order agree and both match totals equal their crossed totals. A malformed query model or unsupported enum value fails without business data, rather than selecting defaults
- **AND** a new console receiving an old window without match totals can use it for defaults only. For a nondefault choice it presents a read error, never its rows, counts or updates, whether the old server ignored or refused the argument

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

### Requirement: Page current and past incident members

A member read SHALL return up to 50 initially and up to 200 on continuation or rebase. It SHALL order firing before departed, each by display severity, first join and alert ID. Each page SHALL provide counts and a continuation from one committed view. A new placement above the accepted cohort SHALL NOT invalidate its continuation. A sort change within that cohort SHALL invalidate it. The server SHALL NOT keep a transaction, lock or copy of the member list between page reads.

#### Scenario: CF14 paging returns the full ordered cohort once
- **WHEN** a crossed incident has more than 250 members with firing, cleared and moved members, tied ranks and a returning alert
- **THEN** the first page contains 50 and the next contains up to 200, a traversal with unchanged ordering returns each retained member exactly once, and the returning alert sorts by its first join while both join times are available

#### Scenario: CF15 ordering change invalidates a continuation
- **WHEN** an existing member in the accepted cohort changes between firing and departed, or changes its displayed severity, after a client receives its cursor
- **THEN** the next read using that cursor reports a stale member page and returns no mixed-order page; a rebased first page is valid against its own committed view

#### Scenario: CF16 input bounds and incident binding
- **WHEN** a request sends a malformed, noncanonical or overflowing ID, a malformed, oversized or wrong-incident cursor, an anchor that is not in the cohort, an unsupported page size, or an oversized targeted member request
- **THEN** it fails without a page or SQL diagnostics, and a valid request for a missing or uncrossed incident gets the same not-found result

#### Scenario: CF17 absent alert record keeps its membership row
- **WHEN** a membership view has no matching alert details
- **THEN** the page still contains the membership with its state, severity and times, and has no invented summary, source or generator URL

#### Scenario: CF18 moves keep their actual destination and severity
- **WHEN** an alert clears in one incident, is split out of another, or moves in a merge and later changes in the destination
- **THEN** each source membership retains its own departure reason, severity and time, and the move names its actual immediate destination rather than whichever incident holds the alert now

#### Scenario: CF19 old ambiguous history is not reconstructed
- **WHEN** an older incident or departed membership has no stored proof of a historical time, departure kind or destination
- **THEN** the read returns the available facts and explicitly marks the rest unavailable, without guessing based on current membership, matching timestamps, or retained event payloads

#### Scenario: CF20 cross-rule membership and link visibility
- **WHEN** a member is active in several crossed incidents, one unlisted by the 500 limit, and also in an uncrossed incident
- **THEN** its other crossed incident numbers appear once with current eligibility, the uncrossed one is absent from “Also in,” and an explicit incident link to a hidden group can identify the destination as not listed without disclosing its members or shared values

#### Scenario: CF21 inactive details and missing evidence never change writer behavior
- **WHEN** a large member page is read while correlation keeps committing, including beside an independent held writer row lock
- **THEN** both operations can complete without waiting for each other's incident or membership locks and, when all commits are visible, paging gives the stored member set and exact counts without modifying incident state, history, outputs or retention

#### Scenario: CF22 stream of new joins leaves existing pages usable
- **WHEN** a reader pages through several hundred accepted members while new placements commit above its ceiling between successive reads, including higher-ranked alerts
- **THEN** the existing cohort traversal returns every accepted member exactly once and stays valid; the new placements are absent until requested in their own interval

#### Scenario: CF23 an upgraded member retains its cohort
- **WHEN** an incident has a pre-upgrade inactive member with no first-placement version, the incident is expanded, and that alert reactivates
- **THEN** reactivation invalidates the old ordering where it affected the cohort, but neither counts as a new member nor assigns a new first-placement version; the refreshed cohort still contains the original member exactly once

#### Scenario: CF24 rebase skips displayed members in one bounded read
- **WHEN** an accepted cohort reorders repeatedly and a stale-page recovery submits a bounded set of already displayed alert IDs
- **THEN** the server reads from the start of the current order, returns up to 200 unseen members from one transaction, and omits the submitted IDs without reopening the old cursor
- **AND** an over-limit, duplicate or invalid exclusion list fails without a page before doing member lookup

#### Scenario: CF28 a merge back reactivates an existing member as a reorder
- **WHEN** an alert is split out of an incident into a child, that child is merged back into the original incident, and a reader holds a continuation for the original incident captured before the merge
- **THEN** the old continuation reports a stale member page, the rebased cohort contains the alert exactly once with its original first join, and the alert is not counted as a new member

### Requirement: Bound incident read work without blocking correlation

Incident reads SHALL use short read-only database transactions and SHALL NOT acquire incident writer locks. When concurrent read capacity is full, the server SHALL return a retryable busy result without starting another incident read. A read that exceeds its request budget SHALL stop issuing database work and return a sanitized error without a partial result.

#### Scenario: CF25 competing reads get a bounded busy result
- **WHEN** both incident reader slots are occupied and another authorized read arrives
- **THEN** it receives a typed busy result before incident database admission, after checking access, neither existing read is cancelled, and a fresh request can succeed after a slot becomes available

#### Scenario: CF26 the read deadline closes its transaction
- **WHEN** one incident read exhausts its shared deadline at pool admission or between database steps, with another writer able to commit independently
- **THEN** it returns no partial page, releases any read transaction and slot, and a later read can see the independent writer's commit without changing that writer's outcome

### Requirement: Resolve people only for signed-in incident views

Only admitted viewers, operators and admins SHALL receive actor facts in incident snapshots and feeds. Resolve stored actors together in the incidents' database view, never from a client claim. For displayed people, `owner`, `closedBy` and `splitBy` SHALL hold current emails alone. Each paired flag (`ownerRemoved`, `closedByRemoved`, `splitByRemoved`) SHALL report removal independently and default to false if omitted. Do not expose a directory or add actors to summaries.

#### Scenario: AE1 Another operator acts
- **WHEN** an operator acknowledges an incident and a viewer reads a snapshot and a feed page
- **THEN** the operator's email appears in the snapshot, feed window and current update, while the entry contains no actor

#### Scenario: AE2 The person leaves and an address returns
- **WHEN** different people acknowledge, close, merge and split, then one loses access and another joins with a different address
- **THEN** the snapshot, feed window and current updates agree on each displayed actor, even when owner and closer differ
- **AND** the next read keeps the original addresses and sets only the removed person's displayed flags to true
- **AND** restoring the original account clears those flags without an incident write
- **AND** an ended split child retains the original `splitBy` reference and false flag

#### Scenario: AE3 Old and unmatched references
- **WHEN** a page includes an old machine name identical to a person's bare UUID, an unmatched person ID, a malformed person reference and an absent actor
- **THEN** the machine and unmatched or malformed references remain unchanged, the absent actor stays null, all those flags are false and other people still resolve
- **AND** only the complete stored text `person:` followed by the person's lowercase, hyphenated ID resolves, so the same reference with uppercase letters or extra spaces remains unchanged

#### Scenario: AE4 The window is full
- **WHEN** a page contains 500 listed incidents and an update for an incident outside that window
- **THEN** the reply names the actors of every listed incident and of the departing incident, without changing order, totals or cursor behavior

#### Scenario: AE5 The reader has no access
- **WHEN** a caller without a valid session or a removed reader requests either list operation against data with known actors
- **THEN** the server refuses the call without returning addresses or removal facts, including in the error

### Requirement: Keep actor emails out of stored and exported data

Resolving an actor SHALL NOT change stored events, incidents, notes, receipts, activity or output. Actor emails and removal facts SHALL NOT enter logs, metrics, errors, exports, subscriber messages or demo recordings through these reads.

#### Scenario: AE6 Authorship survives a read
- **WHEN** a viewer reads an acknowledgement that identifies the operator by email
- **THEN** the incident still stores the operator's person ID, not the address

#### Scenario: AE7 A successful read stays out of logs
- **WHEN** a successful read returns an actor's address and the server stops
- **THEN** neither the captured output nor the server's log tables contain that address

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

### Requirement: A member page belongs to its parent

A valid page or refresh SHALL require a readable crossed parent before any stored-state check. All placements of that parent are readable in this context, even when the alert is not separately readable. Preserve existing input limits, ordering, counts and stale recovery on that set. Refresh SHALL return only requested members of that parent and relations only when requested.

#### Scenario: TR12 Hidden equals absent
- **WHEN** a valid first page, continuation, interval, exclusion rebase or refresh targets an inaccessible, uncrossed or absent incident, including after revocation with an obsolete cursor
- **THEN** all give the same not_found without version, reorder, anchor, count, relation or alert detail, even for an empty refresh or an upper bound beyond the stored version

#### Scenario: TR13 Syntax does not probe
- **WHEN** an oversized, duplicate or malformed ID list, wrong-parent cursor or unsupported limit accompanies a hidden or missing ID
- **THEN** both fail identically with invalid_member_request before parent lookup, while a permitted parent still distinguishes a stale cohort from an invalid anchor

#### Scenario: TR14 Parent defines membership
- **WHEN** a public incident has 251 active and departed placements including a Red-only alert, a move and a placement lacking alert details
- **THEN** an outsider sees exact member, firing, firing-at-close where applicable and cohort counts, pages of 50, 200 and one, and the Red membership but not the standalone Red alert

### Requirement: Inaccessible references disclose only link existence

In snapshots, member pages and refresh, the server SHALL withhold inaccessible peers from all references, including status and movement history. Return one existence flag for inaccessible explicit links when returning relations. Keep readable off-window and below-threshold links distinct. Only readable crossed active peers qualify for Also in. Apply the combined 16,384 limit to returned relation and Also in rows only.

#### Scenario: TR16 Hidden and visible links
- **WHEN** links include manual, successor, split and merge facts in both directions, with inaccessible peers and readable unlisted and uncrossed peers
- **THEN** one flag covers every inaccessible link without peer ID, title, direction, time, kind or count, and only readable links retain their details and existing order

#### Scenario: TR17 Mask history at source
- **WHEN** a snapshot includes an incident with a restricted merge target or split origin
- **THEN** no hidden ID or `mergedMembers` value appears in the snapshot, including serialized history. Local actors, `closedBy`, `closedByRemoved`, times, ownership and `canReopen` keep their original meaning

#### Scenario: TR18 Other placements and moves
- **WHEN** a member moved to an inaccessible peer and is also active in other incidents, some inaccessible or uncrossed
- **THEN** the hidden move has no departure kind, time or destination, Also in contains only readable active crossed alternatives once each, and a readable historical destination never changes to a later one

#### Scenario: TR19 Combined relation budget
- **WHEN** a page or refresh has 16,384 readable links and member-peer pairs together, plus inaccessible ones, then one more readable pair
- **THEN** the first succeeds even with many hidden peers and the next gives console_read_failed without a partial result, including when links alone overflow

#### Scenario: TR20 No inferred link
- **WHEN** an alert shares an inaccessible placement but the parent has no explicit link to it
- **THEN** the placement adds neither an Also in reference nor a hidden-link indication, and a refresh requesting only links returns no member rows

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

### Requirement: Resolve source names only for returned IDs

Each current console projection SHALL return the active configuration's optional name for each source UUID it already discloses, in the same consistent read. A name SHALL NOT authorize a read or identify a source. The projection SHALL NOT publish a directory, change feed eligibility or create activity for a configuration edit.

#### Scenario: SN5 Alert snapshots and current feed rows
- **WHEN** a viewer reads a firing snapshot and then a feed with repeated activity, a resolution, an excluded alert and a lookahead
- **THEN** each returned `AlertView.sourceInstance` has its matching nullable `sourceName`, including a resolved current row. No name comes from an excluded, missing or lookahead-only row, notice, entry or wake-up
- **AND** the cursor, counts, order, `more` and `heldBack` are unchanged by names

#### Scenario: SN6 Incident opening scopes
- **WHEN** a reader receives a snapshot, a live window and an off-window update for readable crossed incidents
- **THEN** `ConsoleIncidentView.namespaceSourceName` uses the exact lowercase source UUID in `namespace`, never a member's name or the historical name. A shared text namespace and a null namespace have no source name
- **AND** hidden parents, hidden peers and uncrossed incidents supply no names, even in relations or counts

#### Scenario: SN7 Members follow the readable parent
- **WHEN** a reader pages firing and departed members, accepts arrivals and refreshes loaded IDs, including an expired alert and one in another incident
- **THEN** `ConsoleIncidentMember.sourceName` follows its own `source` even in a shared namespace. Missing alert details return neither ID nor name. Other incidents supply only the existing allowed references
- **AND** direct reads of an unreadable parent keep the same refusal as a missing one, even for an empty refresh. A caller cannot request labels by guessing alert IDs

#### Scenario: SN8 Publication between reads
- **WHEN** publication commits during a read and a later read projects the same versions after a rename, disable, name removal or source removal
- **THEN** the first read sees one consistent configuration. The next sees the new spelling, retains a configured disabled source's name or drops the absent name or source. No active match gives no name. An empty feed need not resend unchanged alerts
- **AND** old clients can ignore each extra field. The new generated models read an omitted field as null without changing existing fields or call arguments

### Requirement: Return search evidence only for the selected window

Both incident list calls SHALL accept optional text and opening bounds inside the existing query. Validate after admission and before list work. Return summary-only reasons in the same view as the rows. A console requesting any of these choices SHALL reject an answer without evidence that the server supports them. Do not change the ledger, rights or read budget.

#### Scenario: SG7 A scoped window without an event
- **WHEN** a viewer reads a snapshot and then a feed with an empty activity page after a summary changes, including while a concurrent write commits
- **THEN** each answer agrees with one committed view, even at the same incident version. `summaryMatches` maps only returned summary-only incident numbers to true for current or false for past. It is present even when empty.
- **AND** unfiltered totals, stamp, rules and threshold counts keep their scope. With the same cursor and data, entries, off-window updates, `more`, watermark, `heldBack` and next cursor match an ordinary read. No match metadata attaches to independent updates

#### Scenario: SG8 No hidden influence
- **WHEN** an outsider varies the search while only another team's incidents, peers, owners, placements and higher ranks change, then loses the last grant or reads under deny-all
- **THEN** at fixed readable facts, numbers, order, omissions, reasons and names stay the same. A guessed hidden value behaves like an absent value. No hidden name appears in a failure. Deny-all returns no rows, matches or reasons
- **AND** admin and newly granted reads include only what their own view permits. An old cursor grants nothing. Anonymous, removed and locally refused callers receive no business validation or result

#### Scenario: SG9 ID-5 before list work
- **WHEN** an admitted caller sends either method an impossible date, missing or invalid offset, empty bound, excess precision, equal or reversed range or invalid text, including with both slots occupied
- **THEN** for a decoded query return HTTP 400 with a typed `IncidentConsoleException` code `invalid_q`, `invalid_from`, `invalid_until` or `until_not_after_from`, in that priority. Check the instants after offset conversion. Never take a list slot, run list SQL, return a default result or expose a supplied value
- **AND** accept uppercase T, seconds, optional one to nine fractional digits and Z or signed HH:MM, with real calendar and UTC years 0001 to 9999, hours 00 to 23 and minutes and seconds 00 to 59. Reject malformed wire types without data

#### Scenario: SG10 Mixed clients and servers
- **WHEN** a previous client omits the new fields, or a new client gets old answers with both match totals but no `summaryMatches` for text alone, either bound alone or a combined query
- **THEN** old requests keep their rows and totals. For any new choice, including empty results and Ended only, the console applies neither a snapshot nor a feed answer lacking the map. Show Error, keep only an earlier accepted same-query view as stale, and never retry with fewer choices
- **AND** check current generation and rights first. A compatible response with an empty map succeeds. Existing choices alone still follow IQ8

#### Scenario: SG11 Quiet and saturated searches
- **WHEN** a connected search stays off tab without events, two admitted reads are held, a third arrives and one admitted read exhausts its budget
- **THEN** the ordinary ten-second check still reads the applied query. The third receives `console_read_busy` without waiting in a server queue. The expired read returns `console_read_failed` with no partial result. A released slot admits a new read. No extra poller starts

### Requirement: Count readable open groups and label returned teams

Both list calls SHALL accept optional grouping. Count each represented group over all matching opens in the window's committed view. Only under team grouping, supply team key and name for every returned assigned incident, including ended rows and updates. Grouping SHALL NOT change rights, rank, matching, totals, activity, update membership, cursor or budget. A grouped console SHALL reject a response without the count map before applying any part of it.

#### Scenario: SG7-G Quiet or concurrent changes
- **WHEN** a team is renamed, a person acknowledges an incident or a match beyond place 500 changes a count during a read, then the viewer receives another snapshot or an empty activity page
- **THEN** each window uses one committed view. The next view reflects the new facts even at equal incident version. For grouped requests `groupCounts` maps exactly the returned open decimal incident numbers to full positive counts, equal within each identity. Under team grouping every returned incident with a team carries `teamKey` and `teamName`, also in `updates`
- **AND** compared at the same cursor and view without grouping, IDs, reasons, stamp, threshold counts, totals, entries, more, heldBack and next cursor agree. `groupCounts` covers only the open rows of the window. Apart from the two team fields, `updates` is the same with and without grouping

#### Scenario: SG8-G Invisible competitors
- **WHEN** a viewer varies grouping and search while inaccessible incidents, namesakes, owners, rules, members, peers and high ranks change, then loses access or reads under deny-all
- **THEN** at fixed readable facts no label, disambiguating key, count, order, omission, match reason or error changes. Hidden names never appear in failures. A group absent from the open window contributes no heading or map entry, even if a readable update names its team. Deny-all returns no rows, an empty grouping map and zero counts. A cursor confers no rights
- **AND** newly granted readers and admins see only what their current scope admits. Anonymous, removed and locally refused callers get no business data

#### Scenario: SG9-G Wire choices
- **WHEN** a previous client omits grouping or an admitted caller sends team, rule, owner, an unknown enum or a wrong type to either call
- **THEN** absence or null keeps the ordinary answer without grouping fields. The three named choices keep the same matches. Invalid values fail without business data or a fallback query

#### Scenario: SG10-G Mixed responses
- **WHEN** a grouped snapshot or feed returns both totals and search evidence but no grouping map
- **THEN** after checking generation and access, reject the entire response, even for empty or Ended only results. Show Error with only an earlier accepted same-query view as stale. No cursor, ledger, source, panel, speech or badge update comes from the rejected page. Retry only the same criteria
- **AND** an empty map succeeds for no open rows. A heading whose incident has no count in the map shows no number. SG10 still applies independently to text and bounds. An obsolete refusal or error does not affect a newer view

#### Scenario: SG11-G Quiet and busy grouped reads
- **WHEN** a grouped list stays off tab without events, two reads occupy both slots and a third arrives, then a deadline expires
- **THEN** the ten-second check reads the applied criteria. The third read gets `console_read_busy` without queuing. Expiry gives `console_read_failed` without partial results. The next admitted read can reuse the released slot. SR1 through SR5 apply without a new poller

### Requirement: Return evidence for exact filters

Both incident list calls SHALL return `selectedNames` in the window whenever any name restriction applies, even if empty. Resolve only eligible specific choices, independent of other filters, in the same view. A choice result SHALL carry the same `accessStamp` as a list under the same rights. Preserve existing incident read admission, deadline and ledger behavior.

#### Scenario: NF11 Quiet and empty windows
- **WHEN** a team or monitor changes name, a person leaves or an assignment changes at equal incident version, then a snapshot and a feed with no activity match no rows
- **THEN** refresh each still eligible selection even on an empty intersection, drop unavailable labels and preserve the criterion. Shortcuts alone give an empty collection. Without name filters omit the field. At the same cursor and data keep entries, updates, watermark, heldBack, more and next cursor identical to the same query without names. No selection data attaches to independent updates

#### Scenario: NF12 Two places and one deadline
- **WHEN** two incident reads occupy the budget, a viewer asks for a menu, or a held menu takes the last place and a list arrives, then an admitted menu exhausts the injected deadline
- **THEN** the third request gets `console_read_busy` without database work. The expired request returns `console_read_failed` without partial results, retains its place until the driver settles and allows a later read. No input, actor address or returned choices enter diagnostics

#### Scenario: NF13 Mixed server answers
- **WHEN** a filtered snapshot or feed from an older process includes totals, search evidence and group counts but lacks selectedNames, even with no matches, only a shortcut or Ended only
- **THEN** check generation and rights first. Reject the entire answer as Error, retain only previously accepted same-query data marked stale and retry the same criteria by snapshot. No cursor, panel, speech, badge or update advances. Accept an empty collection. Keep the existing checks for other options

#### Scenario: NF14 Old calls and new admission
- **WHEN** older clients omit every new field and callers try the new unary method through the generated protocol and raw dispatch
- **THEN** old requests retain their results and shape. Apply AC1 to AC4 and AC16 to the method, refuse anonymous or removed callers without business data, and keep teams.search admin-only. Invalid business inputs confer no access

### Requirement: Return private choices with incident windows

Each incident snapshot and feed window SHALL carry the caller's saved views in the same database read, even when no incident matches. Never execute saved queries to build that collection. View writes SHALL NOT affect incident activity, versions, cursors or access stamps.

#### Scenario: PV11 Private projection
- **WHEN** a viewer and admin take snapshots and empty feed pages with different saved views, including ten searches, while a second device edits them
- **THEN** each sees only their own rows in stable folded name order, including an explicit empty collection. A read already holding its snapshot keeps its set. The next sees the edit without incident activity or a changed stamp

#### Scenario: PV12 Bounded projection
- **WHEN** a caller with ten views reads a grouped source query and a plain query with no matches
- **THEN** count one bounded personal lookup per window inside the current budget and no additional search statements with ten saved views versus zero. Rows, omissions, cursor eligibility and held-back signal do not change
