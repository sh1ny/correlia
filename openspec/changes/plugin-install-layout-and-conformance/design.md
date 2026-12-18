# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | yes | A new `correlia-plugins` executable and a lockfile library shared by it, publication, startup and the supervisor. |
| T2 State (persistent state, caches, 3+ state machine) | yes | A new on-disk lockfile and layout; published output definitions gain a new shape in stored snapshots. |
| T3 Concurrency (background work, workers/isolates, async, retries) | yes | Two installs can run at once; a background checksum report runs after startup; the supervisor launches while an operator may install. |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | yes | Lockfile format, ingest config format 3, the stored definition shape, a command operators run, and a conformance suite over the plugin protocol. |
| T5 Volume (grows without a fixed bound) | yes | Installed versions accumulate in the layout until someone removes them. |
| T6 Risk (security, money, data loss, unrecoverable user data) | yes | The lockfile and launch checks are what stop a tampered executable from running with the server's rights. |

TIER: FULL

## Context

The proposal (`proposal.md`) gives the why and the owner's scope decisions S1 to S4. What the approach
depends on today:

- A plugin output names a file and its digest. Parsing accepts exactly the keys `id`, `kind`, `plugin`,
  `sha256`, `config` and `secret_refs` (`correlia_server/lib/src/ingest/bootstrap.dart:381-394`), and an
  extra key fails as `unknown_field` on the containing object
  (`correlia_server/lib/src/ingest/bootstrap.dart:839-848`). The definition stores `plugin` and `sha256`
  (`correlia_server/lib/src/ingest/bootstrap.dart:119-133`).
- The definition digest is the SHA-256 of that stored JSON
  (`correlia_server/lib/src/ingest/bootstrap.dart:135`); queueing computes it
  (`correlia_server/lib/src/output/queue_intents.dart:13-15`) and stores it on each intent
  (`correlia_server/lib/src/output/queue_intents.dart:143`, `correlia_server/lib/src/output/queue_intents.dart:192`). Any new key in a plugin definition changes
  its digest, so format 2 definitions must serialize exactly as today.
- Only input format versions 1 and 2 parse (`correlia_server/lib/src/ingest/source_config.dart:3-8`).
  Format 2's extra root keys and namespaces are gated on `version == 2`
  (`correlia_server/lib/src/ingest/bootstrap.dart:313-326`), and so is the undeclared-namespace check
  (`correlia_server/lib/src/ingest/source_config.dart:502-506`). Every snapshot is written with
  `format_version: 2` (`correlia_server/lib/src/ingest/bootstrap.dart:240-241`), and its ID is the
  SHA-256 of those bytes (`correlia_server/lib/src/ingest/bootstrap.dart:256`). The pipeline reads
  `format_version` only to tell format 1 from the rest
  (`correlia_server/lib/src/pipeline/row_decode.dart:278-281`).
- A publication whose snapshot ID differs from the active one is refused unless its revision is higher
  and the snapshot is new (`correlia_server/lib/src/ingest/config_repository.dart:240-255`). Two
  processes that build different bytes from one config and revision therefore refuse each other.
- Every process role runs startup publication
  (`correlia_server/lib/src/ingest/ingest_startup.dart:67-68`), and the plugin directory is required for
  every role except `api` (`correlia_server/lib/src/ingest/ingest_startup.dart:93`), and only when the
  config has a plugin output (`correlia_server/lib/src/ingest/bootstrap.dart:599-615`). The directory check
  requires a directory owned by the server's user and not writable by group or others
  (`correlia_server/lib/src/ingest/bootstrap.dart:675-698`).
- Before each launch the supervisor finds the definition in the pinned snapshot and calls
  `verifyPluginExecutable` with the plugin name and `sha256`
  (`correlia_server/lib/src/plugin/plugin_supervisor.dart:322-335`). That function checks the name
  pattern, resolves symlinks inside the plugin directory, checks the file type, writable bits and owner,
  and compares its SHA-256; it does not check the execute bit or the directories above the file
  (`correlia_server/lib/src/plugin/plugin_executable.dart:17-44`). A rejection becomes
  `plugin_executable_rejected` (`correlia_server/lib/src/plugin/plugin_supervisor.dart:408-411`). The
  status row takes the plugin name and version only from a live connection's metadata
  (`correlia_server/lib/src/plugin/plugin_supervisor.dart:492-494`), so a rejected launch has none today.
  Supervisor shutdown awaits its tracked operations
  (`correlia_server/lib/src/plugin/plugin_supervisor.dart:684-688`).
- `OutputPluginConnection` caps its start deadline at 10 seconds
  (`correlia_server/lib/src/plugin/output_plugin_connection.dart:235-237`) and its health deadline at 2
  seconds (`correlia_server/lib/src/plugin/output_plugin_connection.dart:455-458`). It is built on
  `PluginLaunchCore` with the production cookie
  (`correlia_server/lib/src/plugin/output_plugin_connection.dart:248-257`). `PluginLaunchCore.start`
  uses its config's timeout without a cap (`correlia_server/lib/src/plugin/plugin_host.dart:241-252`)
  and exposes the authenticated channel once ready
  (`correlia_server/lib/src/plugin/plugin_host.dart:200-206`). Its stdout and stderr consumers fold
  everything after the handshake line into one 64 KiB tail
  (`correlia_server/lib/src/plugin/plugin_host.dart:340-385`,
  `correlia_server/lib/src/plugin/plugin_host.dart:477-487`), and its stop path closes the RPC connection, which
  cancels the forwarded stdio stream (`correlia_server/lib/src/plugin/plugin_host.dart:511-520`,
  `correlia_server/lib/src/plugin/plugin_rpc_connection.dart:140-150`), then closes stdin
  (`correlia_server/lib/src/plugin/plugin_host.dart:525-529`), and after the exit cancels both pipe
  subscriptions without waiting for them to drain (`correlia_server/lib/src/plugin/plugin_host.dart:534-543`).
  A failed start runs the same cleanup before it reports the error, and `onExit` reads the process it
  has by then cleared (`correlia_server/lib/src/plugin/plugin_host.dart:213`,
  `correlia_server/lib/src/plugin/plugin_host.dart:448-456`). The handshake line is consumed apart from
  the diagnostic tail (`correlia_server/lib/src/plugin/plugin_host.dart:340-385`). A launch's environment holds the cookie,
  the protocol versions, a private socket directory and the client certificate
  (`correlia_server/lib/src/plugin/plugin_host.dart:299-307`). Test controls live in
  `PluginHostTestControls` (`correlia_server/lib/src/plugin/plugin_host.dart:28-50`), but only the
  private `PluginLaunchCore._` constructor takes them, and the public testing factory builds a
  `PluginHost` with the experimental cookie key (`correlia_server/lib/src/plugin/plugin_host.dart:52-55`,
  `correlia_server/lib/src/plugin/plugin_host.dart:157-168`,
  `correlia_server/lib/src/plugin/plugin_host.dart:557-562`).
- After the handshake, the RPC connection opens go-plugin's forwarded stdio stream
  (`/plugin.GRPCStdio/StreamStdio`, `correlia_server/lib/src/plugin/plugin_rpc_connection.dart:334-335`)
  and discards every message and error (`correlia_server/lib/src/plugin/plugin_rpc_connection.dart:121`,
  `correlia_server/lib/src/plugin/plugin_rpc_connection.dart:134-137`), so a plugin's stdout and stderr
  writes after `plugin.Serve` can arrive there rather than on the pipes.
