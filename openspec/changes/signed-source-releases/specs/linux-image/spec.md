# Local Linux image

## MODIFIED Requirements

### Requirement: Complete native runtime
Each candidate SHALL contain the native server and plugin CLI, their runtime libraries, migrations, schema, local web build and installed NATS output. The build SHALL select multi-platform base images by index digest and check the target CPU of the built files. Private installation files SHALL NOT enter the build inputs, candidate or build output.

#### Scenario: LI1 Run the matching binaries
- **WHEN** a clean machine for each of `linux/amd64` and `linux/arm64` starts the matching image with private inputs and isolated dependencies
- **THEN** the machine runs native executables and libraries without emulation, the server applies the packaged migrations and serves the built console at `/incidents` without an external asset host

#### Scenario: LI2 Check the built CPU types
- **WHEN** CI builds each native image from the extracted source
- **THEN** the ELF machine types of the server, CLI, helper and native libraries match the host and each of the two installed plugin executables matches its designated CPU. A mismatch fails verification.

#### Scenario: LI3 Exclude local secrets
- **WHEN** an extracted tree contains distinct test values in `.private/`, `.env`, `tls/`, local config, `passwords.yaml` and old build output
- **THEN** none appears in the transferred context, build log, saved image configuration, history or any decompressed image layer, including files deleted later
