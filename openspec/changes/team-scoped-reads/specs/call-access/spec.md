## ADDED Requirements

### Requirement: Admission does not grant every row

After normal admission the server SHALL apply team-access to `incidentConsole.snapshot`, `.members`, `.refresh`, `alertConsole.snapshot` and stored inputs of `ruleSimulator.simulate`. Read the active person, installation role, memberships and data in one consistent view per read. Each subsequent request uses current rights. No change to feeds, wake-ups, private notes, actions, tools or queue admission.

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
- **WHEN** an admitted caller becomes inactive before the protected database view, or loses installation operator status before stored lookup
- **THEN** inactivity refuses the read without rows or counts and demotion refuses simulation without event diagnostics