- `OutputPluginConnection` checks each `Configure` answer against ADR 0026's rules: size, class pattern,
  information bounds, and that an accepted answer has no class or field errors and a rejected one no
  information (`correlia_server/lib/src/plugin/output_plugin_connection.dart:300-317`). It checks each
  batch answer for known event ids, no repeats, a known outcome, an empty class on an acknowledgement and
  a valid class otherwise (`correlia_server/lib/src/plugin/output_plugin_connection.dart:554-576`). These
  checks are inline in the connection class, as is the 256-byte health reason bound
  (`correlia_server/lib/src/plugin/output_plugin_connection.dart:478-481`) and the batch limits checked
  before sending (`correlia_server/lib/src/plugin/output_plugin_connection.dart:504-535`), together with the answer-count and pending-sequence check
  (`correlia_server/lib/src/plugin/output_plugin_connection.dart:545-550`) and the positive-limits check
  (`correlia_server/lib/src/plugin/output_plugin_connection.dart:342-348`). An oversized frame is refused
  by the bounded channel before decoding (`correlia_server/lib/src/plugin/bounded_channel.dart:34-46`,
  `correlia_server/lib/src/plugin/bounded_channel.dart:162-176`) and
  classified first (`correlia_server/lib/src/plugin/output_plugin_connection.dart:418`).
- Before a launch the supervisor verifies the path, then resolves secrets, then starts that path by name
  (`correlia_server/lib/src/plugin/plugin_supervisor.dart:331-352`).
- `mise run plugins:build` writes the flat `build/plugins/output-nats` and `build/plugins/natsdev`
  (`mise.toml:53-58`). `mise run test` runs that build only when the run selects the `plugin` or `e2e`
  tier or all tiers (`tool/lib/src/test_command.dart:129-141`). CI runs the `plugin` tier
  (`.github/workflows/ci.yml:139-140`). The evaluation build compiles its own `output-nats` straight into
  its runtime tree (`tool/evaluation/build.sh:45-48`).
- `output-nats` serves the production cookie and protocol 1 through stock `plugin.Serve`
  (`plugins/output-nats/main.go:45-54`) and reports version `1.0.0` as a literal in `GetMetadata`
  (`plugins/output-nats/config.go:30`). It takes secrets `token` or `creds`
  (`plugins/output-nats/config.go:74-81`) and rejects an event whose tenant is not a safe subject token
  (`plugins/output-nats/publish.go:48-52`, `plugins/output-nats/publish.go:118-121`). Its `Deliver`
  returns when the host half-closes the call (`plugins/output-nats/publish.go:163-168`), as the fixture's
  does (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:129`), and its stdin
  watcher calls `os.Exit(0)` without flushing forwarded output (`plugins/output-nats/stdin.go:9-14`). Its `Configure` dials the server with a fixed 5-second
  timeout and looks up the stream within a fixed 8 seconds (`plugins/output-nats/config.go:84`,
  `plugins/output-nats/config.go:112`); publishing uses fixed 10-second limits
  (`plugins/output-nats/config.go:107`, `plugins/output-nats/publish.go:107`). The local broker takes an
  authentication token (`tool/natsdev/main.go:55`, `tool/natsdev/main.go:85-90`). `natsdev` bounds broker
  start and stop by fixed 10 and 15 seconds (`tool/natsdev/main.go:22-23`) and stream setup by a fixed
  10 seconds, even in its stdin-lease mode (`tool/natsdev/main.go:233`, `tool/natsdev/main.go:250-251`).
- The Go test fixture `output-production` serves the production cookie
  (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:166`). It already echoes a
  secret as a field error's name and message on request
  (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:54-60`), rejects configuration
  with chosen classes including an invalid one
  (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:66-71`), drops, renames or
  repeats a batch outcome
  (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:142-144`) and stalls health
  calls after writing an arrival marker
  (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:111-117`). Its stdin watcher
  starts only after its handshake-stall path
  (`correlia_server/test/plugin/fixtures/go/cmd/output-production/main.go:155-163`). It has no mode that
  ignores stdin, reports another version, writes plain stderr, writes a second stdout line or answers a
  delivery with an invalid class.
- The project sets file modes by running `/usr/bin/chmod` (`correlia_server/tool/demo/inputs.dart:57`),
  and reads a file's owner by running `/usr/bin/stat -c %u` (`correlia_server/lib/src/plugin/plugin_executable.dart:30-40`);
  `FileStat` reports neither the owner nor the link count.
- An existing tool takes an exclusive Dart file lock with `lockSync(FileLock.exclusive)` and treats a
  `FileSystemException` as "held" (`correlia_server/tool/icinga2_capture/staging.dart:9-18`), and a
  tracked test shows that a second process is refused at once while the first holds it
  (`correlia_server/test/unit/ingest/icinga2_capture_staging_test.dart:18-38`).
- The worker builds its supervisor whenever the workspace is configured, with `CORRELIA_PLUGIN_DIR`
  defaulting to an empty string (`correlia_server/lib/src/ingest/ingest_workers.dart:56-68`). Its
  shutdown completes a `_stopping` signal first, then stops the relay, the event streams, the pipeline
  and only then the supervisor (`correlia_server/lib/src/ingest/ingest_workers.dart:144-165`).

## Decisions

### D1: Install layout path and lockfile name

