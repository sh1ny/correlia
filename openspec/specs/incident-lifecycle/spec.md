# incident-lifecycle Specification

## Purpose
Defines how Correlia stores incidents and their member alerts, which lifecycle transitions an incident can make, and the rules every writer of incident state follows.

## Requirements

### Requirement: Incident status is open, resolved or closed

An incident SHALL have exactly one status: `open`, `resolved` or `closed`. It SHALL open on its first member, including a member moved by split. It SHALL resolve automatically only when it has no active member left. It SHALL close only through manual close or as the source of a manual merge. `closed` SHALL be final. Status changes SHALL NOT depend on acknowledgement or observation count. Elapsed time alone SHALL never change status.

#### Scenario: Open, then resolve when the last member clears
- **WHEN** a firing alert opens an incident, a second alert joins, the first clears and then the second clears
- **THEN** the incident is `open` after each of the first three steps and `resolved` after the last

#### Scenario: Closed is final
- **WHEN** an operator closes an open incident and a member alert of it later clears and fires again
- **THEN** the incident stays `closed`, and the re-fire never sets it back to `open` or `resolved`

### Requirement: Acknowledgement records an owner without changing status

Acknowledging an `open` or `resolved` incident SHALL record the owner, the acknowledging actor and the time. Acknowledging it as another actor SHALL replace the owner. Unacknowledging SHALL clear the owner. None of these SHALL change status, membership, admission or threshold state. A reopen SHALL keep the owner. Acknowledgement of a `closed` incident SHALL be refused.

#### Scenario: Ownership transfers and both actions are kept
- **WHEN** actor A acknowledges an open incident and actor B then acknowledges it
- **THEN** the owner is B, the status is still `open`, and the ledger holds both acknowledgements with their actors and times

#### Scenario: Acknowledging a closed incident is refused
- **WHEN** an actor acknowledges a `closed` incident
- **THEN** the call fails with `incident_closed` and the incident's version and owner are unchanged

#### Scenario: A reopen keeps the owner
- **WHEN** an acknowledged incident resolves and is reopened within its reopen window
- **THEN** it is `open` with the same owner

### Requirement: Operator changes carry the version they saw

Acknowledge, unacknowledge and close SHALL take the incident version the operator saw. A version that is not current SHALL fail with `stale_version` and change nothing. An action on an incident that does not exist SHALL fail with `not_found`. On a `closed` incident the closed outcomes come first, whatever the version: close reports `already_closed`, and acknowledge and unacknowledge fail with `incident_closed`. Every change to an incident SHALL increase its version by one per recorded effect.

#### Scenario: A stale version is refused
- **WHEN** an operator closes an incident with version 3 after a member joined and moved it to version 4
- **THEN** the close fails with `stale_version` and the incident stays `open` at version 4

#### Scenario: The current version is accepted
- **WHEN** an operator acknowledges an incident with its current version
- **THEN** the owner is set and the version increases by one

#### Scenario: An unknown incident is not found
- **WHEN** an operator acknowledges an incident ID that does not exist, either alone or in a transaction that holds another incident's group lock
- **THEN** the action fails with `not_found` and no incident or ledger entry changes

### Requirement: Manual close keeps firing members attached (D6)

A manual close SHALL apply to an `open` or `resolved` incident and SHALL end its admission. Still-firing members SHALL stay active members of the closed incident and SHALL NOT reopen it. A severity change of such a member SHALL update the closed incident's severity.

#### Scenario: COR-7 close while alerts still fire
- **WHEN** an operator closes an incident while two of its members are firing and one of them then changes from warning to critical
- **THEN** the incident is `closed` with both members active and current severity critical, and no new incident exists

#### Scenario: Closing a closed incident changes nothing
- **WHEN** an operator closes an incident that is already `closed`
- **THEN** the call reports `already_closed` and the version does not change

### Requirement: A re-fire after close is a new alert of its group

When a member that was still firing when its incident was closed clears and later fires again, it SHALL be handled as a new alert of its current group, keeping its former-member cap exemption, and SHALL never join the closed incident. The incident it lands in SHALL get a link from the closed incident with reason `closed`, unless that pair is already linked, even after a key change. If the rule does not select it then, the link SHALL wait for its next applied firing the rule selects.

