# Spec delta

## ADDED Requirements

### Requirement: Read incidents through the local console boundary

Incident console reads SHALL use the existing development and test console access policy before validating incident inputs or reading data. Replies SHALL contain only console display fields and the metadata needed to page and follow changes. They SHALL NOT contain note text, raw or canonical payloads, rule bodies, fingerprints, credentials, or database diagnostics.

#### Scenario: CF1 local reads are separate from operator access
- **WHEN** a loopback client with an allowed Host and Origin uses an API or all process in development or test without any machine credential
- **THEN** it can read the incident console and cannot use that read access for an operator mutation or a private note read

#### Scenario: CF2 denied requests do not inspect incidents
- **WHEN** a request has a non-loopback peer, a refused Host or Origin, an absent request context, a disallowed run mode or the worker role
- **THEN** each new read refuses access before inspecting identifiers or reading the database, and returns no incident data; a forwarded address does not change the result

#### Scenario: CF3 sensitive fields stay inside their boundaries
- **WHEN** an incident has shared values, an operator note, associated raw and canonical events, and output subscribers
- **THEN** the authorized console receives the approved display values but no private or raw content, the values and notes do not appear in transport output, logs or errors, and the change does not add or modify any delivery intent

### Requirement: Capture the incident window and counts together

An incident snapshot SHALL return at most 500 crossed incidents, ordered with open first by display severity and newest opening, then ended by latest visible change. The same read SHALL return the full listed-category and hidden-category totals, the presence of active correlation rules, and a feed cursor. The totals SHALL cover the same committed database view as the rows and exclude closed uncrossed incidents.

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

### Requirement: Follow incident changes without splitting the current view

The incident feed SHALL follow the durable activity cursor and watermark. It SHALL return current crossed incident views for incident effects on the page and a current ordered window with all four totals from the same database view. Current views are not historical versions. The response SHALL report whether activity is held back even when no eligible row or total changed.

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

Incident reads SHALL use short read-only database transactions and SHALL NOT acquire incident writer locks. When concurrent read capacity is full, the server SHALL return a retryable busy result without starting another read. A read that exceeds its request budget SHALL stop issuing database work and return a sanitized error without a partial result.

#### Scenario: CF25 competing reads get a bounded busy result
- **WHEN** both incident reader slots are occupied and another authorized read arrives
- **THEN** it receives a typed busy result before database admission, neither existing read is cancelled, and a fresh request can succeed after a slot becomes available

#### Scenario: CF26 the read deadline closes its transaction
- **WHEN** one incident read exhausts its shared deadline at pool admission or between database steps, with another writer able to commit independently
- **THEN** it returns no partial page, releases any read transaction and slot, and a later read can see the independent writer's commit without changing that writer's outcome