- **Choice:** `<plugin dir>/_installed/<name>/<version>/<platform>/<name>`, with platforms `linux_amd64`
  and `linux_arm64` (mapped from Dart's `Abi.linuxX64` and `Abi.linuxArm64`), and the lockfile
  `<plugin dir>/_correlia-plugins.lock.json`. Names keep today's pattern `^[a-z0-9][a-z0-9._-]{0,63}$`, so
  no format 2 file can be named `_installed` or `_correlia-plugins.lock.json`.
- **Rejected:** `<plugin dir>/<name>/<version>/...` (the first layout the owner approved), because a
  format 2 file at `<plugin dir>/<name>` and a directory of the same name cannot both exist, so an
  install could not keep format 2 work draining while it adds format 3 (design review round 1, C1);
  `<plugin dir>/<name>@<version>/<platform>/<name>`, because one plugin's versions would no longer share
  a folder; the lockfile name `correlia-plugins.lock.json`, because it is itself a legal format 2 plugin
  name and an existing file of that name would be read as the lockfile (design review round 2, C1).
- **Reversal cost:** high: change 2's image and every operator install use the path.
- **Important:** yes (binds future changes: on-disk layout).
- **Chosen by:** user (owner, 2026-12-18, after design review rounds 1 and 2; the lockfile name changed after round 2)

### D2: Lockfile format

- **Choice:** `{"format":1,"plugins":[{"name","platforms":{"<platform>":{"sha256"}},"protocol":"correlia.plugin.v1","version"}]}`
  as the spec's `Plugin lockfile format`, `Lockfile names and versions` and `Lockfile canonical bytes`
  requirements state, with semver versions. The reader parses the file, rebuilds its canonical bytes
  and refuses the file unless they are identical. That one rule refuses duplicate member names (which
  `jsonDecode` would otherwise resolve to the last value), unsorted content and whitespace. Each checksum
  sits in an object so a signature can join it later; because unknown keys are refused, that later key
  still needs a new format number, and the object only avoids reshaping existing entries.
- **Rejected:** a platform mapped straight to a checksum string, because a signature later would
  reshape every entry.
- **Reversal cost:** high: operators and change 2 write this file.
- **Important:** yes (binds future changes: file format).
- **Chosen by:** user (owner, 2026-12-18)

### D3: Format 3 plugin output and the stored definition

- **Choice:** format 3 is format 2 with one difference: a plugin output has keys `id`, `kind`, `plugin`,
  `version`, `config` and `secret_refs`, and no `sha256`. The `version == 2` gates of
  `bootstrap.dart:313-326` and `source_config.dart:502-506` become `version >= 2`. Publication reads the
  lockfile entry for (name, version), refuses it when there is no checksum for this machine's platform,
  and stores `{"id","kind":"plugin","plugin","version","checksums":{"<platform>":"<sha256>"},"config","secret_refs"}`
  with the entry's full checksum map. A format 1 or 2 output stores exactly today's JSON (C1). Launch
  reads `checksums` when present, else `sha256`.
- **Rejected:** storing only name and version and reading the checksum from the lockfile at each
  launch, because replacing a binary and its lockfile entry together would then run new bytes for work
  pinned to old ones.
- **Reversal cost:** high: stored definitions are pinned by queued work.
- **Important:** yes (binds future changes: config format and stored definition).
- **Chosen by:** user (owner, 2026-12-18, S1)

### D4: Snapshot format number

- **Choice:** a published snapshot writes `format_version: 3` only when it holds a versioned plugin
  output, and `2` otherwise, so a format 1 or 2 config publishes byte for byte as today and keeps its
  snapshot ID.
- **Rejected:** moving every snapshot to 3, because each install would republish an unchanged config
  under a new snapshot ID on its first start after the upgrade.
- **Reversal cost:** medium.
- **Important:** yes (binds future changes: stored snapshot format).
- **Chosen by:** user (owner, 2026-12-18)

### D5: Lockfile in the API role

- **Choice:** when the config has a format 3 plugin output, every role reads the lockfile before
  publication, so an API-only process needs `CORRELIA_PLUGIN_DIR` holding at least the lockfile. Without
  it, startup fails with a config error naming `CORRELIA_PLUGIN_DIR`. The API role still does not need
  the executables, and its directory check covers the directory and the lockfile only.
- **Rejected:** API-only processes leaving plugin outputs out of their publication, because their
  snapshot would differ from the worker's for the same config.
- **Reversal cost:** low.
- **Important:** yes (changes a setting users see).
- **Chosen by:** user (owner, 2026-12-18)

### D6: The `correlia-plugins` command

- **Choice:** a separate executable built from `correlia_server/bin/correlia_plugins.dart`:
  `correlia-plugins install --dir <plugin dir> --name <name> --version <version> --platform
  <platform>=<file> [--platform <platform>=<file>]` and `correlia-plugins verify --dir <plugin dir>`.
  `--dir` defaults to `CORRELIA_PLUGIN_DIR`. Exit codes: 0 success (`installed`, `unchanged`,
  `repaired`, or every entry `ok`), 1 a check or refusal, 64 a usage error. Output names entries, never
  checksums. Its code imports the lockfile library and nothing from Serverpod.
- **Rejected:** subcommands of the server binary, because their parsing would mix with Serverpod's
  startup flags.
- **Reversal cost:** medium: operators and change 2 call it.
- **Important:** yes (binds future changes: a command operators run).
- **Chosen by:** user (owner, 2026-12-18; the repeated `--platform <platform>=<file>` form follows D13)

### D13: A lockfile entry is written once and never changes

- **Choice:** an install writes a (name, version) entry whole, with every platform it will ever have. A
  later install of that name and version must give the same platforms and bytes (then it prints
  `unchanged` or `repaired`) or it is refused; a new platform needs a new version. Every host of one
  deployment gets the same lockfile (change 2's image ships it). Only entries a config references reach
  its snapshot. When two hosts' entries for a referenced version differ, the second publisher of the
  same config and revision fails: with the activation conflict of `config_repository.dart:240-255` when
  the config sets no `expected_active_snapshot` or names the active one, and with `snapshot_mismatch`
  from `config_repository.dart:206-215` when it names an older snapshot.
- **Rejected:** storing only this machine's checksum in the snapshot, because an amd64 API process and
  an arm64 worker would publish different snapshots for one config and refuse each other; letting
  install add a platform to an existing version, because the stored definition copies the whole map, so
  an unchanged config would then publish different bytes at the same revision and its restart would be
  refused (design review round 1, C6).
- **Reversal cost:** high: operators and change 2 rely on entries never changing.
- **Important:** yes (binds future changes: install contract).
- **Chosen by:** user (owner, 2026-12-18, after design review round 1)

### D7: Atomic, durable install and one writer at a time

- **Choice:** only `correlia-plugins install` writes the layout and the lockfile (C4). It runs in this
  order:
  1. **Lock:** check the plugin directory (owned, not group- or other-writable) and
     `<plugin dir>/.correlia-plugins.lock` without following links (absent, or a regular file owned by
     the server's user). If absent, create it with `FileMode.append` (which never truncates). Then, on
     every run, set mode 0600 with `/usr/bin/chmod` (as `tool/demo/inputs.dart:57` does), so a run
     interrupted between creation and chmod leaves nothing the next run refuses. Open it once and take
     `lockSync(FileLock.exclusive)`, which fails at once when another process holds it
     (`staging.dart:9-18`, proven across processes by `icinga2_capture_staging_test.dart:18-38`). A held
     lock exits 1 naming it. With the lock held, run `/usr/bin/stat -c '%h %u'` on it (as
     `plugin_executable.dart:30-40` reads the owner) and exit 1 unless it has one link and the server's
     owner. Linux releases a process's record locks on a file when the process closes any descriptor of
     that file, so the installer keeps this one descriptor until it exits and, because a single link
     means no other name for the file exists, never opens the file again through a source (C26). The
     lock file is a persistent coordination file: it is created once, never removed (two installers
     unlinking and recreating it could lock different files) and is the one file a refused install may
     leave behind or change the mode of.
  2. **Sources:** resolve each `--platform` file and refuse, with exit 64, one that resolves to the
     lockfile, the lock file, a reserved temporary name or any path under `_installed` (C21).
  3. **Preflight, read only:** read and validate the lockfile (no-follow regular-file check first);
     check every source (regular, at most 256 MiB) and hash it; check every destination path component
     with no-follow stat calls (`FileSystemEntity.typeSync(path, followLinks: false)`): a link, another
     owner or a group- or other-writable directory refuses the install. Decide the outcome: a new entry
     (`installed`), an existing entry with other platforms or bytes (refuse, D13), an existing equal
     entry whose files all exist with mode 0700 (`unchanged`), or one whose files are only missing or
     have another mode (`repaired`). For every outcome an existing executable is refused when it holds
     other bytes, is owned by another user, or is writable by group or others: install never replaces
     the bytes of a file in the layout (C16), and removing a write bit does not revoke a descriptor
     another writer already opened, so the operator stops the outputs that use it and removes it first.
     A matching executable at a new entry's path is adopted and set to 0700. Check
     that the new lockfile stays within 64 KiB and 256 entries. A refusal changes nothing.
  4. **Clean:** remove leftover files with the reserved names `.<name>.install-<16 hex>` in the platform
     directories this install checked, and `._correlia-plugins.lock.json.install-<16 hex>` in the plugin
     directory.
  5. **Stage:** create missing directories with mode 0700; per missing executable, copy the source to
     `.<name>.install-<16 hex>`, set mode 0700, re-hash the copy and refuse if it differs from the
     preflight hash, fsync it. Set mode 0700 with `/usr/bin/chmod` on each existing executable step 3
     accepted with another mode.
  6. **Commit executables:** rename each staged file to `<name>`, then fsync every directory on the
     entry's paths (each platform directory, the version, plugin-name and `_installed` directories),
     whether or not this run created or changed them. An executable an interrupted run renamed and this
     run adopted is then durable too before any lockfile names it.
  7. **Commit lockfile (`installed` only):** write `._correlia-plugins.lock.json.install-<16 hex>`, set
     mode 0600 with `/usr/bin/chmod`, fsync it, rename it over the lockfile, fsync the plugin directory.
  8. **Sync (`unchanged` and `repaired`):** step 6 has synced the entry's directories; fsync the plugin
     directory too, so a lockfile rename an interrupted run left unsynced becomes durable.
  A crash before step 7's rename leaves the old lockfile and files that no entry names, or that match
  their entry; the next install of that entry cleans the temporary files and reports `installed`. A
  crash after it leaves an entry whose executables step 6 already made durable.
- **Rejected:** writing the lockfile in place, because a crash would leave a malformed lockfile that
  stops startup; a blocking lock, because a stuck install would hang the next one with no message;
  checking each platform just before writing it, because a later refusal would leave an earlier
  platform replaced (design review round 2, C4); cleaning before the preflight, because a refused
  install would already have changed files (design review round 3, C2); opening the lock with
  `FileMode.write`, because it truncates the target; letting a repair overwrite a file with other bytes,
  because a launch that had just checked those bytes would then start different ones (design review
  round 4, C1); removing the write bits of a group- or other-writable executable in place, because a
  writer that opened it before keeps its descriptor (design review round 5, C2); refusing source aliases
  only by path, because a hard link to the lock file under another name would release the lock when its
  descriptor closes (design review round 5, C1); syncing only the directories a run created, because an
  adopted file from an interrupted run would then be named before it is durable (round 5, C3).
- **Reversal cost:** low.
- **Important:** no (internal mechanism, none of the four criteria).
- **Chosen by:** agent

### D8: Startup and launch checks share one library

- **Choice:** one library (`correlia_server/lib/src/plugin/install/`) parses the lockfile (D2) and runs
  the per-entry check: the layout path; every directory from the plugin directory down owned by the
  server's user and not group- or other-writable; the file a regular file owned by the server's user,
  with the owner execute bit and no group or other write bit; at most 256 MiB; and its streamed SHA-256.
  Startup uses it in three places:
  - before publication, the lockfile is read when the spec's `Lockfile at startup` requirement says so.
    A missing, malformed or unsafe lockfile is a `BootstrapError` naming it, raised before the
    publication transaction, so the active snapshot is unchanged;
  - publication of format 3 outputs reads the parsed entries (D3, D5);
  - after startup, a worker that read the lockfile at startup checks every entry of that parsed
    lockfile for its platform in one background task, one entry at a time. It logs
    `plugin lockfile entry rejected` with name, version, platform and result. A worker whose config has
    no plugin output read no lockfile and runs no report; its historical work is still checked at launch
    against the pinned checksum. The task takes the worker's `_stopping` signal and starts no entry once
    it completes, which happens before the relay stops (`ingest_workers.dart:144-165`). The supervisor
    tracks the task like its other operations, so its `stop` waits for at most the current entry.
  Launch extends `verifyPluginExecutable` with the layout path, the no-follow check of every component at
  or below `_installed`, the per-directory, execute-bit and size checks, and checks the pinned checksum
  (C2); it does not read the lockfile. Flat format 2 files keep today's resolve-inside-the-root rule.
  Launch checks a path and then starts it by name (`plugin_supervisor.dart:331-352`). Only install
  writes there, and install never replaces the bytes of an existing file (C16): it only writes files
  that are missing, and it refuses, rather than tightens, an executable another user could have opened
  for writing. A launch only passes its check on a file that exists, so between the check and the
  start install cannot change the bytes, whatever the current lockfile entry says.
  A test-only `afterVerify` hook in the supervisor holds a launch between the check and the start to
  prove it. A process running as the server's user can still swap the file in that window; the layout
  is owner-only, and that user can already run anything. The supervisor keeps the
  expected plugin name and version from the pinned definition on its instance and writes them to the
  status row when there is no connection, and the rejection log line names the output, plugin and
  version.
- **Rejected:** hashing every entry before startup completes, because one large unused executable would
  delay intake; re-reading the lockfile at each launch, because the pinned checksum is stricter and the
  lockfile can gain newer versions while old work drains.
- **Reversal cost:** low.
- **Important:** no (internal structure; the behaviour is in the specs the owner's S2 set).
- **Chosen by:** agent

### D9: Conformance session on the launch core

- **Choice:** a library under `correlia_server/test/plugin/conformance/` with a `ConformanceProfile`
  (executable and arguments, expected name and version, valid config and secrets, invalid config, events
  to deliver, one event to reject, start and health deadlines, optional setup and teardown) and a list
  of checks, each returning pass or fail with its rule. `defineConformanceSuite(profile)` wraps each
  check in a `test`. Each check runs its own session:
  - **Launch:** a new `@visibleForTesting` factory `PluginLaunchCore.forConformanceTesting(config,
    controls)` builds a core with the production cookie key `CORRELIA_PLUGIN` and the given controls, so
    the session gets the production handshake, AutoMTLS and the profile's uncapped start deadline
    (`plugin_host.dart:241-252`). The profile's arguments pass through `PluginHostConfig.arguments`, so
    negative tests select fixture modes and marker paths. Sessions never use `OutputPluginConnection`.
  - **Calls:** raw generated `PluginService` and `OutputService` clients on the core's authenticated
    channel, each with the profile's deadline; a session opens at most one `Deliver` stream.
  - **Wire rules:** every production answer check moves into pure functions returning the broken rule
    or none, in production order: `validateConfigureAnswer` (`output_plugin_connection.dart:300-317` and
    the positive limits of `:342-348`), `validateHealthAnswer` (the reason bound of `:478-481`) and
    `validateDeliverAnswer` (the pending-sequence and count check
    of `:545-550` and the per-result checks of `:554-576`). The production connection and the suite both
    call them, so they cannot drift, and production behaviour and error classes do not change. The
    session's channel is the same bounded channel, so an oversized frame fails before decoding. The
    channel's failure is a connector-wide `FormatException` whose reason says compressed or invalid,
    oversized or truncated (`bounded_channel.dart:29-57,96-107,157-176`). The session records which call
    was open and keeps that reason: only an oversized frame while the `GetMetadata` or `Configure` answer
    was awaited maps to the `64 KiB` rule, checked first as in production (`:418`); any other frame
    failure fails the open call's check naming the call and the reason.
    The suite adds that a sequence is answered once: it reads the `Deliver` answer stream until it ends
    at the plugin's exit (see Shutdown), so a repeated answer sent after the expected one is still seen.
  - **Output:** two new optional observers in `PluginHostTestControls`. `outputObserver` gets every
    stdout byte after the handshake line and every stderr byte from the pipes, before the 64 KiB tail,
    and the pipes' done events; `stdioObserver` gets every forwarded stdio message (its channel and
    bytes) and the forwarded stream's end or error, passed to `PluginRpcConnection.connect` so the stream
    is still drained as today. An `UNIMPLEMENTED` answer to the stdio call means no forwarded output. A
    plugin's exit closes its end of the socket, which reaches the host as a transport error
    (`openssl_socket.dart:225-233,353-383`), and nothing orders that error against the exit future
    (`plugin_host.dart:213`). So the session classifies the forwarded stream's error by phase, not by
    arrival order: an error after `closeStdinForTest()` counts as the stream's end, whichever of it and
    the exit arrives first; an error before the stdin close fails the check that reads output. Forwarded output is only what reached the host: go-plugin forwards stdio over an
    ordinary stream and `output-nats` exits straight from its stdin watcher (`stdin.go:9-14`), so a
    write in the last instant before exit can be lost in transit. The checks cover what arrived (C22);
    the deterministic forwarded test waits until the observer has received the fixture's line before it
    closes stdin. The session keeps at most 1 MiB of stdout and
    1 MiB of stderr, each across both transports; past that the check fails with `output over bound`
    and the rest is discarded.
  - **Shutdown:** every session except the wrong-cookie one ends the same way, so no output is cut off.
    After the check's calls the session half-closes its `Deliver` request stream if it opened one and
    reads answers until the call completes, under the hang guard; a call still open when the guard fires
    fails the delivery check with `no Deliver completion after half-close` (C23). If the exit future has
    already completed at this point, the lifecycle check fails with `exit before stdin close`, because an
    exit that came first does not show the plugin watches stdin. Only then does it call a new
    `closeStdinForTest()` on `PluginLaunchCore`, which closes the child's stdin and does nothing else
    (no controller shutdown, no connection close, no signal). It then waits, under the hang guard, for
    the process exit (held by a new test-only `exitCodeForTest` future that cleanup never clears), both
    pipes' done events and the forwarded stream's end. Only then does
    any check that reads output decide, and only then does `stopWithGrace` run, to release the
    channel and socket directory. If the hang guard fires first, the lifecycle check fails with
    `no exit after stdin close`, every check that reads output fails with the same rule, and
    `stopWithGrace` kills and reaps the process.
  - **Wrong cookie:** this check bypasses the core's start. A new test-only
    `PluginLaunchCore.prepareLaunchForTesting()` creates the private socket directory and returns the
    exact command and environment a valid launch would use (`plugin_host.dart:299-307`); the check swaps
    only the cookie value, starts the process with `Process.start`, observes stdout from its first byte,
    keeps stdin open and owns the exit future itself. It judges only after the exit and both pipes' end,
    in this precedence: a handshake line fails with `handshake despite wrong cookie` (the check then
    closes stdin, kills after the guard and awaits the exit, without a second failure); otherwise any
    stdout byte fails, naming the byte count; otherwise a non-zero exit passes. One guard starts with the
    process and ends at the exit and both pipes' end, so a plugin that keeps stdout open, silent or in
    the middle of a line, cannot hang the check. When the guard fires (in negative tests, explicitly,
    after the fixture's marker file shows it reached its stay-alive stage, D10), the same precedence
    applies with `no exit on wrong cookie` last, and the check kills and reaps the process. The check
    removes the socket directory afterwards.
  - **Secrets:** a scanner looks for each profile secret's bytes in every raw answer field (metadata,
    `Configure` classes, field names and messages, information keys and values, health reasons,
    delivery event ids and classes) before any sanitising, and in the accumulated stdout and stderr of both
    transports, so bytes split across chunks are found. A finding names only its place (`field error 1`,
    `configuration information key stream`, `stderr line 3`, `result 2`). Reports, failure messages and
    test expectations quote a plugin value only after the scanner cleared it and it matches its own
    grammar (a version, an error class, an event id the suite sent); otherwise they name its position, and a final step asserts that the rendered report holds no
    secret bytes.
  - **Limits:** after `Configure`, the session takes the smaller of the host's offered limits
    (`output_plugin_connection.dart:289-299`) and the plugin's, as production does (`:342-348`), and
    sends one batch at a time within them. A profile batch that does not fit is a profile error naming the limit, not a plugin failure.
  - **Directory mode:** `mise run plugin:conformance` first runs the shared lockfile check (D8) on the
    selected entry for the host platform and starts no process when it fails.
  Negative tests run single checks against the `output-production` fixture and assert that the check
  fails with its rule. They reuse its `echo_configure_secret` config, its `stall-health` mode, its
  invalid `Configure` modes and its broken batch modes, and the fixture gains `ignore-stdin`,
  `ignore-cookie` (sets the expected cookie in its own environment before `plugin.Serve`),
  `partial-stdout-exit`, `close-stdout-stay`, `silent-stay` and `partial-stdout-stay` (for the
  wrong-cookie path, before `plugin.Serve`; the stay modes write a marker file), `exit-after-health`,
  `report-version=<v>`, `plain-stderr`, `plain-stderr-on-exit` (on the original stderr pipe),
  `forwarded-stderr-on-exit` (through the redirected `os.Stderr`), `forwarded-stdout`, `extra-stdout`,
  `flood-stderr`, `secret-in-info`, `secret-in-log` (split across two writes), `secret-event-id`,
  `long-health-reason` (100 three-byte characters), `keep-deliver-open`, `reject-all` and
  `deliver-invalid-class`. The broken batch modes (`missing`, `unknown`, `duplicate`,
  `repeated-sequence`) start from a conforming answer that rejects the profile's must-reject event, so
  each test fails only on the rule it targets. `duplicate` changes today: it appends a result
  (`output-production/main.go:142-144`), which the count check of `output_plugin_connection.dart:545-550`
  catches before the duplicate check; it now writes one result's event id over another's, keeping the
  count, so the test reaches the duplicate check. `missing` keeps the count check covered.
- **Rejected:** driving checks through `OutputPluginConnection`, because its 10-second start and
  2-second health caps, its sanitised rejections and its own delivery stream hide the violations the
  checks look for (design review round 1, C3 and C4); copying the production wire rules into the suite,
  because the two copies would drift (design review round 2, C3); a separate Go test harness, because
  the host's own handshake and TLS code is what a plugin must work with, and the 1.x SDKs extend a Dart
  suite.
- **Reversal cost:** low.
- **Important:** no (test-only hooks, plus a behaviour-preserving extraction; S4 set by the owner).
- **Chosen by:** agent

### D10: Waits in the conformance suite

- **Choice:** every wait in the suite ends on an event: the handshake line, a gRPC answer, an observed
  process exit, the end of an output stream, a fixture's arrival marker file. The CI profile sets the
  start, call and health deadlines to two minutes, so they act only as hang guards, and the checks
  assert outcomes, not elapsed time. Each conformance test has a 10-minute test timeout covering setup,
  the check and reaping. `natsdev` gains test-tool flags `--ready-limit`, `--stop-limit` and
  `--setup-limit`, defaulting to today's 10, 15 and 10 seconds (`tool/natsdev/main.go:22-23`,
  `tool/natsdev/main.go:233`, `tool/natsdev/main.go:250-251`); the conformance profile sets each to two
  minutes and still ends setup by closing stdin, and awaits `natsdev`'s exit. The Dart helper that starts
  it (`test/plugin/support/natsdev.dart`) passes no such flags today, waits 15 seconds for the readiness
  line (`:122-128`) and kills after 5 seconds in `close` (`:181-194`); it gains the three limits as
  parameters, forwards them as the flags, and uses them for its readiness wait and its exit wait before
  any kill. Other callers keep today's values. The `output-nats` profile
  does not require acknowledgements (the spec leaves acknowledged or retryable to the plugin), so its
  fixed 10-second publish limits cannot fail a check; its configure-time limits follow the call deadline
  (D14).
  Negative tests that need a deadline to pass fire it through an injected trigger, only after observing
  that the plugin reached the stage under test: the `stall-health` marker file for a health call, the
  start of the exit watch for `ignore-stdin`.
- **Rejected:** the production 2-second health deadline in CI, because a slow runner would fail a
  conforming plugin.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** agent

### D11: One version source for `output-nats`

- **Choice:** `plugins/output-nats/VERSION` holds `1.0.0`. The Go code embeds it with `//go:embed` for
  `GetMetadata`, and `plugins:build` passes it to `correlia-plugins install`. The conformance suite
  reads the expected version from the lockfile entry, so drift between the file, the binary and the
  lockfile fails the identification check.
- **Rejected:** a `-ldflags -X` version, because a plain `go build` would then report an empty version.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** agent

### D12: Development build

- **Choice:** `plugins:build` keeps writing the flat `build/plugins/output-nats` for format 2 tests,
  then deletes and recreates `build/plugin-layout/` and runs `correlia-plugins install` into it for the
  host platform. That directory is a disposable build product, so a changed `output-nats` under an
  unchanged `VERSION` gets a fresh entry each build and never meets D13's refusal. Tests that need a
  mixed format 2 and format 3 directory build their own in a test temporary directory. The evaluation
  bundle does not change (S5).
- **Rejected:** installing into `build/plugins/` itself, because a second build of a changed binary
  under the same version would be refused (design review round 1, C2); moving every test to format 3
  now, because format 2 must keep working until change 2 and its tests prove it.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** agent

### D14: `output-nats` configure-time limits follow the call deadline

- **Choice:** `output-nats` `Configure` bounds its server dial and stream lookup by the deadline of the
  `Configure` call's context, and falls back to today's 5 and 8 seconds only when the context has no
  deadline. The production host always sends one (`output_plugin_connection.dart:289-299`), at most its
  10-second start budget (`output_plugin_connection.dart:235-237`), so production keeps a bound of the same size; the
  conformance suite's two-minute deadline then governs under test. Publishing limits do not change.
- **Rejected:** a test-only environment variable or build tag in `output-nats`, because the suite would
  then test a binary or setting that production never uses; requiring acknowledgements in the suite,
  because the plugin's fixed publish limits would make a slow runner fail a conforming plugin (design
  review round 2, M5).
- **Reversal cost:** low.
- **Important:** no (no setting or format changes; the host's deadline already bounds the call).
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | How an output refers to its plugin | Format 3 names plugin and version; publication copies lockfile checksums | Per-output sha256 plus lockfile; install-time check only | high | yes | user |
| S2 | Binary that no longer matches | Keep running; outputs on it do not launch; missing or malformed lockfile stops startup | Stop the server on any mismatch | low | yes | user |
| S3 | How plugins get into the layout | `correlia-plugins install` and `verify` | Build scripts and manual steps | medium | yes | user |
| S4 | Conformance suite form | Test-only suite in the plugin tier, CI on `output-nats` | Shipped command in the image | low | yes | user |
| S5 | Out of scope | Evaluation bundle, Buf baseline freeze, `remove`, launch-time metadata check | Moving the evaluation bundle now | low | no | agent |
| D1 | Layout path and lockfile name | `<dir>/_installed/<name>/<version>/<platform>/<name>`, `_correlia-plugins.lock.json` | `<dir>/<name>/<version>/...`; `<name>@<version>` | high | yes | user |
| D2 | Lockfile format | Format 1, canonical bytes, checksum in an object, bounds, semver | Platform to checksum string | high | yes | user |
| D3 | Stored definition | Format 3 stores version and every platform checksum; format 2 unchanged | Read checksum from lockfile at launch | high | yes | user |
| D4 | Snapshot format number | 3 only with a versioned plugin output | Every snapshot moves to 3 | medium | yes | user |
| D5 | Lockfile in the API role | Required when a format 3 plugin output exists | API role skips plugin outputs | low | yes | user |
| D6 | Command line | Separate `correlia-plugins` executable, repeated `--platform <platform>=<file>` | Server binary subcommands | medium | yes | user |
| D13 | Entry immutability | Entry written once, whole; same lockfile on every host | Host-only checksum; adding platforms later | high | yes | user |
| D7 | Atomic install | Safe non-truncating lock, read-only preflight, then cleanup of reserved names, staged copies, renames, sync on every success | In-place write; blocking lock; per-platform checks; clean first; truncating lock | low | no | agent |
| D8 | Startup and launch checks | One library; lockfile read before publication; background checksum report; status names the pinned plugin; install never replaces an existing file's bytes | Hash all before startup; re-read lockfile at launch | low | no | agent |
| D9 | Conformance session | Production-cookie test factory, raw clients, shared wire-rule functions, pipe and forwarded-stdio observers kept through a stdin-only shutdown, raw wrong-cookie launch, raw secret scan, entry check first | `OutputPluginConnection`; copied rules; Go harness | low | no | agent |
| D10 | Waits in the suite | Event waits; 2-minute hang guards, `natsdev` limits included; triggers fired after arrival | Production 2 s deadline in CI | low | no | agent |
| D11 | Version source | `plugins/output-nats/VERSION` embedded and passed to install | `-ldflags -X` | low | no | agent |
| D12 | Development build | Fresh `build/plugin-layout/` each build; flat file kept | Install into `build/plugins/`; all tests to format 3 now | low | no | agent |
| D14 | `output-nats` configure limits | Bounded by the `Configure` call deadline, old values as fallback | Test-only knob; requiring acks | low | no | agent |

## Assumptions

- **A1:** Stock go-plugin, given a wrong magic cookie, prints a message and exits with a non-zero code
  without writing to stdout. Not checked because no current test starts a production plugin with a wrong
  cookie. Depends on it: the wrong-cookie check (D9) and its test.

## Carried constraints

- **C1:** A format 1 or 2 plugin definition must serialize byte for byte as before, because its digest
  pins queued work. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/ingest/bootstrap.dart` `PluginIngestOutput.toJson`
- **C2:** Launch checks the checksum stored in the pinned definition, never the lockfile, so replacing a
  binary and its lockfile entry together cannot run new bytes for old work. Kind: invariant.
  Destination: doc comment: `correlia_server/lib/src/plugin/plugin_executable.dart`
  `verifyPluginExecutable`
- **C3:** An installed (name, version) entry is immutable and whole: install refuses different bytes or
  platforms, and a new build or platform needs a new version. Kind: invariant. Destination: spec:
  `specs/plugin-installation/spec.md` → Requirement: Install a plugin
- **C4:** There is no `remove` command, and nothing but `correlia-plugins install` writes the lockfile;
  old versions stay installed. Removing one safely needs a check that no queued or replayable work pins
  it, which a later change adds with the command. Kind: deliberate gap. Destination: ADR 0045
- **C5:** A checksum mismatch does not stop startup; only a missing, malformed or unsafe lockfile does.
  Kind: invariant. Destination: spec: `specs/plugin-installation/spec.md` → Requirement: Lockfile at
  startup
- **C6:** The conformance suite's CI deadlines are hang guards only; no check asserts elapsed time.
  Kind: invariant. Destination: doc comment:
  `correlia_server/test/plugin/conformance/conformance_suite.dart` `ConformanceProfile`
- **C7:** Every publishing role, the API role included, resolves the same full checksum map from one
  shared lockfile. Kind: invariant. Destination: ADR 0045
- **C8:** A snapshot without a versioned plugin output keeps `format_version: 2` and its existing
  content address. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/ingest/bootstrap.dart` `IngestBootstrap.publicJson`
- **C9:** The conformance suite is test-only and is not shipped in the production image until the 1.x
  SDKs. Kind: deliberate gap. Destination: ADR 0045
- **C10:** Launch does not compare a plugin's reported name and version with its installed identity;
  the conformance suite checks that for first-party plugins. Kind: deliberate gap. Destination: doc
  comment: `correlia_server/lib/src/plugin/plugin_executable.dart` `verifyPluginExecutable`
- **C11:** The Buf breaking-change baseline for `correlia.plugin.v1` stays unfrozen until the 1.0
  release (ADR 0025 D15). Kind: deliberate gap. Destination: ADR 0045
- **C12:** Signed lockfile entries stay out of scope until 1.x (D33). Kind: deliberate gap.
  Destination: ADR 0045
- **C13:** The layout lives under `_installed` and the lockfile and lock have fixed names that the
  plugin name pattern cannot produce, so a format 2 file never collides with them. Kind: invariant.
  Destination: ADR 0045
- **C16:** `correlia-plugins install` never replaces the bytes of an existing file in the layout; it
  only writes missing files and sets mode 0700 on existing ones no other user can write, and refuses
  the rest. Launch relies on this between its check and its start,
  whatever the current lockfile entry says. Kind:
  invariant. Destination: doc comment: `correlia_server/lib/src/plugin/plugin_executable.dart`
  `verifyPluginExecutable`
- **C17:** Install refuses before it changes anything except the persistent lock file, which it may
  create and set to mode 0600: the whole preflight runs before cleanup or any other write, executables
  are renamed and every directory on the entry's paths is synced before the lockfile names them, and
  every success syncs the entry's directories.
  Kind: invariant. Destination: doc comment: `correlia_server/lib/src/plugin/install/installer.dart`
  `PluginInstaller.install`
- **C18:** Startup never hashes the installed executables; hashing runs in the background report and at
  launch, so a large or unused executable cannot delay intake. Kind: rejected alternative. Destination:
  doc comment: `correlia_server/lib/src/plugin/install/checksum_report.dart` `ChecksumReport`
- **C19:** Conformance checks that read output decide only after a stdin-only close, the plugin's own
  exit and the end of both pipes and the forwarded stdio stream; the diagnostic tail is never their
  source. The wrong-cookie check is the one exception: it keeps stdin open and decides after the exit
  and both pipes' end, under a guard that starts with the process. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/plugin/plugin_host.dart` `PluginHostTestControls`
- **C20:** `plugins/output-nats/VERSION` is the only version source, read by the Go code and the build;
  a version injected only at build time is rejected because a plain `go build` would report none. Kind:
  rejected alternative. Destination: comment: `plugins/output-nats/version.go`
- **C21:** Install refuses a source that resolves to the lockfile, the lock file, a reserved temporary
  name or a path under `_installed`, because cleanup or staging would otherwise remove or overwrite its
  own input. Kind: invariant. Destination: spec: `specs/plugin-installation/spec.md` → Requirement:
  Install sources
- **C22:** The conformance suite checks forwarded output only as far as it reached the host; a plugin
  that exits from its stdin watcher can lose a forwarded write in transit, and the suite does not add a
  flush protocol. Kind: deliberate gap. Destination: doc comment:
  `correlia_server/test/plugin/conformance/conformance_session.dart` `ConformanceSession`
- **C23:** A session half-closes `Deliver` and reads answers until the call completes before it closes
  stdin, so a repeated answer cannot be lost to the plugin's exit. Kind: invariant. Destination: doc
  comment: `correlia_server/test/plugin/conformance/conformance_session.dart` `ConformanceSession.finish`
- **C24:** `correlia-plugins` is a separate executable, not a server subcommand, so its parsing stays
  apart from Serverpod's startup flags. Kind: rejected alternative. Destination: ADR 0045
- **C25:** `output-nats` takes its configure-time limits from the `Configure` call's own deadline, never
  from a test-only variable or a special build, so the suite tests the shipped behaviour. Kind:
  rejected alternative. Destination: doc comment: `plugins/output-nats/config.go`
  `outputServices.Configure`
- **C26:** Install opens the lock file once, keeps that descriptor until it exits and requires the file
  to have one link, because Linux releases a process's record locks when it closes any descriptor of
  the file, so a second name for it opened as a source would end mutual exclusion. Kind: invariant.
  Destination: doc comment: `correlia_server/lib/src/plugin/install/installer.dart`
  `PluginInstaller.install`
- **C27:** The evaluation image and bundle keep the flat format 2 layout in this change; change 2 moves
  them, because it replaces that packaging and would redo the work (S5). Kind: deliberate gap.
  Destination: ADR 0045
- **C14:** Development builds install into the disposable `build/plugin-layout/`, recreated each
  build, never into a kept layout, because entries are immutable and a rebuilt binary under the same
  version would be refused. Kind: rejected alternative. Destination: comment: `mise.toml`
  `plugins:build` task
- **C15:** The conformance session never goes through `OutputPluginConnection`, whose deadline caps
  and sanitising hide violations, and shares the host's wire rules through `validateConfigureAnswer`,
  `validateHealthAnswer` and `validateDeliverAnswer` instead of copying them. Kind: rejected alternative. Destination: doc
  comment: `correlia_server/test/plugin/conformance/conformance_session.dart` `ConformanceSession`

## Diagrams (FULL)

Components and who reads what (T1, T4):

```mermaid
flowchart LR
  CLI[correlia-plugins install/verify] -->|writes| L[(_correlia-plugins.lock.json)]
  CLI -->|copies| B[(_installed/name/version/platform/name)]
  P[Startup publication, every role] -->|reads entry, format 3 only| L
  P -->|stores version + checksums| S[(config snapshot in Postgres)]
  R[Background checksum report] -->|checks each entry| B
  R --> L
  SUP[PluginSupervisor launch] -->|reads pinned definition| S
  SUP -->|path, modes, sha256| B
  C[Conformance suite, plugin tier] -->|reads entry| L
  C -->|PluginLaunchCore + raw clients| B
```

Install sequence (T3):

```mermaid
sequenceDiagram
  participant Op as Operator or build
  participant I as correlia-plugins install
  participant FS as Plugin directory
  Op->>I: install --name --version --platform p=file ...
  I->>FS: check, create if absent, chmod 0600, lockSync(.correlia-plugins.lock), one link
  alt lock held or lock file unsafe
    I-->>Op: exit 1, names the lock file
  end
  I->>I: refuse sources that alias installer files (exit 64)
  I->>FS: preflight (read only): lockfile, sources, no-follow destination checks
  alt any check fails, entry differs (D13), or a file holds other bytes or is exposed to another writer
    I-->>Op: exit 1, nothing changed
  end
  I->>FS: remove leftover reserved temporary files
  opt unchanged
    I->>FS: fsync every directory on the entry paths and plugin dir
    I-->>Op: exit 0, unchanged
  end
  I->>FS: stage missing files (temp, 0700, re-hash, fsync), set 0700 on accepted files
  I->>FS: rename staged files, fsync every directory on the entry paths
  opt repaired
    I->>FS: fsync plugin dir
    I-->>Op: exit 0, repaired (lockfile untouched)
  end
  I->>FS: lockfile temp, 0600, fsync, rename, fsync plugin dir
  I-->>Op: exit 0, installed
```

Stored definition shapes (T2, T4):

```mermaid
flowchart TB
  F2[Format 2 output: plugin, sha256] -->|unchanged JSON| D2[Definition: id, kind, plugin, sha256, config, secret_refs]
  F3[Format 3 output: plugin, version] -->|lockfile entry| D3[Definition: id, kind, plugin, version, checksums, config, secret_refs]
  D2 --> FLAT[Launch: plugin dir / plugin]
  D3 --> LAY[Launch: plugin dir / _installed / plugin / version / platform / plugin]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Lockfile | `correlia-plugins install` (C4) | Until replaced | Each install replaces it whole | The file on disk, for publication, verify and the report |
| Installed executables | `correlia-plugins install` | Until removed by hand | Never rewritten; a repair only writes a missing file or fixes modes (C16) | The file on disk |
| Checksums in a stored definition | Startup publication | As long as the snapshot is retained | Immutable; a new version is a new definition | The snapshot row, for launch (C2) |
| Expected plugin name and version per instance | `PluginSupervisor` | The instance | Read from the pinned definition at launch | The pinned definition |
| `.correlia-plugins.lock` (lock file) | `install` creates it once | Persistent, never removed | The advisory lock is released on exit, including a crash | n/a |
| `build/plugin-layout/` | `mise run plugins:build` | One build | Deleted and rebuilt each build | n/a, disposable |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| `install` | Before the lockfile rename: temp files or executables no entry names remain | Repeat the same install; it cleans its temp files and adopts matching bytes | yes | The operator, from the exit code |
| `install` after a machine crash | A rename not yet synced can be lost | The next install of that entry, whatever its outcome, syncs every directory on the entry's paths before any new lockfile, and the plugin directory (D7 steps 6 and 8) | yes | The operator, from `verify` |
| Lockfile on disk | Malformed or unsafe | Startup fails with a config error naming it; the active snapshot is unchanged | n/a | The operator, at startup |
| Installed binary | Bytes changed, missing or unsafe | Its outputs do not launch; work stays queued; the operator stops the outputs that use a changed or group- or other-writable file, removes it, and `install` of the same entry writes it again | yes | Background report log line, `plugin_executable_rejected` with plugin and version in status, `verify` |
| Publication | Version not installed for this platform | Activation fails with a field error on `version`; the old snapshot stays | yes, after install | The operator, at startup |
| Publication across hosts | Lockfiles differ in an entry the config references | The second publisher fails with the activation conflict or `snapshot_mismatch` (D13); unreferenced differences change nothing | yes, after copying the shared lockfile | The operator, at that host's startup |
| Background report | Process shuts down mid-hash | Starts no entry after `_stopping`; the supervisor's stop awaits the current one; nothing is written | n/a | nobody needs to |
| Conformance suite | A plugin hangs | The hang guard ends the check; the suite stops the process and awaits its exit | yes | CI, with the failed rule |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Lockfile size | 64 KiB, 256 entries, 2 platforms each | Malformed; install refuses to add past it | none | 256 entries is far above the one first-party plugin and a few third-party ones per install |
| Executable size | 256 MiB | `unsafe` in verify and the report; launch rejected; install refuses | none | Hashing is streamed; 256 MiB hashes in seconds |
| Installed versions on disk | No bound beyond the 256 entries; leftovers of an interrupted install are cleaned by the next install of that entry | Old versions stay until removed by hand (C4); verify lists `unreferenced` version directories | none | Disk use grows with versions kept; the operator sees kept and `unreferenced` versions in verify |
| Startup lockfile read | One read of at most 64 KiB | n/a | none | n/a |
| Background report | One entry at a time, at most 256 entries of at most 256 MiB | n/a | none; stops between entries at shutdown | Runs after startup and does not delay intake |
| Launch verification | One streamed hash of at most 256 MiB | n/a | Shutdown waits for the current verification, as today | n/a |
| Conformance output capture | 1 MiB of stdout and 1 MiB of stderr per session, across pipes and forwarded stdio | Check fails with `output over bound`; further bytes discarded | Profile deadlines (D10) | n/a, test-only |
| Install temporary files | One staged file per platform and one temporary lockfile per run | Removed by the next install under the lock (D7 step 4) | none | n/a |

## Flow & State Gaps (FULL)

- **Install while the server runs:** a launch reads only the pinned checksum and the file at its layout
  path. Installing a new version writes a new directory. A repair only writes a missing file or sets a
  mode, never replaces a file's bytes (C16), and refuses an executable another user could write. To
  replace a damaged or exposed executable the operator stops the outputs that use it, removes it and
  repeats the install, which writes a new file the launch then checks.
- **Lockfile replaced during publication or verify:** each reads the file once and sees the old or the
  new file, because install renames atomically.
- **Old work after an upgrade:** work pinned to version 1.0.0 keeps launching 1.0.0 while it stays
  installed. Nothing removes it in this change (C4). If an operator deletes it by hand too early, those
  intents stay queued with `plugin_executable_rejected` naming the version, as today when a pinned file
  is gone.
- **Mixed format 2 and format 3 work:** a format 2 definition launches `<plugin dir>/<name>`; a format 3
  definition for the same output launches its `_installed` path. Both live in one plugin directory and
  drain independently.
- **Different platforms in one deployment:** each worker checks its own platform's checksum from the
  shared map. A worker whose platform the entry lacks records `plugin_executable_rejected`.
- **Lockfile changed between two restarts:** a new entry for a new version changes no existing
  definition. A different entry for an existing version cannot come from `install` (D13). A hand edit
  either makes the restart fail on the activation fence or, for a version already published, changes
  only what the report and verify say, never what launch accepts (C2).
- **Crash during install:** see Failure & Visibility.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Checksums copied into the stored definition | yes | Without it, a replaced binary plus lockfile would run new bytes for old work, unnoticed | none |
| Whole, immutable lockfile entries | yes | Adding a platform later would make an unchanged config's restart fail on the activation fence | none |
| Canonical-bytes lockfile check | yes | Duplicate member names would give two readers different checksums | none |
| Per-directory ownership and mode checks, execute bit, size cap | yes | A group-writable version directory lets another user swap the file; a non-executable or oversized file would fail late or stall hashing | none |
| Non-blocking install lock | yes | Two concurrent installs would lose one entry with no error | none |
| Atomic, fsync-ordered lockfile replace | yes | A torn lockfile stops startup; an unsynced executable rename could leave an entry naming a missing file after a crash | none |
| Background checksum report | yes | The exit criterion asks that a tampered install is refused; the report shows it before any launch without delaying intake | none |
| Status naming the pinned plugin and version | yes | A rejected launch has no connection, so status would show no plugin at all | none |
| Launch-time check of reported name and version | no | The conformance suite checks it for first-party plugins (C10); third-party plugins are 1.x | A field report of a wrong binary installed under a right name |
| `remove` command | no | Removing safely needs a pinned-work check; old versions are rare before 1.x (C4) | Operators keeping many versions |
| Signatures in the lockfile | no | D33 moved the signed-manifest option to 1.x (C12) | The owner asks for signing in 1.0 |
| Reading the lockfile at each launch | no | The pinned checksum is stricter (D8) | none |

## Risks / Trade-offs

- [An operator hand-edits the lockfile] → it is unsupported (C4); a non-canonical edit is malformed and
  stops startup with an error naming the file, and `verify` shows it.
- [A conforming plugin fails the suite on a slow runner] → deadlines in the CI profile are hang guards
  only (D10).
- [Format 2 and 3 paths both live until change 2] → C1 and the format 2 tests keep the old path exact;
  change 2 decides when the bundle stops writing format 2.
- [A1 is wrong] → the A1 task runs first and the check is written to the observed library behaviour.
- [A deployment copies different lockfiles to its hosts] → when a referenced entry differs, the second
  host's startup fails with an existing publication error (D13); the guide says every host uses one
  lockfile.

## ADRs

- **In force, constraining this change:** ADR 0020 (hybrid plugin model; distribution from a local
  directory with a sha256 lockfile per OS and architecture), ADR 0025 (output contract, D12 Go modules,
  D15 compatibility gate, D18 secrets, D19 health history), ADR 0026 (typed `Configure` diagnostics,
  which partially supersedes ADR 0025 D1 and sets the `Configure` answer rules the suite checks), ADR 0018 (stdin-EOF exit watcher), ADR 0014
  (Linux first).
- **To record during apply:** ADR 0045, "Plugin install layout, lockfile and config format 3": D1 to D6
  and D13, with C4, C7, C9, C11, C12, C13, C24 and C27. It supersedes none; ADR 0020's distribution line stays in
  force and this ADR fills it in.
