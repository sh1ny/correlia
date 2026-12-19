# Proposal

## Why

This is change 1 of the M10 foundations lane in `openspec/roadmap.md`. The lane runs beside M4, and
Specwright's `next` does not read it yet (specwright#381), so this change was started from the lane by
hand. The roadmap lists no prerequisites for it. It moves this lane exit criterion closer: "The protocol
conformance suite passes for `output-nats`, and an install with a tampered plugin binary is refused by its
lockfile checksum." The criterion is agent-verified, so this change adds no `[user]` task.

Today each plugin output in the ingest config names one file in a flat `CORRELIA_PLUGIN_DIR` and pins it
with its own SHA-256. That pin is tied to one CPU type, so one config cannot serve the multi-arch image
that change 2 (`production-packaging`) builds. There is also no record of what is installed. Replacing a
plugin means draining all of the old binary's work first, because only one copy can sit under its name.
And nothing proves that a plugin speaks `correlia.plugin.v1` correctly, although 1.0 declares the output
part of that protocol stable (D36). D33 keeps three items from the old M8 in 1.0 for this reason: the
install layout, a lockfile with checksums, and a conformance suite run against `output-nats`.

## What Changes

- An install layout under the plugin directory: one directory per plugin, version and platform
  (`<plugin dir>/_installed/<name>/<version>/<platform>/<name>`). Several versions of one plugin can be
  installed side by side, next to the flat files format 2 configs still use.
- A lockfile, `_correlia-plugins.lock.json`, in the plugin directory. It records each installed plugin's
  name, version and protocol, and a SHA-256 for each platform it has.
- Ingest config format 3. A plugin output names its plugin and version and carries no checksum.
  Publication copies that version's lockfile checksums into the published output definition, so queued
  work still binds to exact bytes. Format 1 and format 2 configs keep working as they do today until
  change 2 moves the evaluation bundle to the layout.
- Worker startup reads the lockfile. A missing lockfile when a versioned plugin output is configured, or
  a malformed or unsafe lockfile when any plugin output is configured, stops startup with a config error.
  A plugin whose binary does not match its checksum does not stop startup. Its outputs do not launch,
  their work stays queued, and the status and log name the plugin with `plugin_executable_rejected`.
- A `correlia-plugins` command with `install` (copies one binary per platform into the layout with
  owner-only modes, records their checksums and updates the lockfile atomically; an installed version
  never changes, so a new build or platform needs a new version) and `verify` (checks every lockfile entry
  for this platform and exits non-zero on a mismatch). `mise run plugins:build` still writes flat files.
  By default, each conformance run uses `correlia-plugins install` to install the built `output-nats`
  in its own private directory.
- A protocol conformance suite in the `plugin` test tier. It runs any plugin executable through the
  part of `correlia.plugin.v1` that 1.0 freezes: the handshake, `GetMetadata`, `Configure`,
  `CheckHealth`, `Deliver` and exit on stdin close. CI runs it against `output-nats`, and
  `mise run plugin:conformance` runs it against a given binary. It is test-only and does not ship in
  the image.

## Capabilities

### New Capabilities

- `plugin-installation`: the plugin install layout, the lockfile format and its startup checks, and the
  `correlia-plugins install` and `verify` commands.
- `plugin-protocol-conformance`: the conformance suite that checks a plugin executable against the frozen
  part of `correlia.plugin.v1`, and its profile for `output-nats`.

### Modified Capabilities

- `output-delivery`: `Validated plugin output definitions` accepts a format 3 plugin output that names a
  plugin and version, and resolves its checksums from the lockfile at publication.
- `plugin-supervision`: `Verified plugin launch` resolves a versioned output's executable through the
  install layout and checks it against the checksum for this machine's platform in the pinned definition.
- `workspace-tooling`: the enrichment demo keeps the plugins it builds inside its run directory and
  refuses an unsafe checkout or catalog directory before it reserves a run.

## Impact

- Server: config parsing and publication (`correlia_server/lib/src/ingest/bootstrap.dart`), plugin
  directory validation at startup, executable verification
  (`correlia_server/lib/src/plugin/plugin_executable.dart`) and the supervisor's launch path.