#### Scenario: COR-7 a re-fire after close starts a linked incident
- **WHEN** a member of a closed incident clears and then fires again, and its group has no incident other than the closed one
- **THEN** a new `open` incident holds it, linked to the closed incident as its predecessor with reason `closed`

#### Scenario: A re-fire after close joins an admitting successor
- **WHEN** incident A is closed while member X fires, another alert opens incident B in the same group, and X then clears and fires again while B is open and B's cap admits X
- **THEN** X is an active member of B, B is linked to A with reason `closed`, and A stays `closed`

#### Scenario: A re-fire after close reopens a recently resolved successor
- **WHEN** incident A is closed while member X fires, B opens in the same group and resolves, and X clears and fires again within B's reopen window and B's cap admits X
- **THEN** B is `open` again with X as an active member, B is linked to A with reason `closed`, and A stays `closed`

#### Scenario: A former member's own open incident wins over the closed incident's rule
- **WHEN** X and Y are members of incident A with a 3600-second reopen window and both clear, so A resolves with its admission marker set; a rule edit sends X into incident B, an operator closes B while X fires, and X clears; a later edit restores A's grouping, Y fires within A's window and reopens A; and X fires again past A's cap
- **THEN** X's original row in A is active again, A still admits, A gets the `closed` link from B, and no successor of A opens

#### Scenario: A re-fire after close keeps an existing link
- **WHEN** incident A's cap opens successor B with a `cap` link, A is closed while member X fires, and X clears and fires again while B admits it
- **THEN** X is an active member of B, and A and B keep exactly one link, with reason `cap`

#### Scenario: The closed link is still owed after the rule is removed and restored
- **WHEN** incident A of rule R is closed while member X fires, X clears, R is removed, X fires and clears again, R is published again, and X fires
- **THEN** X lands in an incident of R that gets the `closed` link from A, and the firing while R was absent created no incident and no link

#### Scenario: A member that cleared before the close gets no closed link
- **WHEN** incident A has members X and Y, X clears while A is open, an operator closes A, a rule edit changes X's group key, and X fires again
- **THEN** X lands in an incident of the new key with no link from A

#### Scenario: A cleared-before-close member keeps the normal succession link
- **WHEN** incident A has members X and Y, X clears while A is open, an operator closes A while Y fires, and X fires again with an unchanged group key into a group with no other incident
- **THEN** X opens incident B, and B carries exactly one link from A with reason `closed`, the group's ordinary succession link

#### Scenario: A re-fire after close under a changed group key
- **WHEN** incident A is closed while member X fires, a rule edit changes X's group key, and X clears and fires again
- **THEN** X is an active member of an incident of the new key, that incident is linked to A with reason `closed`, and A stays `closed`

### Requirement: Membership is relational

Each incident SHALL record its members as one row per alert with first join, last join and leave times and an active flag. An alert SHALL have at most one active membership per rule. The active member count and each threshold count SHALL include every active member or eligible contribution under the count's own rules, with no display limit. Membership SHALL never be a document on the incident.

#### Scenario: COR-3 partial recovery shrinks only the recovered member
- **WHEN** a host alert and two service alerts on the same host are members of one incident, one service recovers and then the host recovers
- **THEN** after the first recovery only that service's membership is inactive, after the second the host's is too, and the incident stays `open` with one active member

#### Scenario: A second active membership is rejected by the store
- **WHEN** a write adds an active membership for an alert under a rule in a second incident while the alert's active membership under that rule remains
- **THEN** the store refuses the write and the first membership is unchanged

#### Scenario: COR-3 members beyond a display limit still count
- **WHEN** an incident has more active members than any page of members a reader asks for
- **THEN** its stored active member count is the full count, and it resolves only when that count reaches zero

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

### Requirement: Writers lock groups before incident rows

Every incident mutation SHALL require its exact group in the transaction's lock plan. All writers SHALL map signed group keys monotonically to 1,024 advisory lock buckets and acquire the distinct buckets once, in ascending order, before alert and incident locks. Incident rows SHALL lock in ascending ID order. A missing group SHALL fail without effect even if its bucket is held. No writer SHALL extend the plan after acquisition.

