# Spec Delta

## ADDED Requirements

### Requirement: An incident keeps its opening team

Every new ordinary incident SHALL store the team or absence of a team from the candidate rule in the raw pin, even below threshold. Neither the label nor a later rule edit SHALL assign an existing incident. A split SHALL copy the source team. Merging and linking SHALL preserve both assignments.

#### Scenario: AS6 Independent openings
- **WHEN** a Green alert matches a Red rule below threshold, a Blue rule at threshold and an unassigned rule
- **THEN** the incidents start Red, Blue and unassigned respectively, only Blue grants alert access until Red crosses, and a Red outsider cannot count the hidden Red group

#### Scenario: AS7 Edit while admitting
- **WHEN** a Red rule becomes Blue or loses its team while its group admits new members, or a previously unassigned rule acquires a team
- **THEN** active members, new joins, rejoins, the first crossing and recovery keep the original team or null and do not create a second group for the edit

#### Scenario: AS8 Reopen or replace
- **WHEN** after a change from Red to Blue a resolved group reopens inside its window, or a new group follows expiry, manual close or the admission cap
- **THEN** the reopen stays Red, each new successor is Blue and no predecessor or automatic link transfers ownership

#### Scenario: AS9 Operator moves
- **WHEN** an authorized operator links Red to Blue, splits Red, then merges the split into Blue after the original rule changes
- **THEN** the new split starts Red, the target stays Blue, both Red rows stay Red and the moved alert retains access through both crossed teams, not the link alone

#### Scenario: AS10 Two pins race
- **WHEN** two workers under different team assignments race to open the same admitting group in either serialization order
- **THEN** only the opening candidate assigns the one incident and both members follow that team, regardless of which snapshot is now active
