# 0045. Plugin install layout, lockfile and config format 3

- Status: accepted (2026-12-19)
- Supersedes: none. This fills in the distribution rule in [ADR 0020](0020-plugin-architecture.md).
- Chosen by: user (item 537, `plugin-install-layout-and-conformance`, D1 to D6, D13 and D15 to D17).

## Decision

Install each version beside its predecessors. A config selects a version, and publication pins its
bytes for every supported platform. A worker can then finish queued work with an older executable
while another version handles new work. Changing a file and its lockfile together cannot change the
bytes a worker accepts for an existing intent.

### Files and checksums (D1, D2, D13)

Under `CORRELIA_PLUGIN_DIR`, reserve these names (C13):

- `_installed/<name>/<version>/<platform>/<name>` for executables, at most 256 MiB each.
- `_correlia-plugins.lock.json` for the checksums.
- `.correlia-plugins.lock` for the installer's exclusive lock.
- `._correlia-plugins.install-<16 characters>` for staging directories.

None matches the flat plugin name pattern `^[a-z0-9][a-z0-9._-]{0,63}$`. A flat plugin and its
installed versions can share a directory. Versions use SemVer 2.0.0 without build metadata, up to 64
characters. Platforms are `linux_amd64` and `linux_arm64`.

The lockfile is a JSON object with `format` set to `1` and a `plugins` array. Each entry has `name`,
`platforms`, `protocol` (`correlia.plugin.v1`) and `version`. Each platform maps to an object with
one `sha256` field, a string of 64 lowercase hexadecimal digits. The object lets a future format add
a signature without changing the shape of the platform value (C32). Readers reject unknown fields,
so adding one still requires a new format number. Signatures wait until 1.x (C12).

Sort keys at every level and entries by name, then by version text. Write no whitespace except one
final newline. Reject duplicate keys, duplicate name and version pairs, any noncanonical encoding,
more than 256 entries or more than 64 KiB. Install every platform for a version in one operation.
Changing bytes or adding or dropping a platform requires a new version. Otherwise the same config
could produce different snapshots at the same revision.

### Publication and rollout (D3, D4, D5)

Format 3 keeps format 2's features. A plugin output has `id`, `kind`, `plugin`, `version`, `config`
and `secret_refs`, with no `sha256`. Every publisher, including an API-only host, needs the same
lockfile for these outputs. The API host does not need the executables. Publication requires an
entry for each referenced version with a checksum for the local platform. It copies the full map
of platform names to digests into `checksums` in the stored definition (C7). Copying only the local
checksum would make amd64 and arm64 hosts disagree. Unreferenced entries do not affect the snapshot.

Only a snapshot containing a versioned plugin output has `format_version: 3`. Other snapshots keep
`format_version: 2`. Format 1 and 2 inputs keep their flat `sha256` pins, definition digests and
snapshot IDs. Workers with only flat outputs can start without a lockfile but reject an unsafe or
malformed one. A bad executable blocks its own launch, not startup.

Upgrade all publishers and workers before publishing the first versioned output. Do not downgrade
while format 3 work remains replayable (C38). Publisher version 6 does not enforce this. An older
publisher can still activate a higher revision, and an older worker expects `sha256`. The evaluation
image and bundle keep the flat format 2 layout until the production packaging change (C27).

### Installation and recovery (D6, D15, D16, D17)

Keep `correlia-plugins` separate from the server so its arguments cannot conflict with Serverpod's
startup flags (C24). `install --name <name> --version <version> --platform <platform>=<file>` takes
one `--platform` per file. `verify` checks installed entries for this host and reports unreferenced
versions without changing them. Both take `--dir <directory>`, defaulting to `CORRELIA_PLUGIN_DIR`.
Exit 0 means success, 1 means a failed check or operation, and 64 means invalid usage. Report the
entry and outcome without printing checksums.

D15 requires trusted sources, including directories traversed through links. D17 requires checked
parents all the way from `/` at install, verify, startup and launch. Only root or the server user
may own those parents and source paths. Group and other write access disqualifies them, even on a
sticky directory. The server user must own the plugin directory and installed files. Install creates
directories and executables with mode 0700 and publishes the lockfile atomically with mode 0600.

D16 prohibits replacing existing executable bytes. Repeat an install to restore missing files or
repair the mode of a safe, matching single-link file. For wrong bytes, a different owner, multiple
links or group or other write access, stop affected outputs, investigate, remove the suspect file
and reinstall. Launch checks a path and then starts it by name. Another writer with the server's
identity could replace that path in between. Any future updater must respect the same restriction
as the installer while launches are possible (C62).

Only `install` writes the lockfile. Hand edits are unsupported. A canonical edit can change the bytes
accepted for new intents after a higher revision activates. Old versions stay installed. A `remove`
command needs a check for queued and replayable work first (C4).

The conformance suite runs in tests and stays out of the production image until the 1.x SDKs (C9).
The Buf breaking-change baseline for `correlia.plugin.v1` remains unfrozen until 1.0, as decided in
[ADR 0025](0025-plugin-protocol-v1-output-contract-and-supervision.md) D15 (C11).