#### Scenario: A batch locks incident rows in ascending ID order
- **WHEN** a transaction's changes reach the higher-ID incident before the lower one, and another transaction holds the higher-ID row
- **THEN** the transaction waits for the higher-ID row while it already holds the lower-ID row

#### Scenario: A recovery batch locks incident rows in ascending ID order
- **WHEN** a transaction applies only cleared changes, which reach the higher-ID incident before the lower one through the alerts' memberships, and another transaction holds the higher-ID row
- **THEN** the transaction waits for the higher-ID row while it already holds the lower-ID row, and both alerts leave their incidents after the release

#### Scenario: No incident row is locked while a group lock waits
- **WHEN** a transaction applies changes in two groups while another transaction holds the higher group lock
- **THEN** the first transaction waits for that group lock holding the lower group lock and no incident row lock, and both changes join their incidents after the release

#### Scenario: COR-2 a join races a close
- **WHEN** an operator closes the group's admitting incident with the version it read while another writer, on a separate connection, adds a new firing alert to the same group, in both lock orders
- **THEN** neither call fails with anything but `stale_version`; when the close locks first, the alert opens a new incident linked to the closed one; when the join locks first, the alert stays attached, the close fails with `stale_version`, and the same close with the reloaded version succeeds

#### Scenario: Two multi-alert transactions in opposite group order
- **WHEN** one transaction applies an alert change for incident 20 in group G1 and then one for incident 10 in G2, while another applies changes in G2 and then G1, concurrently
- **THEN** each takes both group locks before any incident row, locks incident 10 before incident 20, both commit, and no deadlock occurs

#### Scenario: Re-fires into each other's groups link closed incidents without deadlock
- **WHEN** closed incident A is in group G1 and closed incident B in G2, and on separate connections a member of A that was firing at A's close re-fires into G2 while a member of B that was firing at B's close re-fires into G1, both after a key change
- **THEN** each transaction locks both groups, since each source is the alert's latest membership, so they serialize; both commit, each landing incident has its `closed` link, and no deadlock occurs

#### Scenario: A link insert does not wait for an incident row lock
- **WHEN** one transaction holds incident A's row lock taken by the writer and another inserts a link whose predecessor is A
- **THEN** the link insert's foreign-key check does not wait for the first transaction

#### Scenario: A batch opens an incident and then joins it
- **WHEN** one transaction applies two distinct firing alerts of an empty group in order, under a rule counting three distinct active alerts
- **THEN** the first opens the incident and the second joins it, one incident exists with both members, and the ledger holds exactly `opened` at version 1 then `member_joined` at version 2

#### Scenario: A batch fires and then clears the same alert
- **WHEN** one transaction applies a firing of alert X in an empty group, then a newer recovery of X, under a rule counting three distinct active alerts
- **THEN** the first opens the incident and the second sees the membership it created: X's membership is inactive, the incident is `resolved`, and the ledger holds exactly `opened` at version 1 then `resolved` at version 2

#### Scenario: A first-seen alert locks its groups before its row exists
- **WHEN** a transaction discovers the groups of an alert that has no stored row yet, from its candidate groups alone, locks them, and only then inserts the alert row and applies its firing change in the same transaction
- **THEN** discovery returns the candidate group, no alert, incident or membership is visible to another connection before the commit, and after it the change has opened the incident with the alert as its active member

#### Scenario: A membership that moved after discovery forces a retry
- **WHEN** a transaction discovers no membership for alert X and locks group G, and before its lookups under lock another transaction commits X joining an incident in group H outside the lock set and then clearing, while another member keeps that incident open
- **THEN** X has no active membership, `prepare` reports `lock_set_stale` before any incident row is locked, the caller rolls back, and the retry, discovering H, rejoins X to that incident

#### Scenario: An active membership outside the lock set forces a retry
- **WHEN** a transaction discovers alert X's groups under rule R and locks them, and before its lookups under lock another transaction commits X as an active member of an incident under rule S, whose group is outside the lock set
- **THEN** `prepare` reports `lock_set_stale` before any incident row is locked, and X stays an active member of the S incident only

