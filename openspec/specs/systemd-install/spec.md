# systemd-install Specification

## Purpose
Run one native Correlia service from the same verified source as Compose and keep its state through stopped upgrades.

## Requirements

### Requirement: Export a complete host folder
One Docker build command from extracted source SHALL produce a private, same-CPU Linux folder for x86-64 or arm64 without requiring a development checkout. It MUST run without Docker on Debian 12+, Ubuntu 24.04+ and RHEL 9 and its clones with glibc 2.34 or later and OpenSSL 3.

#### Scenario: SD1 Move the build
- **WHEN** an operator builds to a fresh path and copies the result to a different directory on the same CPU type
- **THEN** the server, plugin CLI, helper and native libraries match the host architecture, and production config, migrations, schema SQL, local console and both reviewed plugin platforms travel together without installation secrets

#### Scenario: SD2 Reject a changed plugin
- **WHEN** a reviewed plugin checksum no longer matches the build
- **THEN** the native export fails before producing a usable folder

### Requirement: Prepare one private installation
The operator SHALL be able to create production credentials without Docker and use a dedicated non-login account, local PostgreSQL 16, JetStream and mail. Setup MUST NOT overwrite private files. The operator MUST verify the plugin and prepare the stream once during installation and each update before first starting that version. Ordinary starts MUST NOT depend on these commands.

#### Scenario: SD3 First start
- **WHEN** the operator prepares an empty broker and starts the service with fresh credentials and a database owned by a non-superuser application role
- **THEN** the helper creates CORRELIA_EVENTS for event and incident subjects with file storage, acknowledgements, a ten-minute duplicate window and a 943718400-byte limit that discards oldest first
- **AND** the server applies the migrations as that role

#### Scenario: SD4 Existing credentials
- **WHEN** someone repeats generation with a complete or partial private directory present
- **THEN** generation fails without replacing a key, password or bearer or completing a partial set

#### Scenario: SD5 Incompatible stream during an update
- **WHEN** the operator runs stream setup against an existing stream with incompatible retention
- **THEN** setup reports the incompatibility and exits unsuccessfully without changing the stream or its retained messages

### Requirement: Run locally under systemd
The unit SHALL run production with all roles under the dedicated account, without capabilities or privilege gain, with a read-only installation, hidden homes and private temporary space. Only the API on 127.0.0.1:18080 and web on 127.0.0.1:18082 SHALL serve Correlia. Optional network access MUST use the existing restricted HTTPS site and browser settings.

#### Scenario: SD6 Use the service
- **WHEN** an operator claims the first admin, signs in with a new mailed code and posts an authenticated alert
- **THEN** the built console loads, the session identifies the admin and JetStream holds the matching event and incident through the installed output

#### Scenario: SD7 Reject direct access and writes
- **WHEN** the service and its plugin run and a client probes a non-loopback host address
- **THEN** no application listener accepts there, both local listeners answer and the unprivileged service cannot write its program, plugins or settings but can use private temporary space

#### Scenario: SD8 Enable the existing site
- **WHEN** the operator selects one HTTPS origin, Secure cookies and the shipped host nginx rules
- **THEN** an admitted client can sign in through that name and an unlisted peer gets 403, while both application sockets stay local

### Requirement: Stop and replace a release
The service SHALL stop on systemd's explicit stop and release its listeners and children. The operator MUST switch the current link only while stopped, preserve credentials and state, and restore the matching stopped physical backup before restarting older software on migrated data. A plugin version change MUST wait for work pinned to the old version.

#### Scenario: SD9 Stop and switch
- **WHEN** the operator stops the unit, switches to a second release folder and starts it
- **THEN** the old service group has no live processes before the switch, the new process uses the second folder and the original admin, incident and retained delivery remain available

#### Scenario: SD11 Restore the stopped set
- **WHEN** the operator restores the backup after a test write changed the database and stream
- **THEN** the saved release runs with its matching PostgreSQL cluster, JetStream store and private files and can read the original incident and retained event but not the later test write

#### Scenario: SD12 Boot and crash policy
- **WHEN** the machine boots or the main process dies unexpectedly
- **THEN** the unit follows the selected boot and failure settings independently, and an explicit systemctl stop leaves it inactive in either case
