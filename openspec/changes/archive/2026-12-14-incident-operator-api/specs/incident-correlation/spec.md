# Incident correlation delta

## MODIFIED Requirements

### Requirement: One durable work item for the first crossing

The incident writer SHALL create one durable intent keyed by incident and `threshold_crossed` in the crossing transaction, independent of outputs. Pipeline work SHALL identify its cause event. An operator crossing SHALL use the action time and identify the crossing activity, without an event cause. Reopens and later crossings SHALL NOT duplicate the intent. The intent does not send notifications.

#### Scenario: Crossing without subscribers
- **WHEN** an incident crosses on opening with no incident outputs configured
- **THEN** one work item identifies the crossing version and cause and no incident delivery is queued

#### Scenario: Cause evidence expires
- **WHEN** the cause of a crossing becomes eligible for event retention with no protecting delivery
- **THEN** maintenance can remove the event and the notification intent still identifies its UUID and crossing version without retaining the payload

#### Scenario: Recross and rollback
- **WHEN** a first crossing rolls back, succeeds on retry, then the incident resolves and reopens above threshold
- **THEN** no work survives the rollback and exactly one work item remains for the committed crossing

#### Scenario: A manual move causes the first crossing
- **WHEN** a move makes an incident reach its threshold, a failed publication rolls the move back, and the same request later succeeds
- **THEN** only the committed crossing has a work item, with the crossing's version and activity ID and no event cause; subsequent retries or re-crossings add none

## ADDED Requirements

### Requirement: Serialize operator membership moves with correlation

An operator move and an automatic writer SHALL use the same group buckets, alert lock order and incident row order. Each SHALL rediscover and retry its entire transaction when a moved or newly joined alert requires an unplanned exact group. A move SHALL change only the requested rule's memberships and SHALL NOT lose an automatic join through another rule.

#### Scenario: COR-9 an automatic join commits between an operator's check and alert lock
- **WHEN** merge or split discovers the affected alert's group locks, and before the operator takes those locks or the alert lock automatic correlation commits a join through another rule
- **THEN** after locking the alert the operator detects the missing exact group even if its bucket is held, rolls back and retries with the new group, and both the new automatic membership and the intended move persist once

#### Scenario: COR-9 an automatic join waits behind the operator's held group
- **WHEN** merge or split already holds the moved alert's original group lock, and automatic correlation attempts a firing which adds a membership through another rule
- **THEN** the automatic writer cannot commit that join before the move; it continues from the committed membership after the operator releases the lock, re-planning if necessary, with one active membership per rule and no lost join

#### Scenario: COR-9 a recovery discovers its alert before a move
- **WHEN** a real pipeline recovery discovers an alert under its old incident, then a merge or split moves it before the recovery locks its alert row
- **THEN** the recovery finds the current destination, refreshing its plan when a new exact group is required, and clears both the moved membership and any other active rule membership without reviving the source

#### Scenario: A same-group join races a close through the API
- **WHEN** an automatic join and an operator close race in both commit orders
- **THEN** the join commits before close and a stale close sees `stale_version`, or close commits first and the join follows the normal successor policy, with no duplicate admitting incident
