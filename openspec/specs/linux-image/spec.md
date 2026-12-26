# linux-image Specification

## Purpose
Package Correlia for both supported Linux CPUs so the same configuration can sign people in and deliver alerts without running the server as root.

## Requirements

### Requirement: Complete native runtime
Each locally built image SHALL contain the native server and plugin CLI, their runtime libraries, migrations, schema, local web build and installed NATS output. The build SHALL select multi-platform base images by index digest and check the target CPU of the built files. Private installation files SHALL NOT enter the build inputs or build output.

#### Scenario: LI1 Run the matching binaries
- **WHEN** a clean machine for each of `linux/amd64` and `linux/arm64` starts the matching image with private inputs and isolated dependencies
- **THEN** the machine runs native executables and libraries without emulation, the server applies the packaged migrations and serves the built console at `/incidents` without an external asset host

#### Scenario: LI2 Check the built CPU types
- **WHEN** CI builds each native image from the extracted source
- **THEN** the ELF machine types of the server, CLI, helper and native libraries match the host and each of the two installed plugin executables matches its designated CPU. A mismatch fails verification.

#### Scenario: LI3 Exclude local secrets
- **WHEN** an extracted tree contains distinct test values in `.private/`, `.env`, `tls/`, local config, `passwords.yaml` and old build output
- **THEN** none appears in the transferred context, build log, saved image configuration, history or any decompressed image layer, including files deleted later

### Requirement: One installed plugin identity
Both images SHALL carry the same installed `output-nats` version, both executables and one byte-identical canonical lockfile. A format 3 publication SHALL pin both platform checksums. Neither image SHALL rely on a flat fallback.

#### Scenario: LI4 Match both platform pins
- **WHEN** the same versioned output configuration is published in each image
- **THEN** both lockfiles match, each lists exactly the two expected platform hashes for that version, the installed bytes match those hashes and both stored output definitions contain the same full checksum map
- **AND** local plugin verification succeeds in each image without modifying the tree

#### Scenario: LI5 Detect a changed executable
- **WHEN** a disposable copy changes the installed host executable without changing its lockfile
- **THEN** verification exits with status 1 and identifies the mismatched plugin, version and platform without printing either digest

### Requirement: Restricted server execution
The server and plugin SHALL run under the same fixed non-root numeric user on both CPUs with no capabilities or privilege gain, a read-only root and private inputs, and writable non-executable temporary storage at `/tmp`. The package check SHALL require a successful delivery, not readiness alone.

#### Scenario: LI6 Deliver under the restricted user
- **WHEN** an authenticated webhook crosses the incident threshold under these restrictions
- **THEN** the packaged plugin delivers the matching event and incident output to the intended JetStream stream, the root and input mounts reject writes, and the plugin and server run as the image user

#### Scenario: LI8 Wrong private owner
- **WHEN** a private storage key is readable only by a different user
- **THEN** the server does not become ready, the failure identifies the private input without its contents and the key stays unchanged

### Requirement: Build without anonymous files on overlayfs

Both package builds SHALL work on supported Linux hosts whose Docker overlayfs rejects `O_TMPFILE`. Both SHALL use the regular plugin installer with its exclusive lock and unchanged trust checks. The build MUST NOT require a writable plugin directory in the running Compose service.

#### Scenario: BK1 Export the native folder

- **WHEN** an operator builds the native folder from extracted source on Debian 12 with Linux 6.1 and overlayfs without `O_TMPFILE`
- **THEN** the export succeeds with both reviewed executables, the matching checksum file and an empty private install lock, with the same modes as on a newer builder

#### Scenario: BK2 Build the Compose image

- **WHEN** an operator builds the Compose image on the same affected host from the same source
- **THEN** the installed plugin verifies as the runtime user, both platform checksums match, and user and group 10001 own the plugin tree with directories and executables at 0700 and both lock files at 0600
