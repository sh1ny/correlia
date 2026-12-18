# Spec Delta

## Purpose

Defines how external plugins are installed on a Correlia host: the directory layout, the lockfile that
records each installed version's checksums, the commands that write and check them, and the checks the
server makes at startup.

## ADDED Requirements

### Requirement: Plugin install layout

An installed executable SHALL live at `<plugin dir>/_installed/<name>/<version>/<platform>/<name>`,
`<platform>` being `linux_amd64` or `linux_arm64`, beside any format 2 file at `<plugin dir>/<name>`.
Every directory from the plugin directory down to the executable SHALL
be owned by the server's user and not writable by group or others. The executable SHALL be executable by
its owner and at most 256 MiB.

#### Scenario: Two versions and a format 2 file side by side
- **WHEN** the flat format 2 file `output-nats` and `output-nats` versions `1.0.0` and `1.1.0` for `linux_amd64` are installed in one plugin directory
- **THEN** the directory holds `output-nats`, `_installed/output-nats/1.0.0/linux_amd64/output-nats` and `_installed/output-nats/1.1.0/linux_amd64/output-nats`, and the lockfile has one entry for each version

#### Scenario: Format 2 file named like the old lockfile name
- **WHEN** a format 2 output pins a flat plugin file named `correlia-plugins.lock.json`, and `_correlia-plugins.lock.json` holds a valid entry for `output-nats` `1.0.0`
- **THEN** startup reads only `_correlia-plugins.lock.json` as the lockfile, and the format 2 output launches from its flat file

#### Scenario: Unsafe directory or file in the layout
- **WHEN** an installed version's directory is group-writable, or its executable has mode 0600, or its executable is larger than 256 MiB
- **THEN** `correlia-plugins verify` reports that entry as `unsafe` and exits 1, and a launch of that version records `plugin_executable_rejected` and starts no process

### Requirement: No symbolic links in the layout

Nothing at or below `_installed`, nor the lockfile or the install lock file, SHALL be a symbolic link.
Install, verify, startup and launch SHALL treat one as unsafe and SHALL NOT follow it. Format 2 flat
files keep today's rule: a link may resolve only inside the plugin directory.

#### Scenario: Linked version directory
- **WHEN** `_installed/output-nats/1.0.0` is a symbolic link to another directory owned by the server's user that holds a matching executable
- **THEN** verify reports that entry as `unsafe` and exits 1, and opens nothing in the link's target

#### Scenario: Linked lockfile
- **WHEN** the lockfile is a symbolic link to a valid lockfile elsewhere
- **THEN** it is unsafe, and startup and verify fail naming the lockfile

### Requirement: Plugin lockfile format

The lockfile `_correlia-plugins.lock.json` SHALL be a JSON object `{"format":1,"plugins":[...]}`
with at most 256 entries. Each entry SHALL be
`{"name":<name>,"platforms":{<platform>:{"sha256":<64 lowercase hex>}},"protocol":"correlia.plugin.v1","version":<version>}`
with one or two platforms, and a (name, version) pair SHALL appear once. Anything else SHALL make the
lockfile malformed.

#### Scenario: Valid lockfile
- **WHEN** the lockfile holds `output-nats` `1.0.0` with SHA-256 values for `linux_amd64` and `linux_arm64` in canonical form
- **THEN** the server and `correlia-plugins verify` read both checksums for that version

#### Scenario: Malformed lockfile
- **WHEN** the lockfile repeats a (name, version) pair, has an unknown key, a checksum that is not 64 lowercase hex characters, an unknown platform, no platform or more than 256 entries
- **THEN** it is malformed, and the error names the lockfile and the failing field path without echoing its value

### Requirement: Lockfile file safety

The lockfile SHALL be a regular file owned by the server's user and not writable by group or others,
checked without following links before anything opens it.

#### Scenario: Unsafe lockfile
- **WHEN** the lockfile is group-writable, owned by another user, or a named pipe
- **THEN** it is unsafe, the error names the lockfile, and nothing opens it

### Requirement: Lockfile names and versions

A lockfile name SHALL match `^[a-z0-9][a-z0-9._-]{0,63}$`. A version SHALL be a SemVer 2.0.0 version
without build metadata: `MAJOR.MINOR.PATCH` with no leading zeros, and an optional pre-release of
dot-separated identifiers, each non-empty, made of `[0-9A-Za-z-]`, and without a leading zero when it is
all digits. A version SHALL be at most 64 characters. Any other name or version SHALL make the lockfile
malformed and SHALL be refused by `correlia-plugins install`.

