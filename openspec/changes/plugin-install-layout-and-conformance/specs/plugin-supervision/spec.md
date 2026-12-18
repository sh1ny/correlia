# Spec Delta

## MODIFIED Requirements

### Requirement: Verified plugin launch
Before every launch the supervisor SHALL verify:
- the executable resolves inside the configured plugin directory: for a versioned definition, at its
  install layout path for this machine's platform, with no symbolic link at or below `_installed`; for a
  definition pinned by its own `sha256`, at its flat file name, whose links may resolve only inside the
  plugin directory as before;
- it is a regular file owned by the server's user, executable by its owner and not writable by group
  or others, and for a versioned definition every directory from the plugin directory down to it is
  owned by the server's user and not writable by group or others, and the file is at most 256 MiB;
- its SHA-256 equals the pinned digest: for a versioned definition, the checksum for this machine's
  platform that publication copied into the definition.

A failed check SHALL prevent the launch and record its error class. Between a passed check and the
process start, `correlia-plugins install` SHALL NOT change the bytes at the checked path. The instance's status and the
rejection log line SHALL name the plugin and, for a versioned definition, the version from the pinned
definition.

#### Scenario: Pinned executable launches
- **WHEN** a plugin output names an owner-only executable in the plugin directory whose SHA-256 matches its pin
- **THEN** the supervisor launches it, and the instance reaches `ready` after handshake, metadata, configuration and a serving health check

#### Scenario: Replaced or unsafe executable
- **WHEN** the executable's bytes change after the pin, it is group-writable, it is a symlink out of the plugin directory or it is missing
- **THEN** no process is started, the instance records error class `plugin_executable_rejected` and enters restart backoff

#### Scenario: Versioned executable launches from the layout
- **WHEN** a versioned definition for `output-nats` `1.0.0` runs on a `linux_amd64` worker whose `_installed/output-nats/1.0.0/linux_amd64/output-nats` matches the definition's `linux_amd64` checksum
- **THEN** the supervisor launches that file and the instance reaches `ready`

#### Scenario: Lockfile and binary both replaced
- **WHEN** after publication both the installed executable and its lockfile checksum are changed to new bytes for the same version
- **THEN** no process is started and the instance records `plugin_executable_rejected`, because the launch checks the checksum stored in the pinned definition

#### Scenario: Symbolic link inside the layout
- **WHEN** the version directory `_installed/output-nats/1.0.0` is a symbolic link to another directory owned by the server's user that holds a matching executable
- **THEN** no process is started and the instance records `plugin_executable_rejected`

#### Scenario: Install between check and start
- **WHEN** a launch of `output-nats` `1.0.0` is held after its check passed and before its process starts, and an operator installs `output-nats` `1.0.0` with other bytes while the lockfile has no entry for it
- **THEN** the install exits 1 naming the existing file, and the launched process runs the checked bytes

#### Scenario: Repair with a conflicting entry between check and start
- **WHEN** a historical definition pins bytes A, the lockfile entry for that version names bytes B, the executable holds A, and a launch is held after its check passed while an operator runs the repair for B
- **THEN** the install exits 1 naming the existing file, and the launched process runs A

#### Scenario: No checksum for this platform
- **WHEN** a versioned definition holds only a `linux_amd64` checksum and runs on a `linux_arm64` worker
- **THEN** no process is started and the instance records `plugin_executable_rejected`

#### Scenario: Old version drains beside the new one
- **WHEN** intents are pinned to a definition for `output-nats` `1.0.0`, a new snapshot moves the output to `1.1.0`, and both versions are installed
- **THEN** the old intents are delivered by a `1.0.0` process and new intents by a `1.1.0` process

#### Scenario: Historical version rejected at its next launch
- **WHEN** intents are pinned to a definition for `output-nats` `1.0.0`, the active config has moved to `1.1.0`, and the `1.0.0` executable is replaced with other bytes after startup and before the `1.0.0` instance's next launch, held at the launch barrier until the replacement is done
- **THEN** the `1.0.0` instance records `plugin_executable_rejected`, its status row names plugin `output-nats` and version `1.0.0`, the log line names the output, plugin and version without any checksum, and the `1.1.0` intents keep delivering

#### Scenario: Format 2 and format 3 work for one plugin drain together
- **WHEN** one output has intents pinned to a format 2 definition launched from the flat `output-nats` file and newer intents pinned to a format 3 definition for `output-nats` `1.0.0`, both in one plugin directory
- **THEN** each set is delivered by a process launched from its own file
