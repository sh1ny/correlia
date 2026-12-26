## ADDED Requirements

### Requirement: Build without anonymous files on overlayfs

Both package builds SHALL work on supported Linux hosts whose Docker overlayfs rejects `O_TMPFILE`. Both SHALL use the regular plugin installer with its exclusive lock and unchanged trust checks. The build MUST NOT require a writable plugin directory in the running Compose service.

#### Scenario: BK1 Export the native folder

- **WHEN** an operator builds the native folder from extracted source on Debian 12 with Linux 6.1 and overlayfs without `O_TMPFILE`
- **THEN** the export succeeds with both reviewed executables, the matching checksum file and an empty private install lock, with the same modes as on a newer builder

#### Scenario: BK2 Build the Compose image

- **WHEN** an operator builds the Compose image on the same affected host from the same source
- **THEN** the installed plugin verifies as the runtime user, both platform checksums match, and user and group 10001 own the plugin tree with directories and executables at 0700 and both lock files at 0600
