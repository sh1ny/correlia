## ADDED Requirements

### Requirement: Return private choices with incident windows

Each incident snapshot and feed window SHALL carry the caller's saved views in the same database read, even when no incident matches. Never execute saved queries to build that collection. View writes SHALL NOT affect incident activity, versions, cursors or access stamps.

#### Scenario: PV11 Private projection
- **WHEN** a viewer and admin take snapshots and empty feed pages with different saved views, including ten searches, while a second device edits them
- **THEN** each sees only their own rows in stable folded name order, including an explicit empty collection. A read already holding its snapshot keeps its set. The next sees the edit without incident activity or a changed stamp

#### Scenario: PV12 Bounded projection
- **WHEN** a caller with ten views reads a grouped source query and a plain query with no matches
- **THEN** each window adds one bounded personal lookup inside the current budget and no incident search per saved view. Rows, omissions, cursor eligibility and held-back signal agree with the same read without saved views