#### Scenario: A failed lock set refuses writes
- **WHEN** the per-statement hook fails while `lockGroups` takes the second of two group locks, and the caller keeps using the transaction
- **THEN** an alert change and an operator close both fail with `group_not_locked`, a second `lockGroups` call is refused, and nothing changes

#### Scenario: A write through another transaction fails
- **WHEN** a writer locks a group in one transaction and is then asked to prepare, apply or close through another transaction, while the first is still open or after it committed
- **THEN** each call fails with `wrong_transaction` before any statement runs, and no incident, membership or ledger entry changes

#### Scenario: A change without the group lock fails
- **WHEN** a writer asks to add a member to an incident whose group it did not lock
- **THEN** the call fails with `group_not_locked` and nothing changes

#### Scenario: Apply takes only the changes prepare planned
- **WHEN** a writer that holds the group locks is asked to apply a change before `prepare`, or one that `prepare` did not list, or to `prepare` a second time
- **THEN** each apply fails with `not_prepared` before any statement runs, the second `prepare` is refused, and no incident, membership or ledger entry changes

#### Scenario: Inputs changed after prepare apply as planned
- **WHEN** the caller replaces a batch entry while `prepare` runs, and empties the candidate list it built a firing change from after `prepare`
- **THEN** the replacement change fails with `not_prepared`, and the planned change joins the group's incident with the candidates it had when it was created

#### Scenario: An operator action outside the lock set is refused
- **WHEN** a transaction locks incident A's group and then acknowledges incident B of another group
- **THEN** the action fails with `group_not_locked`, and B's version, owner and ledger are unchanged

#### Scenario: A bucket collision is not a discovered group
- **WHEN** a membership appears after discovery under a different full key in a bucket the worker will acquire
- **THEN** preparation refuses the new group with `lock_set_stale` before any incident row lock and retry discovers both exact keys

#### Scenario: Different groups in one bucket
- **WHEN** concurrent writers mutate two distinct groups in the same bucket
- **THEN** they serialize and keep independent memberships, versions, activity and counts under their original stored keys

### Requirement: The writer takes each applied alert change once

The incident writer SHALL take only alert changes the alert writer applied: an applied or repaired observation, with its event ID. It SHALL never receive a duplicate, stale, late or future-dated observation or a silent confirm. Each event ID SHALL reach it at most once per committed transaction, so a counted observation is never counted twice.

#### Scenario: A duplicate observation adds nothing
- **WHEN** an observation already counted for an incident is delivered again and the alert writer classifies it as a duplicate
- **THEN** the incident's observation count, membership and version are unchanged

#### Scenario: A rolled-back count is counted once on retry
- **WHEN** a transaction counts an observation and rolls back, and the retry commits
- **THEN** the incident's observation count increased by exactly one

### Requirement: A new firing alert joins, opens or reopens

For a firing alert with no active membership under the rule, the writer SHALL choose in order: rejoin the incident of the alert's latest membership under the rule if it is `open`, whatever the alert's current group key; join the group's admitting incident if the cap admits it; reopen the group's latest incident if it resolved automatically within its reopen window; otherwise open a new admitting incident. The choice SHALL depend only on stored state and the observation's observed time.

#### Scenario: COR-5 uncapped group keeps one incident
- **WHEN** matching alerts keep arriving for an uncapped group while one member stays firing, across any span of observed time
- **THEN** every alert joins the same incident

#### Scenario: A repeated firing observation changes no membership
- **WHEN** an active member of an incident under rule R1 sends another applied firing observation
- **THEN** it stays an active member of the same incident, no incident of R1 opens, and only its severity, host contribution and observation count can change, plus a first crossing as a separate effect; the count and host updates themselves raise no version and write no ledger entry

#### Scenario: A repeat that causes the first crossing
- **WHEN** a rule counts observations with a threshold of three and an active member's applied firing observation with unchanged severity and host moves the count from two to three
- **THEN** the incident is crossed with exactly one new entry, `threshold_crossed`, and one version step, while the repeat before it, from one to two, raised no version and wrote no entry

