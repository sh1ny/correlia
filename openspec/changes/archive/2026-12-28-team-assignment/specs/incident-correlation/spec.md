# Spec Delta

## ADDED Requirements

### Requirement: An incident keeps its opening team

Every new ordinary incident SHALL store the team or absence of a team from the candidate rule in the raw pin, even below threshold. Neither the label nor a later rule edit SHALL assign an existing incident. A split SHALL copy the source team. Merging and linking SHALL preserve both assignments.

#### Scenario: AS6 Independent openings
- **WHEN** a Green alert matches a Red rule below threshold, a Blue rule at threshold and an unassigned rule
- **THEN** the incidents start Red, Blue and unassigned respectively, only Blue grants alert access until Red crosses, and a Red outsider cannot count the hidden Red group

#### Scenario: AS7 Edit while admitting
- **WHEN** two batches enter the same group in sequence under different pins, one before and one after a rule changes teams, loses its team or gains one
- **THEN** the first opening fixes both snapshot and team or null, and joins, rejoins, first crossing and recovery preserve that one group and its assignment

#### Scenario: AS8 Reopen or replace
- **WHEN** after a change from Red to Blue a resolved group reopens inside its window, or a new group follows expiry, manual close or the admission cap
- **THEN** the reopen stays Red, each new successor is Blue and no predecessor or automatic link transfers ownership

#### Scenario: AS9 Operator moves
- **WHEN** an authorized operator links Red to Blue, splits Red, then merges the split into Blue after the original rule changes
- **THEN** the new split starts Red, the target stays Blue, both Red rows stay Red and the moved alert retains access through both crossed teams, not the link alone
