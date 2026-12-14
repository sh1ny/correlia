# Change feed delta

## ADDED Requirements

### Requirement: Operator activity carries attribution without note text

Operator incident entries SHALL identify the authenticated actor, effect, incident ID, version and time without an alert event or raw delivery. Merge, split and link entries SHALL name the related incident. A `note_added` entry SHALL refer to its note by incident and version, and SHALL NOT store or return its text. Public feed reads SHALL NOT read private note records.

#### Scenario: Operator moves and notes carry metadata only
- **WHEN** an authorized operator adds a note, links two incidents and moves membership by merge or split
- **THEN** the committed ledger records each affected incident's version, change kind, authenticated machine and timestamp and identifies the related incidents, without an alert cause or note text

#### Scenario: A rollback leaves no feed marker for private data
- **WHEN** a note or move rolls back after the activity insertion and an independent writer commits an alert change
- **THEN** the subsequent feed has no entry from the failed call and returns the alert change when the watermark passes it