#### Scenario: A repeat that newly matches a second rule
- **WHEN** X is an active member of an incident under rule R1, no incident of rule R2 exists, and X's next applied firing observation also matches R2
- **THEN** X stays an active member of its R1 incident, and that repeat opens an R2 incident with X as its first member

#### Scenario: A rule edit leaves active members in place (D30)
- **WHEN** an active member's rule is edited so that its next observation computes a different group key
- **THEN** the alert stays an active member of its incident and does not join an incident of the new key

### Requirement: A cleared member that fires again rejoins its open incident

When a rule still selects a firing alert as a candidate and the alert's latest membership under that rule belongs to an `open` incident, it SHALL become an active member of that incident again, even when the incident no longer admits new members and even when a rule edit changed the alert's group key. An open latest membership SHALL take precedence over any admitting incident of the alert's current key. Its first join time SHALL be kept and its last join time updated.

#### Scenario: Rejoin after a rule edit changed the key
- **WHEN** X clears while Y keeps incident A open, a rule edit changes X's group key, the new key already has an admitting incident C, and X fires again while A is still open
- **THEN** X is an active member of A again, C does not hold it, and no other incident of the new key holds it

#### Scenario: A removed rule does not reactivate a former member
- **WHEN** X clears while Y keeps incident A open, A's rule is removed, and X fires again
- **THEN** X's membership in A stays inactive

#### Scenario: Rejoin past the cap
- **WHEN** a member of an incident capped at 300 seconds clears, another member keeps it open, and the first fires again 600 seconds after the incident opened
- **THEN** it is an active member of the same incident again and no successor opens

#### Scenario: A new alert after the cap does not rejoin
- **WHEN** an alert that was never a member of that incident arrives 600 seconds after it opened
- **THEN** it does not join it

### Requirement: A former member keeps its membership row in a destination

When the selection order brings an alert into an incident where it already has a membership row, the writer SHALL reactivate that row, keeping its first join time, and the alert SHALL count as a former member there, exempt from the cap, whether or not that incident is its latest membership.

#### Scenario: A former member reopens past the cap after two key changes
- **WHEN** X opens incident A at observed time 0 under a 60-second cap and a 300-second window and clears at 10, a rule edit sends X to another group where it fires and clears, a later edit restores A's grouping, and X fires at 100 within A's window
- **THEN** A is `open` again with X's original row active and its first join time 0

#### Scenario: A former member rejoins an admitting incident that is not its latest
- **WHEN** X and Y are members of incident A with a 3600-second reopen window and both clear, so A resolves; a rule edit sends X into incident B, where X is the last member and clears, so B resolves; the edit is reverted after B's reopen window, Y fires within A's window and reopens A, and X fires again
- **THEN** X's original row in A is active again with its first join time kept and its last join time updated, and no second row for X exists in A

### Requirement: The cap ends admission and opens a linked successor

When the cap of the incident's opening rule version refuses a new member, the writer SHALL end that incident's admission permanently and open a new admitting incident for the alert, linked to it with reason `cap`. The earlier incident SHALL keep its members, stay open while any is active and resolve on its own. Admission SHALL NOT resume, even for an observation observed before the deadline but processed later.

#### Scenario: COR-5 capped incident hands new alerts to a successor
- **WHEN** a rule capped at 300 seconds has an open incident with one active member, the member sends another firing observation at 400 seconds and a distinct matching alert arrives at 400 seconds
- **THEN** the member stays in the first incident, the distinct alert is in a new open incident linked to the first with reason `cap`, and the first incident no longer admits

#### Scenario: Admission does not resume for an earlier observation processed late
- **WHEN** admission ended at 400 seconds and an alert observed at 100 seconds is processed afterwards
- **THEN** it joins the successor, not the first incident

#### Scenario: COR-5 each incident resolves only on its own members
- **WHEN** the successor's members all clear while the first incident's member still fires
- **THEN** the successor is `resolved` and the first incident is still `open`

### Requirement: A resolved incident reopens within its reopen window

At the reopen step of the selection order, the group's latest incident, if resolved automatically with its admission marker still set, SHALL reopen and take an alert observed before its resolve time plus its reopen window. The window has no lower bound. A former member SHALL reopen it past the cap; a new alert the cap refuses SHALL end admission and open a successor. A window of 0 and a closed incident SHALL never reopen.

