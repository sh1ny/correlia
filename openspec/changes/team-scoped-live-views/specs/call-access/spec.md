## MODIFIED Requirements

### Requirement: Admission does not grant every row

After normal admission the server SHALL apply team-access to `incidentConsole.snapshot`, `.members`, `.refresh`, `.feed`, `alertConsole.snapshot`, `alertConsole.feed` and stored inputs of `ruleSimulator.simulate`. Read the active person, installation role, memberships and data in one consistent view per read. Each subsequent request uses current rights. Keep the global data-free wake-up, session checks and admission for notes, actions, tools and queues unchanged.

#### Scenario: TR5 Same session across a grant change
- **WHEN** a read pauses after taking its database view and a second session removes membership, then grants it back after the next reads
- **THEN** the first reply uses only its original view, the intervening requests see no protected rows or counts and the later requests regain access without signing in again

#### Scenario: TR6 Refusing check
- **WHEN** the shared access check refuses all resources to an admitted admin
- **THEN** neither snapshot contains data or positive protected counts, both parent calls answer as for absence and no stored simulation, including a notice, returns evidence

#### Scenario: TR7 Separate roles
- **WHEN** an installation viewer operates Blue and an installation operator only views Red
- **THEN** both read their own team and public rows, neither reads the other team, only the latter can simulate and neither can use viewer rights to read private notes

#### Scenario: TR8 Active caller required
- **WHEN** an admitted caller becomes inactive before the protected database view
- **THEN** inactivity refuses the read without rows or counts

#### Scenario: LV1 One view per live read
- **WHEN** a team grant changes after either feed takes its view but before it returns, then the same session pulls again on another API process
- **THEN** the first page, projections, counts, paging signals and stamp agree with the old grants and the second with the new grants, even using a cursor obtained by an admin
- **AND** an inactive person at the start of the view receives no page or stamp

#### Scenario: LV2 No bypass for a live admin
- **WHEN** a signed-in admin pulls both feeds with a decision that refuses every resource, including notices, with activity below and above the watermark
- **THEN** no entries, current rows, updates, peer IDs or positive protected counts appear and both paging flags are false on both feeds
- **AND** ordinary controls for the same admin see the eligible activity, and an empty wake-up grants no access