- New Dart code: the lockfile and layout library, the `correlia-plugins` command
  (`correlia_server/bin/`), and the conformance suite under `correlia_server/test/plugin/`.
- Go: `output-nats` reads its version from one file that the build also reads, and bounds its
  configure-time connect and stream lookup by the `Configure` call's own deadline. Its protocol
  behaviour does not change. The Go test fixture gains modes for the conformance suite's negative tests.
- Tooling: each conformance run installs the built `output-nats` into a private layout of its own,
  removed after the run, and a new `mise run plugin:conformance` task runs the suite against such a
  layout by default. The flat `build/plugins/output-nats` stays for format 2 tests.
- Docs: a new ADR for the layout, the lockfile and config format 3, and an operator guide section on
  installing plugins.
- Not changed: the evaluation image and bundle (change 2 moves them to the layout), the plugin protocol,
  and the database schema.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

The branch check refused this Orca-made worktree because it was not on `main`. The branch
`feat/plugin-install-layout-and-conformance` had the expected name and sat at `origin/main`'s tip
(4aee687f) with no commits of its own, and no archived change has this name, so planning resumed on it
after that manual check.

### S1: How a plugin output refers to its plugin

- **Choice:** Config format 3 names the plugin and its version (`plugin: output-nats`,
  `version: 1.0.0`) with no checksum. Publication copies the lockfile checksums of that version, for
  every platform, into the published definition. Format 1 and 2 configs keep their per-output `sha256`
  and flat file until change 2.
- **Rejected:** keeping the per-output `sha256` and also requiring it to equal the lockfile's, because
  the pin stays tied to one CPU type and the checksum is written twice; checking the lockfile only in an
  install-time command, because the server would not refuse a tampered binary on its own.
- **Reversal cost:** high: config format 3 and the published definition shape are formats operators and
  stored work depend on.
- **Important:** yes (binds future changes: config format and stored definition shape).
- **Chosen by:** user (owner, 2026-12-18, through Ormy)

### S2: A binary that no longer matches the lockfile

- **Choice:** Correlia starts and keeps taking alerts. Outputs on that plugin do not launch, their work
  stays queued, and status and logs name the plugin (`plugin_executable_rejected`). A missing or
  malformed lockfile, when a plugin output that needs it is configured, stops startup like the plugin
  directory check does today.
- **Rejected:** stopping the whole server on any mismatch, because one bad output would stop alert intake.
- **Reversal cost:** low.
- **Important:** yes (changes what users see).
- **Chosen by:** user (owner, 2026-12-18, through Ormy)

### S3: How plugins get into the layout

- **Choice:** a `correlia-plugins` command with `install` and `verify`; the first-party build uses it.
- **Rejected:** no command, with build scripts writing the layout and third parties following manual
  steps, because hand-written checksums and modes are easy to get wrong.
- **Reversal cost:** medium: operators and the image build (change 2) call the command.
- **Important:** yes (binds future changes: a command operators and change 2 use).
- **Chosen by:** user (owner, 2026-12-18, through Ormy)

### S4: What form the conformance suite takes

- **Choice:** a Dart suite in the `plugin` test tier with one profile per plugin. CI runs it against
  `output-nats`, and `mise run plugin:conformance` runs it against a given binary. It is not shipped in
  the image; the 1.x SDKs extend it.
- **Rejected:** shipping it now as a command in the production image for third-party authors, because
  no third-party plugin or SDK exists before 1.x.
- **Reversal cost:** low.
- **Important:** yes (changes what plugin authors and CI see).
- **Chosen by:** user (owner, 2026-12-18, through Ormy)

### S5: Out of scope

- **Choice:** this change does not move the evaluation image and bundle to the layout (change 2), does
  not freeze the Buf breaking-change baseline for `correlia.plugin.v1` (the 1.0 release, ADR 0025 D15),
  adds no `remove` command for old versions, and does not check a plugin's reported name and version
  against its lockfile entry at launch (the conformance suite checks it for first-party plugins).
- **Rejected:** moving the evaluation bundle now, because change 2 replaces that packaging and would redo
  the work.
- **Reversal cost:** low.
- **Important:** no (none of the four criteria: each item can be added later without changing a format).
- **Chosen by:** agent
