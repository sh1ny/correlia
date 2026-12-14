# Incident lifecycle delta

## MODIFIED Requirements

### Requirement: Incident status is open, resolved or closed

An incident SHALL have exactly one status: `open`, `resolved` or `closed`. It SHALL open on its first member, including a member moved by split. It SHALL resolve automatically only when it has no active member left. It SHALL close only through manual close or as the source of a manual merge. `closed` SHALL be final. Status changes SHALL NOT depend on acknowledgement or observation count. Elapsed time alone SHALL never change status.

#### Scenario: Open, then resolve when the last member clears
- **WHEN** a firing alert opens an incident, a second alert joins, the first clears and then the second clears
- **THEN** the incident is `open` after each of the first three steps and `resolved` after the last

#### Scenario: Closed is final
- **WHEN** an operator closes an open incident and a member alert of it later clears and fires again
- **THEN** the incident stays `closed`, and the re-fire never sets it back to `open` or `resolved`

### Requirement: One incident per group admits new members

For each group address (tenant, rule ID, group digest) at most one incident SHALL be admitting new members. Several `open` incidents of one group MAY exist when older ones end admission or an operator creates a split. An automatic new member SHALL join only an incident with its current digest. Manual moves, existing memberships and a returning alert's rejoin SHALL NOT change stored keys.

#### Scenario: COR-1 concurrent problems enter one uncapped group
- **WHEN** two writers on separate connections each add a distinct firing alert, concurrently, to the same uncapped group of a rule with a threshold of two distinct active alerts and no incident
- **THEN** exactly one incident exists for the group with both alerts as active members, it is crossed, and the ledger holds exactly one `threshold_crossed` entry for it

#### Scenario: ID-1 delimiter-bearing tuples open two incidents
- **WHEN** alerts arrive for the groups `(host='a|service=b', service='c')` and `(host='a', service='b|service=c')` of one rule
- **THEN** two incidents exist with different group digests

#### Scenario: A second admitting incident is rejected by the store
- **WHEN** a write tries to make a second incident of the same group `open` and admitting
- **THEN** the store rejects it and the transaction changes nothing

### Requirement: The admission marker is a latch

An incident SHALL admit new members only while it is `open` and its admission marker is set. The marker SHALL be set at automatic opening, kept through an automatic resolve, and cleared for good when the cap ends admission or the incident is closed. An incident opened by a split SHALL start and remain non-admitting.

#### Scenario: A resolve keeps the marker
- **WHEN** an uncapped incident's only member clears and the incident resolves
- **THEN** its admission marker is still set, it admits nothing while `resolved`, and the partial unique index ignores it

#### Scenario: A close clears the marker
- **WHEN** an operator closes a resolved incident whose marker is set
- **THEN** the marker is cleared and stays cleared

#### Scenario: A close after the cap keeps the cap as the reason
- **WHEN** the cap ends an incident's admission and an operator then closes it
- **THEN** the incident is `closed`, its marker stays cleared, and the reason admission ended is still `cap`

### Requirement: Every visible incident change is recorded in the ledger

Each visible incident effect SHALL write one incident activity entry with the new version and change kind. Automatic kinds are `opened`, `member_joined`, `member_rejoined`, `member_left`, `severity_changed`, `threshold_crossed`, `admission_ended`, `resolved` and `reopened`. Manual kinds are `closed`, `acknowledged`, `unacknowledged`, `merged_in`, `merged_out`, `split_out`, `split_opened`, `linked`, `note_added` and `threshold_crossed`. Counting or a host-only move alone SHALL NOT write an entry. Rollback SHALL leave no entry.

#### Scenario: Opening and crossing at once
- **WHEN** a rule counting distinct active alerts with a threshold of one opens an incident
- **THEN** the ledger holds `opened` at version 1 and `threshold_crossed` at version 2, both naming the pipeline actor and causing event

#### Scenario: A reopen that crosses
- **WHEN** a resolved incident below its threshold of two observations reopens on an observation that reaches the count
- **THEN** its ledger gains exactly `reopened` at the next version and then `threshold_crossed`, and no `member_joined`

#### Scenario: Each change kind names its actor and cause
- **WHEN** an incident goes through the following effects: opened, joined, crossed, severity changed, left, rejoined, resolved, reopened, acknowledged, unacknowledged, admission ended and closed
- **THEN** each entry has its own next version; pipeline entries name the pipeline actor with the causing event and raw IDs, and operator entries name the operator with no cause

#### Scenario: A failed change leaves no entry
- **WHEN** an operator close fails with `stale_version`
- **THEN** no activity entry exists for it

## REMOVED Requirements

### Requirement: An operator transaction acts on one incident

**Reason**: Merge and split must commit both sides together. A single named pair also lets a link invalidate both incident versions without violating lock order.

**Migration**: Use `One operator action has a fixed lock plan` below. An operator still cannot combine separate actions or mix operator and automatic work in one transaction.

## ADDED Requirements

### Requirement: One operator action has a fixed lock plan

Each operator transaction SHALL run one awaited action on its declared incident or pair, including a split child created in that transaction. It SHALL NOT apply an alert change. For moves it SHALL recheck the moved alerts' active memberships after taking their alert locks and before incident locks. A missing exact group SHALL roll back and restart with a fresh plan. Another action in either order SHALL fail with `operator_scope` and the transaction SHALL roll back.