#### Scenario: Reopen inside the window
- **WHEN** an incident resolves at observed time T with a 300-second window and a matching alert observed at T+299 seconds fires, and the incident stays below its threshold after that firing
- **THEN** the same incident is `open` again with the alert as an active member; the firing does not cross the threshold, so its ledger gains exactly one entry, `reopened`, at the next version

#### Scenario: After the window a linked incident opens
- **WHEN** the matching alert is observed at T+300 seconds instead
- **THEN** a new `open` incident holds it, linked to the resolved one with reason `resolved`, and the resolved one stays `resolved`

#### Scenario: An observation from before the resolve, processed late, reopens
- **WHEN** an incident resolves at observed time T with a 300-second window and a matching alert observed at T-3600 seconds is processed after the resolve, and the incident stays below its threshold after that firing
- **THEN** the same incident is `open` again with the alert as an active member; the firing does not cross the threshold, so its ledger gains exactly one entry, `reopened`, at the next version

#### Scenario: An observation at the exact resolve time reopens
- **WHEN** the matching alert is observed at exactly T
- **THEN** the same incident is `open` again

#### Scenario: An incident resolved after its admission ended does not reopen
- **WHEN** a capped incident ended admission, then resolves at T, and a new matching alert is observed at T+10 seconds
- **THEN** the incident stays `resolved` and the alert opens or joins another incident

#### Scenario: A newer admitting incident takes a late alert
- **WHEN** an uncapped incident A resolves at T with a 300-second window, an alert observed at T+301 opens B, and a distinct alert observed at T+1 is processed while B admits
- **THEN** the late alert joins B and A stays `resolved`

#### Scenario: A newer closed incident stops an older reopen
- **WHEN** an uncapped incident A resolves at T with a 300-second window, an alert observed at T+301 opens B, an operator closes B, and a distinct alert observed at T+1 is then processed
- **THEN** the late alert opens a new incident C linked from B with reason `closed`, and A stays `resolved` although the alert falls inside A's window

#### Scenario: A window of zero never reopens
- **WHEN** the rule's window is 0 and a member fires again one nanosecond after the resolve, or one observed before the resolve is processed after it
- **THEN** a new linked incident opens in each case

#### Scenario: A cap refusal inside the window ends admission
- **WHEN** an incident resolved automatically while it admitted, so its admission marker is still set and it can reopen but admits no member, its cap has passed, and a new alert fires within its reopen window
- **THEN** the incident stays `resolved`, its admission ends with an `admission_ended` entry, and a new incident holds the alert, linked to it with reason `cap`

### Requirement: Recovery shrinks and resolves

When a member alert clears, every active membership of that alert SHALL become inactive under its group lock. An `open` incident left with no active member SHALL resolve, recording the clearing observation's observed time. A `closed` incident SHALL only lose the member. The result SHALL report how many incidents shrank and how many resolved.

#### Scenario: COR-4 one recovery resolves several incidents
- **WHEN** an alert that is the last active member of two incidents of different rules and one member among others of a third clears
- **THEN** the result reports 3 shrunk and 2 resolved, and the third incident stays `open`

#### Scenario: A clear for an alert with no membership changes nothing
- **WHEN** an alert with no active membership clears
- **THEN** the result reports zero shrunk and zero resolved and no incident version changes

### Requirement: Threshold crossing is a one-time latch

An incident SHALL start below threshold and count with its opening rule version's policy. Observations SHALL count only while it is `open`, continuing after a reopen. Only an `open` incident SHALL cross: the first time the count reaches the threshold it SHALL be marked crossed, once, and stay crossed. A cap SHALL NOT reset the count. Incidents below threshold SHALL stay stored; the default incident list (change 5) and notifications (M6) SHALL exclude them by this latch.

#### Scenario: Threshold of three distinct active alerts
- **WHEN** a rule with a threshold of three distinct active alerts receives three distinct alerts into one incident
- **THEN** the incident is below threshold after one and two members, and crossed after the third, with one crossing record