#### Scenario: Pre-release version
- **WHEN** an operator installs `output-nats` version `1.1.0-rc.1`
- **THEN** the install succeeds and the lockfile entry has that version

#### Scenario: Version outside the grammar
- **WHEN** an operator installs version `v1.0`, `01.0.0`, `1.0.0-01`, `1.0.0-..` or `1.0.0+build`
- **THEN** the command exits 64 naming `--version`, and changes nothing

### Requirement: Lockfile canonical bytes

A lockfile SHALL be in canonical form, so that one file has one meaning: keys sorted, entries sorted by
name and then by version text, no whitespace, one trailing newline, at most 64 KiB. A file that is not
byte for byte its canonical form, including one that repeats a JSON member name, SHALL be malformed.

#### Scenario: Install writes canonical bytes
- **WHEN** `correlia-plugins install` adds an entry
- **THEN** the lockfile it writes equals its own canonical form byte for byte

#### Scenario: Non-canonical file
- **WHEN** the lockfile repeats a JSON member name, has unsorted keys or entries, contains whitespace or is larger than 64 KiB
- **THEN** it is malformed, and the error names the lockfile

### Requirement: Install a plugin

`correlia-plugins install` SHALL install one (name, version) with all its platforms, given as
`--platform <platform>=<file>` pairs, with modes 0700, and add the whole entry to the lockfile. An entry
SHALL never change once written.

#### Scenario: First install
- **WHEN** an operator runs `correlia-plugins install --dir <plugin dir> --name output-nats --version 1.0.0 --platform linux_amd64=<file a> --platform linux_arm64=<file b>` on an empty plugin directory
- **THEN** both executables exist in the layout with mode 0700, the lockfile has one entry with both files' SHA-256 values, and the command exits 0

#### Scenario: Same version with different bytes or platforms
- **WHEN** `output-nats` `1.0.0` is installed and an operator installs that name and version again with a different file, an added platform or a missing platform
- **THEN** the command exits 1, names the entry, and leaves the installed executables and the lockfile byte for byte unchanged

#### Scenario: Install the same entry again
- **WHEN** an operator repeats an install with the same platforms and bytes, and every installed file is intact
- **THEN** the command exits 0, prints `unchanged`, and changes no executable and no lockfile byte

#### Scenario: Repair a damaged install
- **WHEN** the lockfile entry matches the given files, but one installed executable is missing and another has mode 0600, and its directories are owned by the server's user
- **THEN** the command writes the missing executable, sets both to mode 0700, prints `repaired`, exits 0, and leaves the lockfile unchanged

#### Scenario: Installed executable with other bytes
- **WHEN** the lockfile entry matches the given files, but the installed executable has other bytes
- **THEN** the command exits 1 naming that file and saying to remove it before repairing, and the file and the lockfile are unchanged

### Requirement: Install outcomes

The command SHALL print `installed` for a new entry, `unchanged` when nothing needed writing and
`repaired` when it wrote a missing executable or set an existing one's mode to 0700. It SHALL never
replace the bytes of an existing file in the layout, and SHALL replace the lockfile atomically, durably
and with mode 0600 only for a new entry.

#### Scenario: Leftover file at a new entry's path
- **WHEN** the lockfile has no entry for `output-nats` `1.0.0`, and `_installed/output-nats/1.0.0/linux_amd64/output-nats` exists with other bytes than the given file
- **THEN** the command exits 1 naming that path, and the file and the lockfile are unchanged

#### Scenario: Matching leftover file at a new entry's path
- **WHEN** the lockfile has no entry for `output-nats` `1.0.0`, and the executable at that entry's path has the given file's bytes and mode 0755
- **THEN** the command sets its mode to 0700, adds the entry, prints `installed` and exits 0

#### Scenario: Lockfile written under a permissive creation mask
- **WHEN** an install of a new entry runs with creation mask 0002
- **THEN** the new lockfile has mode 0600 and the next startup reads it

### Requirement: Existing executables in an entry's path

An existing executable at an entry's path that is owned by another user or writable by group or others
SHALL be refused with exit 1, unchanged, for every outcome, because another writer may still hold it
open. The operator stops the outputs that use it, removes it and repeats the install, which writes a new
file.

#### Scenario: Group-writable installed executable
- **WHEN** the lockfile entry matches the given files, the installed executable has the right bytes and mode 0770, and another process holds it open for writing
- **THEN** the command exits 1 naming that file and saying to stop its outputs and remove it, and the file's mode and bytes are unchanged

