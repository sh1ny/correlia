# Spec Delta

## MODIFIED Requirements

### Requirement: Alert visibility follows crossed teams

For an alert, the server SHALL use all current and past placements in incidents that crossed threshold and have a team. If any qualify, only members of at least one such team and installation admins may read the alert. Otherwise the exact stored team key decides. A null or unknown key allows all active people. A known key requires membership or admin. This governs alert snapshots, live alert entries and current rows, and stored simulation, not membership facts inside a readable incident.

#### Scenario: TR1 Past teams win
- **WHEN** a Red alert leaves a crossed Red incident, joins a crossed Blue incident, has an old unassigned placement and carries a Green label
- **THEN** Red and Blue members and an admin see it, but a Green-only operator and an outsider do not, even after both incidents end and the alert fires again

#### Scenario: TR2 Crossing changes access
- **WHEN** a Payments label and an unlabelled alert each have an uncrossed Red group and a crossed unassigned incident
- **THEN** the first follows Payments and the second is public until Red crosses, then both follow Red without an alert update

#### Scenario: TR3 Registered key
- **WHEN** a key matches only a display name, then a team registers that exact key and later renames itself
- **THEN** the alert is public before registration and restricted afterwards, including after the rename, while a missing key stays public

#### Scenario: TR4 Fresh install and upgrade keep the firing index
- **WHEN** a fresh installation and a populated previous installation start twice and process labelled alerts without a team registry entry
- **THEN** there is no registered team, old alerts retain their IDs and null keys until a winning update, new winners store their exact labels and all signed-in readers see the same firing alerts
- **AND** both installations retain one valid, non-unique `alerts_firing_id_idx` on `alerts(id)` restricted to `status = 'firing'` after restart

#### Scenario: AS22 Registration without a new observation
- **WHEN** a fixture registers a stored key while an upgraded null-key alert and a newly labelled alert have no crossed team placements
- **THEN** the latter disappears for outsiders from snapshots, feed results and stored simulation, the old one remains public until an applicable update or team crossing, and the admin retains access
