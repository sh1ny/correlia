# Spec Delta

## Purpose

Package Correlia for both supported Linux CPUs so the same configuration can sign people in and deliver alerts without running the server as root.

## ADDED Requirements

### Requirement: Complete native runtime
Each candidate SHALL contain the native server and plugin CLI, their runtime libraries, migrations, schema, local web build and installed NATS output. The build SHALL select multi-platform base images by index digest and reject an absent or incorrect target. Private installation files SHALL NOT enter the build inputs, candidate or build output.

#### Scenario: LI1 Run the matching binaries
- **WHEN** a clean machine for each of `linux/amd64` and `linux/arm64` starts the matching image with private inputs and isolated dependencies
- **THEN** the machine runs native executables and libraries without emulation, the server applies the packaged migrations and serves the built console at `/incidents` without an external asset host

#### Scenario: LI2 Reject a false platform
- **WHEN** a build input pins a single-CPU child instead of the index, lacks either required platform or supplies an amd64 server under an arm64 label
- **THEN** the packaging check identifies the input and refuses the candidate before recording success

#### Scenario: LI3 Exclude local secrets
- **WHEN** the build runs in a checkout with distinct private test values in local passwords, operator files and previous build output
- **THEN** none of those values appears in the transferred context, staged runtime, build output, image config, history or any decompressed image layer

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
The server and plugin SHALL run under the same fixed non-root numeric user on both CPUs with no capabilities or privilege gain, a read-only root and private inputs, and writable non-executable temporary storage at `/tmp`. The package check SHALL require usable scratch space and a successful delivery, not readiness alone.

#### Scenario: LI6 Deliver under the restricted user
- **WHEN** an authenticated webhook crosses the incident threshold under these restrictions
- **THEN** the packaged plugin delivers the matching event and incident output to the intended JetStream stream, the root and input mounts reject writes, and the plugin and server run as the image user

#### Scenario: LI7 Missing scratch cannot pass
- **WHEN** the server has a read-only root and no writable `/tmp`
- **THEN** the package check reports unusable temporary storage and cannot pass on a ready response or accepted webhook

#### Scenario: LI8 Wrong private owner
- **WHEN** a private storage key is readable only by a different user
- **THEN** the server does not become ready, the failure identifies the private input without its contents and the key stays unchanged
