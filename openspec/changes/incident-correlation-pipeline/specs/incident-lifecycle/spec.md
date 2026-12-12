# Spec Delta

## MODIFIED Requirements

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
