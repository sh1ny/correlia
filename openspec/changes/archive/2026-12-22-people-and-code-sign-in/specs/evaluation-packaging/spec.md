# Evaluation sign-in

## ADDED Requirements

### Requirement: Prepare sign-in without opening the installation
Setup SHALL provide separate private values for email and session hashing. They SHALL survive restart and repeated setup without disclosure. An upgrade from a complete pre-auth install SHALL add only the missing pair and preserve credentials and data. A local SMTP receiver SHALL be usable without external network access or a new published port.

#### Scenario: B1 Fresh setup
- **WHEN** an installer runs setup, starts the image with a local mail receiver, stops it and repeats setup and startup
- **THEN** two distinct private values survive unchanged, a real code arrives and signs the installer in, and neither value appears in the image, command arguments, output or logs
- **AND** the console still opens at `http://127.0.0.1:18082` and no external network path opens

#### Scenario: B2 Existing installation
- **WHEN** the stopped previous installation contains an incident, member, retained output and its original credentials and the installer prepares and starts the new bundle twice
- **THEN** sign-in succeeds, the migration runs once, and the original credentials, incident, member and output remain usable

#### Scenario: B3 Incomplete inputs
- **WHEN** only one new value is present, one is malformed, or the previous private files are missing with existing data
- **THEN** setup refuses to replace credentials and startup fails before database initialization with the field or file named but no secret value