#### Scenario: A re-crossing records nothing new
- **WHEN** a crossed incident drops to two active members and then gains a third again
- **THEN** it is still crossed and there is still exactly one crossing record

#### Scenario: A reopen keeps the crossing
- **WHEN** a crossed incident resolves, reopens, and reaches its threshold again
- **THEN** it keeps its original crossing time and version, and there is still exactly one crossing record

#### Scenario: Threshold of one crosses at once
- **WHEN** a rule counting distinct active alerts or observations with a threshold of one opens an incident
- **THEN** the incident is crossed when it opens

#### Scenario: A host-less first alert under a host threshold of one
- **WHEN** a rule counts distinct hosts with a threshold of one, an alert without a host value opens an incident, and a second alert with host a joins
- **THEN** the incident is below threshold after the first alert and crosses when the second joins; the ledger holds `opened` at version 1 with no crossing entry, then `member_joined` at version 2 and `threshold_crossed` at version 3

#### Scenario: Observation count survives clears and the cap
- **WHEN** a rule counts observations with a threshold of five, two alerts send two applied firing observations each, one clears, admission ends by cap and an active member sends one more
- **THEN** the incident crosses on the fifth observation

#### Scenario: Observations stop at resolve and close and continue after a reopen
- **WHEN** a rule counts observations with a threshold of three, an incident gets two applied firing observations and resolves, an observation of another alert reopens it within its window, and a member of a second incident sends observations after that incident was closed
- **THEN** the first incident crosses on the reopening observation, and the closed incident's count and crossing do not change

#### Scenario: A below-threshold incident is marked for consumers
- **WHEN** an incident has fewer members than its distinct-active-alert threshold
- **THEN** its crossed flag is false and its crossing time is empty, which default lists and notifications use to leave it out

#### Scenario: Distinct hosts count only active members with a host
- **WHEN** a rule counts distinct hosts with a threshold of two and receives two alerts on host a, one alert without a host value and one alert on host b
- **THEN** it crosses only when host b's alert joins

#### Scenario: A closed incident does not cross on a host change
- **WHEN** a distinct-host incident with a threshold of two is closed while two members report the same host, and one of them then reports another host with the same severity
- **THEN** its host count is two, but it stays `closed` and uncrossed, with no version step and no new ledger entry

### Requirement: A member's host contribution follows its latest observation

For a distinct-host threshold, each applied firing observation of an active member SHALL set that member's host contribution from the incident's stored host selector, replacing the previous one, or removing it when the observation has no host value. A host-only change SHALL NOT raise the version or write a ledger entry; a crossing it causes SHALL be recorded as `threshold_crossed`. An alert joining or opening an incident SHALL use that incident's own host selector.

#### Scenario: A member's host changes
- **WHEN** a rule counts distinct hosts with a threshold of three, two active members report host a and one reports host c, an applied firing observation of one host-a member then reports host b, and later one with no host value
- **THEN** the incident crosses when host b is reported, with a `threshold_crossed` entry and one version step, and after the observation without a host it counts two hosts with no version step and no new entry

#### Scenario: A NUL in a host selector opens its incident
- **WHEN** a rule counts distinct hosts from a label whose name holds a NUL, and the events also carry a label whose name holds a literal `%00` in its place
- **THEN** the incident opens, its stored selector is the reversibly encoded form, and only the NUL label's values count as hosts

#### Scenario: An edited selector applies only to new incidents
- **WHEN** incident A opened under a rule version selecting the host from `labels.instance`, a later version selects it from `identity_fields.host`, two observations of the same group arrive, one joining A and one opening a successor after A's cap, and then a member of A from before the edit repeats with new values in both fields
- **THEN** the member joining A contributes its `labels.instance` value, the successor's member contributes its `identity_fields.host` value, and the repeating member's contribution moves to its new `labels.instance` value

### Requirement: Current and peak severity

An incident SHALL store current severity as the highest severity among its active members, or none when it has no active member, and peak severity as the highest severity any member ever had while a member. The order SHALL be critical, error, warning, info, unknown.

#### Scenario: Current falls, peak stays
- **WHEN** a critical and a warning member are active and the critical one clears
- **THEN** current severity is warning and peak severity is critical