#### Scenario: A second action is refused even on the same incident
- **WHEN** a caller attempts two operator actions in one writer transaction, on the same incident or two different incidents, or mixes an acknowledgement with an alert change in either order
- **THEN** the writer reports `operator_scope`, the transaction rolls back and no mutation or ledger entry survives

#### Scenario: A pair locks in canonical order
- **WHEN** a merge names the higher incident ID first while another writer already holds the lower incident's row, or the corresponding buckets are requested in reverse order
- **THEN** the merge holds neither higher incident row nor a bucket out of order while it waits, and the two writers do not deadlock

### Requirement: Merge moves the source's firing members

A merge SHALL move all active members of one open incident into a distinct open incident of the same tenant and rule, then close the source and end its admission. It SHALL leave both incidents' policies, ownership, previous notes and history on their original incident. It SHALL keep membership history and move only the active memberships of that rule. The source SHALL record the target as its merge destination.

#### Scenario: Merge across keys uses the chosen target
- **WHEN** an operator merges an open source into an open target of the same rule with different groups, owners, caps and counts, and the target previously held an inactive row for one of the source's active members
- **THEN** the source is closed and empty with the target recorded, while the target remains open with each moved member active exactly once; a reactivated target row keeps its first join, the source rows retain their history, and both owners, policies, observation counts and previous notes are unchanged
- **AND** the ledger holds one `merged_out` and one `merged_in` at the respective next versions, plus a separate first crossing only if the target reaches threshold

#### Scenario: A merged group keeps normal admission
- **WHEN** the merged source and the target have different group keys, a brand-new alert matches the source's group, and a moved alert later updates, clears and fires again while the target remains open and the rule still selects it
- **THEN** the new alert opens or joins its own group's incident, while the moved alert updates and rejoins the target without duplicating membership or reopening the merged source

#### Scenario: A merge cannot change rules or reopen an incident
- **WHEN** the two incidents have different rule IDs, or either is resolved or closed
- **THEN** merge reports `incompatible_rule` or `incident_not_open`, respectively, even if a version is stale, without modifying either incident or producing ledger, crossing or delivery effects; a separate link is permitted

### Requirement: A merge counts moved members under the target policy

Manual moves SHALL update active counts, severity and host reference counts without adding observations. For a merge into a host-counting target with a different selector, the writer SHALL compute the host from the moved alert's latest applied retained observation. Missing evidence SHALL contribute no host until another firing report. Neither move SHALL reduce an incident's peak or reset its crossing latch.

#### Scenario: Host policy changes while some evidence has expired
- **WHEN** the target counts distinct hosts using a different selector, one source member's latest retained observation supplies a host already present in the target, another's gives a new host, and another's observation has expired
- **THEN** all three remain firing in the target, one supplies a new distinct host, one increments an existing host reference count and one has no contribution until it reports; neither observation count changes and no old evidence is retained for the merge

#### Scenario: Active severity is recalculated
- **WHEN** a merge moves critical and warning members into a target with lower severity and the critical member then clears
- **THEN** the source has no current severity and retains its peak, the target reaches critical peak and then its current severity falls to the highest remaining member, and the clear leaves no active membership of that alert under the rule

### Requirement: Split moves one firing member into a non-admitting incident

A split SHALL move one active member out of an open incident with at least two active members. The child SHALL open at the action time under the source rule, group and opening policy, unowned and with zero observations. It SHALL NOT admit new members or become the group's automatic predecessor or reopen candidate. The source SHALL keep its owner, admission and history.

#### Scenario: Split a firing alert and keep the original group
- **WHEN** an operator splits a firing member from an incident with at least two members, another alert matches the group, and the split member reports before clearing
- **THEN** the new incident holds only the moved member and keeps receiving its updates, while the other new alert follows ordinary admission and the source continues under its original cap and owner
- **AND** the ledger holds `split_out` on the source and `split_opened` at version 1 on the new incident, with one first-crossing entry if the new incident's own count meets its threshold

#### Scenario: A split child does not take over succession after it clears
- **WHEN** a split member clears and fires again, or a new alert arrives after the original group's admitting incident resolves
- **THEN** the cleared split remains resolved and ordinary group admission, reopen and predecessor selection ignore the split child; normal former-member and cap rules apply at the ordinary destination

#### Scenario: Refuse a split with no valid division
- **WHEN** the source is resolved or closed, the named alert is not an active member of the source, or it is the source's only firing member
- **THEN** split is refused without opening a new incident, changing membership or writing an effect

### Requirement: Incident pairs have one link

An authorized operator SHALL be able to link two distinct existing incidents of the same tenant, regardless of rule or status. A pair SHALL have at most one link regardless of argument order. A manual link SHALL NOT replace an existing link. A new standalone link SHALL raise both incidents' versions and SHALL NOT change lifecycle or generate a delivery. Merge and split links SHALL be folded into the move's entries.

#### Scenario: Related incidents can be linked without moving alerts
- **WHEN** an operator links a closed incident to an open incident of another rule
- **THEN** one manual link exists, both incidents have one `linked` entry at their next versions, and their memberships, admission, owner, status, crossing work and deliveries are otherwise unchanged

#### Scenario: Existing links keep their original reason
- **WHEN** an operator tries to link a capped predecessor to its successor in reverse order, or attempts a second standalone link after the first
- **THEN** the pair retains exactly one link with its original reason and direction and neither incident gains a version or ledger entry from the duplicate request

#### Scenario: A link cannot cross tenants
- **WHEN** an operator links two existing incidents of different tenants
- **THEN** the call reports `incompatible_tenant` and no link, version or ledger entry changes
