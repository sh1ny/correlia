## ADDED Requirements

### Requirement: Resolve source names only for returned IDs

Each current console projection SHALL return the active configuration's optional name for each source UUID it already discloses, in the same consistent read. A name SHALL NOT authorize a read or identify a source. The projection SHALL NOT publish a directory, change feed eligibility or create activity for a configuration edit.

#### Scenario: SN5 Alert snapshots and current feed rows
- **WHEN** a viewer reads a firing snapshot and then a feed with repeated activity, a resolution, an excluded alert and a lookahead
- **THEN** each returned `AlertView.sourceInstance` has its matching nullable `sourceName`, including a resolved current row. No name comes from an excluded, missing or lookahead-only row, notice, entry or wake-up
- **AND** the cursor, counts, order, `more` and `heldBack` are unchanged by names

#### Scenario: SN6 Incident opening scopes
- **WHEN** a reader receives a snapshot, a live window and an off-window update for readable crossed incidents
- **THEN** `ConsoleIncidentView.namespaceSourceName` uses the exact lowercase source UUID in `namespace`, never a member's name or the historical name. A shared text namespace and a null namespace have no source name
- **AND** hidden parents, hidden peers and uncrossed incidents supply no names, even in relations or counts

#### Scenario: SN7 Members follow the readable parent
- **WHEN** a reader pages firing and departed members, accepts arrivals and refreshes loaded IDs, including an expired alert and one in another incident
- **THEN** `ConsoleIncidentMember.sourceName` follows its own `source` even in a shared namespace. Missing alert details return neither ID nor name. Other incidents supply only the existing allowed references
- **AND** direct reads of an unreadable parent keep the same refusal as a missing one, even for an empty refresh. A caller cannot request labels by guessing alert IDs

#### Scenario: SN8 Publication between reads
- **WHEN** publication commits during a read and a later read projects the same versions after a rename, disable, name removal or source removal
- **THEN** the first read sees one consistent configuration. The next sees the new spelling, retains a configured disabled source's name or drops the absent name or source. No active match gives no name. An empty feed need not resend unchanged alerts
- **AND** old clients can ignore each extra field. The new generated models read an omitted field as null without changing existing fields or call arguments