### Requirement: Install safety and recovery

The command SHALL hold an exclusive, non-blocking lock on a persistent lock file in the plugin
directory, which it may create and never removes. Apart from that file, before it changes or removes
any file it SHALL check every source, every destination and the resulting lockfile, and refuse with no
change when one fails. Every success SHALL sync every directory on the entry's paths and the plugin
directory, and a new entry SHALL do so before the lockfile names it.

#### Scenario: Destination owned by another user
- **WHEN** a directory in the layout path is owned by another user
- **THEN** the command exits 1, names that directory, and changes nothing

#### Scenario: Second platform's destination unsafe
- **WHEN** a repair of `output-nats` `1.0.0` would write both platforms' missing executables, and the `linux_arm64` version directory is group-writable
- **THEN** the command exits 1 naming that directory, and the `linux_amd64` executable and the lockfile are byte for byte unchanged

#### Scenario: Symbolic link in the destination
- **WHEN** `_installed/output-nats` is a symbolic link to another directory owned by the server's user
- **THEN** the command exits 1 naming that path, and nothing in the link's target directory changes

#### Scenario: Install interrupted before the lockfile is replaced
- **WHEN** an install stops after writing an executable and before replacing the lockfile
- **THEN** the lockfile is the previous file, and repeating the same install completes the entry and removes the interrupted install's temporary files

#### Scenario: Install interrupted with a temporary lockfile written
- **WHEN** an install stops after writing and syncing its temporary lockfile and before renaming it, and an operator then installs a different plugin
- **THEN** the second install removes the leftover temporary lockfile, and the lockfile holds the previous entries and the new one

#### Scenario: Unsafe layout with leftover temporary files
- **WHEN** an install's version directory is group-writable and holds a leftover temporary file from an interrupted install
- **THEN** the command exits 1 naming that directory, and the leftover file is still there

#### Scenario: Linked lock file
- **WHEN** the plugin directory's install lock file is a symbolic link to a file elsewhere
- **THEN** the command exits 1 naming the lock file, and the link's target is unchanged

#### Scenario: Interrupted before the directory sync
- **WHEN** an install of a new entry stops after renaming an executable into place and before syncing its directories, and the same install is repeated
- **THEN** the repeat adopts the matching executable, syncs every directory on the entry's paths before it renames the lockfile, prints `installed` and exits 0

#### Scenario: Interrupted after the lockfile rename
- **WHEN** an install of a new entry stops after renaming the lockfile and before its final sync, and the same install is repeated
- **THEN** the repeat prints `unchanged`, exits 0, and syncs the entry's directories and the plugin directory before it exits

#### Scenario: Lock file left with another mode
- **WHEN** an earlier install stopped after creating the lock file and before setting its mode, leaving it with mode 0664
- **THEN** the next install sets the lock file to mode 0600, takes the lock and completes

#### Scenario: Two installs at once
- **WHEN** a second install starts on a plugin directory while the first holds its lock
- **THEN** the second exits 1 naming the held lock and changes nothing, and the first completes

### Requirement: Install sources

A source that resolves to the lockfile, the lock file, a reserved temporary name or a path under
`_installed` SHALL be refused as a usage error before any file changes. The lock file SHALL have exactly
one link, checked before any source is opened, so no source can be another name for it.

#### Scenario: Source with a reserved name
- **WHEN** an operator passes as a source a file named like the installer's temporary lockfile or temporary executable, or a symbolic link to one
- **THEN** the command exits 64 naming that `--platform` value, and the file is still there

#### Scenario: Source hard-linked to the lock file
- **WHEN** an operator passes as a source a hard link to the plugin directory's lock file under another name, and a second install starts after the first has read its sources
- **THEN** the first install exits 1 naming the lock file before it opens any source, and the second install takes the lock only after the first has exited

### Requirement: Verify installed plugins

`correlia-plugins verify` SHALL check every lockfile entry for the host platform: the executable exists
in the layout, passes the ownership, mode and size checks, and its SHA-256 equals the lockfile's. It
SHALL print one line per entry (`ok`, `mismatch`, `missing` or `unsafe`), skip other platforms, and exit
0 only when every entry passes. Version directories no entry names SHALL be listed as `unreferenced`
without changing the exit code.

#### Scenario: Every entry passes
- **WHEN** every lockfile entry for the host platform has a matching, owner-only executable
- **THEN** verify prints `ok` for each and exits 0

