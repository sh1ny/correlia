## ADDED Requirements

### Requirement: Maintain queues as a signed-in person

The bundle SHALL support listing and replaying dead deliveries locally with a current operator or admin session obtained by email code. It SHALL NOT create, stage or use an operator credential pair. Upgrading SHALL preserve source access, sign-in inputs and data without granting any rights through retired files. The stack that owns unfinished work SHALL finish it before replacement.

#### Scenario: PK32 Maintenance with a code
- **WHEN** an invited operator obtains a code through the private mailbox, lists dead deliveries with the shipped recipe and replays one eligible occurrence after repairing its destination
- **THEN** the original delivery reaches the destination, the replay names that person and no session or code appears in command arguments, output or logs of the recipe
- **AND** a refused code or a viewer session yields no queue data and replays nothing

#### Scenario: PK33 Retired secrets have no effect
- **WHEN** a stopped installation with the old queue files upgrades, runs setup and starts with its existing private files and volumes
- **THEN** old tokens cannot read or replay anything, current operator access works, source authentication and stored data survive and no retired file is regenerated, copied into runtime inputs or needed for a restart
- **AND** a fresh setup creates no queue secrets and rejects the former queue setup command

#### Scenario: PK34 Finish with the matching release
- **WHEN** an earlier bundle still needs its own plugin to replay an output and the candidate refuses to start before migration
- **THEN** the earlier bundle can finish with its matching configuration and private files using its own access rules, and the replacement accepts only signed-in operators or admins for queue work

## MODIFIED Requirements

### Requirement: Prepare sign-in without opening the installation
Setup SHALL provide separate private values for email and session hashing. They SHALL survive restart and repeated setup without disclosure. An upgrade from a complete pre-auth install SHALL add only the missing pair and preserve intake credentials, storage keys and data. A local SMTP receiver SHALL be usable without external network access or a new published port.

#### Scenario: B1 Fresh setup
- **WHEN** an installer runs setup, starts the image with a local mail receiver, stops it and repeats setup and startup
- **THEN** two distinct private values survive unchanged, a real code arrives and signs the installer in, and neither value appears in the image, command arguments, output or logs
- **AND** the console still opens at `http://127.0.0.1:18082` and no external network path opens

#### Scenario: B2 Existing installation
- **WHEN** the stopped previous installation contains an incident, member, retained output and its original credentials and the installer prepares and starts the new bundle twice
- **THEN** sign-in succeeds, the migration runs once, and the original intake credentials, storage keys, incident, member and output remain usable

#### Scenario: B3 Incomplete inputs
- **WHEN** only one new value is present, one is malformed, or the previous private files are missing with existing data
- **THEN** setup refuses to replace credentials and startup fails before database initialization with the field or file named but no secret value