#### Scenario: Severity of an active member changes
- **WHEN** an active warning member changes to critical in place
- **THEN** both current and peak severity become critical

#### Scenario: No active member
- **WHEN** the last active member clears
- **THEN** current severity is none and peak severity is unchanged

#### Scenario: Severity follows the full order
- **WHEN** members with severity unknown, info, warning, error and critical join in that order, and then clear from critical down to info
- **THEN** current and peak severity rise with each join; as they clear, current severity falls through error, warning, info and unknown while peak severity stays critical

### Requirement: Incidents keep their opening rule version

An incident SHALL store its rule ID, group digest, display parts, lock key, the configuration snapshot ID and the policy of its opening rule version: threshold unit, host selector, count, cap and reopen window. Later publications SHALL NOT change them. A removed rule's open incidents SHALL keep resolving as their members clear.

#### Scenario: An edited cap does not apply to an open incident
- **WHEN** an incident opened under an uncapped rule version and a later version caps the rule at 60 seconds
- **THEN** a new alert of the same group observed 600 seconds after opening still joins the incident

#### Scenario: An edited threshold does not apply to an open incident
- **WHEN** an incident opened below a threshold of two distinct active alerts, and a later version of the rule, with the same group keys, counts five observations
- **THEN** a second alert joining the incident crosses the threshold under the opening policy, and the incident keeps its stored unit and count

#### Scenario: A removed rule's member still updates its incident
- **WHEN** the rule of an open incident is removed and an active member then changes from warning to critical
- **THEN** the member's severity and the incident's current severity become critical, with no new incident

#### Scenario: A removed rule's incident still resolves
- **WHEN** the rule of an open incident is removed and the incident's last member clears
- **THEN** the incident is `resolved`

#### Scenario: An incident keeps its opening snapshot ID
- **WHEN** an incident opens under one publication, a later publication of the same rule lets another alert join it, and the cap then opens a successor under the later publication
- **THEN** the first incident keeps the first snapshot ID and the successor records the later one

### Requirement: Every visible incident change is recorded in the ledger

Every visible incident effect SHALL write one ledger entry with its new version and kind. Automatic: `opened`, `member_joined`, `member_rejoined`, `member_left`, `severity_changed`, `threshold_crossed`, `admission_ended`, `resolved`, `reopened`. Manual: `closed`, `acknowledged`, `unacknowledged`, `merged_in`, `merged_out`, `split_out`, `split_opened`, `linked`, `note_added`, `threshold_crossed`. Counting or a host-only move alone SHALL NOT write an entry. Rollback SHALL leave no entry.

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

### Requirement: Sub-effects fold into one ledger entry

Sub-effects SHALL fold into the main entry: `opened` includes the first member, `reopened` the returning alert, `resolved` the last member's leave, a member entry any change of current severity, and the `opened`, `reopened`, `member_joined` or `member_rejoined` entry the link it brings; `severity_changed` SHALL be written only for an active member's own severity change; `threshold_crossed` and `admission_ended` SHALL always be separate entries.

#### Scenario: A cap successor's entries
- **WHEN** a capped incident refuses a new alert, which opens a successor whose rule counts distinct active alerts with a threshold of one
- **THEN** the old incident gets one `admission_ended` entry, and the successor gets `opened` at version 1, covering the member and the `cap` link, then `threshold_crossed` at version 2

#### Scenario: A closed link added to an existing incident
- **WHEN** member X of incident A is still firing when A is closed, a rule edit changes X's group key, X clears, and X fires again into incident C of the new key, which admits, is already crossed and has no link from A
- **THEN** C gets exactly one `member_joined` entry and one version step, and the `closed` link from A exists after it

#### Scenario: The last member's clear writes one resolved entry
- **WHEN** an open incident at version 5 has one active member and that member clears
- **THEN** the incident gets exactly one entry, `resolved` at version 6, and no `member_left` entry

#### Scenario: A join that raises current severity
- **WHEN** a critical alert joins an already crossed incident whose active members are all warning
- **THEN** the incident gets one `member_joined` entry and one version step, current severity is critical, and no `severity_changed` entry is written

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