#### Scenario: Tampered binary
- **WHEN** an installed executable's bytes are changed after install
- **THEN** verify prints `mismatch` with that entry's name, version and platform and exits 1, and prints neither checksum

#### Scenario: Missing executable
- **WHEN** a lockfile entry for the host platform has no executable at its layout path
- **THEN** verify prints `missing` for that entry and exits 1

#### Scenario: Unreferenced version directory
- **WHEN** every lockfile entry passes and `_installed/output-nats/0.9.0/` exists with no lockfile entry
- **THEN** verify prints `ok` for each entry and `unreferenced` for `output-nats` `0.9.0`, exits 0, and removes nothing

#### Scenario: Malformed lockfile
- **WHEN** verify runs on a plugin directory whose lockfile is malformed or missing
- **THEN** it prints the lockfile error and exits 1 without checking any entry

### Requirement: Lockfile at startup

At startup, before publication, a process SHALL read the lockfile: every role when the configuration has
a versioned plugin output, and roles that run plugins when it has any plugin output. A missing
`CORRELIA_PLUGIN_DIR` or lockfile when the lockfile is needed for a versioned output, or a malformed or
unsafe lockfile whenever it is read, SHALL stop startup with a config error and leave the active snapshot
unchanged. A checksum mismatch SHALL NOT stop startup.

#### Scenario: Missing lockfile
- **WHEN** a worker starts with a versioned plugin output configured and no lockfile in the plugin directory
- **THEN** startup fails with a config error naming `_correlia-plugins.lock.json` before the server accepts work, and the active snapshot is unchanged

#### Scenario: Malformed lockfile with only format 2 outputs
- **WHEN** a worker starts with only format 2 plugin outputs and a malformed lockfile in the plugin directory
- **THEN** startup fails with a config error naming `_correlia-plugins.lock.json`, and the active snapshot is unchanged

#### Scenario: Format 2 output without a lockfile
- **WHEN** a worker starts with only a format 2 plugin output pinned by its own `sha256` and no lockfile
- **THEN** startup completes and the output launches from its flat file as before

#### Scenario: API-only process with only the lockfile
- **WHEN** an API-only process starts with a versioned plugin output configured and a plugin directory that holds the lockfile and no executables
- **THEN** startup completes and publishes the same snapshot ID a worker with the same config and lockfile publishes

#### Scenario: API-only process without a plugin directory
- **WHEN** an API-only process starts with a versioned plugin output configured and no `CORRELIA_PLUGIN_DIR`
- **THEN** startup fails with a config error naming `CORRELIA_PLUGIN_DIR`, and the active snapshot is unchanged

#### Scenario: Hosts with different lockfiles
- **WHEN** a worker has published a format 3 config that sets no `expected_active_snapshot`, and a second process starts with the same config and revision but a lockfile whose entry for the referenced version has other checksums
- **THEN** the second process's startup fails with the existing snapshot activation conflict, and the active snapshot is unchanged

#### Scenario: Hosts differ only in unreferenced entries
- **WHEN** two processes start with the same format 3 config and revision, and their lockfiles differ only in an entry the config does not reference
- **THEN** both publish the same snapshot ID and both start

### Requirement: Checksum report after startup

After startup, a process that runs plugins and read the lockfile at startup SHALL check every entry of
that parsed lockfile for the host platform in the background, one entry at a time, and log each failing
entry by name, version, platform and result. A process that did not read the lockfile SHALL run no
report. The check SHALL start no further entry once the process begins shutting down, before any other
part stops. It SHALL NOT delay intake or other outputs.

#### Scenario: Tampered plugin at startup
- **WHEN** a worker starts with a configured `output-nats` `1.0.0` output whose installed executable no longer matches its checksum, and a webhook output with queued work
- **THEN** startup completes, a log line names `output-nats` `1.0.0` and its platform as `mismatch`, the plugin output's intents stay queued with `plugin_executable_rejected` and no new attempts, and the webhook intents are delivered

#### Scenario: Shutdown during the check
- **WHEN** the process begins shutting down while the background check is hashing an entry, and the relay's stop is held at a barrier
- **THEN** the check starts no further entry while the relay is held, and shutdown completes after the current entry

#### Scenario: No plugin output in the active config
- **WHEN** a worker starts with only a webhook output configured, and intents pinned to a historical `output-nats` `1.0.0` definition are queued
- **THEN** startup reads no lockfile and runs no report, and the `1.0.0` launch checks the executable against the checksum in its pinned definition
