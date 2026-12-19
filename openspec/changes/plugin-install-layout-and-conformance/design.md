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
- The definition digest is the SHA-256 of that stored JSON after its keys are sorted at every level
  (`correlia_server/lib/src/ingest/bootstrap.dart:135`, `sha256Digest` and `_canonical` at
  `correlia_server/lib/src/ingest/bootstrap.dart:138-152`), not of the bytes `toJson()` emits; the
  snapshot id, by contrast, hashes `publicJson` directly (`correlia_server/lib/src/ingest/bootstrap.dart:256`).
  A format 3 definition's digest goes through the same `sha256Digest`; queueing computes it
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
  seconds (`correlia_server/lib/src/plugin/output_plugin_connection.dart:453-455`). It is built on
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
  (`/plugin.GRPCStdio/StreamStdio`, `correlia_server/lib/src/plugin/plugin_rpc_connection.dart:334-335`;
  its health call asks for service `plugin`, `:340-345`)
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
  `correlia_server/lib/src/plugin/bounded_channel.dart:162-176`). The channel keeps one connector-wide
  `frameFailure`, overwritten by each later failure and without the stream that failed
  (`correlia_server/lib/src/plugin/bounded_channel.dart:70`, `:162`), while a forwarded-stdio call runs
  beside the application calls (`correlia_server/lib/src/plugin/plugin_rpc_connection.dart:121`,
  `:134-137`). At start-up an `OutputPluginException` already raised keeps its class, and otherwise any
  recorded frame failure, oversized, compressed or truncated alike, becomes `plugin_metadata_invalid`
  (`correlia_server/lib/src/plugin/output_plugin_connection.dart:416-422`).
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
  `dart:io`'s `FileStat` has no owner, link-count, device or inode field (only type, mode, size and
  three times). The launch core reads owner, mode and type through `/usr/bin/stat -Lc '%u:%a:%F'`
  (`correlia_server/lib/src/plugin/plugin_host.dart:656-672`). The bootstrap code already binds libc
  through `dart:ffi` for private startup files: it opens with `O_NOFOLLOW`, calls `statx` on the opened
  descriptor with `AT_EMPTY_PATH`, checks type, mode, owner and size there and reads that descriptor
  (`correlia_server/lib/src/ingest/private_bootstrap_file.dart:3-116`); its `statx` struct already
  declares the link count and inode. The installer's adapter follows this pattern (D7).
  The launch core runs its child through `/bin/sh -c 'umask <mask>; exec "$@"'` to choose the child's
  creation mask (`correlia_server/lib/src/plugin/plugin_host.dart:307-315`) and makes private
  directories with `/usr/bin/mktemp -d`, checking mode 0700 (`correlia_server/lib/src/plugin/plugin_host.dart:290-298`,
  `correlia_server/lib/src/plugin/plugin_host.dart:599-610`).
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

### D15: Install reads sources only from trusted directories

- **Choice:** `correlia-plugins install` refuses, with exit 64 naming the directory, a source file
  that is owned by another user than the server's user or root, or that is writable by group or
  others, and likewise a source any directory on whose resolved path is. Operators copy a binary into a
  directory they own before installing it; `mise run plugins:build` writes under `build/`, which
  passes.
- **Rejected:** accepting any readable source, because another user who can write the source's
  directory could swap the file before it is opened, and the descriptor check after opening (D7 step 3)
  refuses only aliases of installer files, not a substituted binary with the right type (design review
  round 8, M8; round 9, M5).
- **Reversal cost:** low: relaxing the rule later breaks no existing install.
- **Important:** yes (behaviour users see: install refuses sources it accepted before the round 8 fix).
- **Chosen by:** user (owner, 2026-12-18, item 537, after design review round 9)

### D16: Install refuses a wrong installed executable and never changes it

- **Choice:** an existing executable at an entry's path that holds other bytes, is owned by another
  user, is writable by group or others, or has more than one link is refused with exit 1 naming it.
  Install never changes such a file, its bytes or its mode. The operator stops the outputs that use it,
  deletes it and repeats the install, which writes a new file. A matching single-link executable owned
  by the server's user and not writable by others is still set to 0700 when its mode differs.
- **Rejected:** moving the suspect file aside under a quarantine name and writing a fresh copy, because
  it leaves quarantine files someone must clean up and hides an incident that needs a person; changing
  the mode of a multiply linked file, because `chmod` would change the other name's file too (design
  review round 9, M4 and M5).
- **Reversal cost:** low.
- **Important:** yes (behaviour users see: a manual step before some repairs).
- **Chosen by:** user (owner, 2026-12-18, item 537, after design review round 9)

### D17: Every directory above the plugin directory is trusted

- **Choice:** startup, `correlia-plugins install` and `correlia-plugins verify` require every directory
  from `/` down to the plugin directory to be owned by root or the server's user and not writable by
  group or others; a sticky shared directory such as `/tmp` does not pass. Startup refuses with a
  `BootstrapError` naming the directory, install and verify exit 1 naming it. Today startup checks only
  the plugin directory itself (`correlia_server/lib/src/ingest/bootstrap.dart:675-698`). Launch runs the
  same check before each start (D8), because launch checks a path and then starts it by name
  (`correlia_server/lib/src/plugin/plugin_supervisor.dart:331-352`), and a user who can write a parent
  directory could rename the whole plugin tree in between, and the swapped plugin would receive its
  secrets. Container paths such as `/plugins` and the development layout under the repository pass. The
  rule applies to every role that needs the plugin directory, flat format 2 outputs included.
- **Rejected:** recording the gap in ADR 0045 and fixing it in a later hardening change, because the gap
  lets another local user run unchecked bytes with plugin secrets (design review round 9, C1).
- **Reversal cost:** low: relaxing the rule later breaks no deployment.
- **Important:** yes (behaviour users see: a deployment with plugins under a shared writable directory
  stops starting).
- **Chosen by:** user (owner, 2026-12-18, item 537, after design review round 9)

### D7: Atomic, durable install and one writer at a time

- **Choice:** only `correlia-plugins install` writes the layout and the lockfile (C4). Its filesystem
  adapter (`correlia_server/lib/src/plugin/install/install_fs.dart`) works on descriptors through
  `dart:ffi` and libc, as `private_bootstrap_file.dart:3-116` already does for private startup files
  (`open` with `O_NOFOLLOW`, `statx` on the opened descriptor with `AT_EMPTY_PATH`, flag values chosen
  per ABI as there). It adds `openat`, `mkdirat`, `unlinkat`, `renameat2`, `fchmod`, `fsync`, `lseek`,
  `flock` and `statx` relative to a directory descriptor with `AT_SYMLINK_NOFOLLOW`. Directory
  descriptors above the plugin directory are `O_PATH | O_DIRECTORY | O_NOFOLLOW` (they are only walked
  and `statx`ed, and a parent may grant search without read); the plugin directory and every directory
  at or below it are opened `O_RDONLY | O_DIRECTORY | O_NOFOLLOW`, because `fsync` refuses an `O_PATH`
  descriptor. Before opening an existing file, the adapter `statx`es its name without following links
  and checks type, links, owner, mode, mount id and identity there, so no unsuitable file is ever
  opened; after opening it compares the descriptor's device and inode with that result and refuses a
  change. A failed call refuses naming the path and the operation. The installer never needs read or
  search permission on anything it just created: a creating `openat` returns a usable descriptor
  whatever mode the creation mask leaves, and a new directory is set to its exact mode with
  `fchmodat(parent, name, mode)` right after `mkdirat` returns and before it is opened. The name lies in
  the plugin directory or below, which only the server's user can write (D17), so nothing but that user
  can swap it in between. A leftover staging tree is trusted one level at a time: before the walk
  descends into or removes anything from a directory, that directory's no-follow `statx` and its opened
  descriptor must show the server's owner, no group or other write bit and the plugin directory's mount
  id; an exposed directory refuses the install, exit 1 naming it, without changing, removing or
  descending through anything. A child directory whose owner bits a mask removed is restored the same
  way only when its containing directory passed that check, so no other user can change the name in
  between, and only after its own no-follow `statx` showed a directory owned by the server's user on the
  plugin directory's mount id, so a restore never reaches through a bind mount into a directory outside
  the layout (C44). The
  install runs in this order:
  1. **Trusted path (before anything else):** walk `/` and each component of the plugin directory's
     path with `openat` relative to the previous descriptor, and `statx` each: every directory above
     the plugin directory owned by root or the server's user and not writable by group or others (D17),
     and the plugin directory owned by the server's user and not writable by group or others. A link or
     an unsafe directory exits 1 naming it, with nothing created, removed or opened for writing. Every
     later path is opened relative to the plugin directory's descriptor or one below it.
  2. **Lock:** `statx` `.correlia-plugins.lock` without following links. If absent, create an anonymous
     file in the plugin directory with `openat(plugin dir, ".", O_TMPFILE | O_RDWR, 0600)`: it has no
     name, the requested mode caps what the creation mask or a default ACL can give, and it vanishes if
     the installer dies. Set exactly 0600 with `fchmod` on that descriptor, whatever the mask removed
     (A2), `fsync` it, and only then give it the lock name with
     `linkat(AT_FDCWD, "/proc/self/fd/<n>", plugin dir, ".correlia-plugins.lock", AT_SYMLINK_FOLLOW)`,
     which fails with `EEXIST` rather than replace a name. So the lock name never holds a file without
     its final mode, and there is no temporary name for an install to clean up or for a source to
     collide with (C43). `EEXIST` means another installer created the lock first: close the anonymous
     file and continue as for an existing file. The creator locks the descriptor it linked. An existing
     lock file must be a regular file with one link, the server's owner, owner read, no group or other
     write bit and the plugin directory's mount id; otherwise exit 1 naming it, without opening it. The
     mount id check catches a bind mount because `statx` reports the mount that contains the looked-up
     path, and a bind-mounted file's path is on its own mount even when its device and inode are the
     source's. It is then opened `O_RDONLY | O_NOFOLLOW |
     O_NONBLOCK`, never for writing, and never changed. Then `flock(LOCK_EX | LOCK_NB)`, which needs no
     write access: a held lock exits 1 naming it. An `flock` lock belongs to the open file description,
     so closing another descriptor of the file does not release it (A3). The lock file is created once
     and never removed, because two installers unlinking and recreating it could lock different files.
  3. **Sources:** for each `--platform` file, walk the path as given, from `/` (or from the working
     directory's own walk from `/` for a relative path), one component at a time with no-follow
     descriptors, checking each directory before using it. A symbolic link is read only after the
     directory holding it passed; its target is then walked the same way from its own start, so every
     directory through which the path selects a file, the link-holding ones included, is checked, not
     only those of the resolved path. Refuse, exit 64 naming the `--platform` value and the directory,
     a source when any of them, or the file, is owned by another user than the server's user or root
     or is writable by group or others (D15); a link that leads outside trusted directories is refused
     before its target is opened. Each source may expand at most 40 links in total (the kernel's own
     limit); one more, which any cycle reaches, refuses with exit 64 naming the `--platform` value and
     `too many symbolic links`, so a cycle cannot hold the lock (C45). Refuse, exit 64, a source that resolves to the lockfile, the lock file, a path inside
     a staging directory or under `_installed`, and, from its no-follow `statx` before any open, one that
     is not a regular file or has the lock file's or the lockfile's device and inode (C21). Then open it
     `O_RDONLY | O_NOFOLLOW | O_NONBLOCK` and keep that descriptor; the hash and the copy read only it
     (C35).
  4. **Preflight, read only:** check the lockfile's name with `statx` (regular, owner, mode, one link,
     the plugin directory's mount id) and only then read and validate it. Hash every source from its
     descriptor, counting bytes and refusing at the 256 MiB bound. Open every existing destination
     directory relative to the plugin directory: a link, another owner or a group- or other-writable
     directory refuses. Every existing destination directory and existing executable must report the
     plugin directory's mount id (`STATX_MNT_ID`), because `renameat2` fails across mounts and a
     file-level bind mount would make a mode repair change an unrelated file; existing platform
     directories must also have distinct device and inode pairs (C39). Decide the outcome: a new entry
     (`installed`), an existing entry with other platforms or bytes (refuse, D13), an existing equal
     entry whose files all exist with mode 0700 (`unchanged`), or one whose files are only missing or
     have another mode (`repaired`). For every outcome an existing executable is refused, unchanged,
     when it holds other bytes, is owned by another user, is writable by group or others, or has more
     than one link (C16, D16). An existing executable with a source descriptor's device and inode is refused,
     exit 64 naming the `--platform` value, before any mode change or publication, because a bind mount of
     an installed executable elsewhere can make a source path outside the layout name that file (C51).
     An existing executable whose no-follow `statx` shows no owner read bit is
     refused, unchanged, exit 1 naming it and saying to restore owner read: the installer cannot hash it,
     and it never grants itself read permission first. A matching single-link executable at a new entry's
     path is adopted. Check
     that the new lockfile stays within 64 KiB and 256 entries. A refusal changes nothing.
  5. **Clean and open a staging directory:** walk each leftover
     `<plugin dir>/._correlia-plugins.install-<16 characters>` with no-follow descriptors and refuse, exit
     1 naming the path, when any directory or file in it reports another mount id than the plugin
     directory, or any directory in it is exposed as described above. Restoring a leftover staging
     directory's missing owner permissions is the one change this walk may make before a refusal. That
     covers the staging root itself (an install interrupted right after `mkdirat` under mask 0777 leaves
     it at 0000): its no-follow `statx` through the already trusted plugin directory's descriptor must
     show a directory owned by the server's user, with no group or other write bit and the plugin
     directory's mount id, before `fchmodat` restores its owner bits and the walk opens it. It touches
     only leftover staging trees, which no lockfile names and no launch
     reads. The walk refuses, exit 64 naming the
     `--platform` value, when any file the walk found has a source's device and inode, because a bind
     mount of a leftover staging directory elsewhere can make a source path outside the layout name a
     file the cleanup would unlink (C51); the walk finishes before the first removal, so a bind mount inside a leftover tree never
     leads a removal into the layout (C37). The walk restores a missing owner permission on a leftover
     directory only as described above, after its mount id matched (C44). Then remove the leftover trees with `unlinkat` relative to
     their descriptors. Create the new staging directory with `mkdirat(plugin dir, <name>, 0700)`, its
     16 characters from `Random.secure()`, retrying a new name on `EEXIST`, set exactly 0700 with
     `fchmodat` before opening it, then open it and `statx` the descriptor for that mode and the server's
     owner. Nothing created inside it can
     be opened by another user, whatever its own mode.
  6. **Stage:** build every missing part of the entry inside the staging directory: missing
     directories with `mkdirat(..., 0700)`, set exactly 0700 with `fchmodat` and then opened, and missing
     executables with `openat(O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW, 0700)` and `fchmod(0700)`. Each
     copy rewinds its source descriptor with `lseek(0)`, counts bytes and stops at the bound; the staged
     file is then rewound and read back through its own descriptor, and refused if that hash differs
     from the preflight one. `fsync` every staged executable and staged directory, then close every
     writable executable descriptor, so no executable becomes visible before its bytes and mode are
     durable, and a launch never meets a file still open for writing (`ETXTBSY`). A refusal here
     removes the staging directory and leaves the layout and the lockfile unchanged.
  7. **Commit executables (every outcome):** this is the commit boundary. Move each staged part into
     place with `renameat2(..., RENAME_NOREPLACE)`: a missing executable into its existing platform
     directory, or the top-most missing directory with everything under it. The call is atomic, fails
     with `EEXIST` rather than replace anything, and leaves no second name, so an interrupted
     publication leaves either the staged name or the published one, each with one link (C40). Then
     `fchmod(0700)` each existing executable step 4 accepted with another mode, through a read-only
     descriptor opened after its no-follow `statx` showed one link and the right mount id. Then `fsync`
     every executable of the entry (staged, adopted, mode-changed or already in place with mode 0700, so
     a chmod or rename an interrupted run left unsynced becomes durable), every directory on the entry's
     paths and the plugin directory. All of it is durable before any lockfile names the entry. A failure
     after the boundary (an `fchmod`, `rename` or `fsync` error, such as on an immutable file) exits 1
     naming the file and the operation; it can leave missing executables published and modes set to
     0700, never changed bytes, and repeating the install completes it. `unchanged` and `repaired` end
     here, after removing the staging directory.
  8. **Commit lockfile (`installed` only):** write the new lockfile inside the staging directory with
     `openat(O_WRONLY | O_CREAT | O_EXCL, 0600)` and `fchmod(0600)`, `fsync` and close it, `renameat2` it
     over `_correlia-plugins.lock.json` (here a replacing rename, flags 0), `fsync` the plugin directory,
     then remove the staging directory. A failure before that rename leaves the old lockfile; a failure
     after it (the plugin directory's `fsync`, or the staging removal) exits 1 naming the operation with
     the new lockfile already visible, which names only executables step 7 made durable, so no
     executable's bytes changed and a repeat prints `unchanged` after syncing the plugin directory.
  A crash before step 8's rename leaves the old lockfile, a staging directory and files that no entry
  names, or that match their entry; the next install of that entry removes the staging directory and
  reports `installed`. A crash after it leaves an entry whose executables and directories step 7 already
  made durable. A real-filesystem test covers a first install, an unchanged repeat and a mode-only
  repair, and the failure tests inject one failing call into the adapter.
- **Rejected:** writing the lockfile in place, because a crash would leave a malformed lockfile that
  stops startup; a blocking lock, because a stuck install would hang the next one with no message;
  checking each platform just before writing it, because a later refusal would leave an earlier
  platform replaced (design review round 2, C4); cleaning before the preflight, because a refused
  install would already have changed files (design review round 3, C2); opening the lock with
  `FileMode.write`, because it truncates the target; letting a repair overwrite a file with other bytes,
  because a launch that had just checked those bytes would then start different ones (design review
  round 4, C1); removing the write bits of a group- or other-writable executable in place, because a
  writer that opened it before keeps its descriptor (design review round 5, C2); refusing source aliases
  only by path, because a hard link to the lock file under another name would be opened and closed as
  a source, which released the record lock used then (design review round 5, C1); syncing only the directories a run created, because an
  adopted file from an interrupted run would then be named before it is durable (round 5, C3); changing the
  lock file's mode before checking its links, because a refused install would change another file
  (round 6, C1); temporary files and directories created with default modes and narrowed afterwards,
  because another user could open them in between and keep the descriptor (round 6, C3); changing an
  existing lock file's mode at all, because a bind mount can make it another name for an executable
  without raising its link count (round 7, C1); syncing only the files a run changed, because a retry
  would publish over a chmod or rename its interrupted predecessor never synced (round 7, C2); renaming
  staged executables into place, because a bind mount that makes two platform directories one would
  let the second rename replace the first platform's file (round 8, C1); syncing only after publication,
  because a launch could run an executable whose bytes a crash then loses (round 8, C2); creating the lock
  file under a umask, because a default ACL on the plugin directory overrides the umask (round 8, C3);
  opening the lock file for writing, because a bind-mounted executable could be opened for writing
  before its identity was checked (round 11, C3); trusting the creation mask for exact modes, because a
  restrictive mask removes owner bits (round 11, C2); shelling out to `stat`, `chmod`, `mktemp`, `ln` and `sync` on paths, because each call re-resolves the
  path, and a hard-link publication leaves a second name that an interruption turns into a refused
  multiply linked executable (round 10, C1 and C4); Dart's `lockSync`, because its record lock is lost
  when any descriptor of the file closes (round 10, C4); a named temporary file for lock creation,
  because a cleanup under the lock could remove a live creator's file or a source with a matching name
  (round 13, C1).
- **Reversal cost:** low.
- **Important:** no (internal mechanism, none of the four criteria).
- **Chosen by:** agent

### D8: Startup and launch checks share one library

- **Choice:** one library (`correlia_server/lib/src/plugin/install/`) parses the lockfile (D2) and runs
  the per-entry check: the layout path; every directory from `/` down to the plugin directory owned by
  root or the server's user and not group- or other-writable (D17); every directory from the plugin
  directory down owned by the server's user and not group- or other-writable; the file a regular file owned by the server's user,
  with the owner execute bit and no group or other write bit; at most 256 MiB; every directory from the
  plugin directory down to the executable, and the executable itself, on the plugin directory's mount
  id (`statx` `STATX_MNT_ID`), so a bind mount of a leftover staging directory is refused by `verify`,
  the report and directory-mode conformance as it is by launch; and its streamed SHA-256.
  Startup uses it in three places:
  - before publication, the lockfile is read when the spec's `Lockfile at startup` requirement says so.
    A missing, malformed or unsafe lockfile is a `BootstrapError` naming it, raised before the
    publication transaction, so the active snapshot is unchanged;
  - publication of format 3 outputs reads the parsed entries (D3, D5);
  - after startup, a worker that read the lockfile at startup checks every entry of that parsed
    lockfile for its platform in one background task, one entry at a time. It hashes with
    asynchronous chunked reads of the opened descriptor (64 KiB per read through a `RandomAccessFile`
    opened from the checked `/proc/self/fd/<n>` path, never the synchronous libc loop of
    `private_bootstrap_file.dart:47-116`), awaiting each read, so intake, relay and health work run
    between chunks. A test holds the report at a barrier inside an entry's read, runs one webhook intake
    and one delivery to completion, then releases it and asserts that the entry's result came after them. It logs
    `plugin lockfile entry rejected` with name, version, platform and result. A worker whose config has
    no plugin output read no lockfile and runs no report; its historical work is still checked at launch
    against the pinned checksum. The task takes the worker's `_stopping` signal and starts no entry once
    it completes, which happens before the relay stops (`ingest_workers.dart:144-165`). The supervisor
    tracks the task like its other operations, so its `stop` waits for at most the current entry.
  The startup directory check (`bootstrap.dart:675-698`) gains the parent-directory rule of D17.
  Launch extends `verifyPluginExecutable` with the parent-directory rule of D17 (for flat files too),
  the layout path, the no-follow check of every component at
  or below `_installed`, the plugin directory's mount id on every directory from the plugin directory
  down to a versioned executable and on the executable itself (so a bind mount of a leftover staging
  directory over a platform directory cannot be launched while another install's recovery walk
  removes its original; a namespace test holds such a launch at `afterVerify`, runs an install of an
  unrelated entry, and asserts the launch was rejected for the mount rule before the hook), the per-directory, execute-bit and size checks, and checks the pinned checksum
  (C2); it does not read the lockfile. Flat format 2 files keep today's resolve-inside-the-root rule,
  links included, and gain two checks. A resolved path with a component inside a staging directory
  (`._correlia-plugins.install-<16 characters>`) is rejected, because install's recovery walk removes
  those trees and could unlink a target that launch had already checked (C59). A resolved target that is
  the lockfile `_correlia-plugins.lock.json` or the lock file `.correlia-plugins.lock` of the plugin
  directory, by name or by the same device and inode, is rejected before it is opened as an
  executable, because install replaces the lockfile at step 8 (and sets it to 0600), so a flat link to
  an owner-executable lockfile with a matching pin would otherwise launch a path install rewrites.
  Because a bind mount
  of a staging directory under another name has no such component, every directory from the plugin
  directory down to the resolved flat target, and the target itself, must also report the plugin
  directory's mount id (`statx` `STATX_MNT_ID`, A2), so no flat target is reached through any mount
  inside the plugin directory. A test in a user and mount namespace (the namespace harness below),
  bind-mounts a leftover staging directory as a plain-named subdirectory with a flat link into it,
  runs a launch with an `afterVerify` hook that would start the recovery walk, and asserts the check rejects the target for the mount rule, so the hook never runs and the walk cannot unlink a checked file. And every directory from the plugin directory down to the resolved
  file is owned by the server's user and not writable by group or others. Today
  `plugin_executable.dart:17-44` checks only the final file, so a flat link to `subdir/output-nats`
  under a group-writable `subdir` could have its target replaced between the check and the start.
  Launch checks a path and then starts it by name (`plugin_supervisor.dart:331-352`). Only install
  writes there, and install never replaces the bytes of an existing file (C16): it only writes files
  that are missing, and it refuses, rather than tightens, an executable another user could have opened
  for writing. A launch only passes its check on a file that exists, so between the check and the
  start install cannot change the bytes, whatever the current lockfile entry says.
  A test-only `afterVerify` hook in the supervisor holds a launch between the check and the start to
  prove it. A process running as the server's user can still swap the file in that window; the layout
  is owner-only, and that user can already run anything. The development server is the one place
  where such a writer runs routinely: `mise run` points `CORRELIA_PLUGIN_DIR` at `build/plugins/`
  (`mise.toml:76-80`), which `plugins:build` writes in place today with `go build -o`
  (`mise.toml:53-58`) and, after D12, replaces by rename, so a build by another agent between
  the check and the start could launch other bytes. The `run` task's default therefore becomes a
  private copy: it makes a unique 0700 directory under `correlia_server/.serverpod/run-plugins/`
  (creating a missing `.serverpod/` or `run-plugins/` with `mkdir` then `chmod 700`, and refusing,
  without changing it, an existing one that fails D17, naming it), copies
  the flat files into it as `privateFlatPluginCopy` does, points `CORRELIA_PLUGIN_DIR` there, and
  removes the directory when the server exits. An explicitly set `CORRELIA_PLUGIN_DIR` is passed
  through untouched and nothing is copied. When `build/plugins/` does not exist (a clean checkout; the
  `run` task depends only on `setup`, `mise.toml:76-80`), the private directory is still made and
  used, left empty, so the server never points at `build/plugins/`: queued historical plugin work
  (`plugin_admission_repository.dart:34-48`) is admitted whatever the active config says, and a build
  that creates `build/plugins/` after startup must not become its launch source. The empty directory
  meets the startup directory check, so a config with no plugin output still starts
  (`bootstrap.dart:599-615`), and historical work finds no executable and stays queued. The task's
  tests cover four cases, each in a private scratch checkout from 3.9's tracked-input copy (D12):
  a clean checkout with a webhook-only config starts with an empty private
  directory; a populated `build/plugins/` is copied; an explicit directory is used as given and left
  unchanged; and a clean checkout with queued historical flat work holds the server at a barrier, runs
  a build that creates `build/plugins/` with matching bytes, releases it and asserts that the launch
  is rejected from the empty private directory for a missing executable and that nothing under
  `build/plugins/` is started. That case calls the same directory-selection and copy code as `run`,
  then starts the test-mode entry point (`bin/main.dart --mode test`, compiled with
  `-Dcorrelia.testHooks=true`, since the launch gate in `ingest_test_gates.dart:13-45` needs both) on its
  own e2e root (`.serverpod/test-e2e/<test-id>/` inside its scratch checkout), never the developer's ports or
  `.serverpod/development/pgdata`; it awaits the gate's entered marker before it creates
  `build/plugins/`. The populated and empty cases also run under creation mask 0002 with
  `.serverpod/` absent, and assert both made parents end at 0700. A `tool`-tier test runs
  the task's copy step against a test-owned source directory, holds a launch from the copy at
  `afterVerify`, renames other bytes over the source, releases it and asserts that the started file is
  the one that was checked (C57). Status identity follows
  one rule. `_launch` today persists `starting` before it reads the pinned snapshot
  (`plugin_supervisor.dart:286-331`), and `PluginAdmissionRepository.next` returns only the output id
  and digest (`plugin_admission_repository.dart:34-48`). The identity now comes with the key: the same
  admission query that selects a key also reads, from the snapshot of that key's earliest queued row,
  the plugin name and version of the output entry with that id, and returns them with the key. The
  projection reads `correlia_queue_snapshot(s."publicJson")`
  (`schema/0018_pipeline_partitions.sql:242-250`), never a direct `::jsonb` cast, because a valid
  snapshot may hold a NUL in opaque plugin config (`test/db/ingest_config_test.dart:684-710`), which
  `jsonb` rejects even in fields the query ignores; the stored text stays the source for the digest
  check and the config. An output id appears once per snapshot, since parsing rejects a duplicate id
  (`lib/src/ingest/bootstrap.dart:341-351`), and the row's digest was computed from that entry, so the
  first match is the entry the digest names. A `db` test publishes a plugin config holding a real NUL
  and a literal `\u0000` beside a healthy definition, and asserts that admission selects both with
  their names and versions. One
  query, so there is no second lookup that can fail or find the row gone after a slot was taken, and no
  change to admission, slot accounting, rotation or the sweep (`plugin_supervisor.dart:222-280`,
  `slot_scheduler.dart:49-94`). The instance keeps the identity from admission, so its first `starting`
  row names it, and the waiting path's `writeWaiting` takes it from the same query result. `_launch`
  still reads the full snapshot afterwards; if that row is gone or the read fails, `_remove` runs as
  today and its `stopped` row keeps the identity read at admission. A `db` test holds a worker on a
  barrier after admission, lets another worker deliver the last intent, and asserts that the held
  worker starts no process and its `stopped` row names the pinned plugin and version. A connection is the authority only while
  the instance is `ready`: `_remove` and every failure path clear the instance's connection before
  their final persist (today `_remove` keeps it through that write, `:545-593`), and `writeWaiting`
  (`plugin_status_repository.dart:124-149`) gains the identity fields, so `starting`, `waiting`,
  backoff, rejected and `stopped` rows show the pinned name and version, and a `ready` row shows the
  reported ones, as `plugin_supervisor.dart:492-494` does and the `Persisted plugin status` requirement
  says, since launch does not compare the two (C10). A flat format 2 definition has no pinned version,
  so its disconnected rows name the plugin only. The shutdown fence writes the same rule: `markStopped`
  (`plugin_status_repository.dart:151-177`), reached after a failed removal or status write
  (`plugin_supervisor.dart:689-710`), takes the pinned identity, sets it and clears the PID, while
  keeping `plugin_forced_stop` ahead of other error classes. Startup, `verify` and launch read files
  they do not lock (launch reads only the executable, never the lockfile), so they validate the opened
  descriptor itself (type, owner, mode, size, hash) and
  never compare it with an earlier name lookup; an atomic lockfile replacement between lookup and open
  only means they read the new file. Only the installer, which holds the lock, compares identities.
  The rejection log line names the output, plugin and version, and the reason. Today
  `PluginExecutableRejected` has no fields and every failure collapses into it
  (`plugin_executable.dart:6-8`, `:43-47`), and the supervisor keeps only `plugin_executable_rejected`
  (`plugin_supervisor.dart:408-411`). The exception gains a `reason`: the rule that failed (such as
  `parent writable by others`, `target directory writable by others`, `checksum mismatch`) and, for a
  directory rule, the directory's path, capped at 256 bytes and with control characters replaced. The
  supervisor logs it with the output, plugin and version; the status error class stays
  `plugin_executable_rejected`, and no checksum is ever logged. Both directory scenarios assert the
  logged reason.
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
    controls)` builds a core with the production cookie key `CORRELIA_PLUGIN` and value
    `correlia.plugin.v1`, which production passes explicitly (`output_plugin_connection.dart:248-257`)
    because `PluginHostConfig` defaults to the experimental value (`plugin_host.dart:73-84`), protocol 1
    and the given controls. The session so gets the production handshake, the environment that does
    not inherit the parent's (`plugin_host.dart:611-620`), AutoMTLS and the profile's uncapped start
    deadline (`plugin_host.dart:241-252`) (C33). The profile's arguments pass through `PluginHostConfig.arguments`, so
    negative tests select fixture modes and marker paths. Sessions never use `OutputPluginConnection`.
  - **Calls:** raw generated `PluginService` and `OutputService` clients on the core's authenticated
    channel, each with the profile's deadline; a session opens at most one `Deliver` stream.
  - **Wire rules:** every production answer check moves into pure functions returning the broken rule
    or none, in production order: `validateMetadataAnswer` (the size, kind, name and version checks of
    `output_plugin_connection.dart:274-288`; the suite's expected name, version and schema checks come
    after it and stay its own), `validateConfigureAnswer` (`output_plugin_connection.dart:300-317` and
    the positive limits of `:342-348`), `validateHealthAnswer` (the reason bound of `:478-481`) and
    `validateDeliverAnswer` (the pending-sequence and count check
    of `:545-550` and the per-result checks of `:554-576`). The production connection and the suite both
    call them, so they cannot drift, and production behaviour and error classes do not change. The
    session's channel is the same bounded channel, so an oversized frame fails before decoding. The
    channel's failure is a `FormatException` whose reason says compressed or invalid, oversized or
    truncated (`bounded_channel.dart:29-57,96-107,157-176`). Today a stream's RPC path is a
    local of `makeRequest` (`:96-110`): `_Stream` receives only the delegate, its response limit and the
    connector, and one `_fail` callback serves both the incoming guard and the outgoing `_GuardedSink`
    (`:141-143`, `:161-162`, `:224-234`). The change passes the path into `_Stream` and gives each
    failure its direction (answer or request), and the channel gains a `frameFailuresByPath` map that
    keeps, for each RPC path, the first rejected frame's direction and reason, so a later failure on another
    path (for example the forwarded stdio stream failing after a `Deliver` frame was rejected) never
    hides or replaces the first one, whichever order they arrive in. Today a transport error goes
    straight to `_fail` (`bounded_channel.dart:161-193`) without the end-of-stream check that a normal
    end runs through `_guard.finish()`, so a partial frame followed by a transport error is not recorded.
    On a transport error the stream now first asks the guard whether a frame is partly read; if so it
    records `truncated frame` for that path and direction in `frameFailuresByPath` before it passes the
    error on, so the shutdown-boundary rule never turns a truncated frame into an ordinary end. A test
    feeds a frame's prefix, and in a second case its header and part of its body, then a transport
    error, and asserts `truncated frame`; a complete frame followed by the same error records nothing.
    The existing `frameFailure` field and the
    production classification of `output_plugin_connection.dart:416-422` do not change. The session
    attributes a frame failure only by its recorded path: an oversized answer frame on the `GetMetadata` or
    `Configure` path fails that call's `64 KiB` rule (an oversized request on that path is the suite's
    own fault and is reported as a profile error), checked before the answer rules (the suite's own,
    finer diagnostic); any other failure fails the check of the call on that path, or the output checks
    for the stdio path, naming the call and the reason.
    The delivery check has two stages, as production uses the stream: production keeps one `Deliver`
    stream open, adds batches and awaits each answer (`output_plugin_connection.dart:357-376`, `:538-540`),
    and closes it only on failure or shutdown (`:580-615`). First, with the request stream open, the
    session sends the profile's first batch and waits for its answer under the hang guard, then sends a
    second batch on the same stream and waits for its answer; no answer fails with
    `no answer while the stream is open`. The session records each of its own actions in order, so
    whether the answer stream ended before the session half-closed is decided by its own sequence, not
    by callback order: an end, successful or not, observed before the session's half-close fails with
    `Deliver completed before half-close` and names any unanswered sequence (C41). The fixture mode
    `end-after-answer` answers the first batch and then completes the call. The fixture mode `answer-on-eof` withholds answers until its
    request stream ends and writes a marker file when it receives the batch; its test fires the guard
    after that marker (C31). Only then does the session half-close and wait for completion.
    `validateDeliverAnswer` also runs when the call completes after the half-close: the set of sent but
    unanswered sequences must then be empty, or the delivery check fails with
    `Deliver completed with unanswered sequences`. The fixture mode `end-without-answer` completes its
    answer stream right after receiving the first batch, without answering it, so its test asserts
    `Deliver completed before half-close` naming that sequence. The suite adds that a sequence is answered once: it drains the `Deliver` answer stream through the
    call's completion after the half-close, before stdin is closed (see Shutdown), so a repeated answer
    sent after the expected one is still seen.
  - **Output:** two new optional observers in `PluginHostTestControls`. `outputObserver` gets every
    stdout byte after the handshake line and every stderr byte from the pipes, and separately the raw
    bytes the core read for the handshake line (`plugin_host.dart:340-385` reads and decodes them apart
    from the diagnostic tail, within its own line bound) before they are decoded, marked `handshake` so
    the secret scanner reads them without counting a valid handshake as extra stdout; a finding there
    names `handshake line` and never quotes it, including stderr written
    before the handshake line, before the 64 KiB tail,
    and the pipes' done events; `stdioObserver` gets every forwarded stdio message (its channel and
    bytes) and the forwarded stream's end or error, passed to `PluginRpcConnection.connect` so the stream
    is still drained as today. The stdio call returns each message as its encoded envelope
    (`plugin_rpc_connection.dart:334-337`, `:350-351`), and the listener drops it (`:134-137`). A new pure
    `decodeStdioData(List<int>)` beside the compatibility client decodes the stock go-plugin v1.8.0
    envelope (A6): field 1 is the channel as a varint (1 stdout, 2 stderr) and field 2 the payload as
    length-delimited bytes; other field numbers are skipped by their wire type, as protobuf allows. A
    truncated varint or length, a known field with the wrong wire type, or a payload past the message
    end is `malformed forwarded stdio message`; channel 0 or any other value is
    `unknown forwarded stdio channel <n>`. Either fails every check that reads output, naming the
    forwarded stream, and the message's bytes are never counted as output. Only the payload reaches the
    output rules, as stdout or stderr by its channel. Production with no observer keeps dropping the
    message undecoded, so its behaviour does not change. The decoder's unit tests use hand-built envelopes
    for each channel, each malformed case and an unknown field; the `forwarded-stdout-live` and
    `forwarded-stderr-live` tests give the separate stdout and stderr evidence against the pinned stock
    server. An `UNIMPLEMENTED` answer to the stdio call means no forwarded output. A
    plugin's exit closes its end of the socket, which reaches the host as a transport error
    (`openssl_socket.dart:225-233,353-383`), and nothing orders that error against the exit future
    (`plugin_host.dart:213`). So the session classifies the forwarded stream's error by phase, not by
    arrival order: an error after `closeStdinForTest()` counts as the stream's end, whichever of it and
    the exit arrives first; an error before the stdin close fails the check that reads output. Forwarded output is only what reached the host: go-plugin forwards stdio over an
    ordinary stream and `output-nats` exits straight from its stdin watcher (`stdin.go:9-14`), so a
    write in the last instant before exit can be lost in transit. The checks cover what arrived (C22);
    the deterministic forwarded test uses the `forwarded-stderr-live` fixture mode, which writes its
    violation through the redirected `os.Stderr` once it serves and then stays alive until stdin
    closes, and the test's `beforeStdinClose` callback awaits the observer's receipt of that line, so
    stdin closes only after the line has arrived. `forwarded-stdout-live` does the same with a second
    stdout line through the redirected `os.Stdout`, and its test awaits the observer's receipt of those
    bytes, so the identification check's forwarded-stdout case cannot pass because a write was lost at
    exit. The original-pipe exit test (`plain-stderr-on-exit`) and the direct-pipe `extra-stdout` case
    stay separate. The session keeps at most 1 MiB of stdout and
    1 MiB of stderr, each across both transports; past that the check fails with `output over bound`
    and the rest is discarded. The output rules (no stdout after the handshake, one JSON object per
    stderr line, the secret scan and the bound) run in the common finish of every session that completed
    a handshake, over all its captured stderr, the bytes before the handshake line included, not only in the lifecycle check, so a violation written only while configuring or
    delivering fails too. The failure names the check whose session saw it and the transport.
  - **Shutdown:** every session except the wrong-cookie one ends the same way, so no output is cut off.
    After the check's calls the session half-closes its `Deliver` request stream if it opened one and
    reads answers until the call completes, under the hang guard; a call still open when the guard fires
    fails the delivery check with `no Deliver completion after half-close` (C23). Next the session
    awaits an optional test-only `beforeStdinClose` callback; only the `exit-after-health`,
    `forwarded-stderr-live`, `forwarded-stdout-live` and late-connection negative tests pass one (see
    below). Then, if the exit future has already completed, the lifecycle check fails
    with `exit before stdin close`, because an exit that came first does not show the plugin watches
    stdin. After stdin closes, only exit code 0 passes the lifecycle check: an exit by a signal the
    suite did not send fails with `crashed after stdin close`, and any other code with
    `non-zero exit after stdin close` naming it; a forced kill is reported only as
    `no exit after stdin close`. The `crash-on-eof` fixture mode kills itself with SIGKILL when its stdin
    reaches end of file, and its negative test asserts `crashed after stdin close` after the reap. Only then does it call a new
    `closeStdinForTest()` on `PluginLaunchCore`, which closes the child's stdin and does nothing else
    (no controller shutdown, no connection close, no signal). It then waits, under the hang guard, for
    the process exit (held by a new test-only `exitCodeForTest` future that cleanup never clears), both
    pipes' done events and the forwarded stream's end. Once the exit is observed, the pipes' and the
    forwarded stream's end are awaited under a separate drain guard, because a descendant that inherited
    stdout or stderr can keep a pipe open after the plugin exits, and a signal to the plugin cannot close
    it. When the drain guard fires, every check that reads output fails with
    `output not drained after exit`, the session cancels the pipe subscriptions and the forwarded call,
    releases the channel and socket directory, and reports; it never counts a cancelled stream as
    observed, and it signals nothing, since it has no handle on the descendant. The wrong-cookie check
    uses the same guard after its exit. A test runs the fixture's `leak-output-descendant` mode, which
    starts a copy of itself that inherits both pipes, connects to a Unix socket the test listens on in its
    private directory, writes its PID to a marker file and blocks reading that connection; the plugin
    exits on stdin close only after the marker exists. The test accepts the connection before it closes
    stdin, so it owns the lease's other end; its release and its death both end the descendant, since
    closing the connection or the listener gives the descendant end of file or a reset. The test fires
    the drain guard after the exit is observed and asserts the failure, then opens a pidfd for the
    descendant (it cannot exit while the test holds the connection open), closes the connection and
    awaits that pidfd. Only then does
    any check that reads output decide, and only then does `stopWithGrace` run, to release the
    channel and socket directory; the plugin has already exited, so its controller shutdown request
    finds no process. If the hang guard fires first, the lifecycle check fails with
    `no exit after stdin close`, every check that reads output fails with the same rule, and the
    session calls a new test-only `killAndReapForTest()` instead of `stopWithGrace`, which would first
    ask the plugin's controller to shut down (`plugin_host.dart:492-510`,
    `plugin_rpc_connection.dart:129-132`). `killAndReapForTest()` takes a
    required `forceStop` control and never signals by PID alone: Dart completes the exit future only
    after the child was reaped (A5), and a PID can be reused in between, which is why the project's
    identity helper treats a PID as insufficient (`test/plugin/support/plugin_process_identity.dart:3-8`). `signalIfExact` (`:63-66`) only narrows that
    race, since it reads `/proc` and then signals by PID. So the conformance session's starter
    (`PluginHostTestControls.processStarter`, `plugin_host.dart:37-48`, `:318`) takes the handle at a
    launch boundary it controls. The core already starts `/bin/sh -c 'umask <mask>; exec "$@"'` with the
    plugin as its arguments (`plugin_host.dart:307-315`); the starter wraps that command once more in a
    gate: `/bin/sh -c 'IFS= read -r g; [ "$g" = go ] && exec "$@"; exit 97'`, which reads one line from
    the child's own stdin, the pipe the session owns. The shell reads a pipe one byte at a time, so it
    consumes only that line and the plugin's stdin afterwards is the same open pipe. Until the session
    writes a line, the child is blocked in that `read`; it can leave it only through a signal, which
    nothing sends, or through end of file, which comes only when every writer of the pipe is gone. So
    while the session lives, the child's PID cannot be reaped or reused, and if the test process dies
    before authorizing, the kernel closes its end of the pipe, the `read` sees end of file and the gate
    exits 97 without running the target. The session opens a pidfd with `pidfd_open` while the child is
    gated, and only then writes `go`; `exec` keeps the PID, so the pidfd is the plugin's. Its
    `forceStop` signals with `pidfd_send_signal`, which the kernel ties to that exact process. If
    `pidfd_open` fails, the session writes `stop`, the gate exits 97 by itself without running the
    plugin, the session awaits that exit and the pipes' end, and the setup fails with
    `kill handle not established`; nothing is signalled. One shared test helper,
    `correlia_server/test/plugin/support/launch_gate.dart` `LaunchGate`, owns the gate, the pidfd, the
    authorization and the reaping for every gated launch: the session's plugin launch, the wrong-cookie
    launch, the `natsdev` server and the managed `natsdev stream` (D10). Its own tests are two. A direct
    test starts a gated child whose target would write a marker file, closes the stdin writer without
    authorizing, and asserts from the child's exit future that it exited 97 and that the marker file
    does not exist. The parent-death test runs a Go probe, `test/plugin/fixtures/go/cmd/gate-orphan-probe`,
    which marks itself a child subreaper with `prctl(PR_SET_CHILD_SUBREAPER)` (its own process only,
    never the test runner), starts a launcher that starts a gated child and blocks, kills the launcher,
    then collects the adopted gated child's status with `wait4` and prints it; the test asserts the
    printed status is exit 97 and that the marker file does not exist. Owning the process and holding a kill handle
    are separate: the session always owns the child's exit future, pipes and stdin. Every launch of a
    session, the wrong-cookie one included, goes through the same gate, so the wrong-cookie launch still
    differs from a valid one only in the cookie value. A test records the order of the pidfd, the gate
    write and the plugin's first byte and asserts the pidfd came first; a wrong-cookie plugin that exits
    at once after the gate opens is judged by its exit and drained pipes; an injected `pidfd_open`
    failure ends with the gate's exit 97, the setup failure and no signal (C42). It then awaits the exit and
    releases the channel and socket directory, with no RPC. The `ignore-stdin` test asserts that the exit future was still open when its trigger fired,
    that the exit was by SIGKILL and that it was observed before the test ends.
  - **Controller shutdown:** ADR 0020 includes the go-plugin `Shutdown` controller in the handshake
    and the host calls it before it closes stdin (`plugin_host.dart:492-510`,
    `plugin_rpc_connection.dart:129-132`), but every other session closes stdin first, so a separate
    session checks it. After the handshake and a health answer, with stdin still open, the session first
    checks the exit future: an exit already observed fails with `exit before controller shutdown` and no
    request is sent, whatever the forwarded stream did. Its test uses `exit-after-health` and holds the
    dispatch until the exit has been observed. Otherwise the session calls
    a new test-only `requestControllerShutdownForTest()` on `PluginLaunchCore`, which sends the
    controller request once under the profile's deadline and returns its result without catching it.
    The stock controller stops its gRPC server before it returns its answer (go-plugin v1.8.0
    `grpc_controller.go`, A6), so the answer often never arrives: an OK answer and an `UNAVAILABLE` or
    connection-closed failure both count as delivered; any other status the plugin sends, such as
    `UNIMPLEMENTED`, fails the check with `controller shutdown refused` naming the code. The check then
    needs the plugin's own exit with code 0, not by a signal, while its stdin is still open, observed
    under the hang guard; a signal gives `crashed after controller shutdown`, another code
    `non-zero exit after controller shutdown`, and a fired hang guard `no exit after controller shutdown`
    followed by `killAndReapForTest()`. The session then closes stdin, awaits both pipes and the
    forwarded stream under the drain guard, and runs the common output rules. Each session has one
    intentional shutdown boundary, and the forwarded stream's error is classified against it: the
    stdin close for the stdin-only sessions, and the dispatch of the controller request for this one,
    since the stock controller ends the forwarded stream while stdin is still open. An error after the
    boundary counts as the stream's end, whichever of it and the exit arrives first; an error before it
    fails the checks that read output, and a malformed frame or envelope fails them in any phase. A test
    runs a stock plugin's controller session twice with explicit barriers in the session's observer
    wrappers: once holding the forwarded stream's error until the exit has been observed, and once
    holding the exit notification until that error has been observed, and asserts the same passing
    result. A refused request has its own path: the session records `controller shutdown refused`,
    closes stdin at once, awaits the exit under the hang guard and drains the output, as the stdin-only
    session does. Both paths end with a new test-only `releaseWithoutShutdownForTest()`, which closes
    the connection and the socket directory and sends no controller request, never `stopWithGrace`,
    which would send a second one (`plugin_host.dart:492-510`). The stdin-only lifecycle session above
    does not change. Two fixture modes give the negative tests, both through a server interceptor on
    the controller's path, with the stdin watcher kept so they need no lease, and both record each
    controller request synchronously in the interceptor, before it returns its answer, by appending one
    line to a count file and syncing it; the test reads that file only after the process has been
    reaped, so the count survives a SIGKILL or an exit straight from the stdin watcher: `controller-unimplemented`
    answers `UNIMPLEMENTED` and keeps serving until stdin closes, and its test asserts
    `controller shutdown refused`, a stdin exit and one request; `controller-ignored` answers OK without
    stopping, and its test fires the hang guard after the answer and asserts
    `no exit after controller shutdown`, a SIGKILL exit through the verified handle and one request (C58).
  - **Failed start:** a core with the conformance observers does not run today's cleanup when a start
    fails after the process was acquired, before or after the handshake line (today `_cleanup` kills by
    PID after the grace, waits at most 5 seconds and cancels the pipe subscriptions,
    `plugin_host.dart:448-475`, `:525-543`). It keeps the process, its still open stdin and
    `exitCodeForTest` and hands them to the session, which runs the common finish above, its
    `beforeStdinClose` callback and `closeStdinForTest()` included (with a late connection handled as
    below). The output rules then judge
    what the plugin wrote, and the check also reports the start failure; a child that does not exit is
    killed only through `killAndReapForTest()` and its identity-checked `forceStop`. A handshake
    deadline is fired explicitly after the fixture's `--stall-handshake-leased-marker` file appears.
    That is a new conformance-only mode beside the existing `--stall-handshake-marker`
    (`output-production/main.go:155-163`), which keeps its `SIGSTOP` because the supervision tests
    `handshake-cleanup` and `startup-status` launch it through the production supervisor
    (`plugin_supervision_test.dart:335-360`, `:434-437`). Both tests will wait for stopped threads
    before firing the startup deadline (D12). Neither proves the leased mode, whose own test waits
    for its marker and fires the deadline explicitly. The leased mode blocks its main goroutine before it installs
    its stdin watcher, so closing stdin cannot end it but its lease watcher (below) still runs: once the session reports, through a test-only
    `stdinClosed` signal, that it closed stdin, the test fires the session's exit guard through its
    injected trigger, and asserts that the exit was by SIGKILL through the verified handle, and that the
    check reports only after that exit and both pipes' end, with no real-time limit expiring. The fixture's
    `fake-handshake-violation` mode prints a handshake line naming a socket that does not exist, writes a
    plain stderr line and waits for stdin to close, so the start fails at the socket check.
    Every fixture mode that deliberately defeats stdin cleanup (`stall-handshake-leased`, `ignore-stdin`,
    `close-stdout-stay`, `silent-stay`, `partial-stdout-stay`) holds a lease. `ignore-cookie` does not:
    it skips only the cookie check and keeps its stdin watcher, so the session's stdin close after
    `handshakeSeen` ends it without a guard. The order
    is fixed: `LaunchGate` listens on a lease socket in the session's private directory before it
    authorizes, takes the pidfd, writes `go`, and then accepts. The fixture's first act is to connect
    to the socket and start a goroutine that exits the process with code 98 on that connection's end
    of file or reset; a failed connect (no listener, because the launcher died after authorizing) also
    exits 98 at once. Only after the connect succeeded does the fixture enter its uncooperative stage
    and write its marker, and the test waits for both the accepted connection and the marker. The
    test's release and its death both end the lease, and an unaccepted connection is reset when the
    listener closes, so no uncooperative fixture outlives the test process. The `gate-orphan-probe`
    covers both sides of authorization: a launcher that dies before `go` leaves a gated child that exits
    97, and one that dies after `go` leaves a fixture that exits 98, whether it died before or after
    the fixture connected; the probe reaps each adopted process and reports its status. For the case
    of a launcher that dies after `go` but before the connect, the probe starts the fixture with a
    test-only `--pre-connect-barrier <socket>`: the fixture connects to a socket the probe itself
    listens on, writes a `pre-connect` marker and blocks reading it before its lease connect, and exits
    98 on that connection's end of file, so the probe's own death also ends it. The probe kills the
    launcher, collects the launcher's exit with `wait4` (it is the probe's own child), and only then
    writes the release byte. The fixture writes a distinct marker before it exits: `lease-connect-failed`
    when the connect failed and `lease-ended` when an established lease ended, and the probe test asserts
    exit 98 with `lease-connect-failed` in this case and with `lease-ended` in the case where the launcher
    dies after the fixture's connection was accepted, so the two paths cannot pass for each other.
  - **Late process start:** when the process start completes after its acquisition deadline, today's
    core disposes of the late child in an unawaited callback with its own 5-second exit wait
    (`plugin_host.dart:317-335`, `_acquire` at `:574-596`), so a check could finish before that child is
    reaped. A core with conformance controls instead exposes the disposal as a test-only
    `lateCleanupForTest` future, completed only after the late child's exit and both pipes' end, with
    no 5-second limit (the session's hang guard bounds it), and the session awaits it before it reports.
    The test holds an injected `processStarter` across an explicitly fired acquisition deadline, then
    releases it, and asserts that the check's result arrives only after the late child's exit.
  - **Late connection:** the core's connection attempt may also complete after the start deadline,
    and today a late connection is closed in an unawaited callback (`plugin_host.dart:423-446`), after
    `PluginRpcConnection.connect` has already started the forwarded stdio stream
    (`plugin_rpc_connection.dart:117-125`). A core with conformance controls hands an outstanding
    connection attempt to the session on any failed start, as `lateConnectionForTest`, with the
    forwarded stream attached to the observers. The session never cancels that stream to end it: it
    closes stdin, awaits the process exit, then awaits the forwarded stream's own end or error (judged
    by phase, C30), and only then calls `close()`, which cancels the call (`plugin_rpc_connection.dart:140-150`).
    On the forced path it kills through the pidfd and awaits the exit; in both paths the stream's end
    is then awaited under the common drain guard, with the same `output not drained after exit` failure
    naming the transport, and an earlier `no exit after stdin close` failure is kept beside it. The test runs the `forwarded-stderr-live` mode, which writes a
    plain-text stderr line through the late connection and stays alive until stdin closes. A test holds
    an injected connection-completion barrier across an explicitly fired start deadline and releases it
    in both orders: before the deadline failure is reported to the session, or from the test's
    `beforeStdinClose` callback, after it. In both orders that callback then awaits the observer's
    receipt of the line before it returns, so stdin closes only after the line arrived, and the output
    check must report it.
  - **Wrong cookie:** this check bypasses the core's start. A new test-only
    `PluginLaunchCore.prepareLaunchForTesting()` creates the private socket directory and returns the
    exact command and environment a valid launch would use (`plugin_host.dart:299-307`); the check swaps
    only the cookie value, starts the process with `Process.start` through the same launch gate, takes
    its pidfd before opening the gate, observes stdout from its first byte,
    keeps stdin open and owns the exit future itself. A complete handshake line ends the wait at once:
    the check completes a `handshakeSeen` signal, closes stdin (a plugin that served despite the cookie
    exits on that like any other), and then waits for the exit under the guard, killing only if the
    guard fires. One guard starts with the process, so a plugin that keeps stdout open, silent or in the
    middle of a line, cannot hang the check; when it fires (in negative tests, explicitly, after the
    fixture's marker file shows it reached its stay-alive stage, D10) the check kills the process. In
    every case the check decides only after the exit is observed and both pipes have ended, so bytes
    already written are counted whatever the pipe scheduling, in this precedence: a handshake line fails
    with `handshake despite wrong cookie`; otherwise any stdout byte fails, naming the byte count;
    otherwise an exit the guard forced fails with `no exit on wrong cookie` (the kill goes through the
    child's pidfd, as for `killAndReapForTest()`); otherwise an exit with 97, 126 or 127 fails with
    `launch failed`, because the gate uses 97 and the shell's `exec` uses 126 and 127 when the target
    cannot be run (a missing interpreter, for example), so such an exit says nothing about the cookie;
    otherwise an exit by a signal the guard did not send (Dart reports it as a negative exit code) fails
    with `crashed on wrong cookie`; otherwise any other positive exit code passes. A conforming plugin
    rejects a wrong cookie with another exit code, as stock go-plugin does with 1 (A1). The
    `crash-on-cookie` fixture mode kills itself with SIGKILL before `plugin.Serve` writes anything, and
    its negative test asserts `crashed on wrong cookie`. A negative test installs a verified executable whose
    first line names an interpreter that does not exist and asserts `launch failed`. The `ignore-cookie` negative test waits on `handshakeSeen`, never on the guard. The raw
    launch uses the command, environment and `includeParentEnvironment: false` that
    `prepareLaunchForTesting()` returns, so it differs from a valid launch only in the cookie value. The check
    removes the socket directory afterwards.
  - **Secrets:** generated decoding keeps only the last occurrence of a singular field or a map key, so
    a secret in an earlier occurrence would be lost before any field is scanned. The scanner therefore
    also reads each answer's bounded encoded payload before decoding, through a test-only answer hook
    on the session's channel, and looks for each secret's bytes in it; the typed validators then run as
    before. Hand-built wire cases cover a `CheckHealth` answer with two `reason` occurrences, the first
    holding the canary, and a `Configure` answer with a duplicate `configuration_info` key whose earlier
    value holds it; a finding there names the call and `encoded answer`, never the value. A scanner
    also looks for each profile secret's bytes in every raw answer field (metadata,
    `Configure` classes, field names and messages, information keys and values, health reasons,
    delivery event ids and classes) before any sanitising, and in all stdout and stderr of both
    transports. The output scan runs on each chunk as it arrives, before the 1 MiB bound discards
    anything, keeping per transport and stream only the last (longest secret length minus 1) bytes, so a
    secret split across chunks or across the bound is found and nothing past the bound is kept. A finding names only its place (`field error 1`,
    `configuration information key stream`, `stderr line 3`, `result 2`). Reports, failure messages and
    test expectations quote a plugin value only after the scanner cleared it and it matches its own
    grammar (a version, an error class, an event id the suite sent); otherwise they name its position, and a final step asserts that the rendered report holds no
    secret bytes.
  - **Limits:** after `Configure`, the session takes the smaller of the host's offered limits
    (`output_plugin_connection.dart:289-299`) and the plugin's, as production does (`:342-348`), and
    sends one batch at a time within them. A profile batch that does not fit is a profile error naming the limit, not a plugin failure.
  - **Directory mode:** `mise run plugin:conformance` first runs the shared lockfile check (D8) on the
    selected entry for the host platform and starts no process when it fails; that check includes the
    mount rule, so an executable reached through a bind mount is refused before any session starts.
  Negative tests run single checks against the `output-production` fixture and assert that the check
  fails with its rule. They reuse its `echo_configure_secret` config, its `stall-health` mode, its
  invalid `Configure` modes and its broken batch modes, and the fixture gains `ignore-stdin`,
  `ignore-cookie` (sets the expected cookie in its own environment before `plugin.Serve` and keeps the
  stdin watcher of `output-production/main.go:163`),
  `partial-stdout-exit`, `close-stdout-stay`, `silent-stay` and `partial-stdout-stay` (for the
  wrong-cookie path, before `plugin.Serve`; the stay modes write a marker file),
  `exit-after-health=<fifo>` (after answering its health call it blocks reading the FIFO the test
  created, and exits 0 when it reads a byte; the test's `beforeStdinClose` callback, which runs only
  after the session has received the health answer, writes that byte and awaits `exitCodeForTest`, so
  the answer always arrives before the exit and the exit before the early-exit check),
  `fake-handshake-violation`,
  `report-version=<v>`, `plain-stderr`, `plain-stderr-on-deliver`, `plain-stderr-on-exit` (on the
  original stderr pipe),
  `forwarded-stderr-live` (through the redirected `os.Stderr`, then stays until stdin closes),
  `leak-output-descendant`, `forwarded-stdout-live` (a second stdout line through the redirected
  `os.Stdout`, then stays until stdin closes), `extra-stdout`,
  `flood-stderr`, `secret-in-info`, `secret-in-log` (split across two writes), `secret-event-id`,
  `long-health-reason` (100 three-byte characters), `keep-deliver-open` (writes a marker file once its
  `Deliver` request stream reaches end of file, and keeps the call open), `reject-all` and
  `deliver-invalid-class`, `end-without-answer` (completes its answer stream right after receiving the first batch, without answering it), `end-after-answer` (answers the first batch, then completes the call), `answer-on-eof` (withholds answers until its request stream ends, writing a marker file when it receives a batch). The broken batch modes (`missing`, `unknown`, `duplicate`,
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
  minutes. The Dart helper that starts the server (`test/plugin/support/natsdev.dart`) passes no such
  flags today, waits 15 seconds for the readiness line (`:122-128`) and kills after 5 seconds in `close`
  (`:181-194`); it gains the ready and stop limits as parameters, forwards them as flags, and uses them
  for its readiness wait and its exit wait before any kill. Today, when `PluginProcessIdentity.read`
  returns `null` right after the start (`natsdev.dart:115-121`), the helper awaits the exit without
  closing stdin, and `plugin_process_identity.dart:19-35` returns `null` for a failed read as well as an
  absent process, so a live server waiting on its stdin lease and the helper would wait for each other.
  The helper's start now goes through the same launch gate as a conformance session (D9) and takes a
  pidfd before the server runs; the `/proc` identity read is no longer needed there. If the pidfd cannot
  be opened, it releases the gate with `stop`, awaits the gate's own exit and fails setup. Any later
  setup failure closes the stdin lease and awaits the exit under the stop limit, and only then kills
  through the pidfd. A test injects a failing `pidfd_open` and a failure after the server is running,
  and asserts in each case that the helper fails setup and the process exits. Stream setup is a separate process,
  `natsdev stream`, which today's tests run through `Process.run` without a lease
  (`test/plugin/support/natsdev_test_driver.dart:36-39`). The helper gains
  `createStream(setupLimit:, token:)`, which starts `natsdev stream --url <u> --exit-on-stdin-close
  --setup-limit <limit>` itself. The broker requires the profile's token, which `serve` receives
  (`natsdev.dart:76-101`) but the stream command cannot send today (`tool/natsdev/main.go:216-249`,
  `tool/natsdev/consume.go:240-258`). `natsdev stream` gains reading a token from the
  `CORRELIA_NATSDEV_TOKEN` environment variable, which `createStream` sets in the child's environment
  (never in its arguments, which other users can list in `/proc/<pid>/cmdline`), and passes it with
  `nats.Token`; no error or log line includes it. `natsdev serve` takes its token from the same
  variable when `--token` is absent (`tool/natsdev/main.go:55`, `:85-90`), and the helper's conformance
  launch uses it, so neither child of a conformance test has the token in its arguments (C34). Other
  callers keep `--token`. A test reads both children's `/proc/<pid>/cmdline` while each is held alive: `serve` until the test
  stops it, and `stream` at a test-only `--hold-before-setup <socket>` barrier: before it connects to
  the broker, the child connects to a Unix socket the test listens on and waits for one byte, in a
  `select` with the setup context that its stdin lease cancels (`tool/natsdev/main.go:250-269`), so the
  end of that connection, a failed connect or the end of stdin each make it exit without setting up
  (a stream child otherwise exits right after its completion line, `:286-291`). A test kills a
  launcher holding both the stdin lease and the barrier connection before the release, under the
  `gate-orphan-probe`, and asserts the stream child exited without creating the stream. The test requires each command line to be non-empty
  and to name the expected subcommand, finds no token in it, then releases the barrier and awaits the
  exit, and
  a setup run with a wrong token fails naming the setup step without printing the token. The child's open stdin is its lease (`streamWithLease`,
  `tool/natsdev/main.go:250-269`); `createStream` reads the `stream CORRELIA_EVENTS` completion line
  (`tool/natsdev/main.go:286-291` prints `stream ` and `eventStream`, which `tool/natsdev/consume.go:19`
  sets to `CORRELIA_EVENTS`) under the profile guard, then awaits the child's exit, and fails
  naming the setup step, after that exit, when the child reports an error. If the guard
  fires first it closes stdin, which cancels the setup, and awaits the exit, killing only when a second
  guard fires. Other callers keep today's values. The `output-nats` profile
  does not require acknowledgements (the spec leaves acknowledged or retryable to the plugin), so its
  fixed 10-second publish limits cannot fail a check; its configure-time limits follow the call deadline
  (D14).
  Negative tests that need a deadline to pass fire it through an injected trigger, only after observing
  that the plugin reached the stage under test: the `stall-health` marker file for a health call, the
  start of the exit watch for `ignore-stdin`, the stay-alive marker file for the wrong-cookie stay modes,
  and the end-of-file marker file of `keep-deliver-open` for the delivery-completion guard (C31).
- **Rejected:** the production 2-second health deadline in CI, because a slow runner would fail a
  conforming plugin.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** agent

### D11: One version source for `output-nats`

- **Choice:** `plugins/output-nats/VERSION` holds `1.0.0`. The Go code embeds it with `//go:embed` for
  `GetMetadata`. `plugins:build` only builds the flat files; the private-layout step of D12 (the
  conformance test's `setUpAll` and `plugin:conformance`) is the one development installer, and it
  reads the file and passes it to `correlia-plugins install`. The conformance suite
  reads the expected version from the lockfile entry, so drift between the binary and the lockfile
  fails the identification check. The first-party CI profile also compares the selected entry's
  version with `plugins/output-nats/VERSION` before any check, so a stale binary and a matching stale
  lockfile still fail; a run against another plugin directory does not read the checkout's version.
- **Rejected:** a `-ldflags -X` version, because a plain `go build` would then report an empty version.
- **Reversal cost:** low.
- **Important:** no.
- **Chosen by:** agent

### D12: Development build

- **Choice:** `plugins:build` keeps writing only the flat `build/plugins/output-nats`, as today. No
  layout is shared between runs: `mise run test`, a CI job or another agent can run tiers at the same
  time (`tool/lib/src/test_command.dart:129-141` builds before plugin and e2e selections), and a shared
  layout that one run deletes and reinstalls could change the executable another run checked before
  its session starts it. So each consumer installs its own: the conformance test's `setUpAll` makes a
  unique 0700 layout through the test helper below. It copies `build/plugins/output-nats` into a
  separate private source directory through `privateFlatPluginCopy`, runs `correlia-plugins install`
  from that source and removes both directories on failure or at `tearDownAll`.
  `mise run plugin:conformance` without a directory does the same and cleans up on exit.
  The install reads its source through one open descriptor and re-hashes what it staged (D7), so a
  concurrent rebuild of the flat file gives either a complete old or new binary or a refusal, never a
  mixed entry, and nothing another run does can change a private layout. Today `plugins:build` runs
  `go build -o` straight onto the final names (`mise.toml:53-58`); after this change it publishes
  each flat file atomically: `go build -o` writes `build/plugins/.<name>.tmp-<pid>`, `chmod 700` sets
  its mode, and `mv -f` renames it over `build/plugins/<name>`, so a reader sees a complete old or new
  file. Development tests that pin and launch the flat binary today read the shared path:
  `NatsProcessFixture.start` hashes `build/plugins/output-nats` and passes its parent as
  `CORRELIA_PLUGIN_DIR` (`correlia_server/test/support/nats_process.dart:20-25`, `:65-72`); its ingest
  input is `format_version: 1` (`:27-30`), so it covers a flat `sha256` pin, not the format 2 parser.
  `incident_delivery_e2e_test.dart:43-44`, `:75-78`, `:116-119` and
  `incident_operator_delivery_e2e_test.dart:543-544`, `:564-575`, `:617-621` hash the same shared file,
  publish the checksum and start it by its shared path. All three move to one helper,
  `privateFlatPluginCopy`, that copies the file through one open descriptor into a unique 0700 directory
  from the test helper, hashes the copy, and returns that directory and digest; each caller pins,
  passes and starts only the copy, keeps its flat-pin coverage, and removes the directory in its
  cleanup, so a concurrent rebuild cannot change what it pinned. The helper takes its source directory
  as a parameter, defaulting to `build/plugins/`. A changed `output-nats` under
  an unchanged `VERSION` gets a fresh entry each run and never meets D13's refusal (C14). A test in the
  `plugin` tier holds the first run's session at a barrier after its executable check, runs a second
  install of different bytes under the same version into a second private layout, releases the
  barrier and asserts that the first session launches the bytes it checked and both layouts pass verify.
  A second case never touches the checkout's `build/plugins/`: it gives `privateFlatPluginCopy` a
  source directory of its own, holds it after its digest, renames a different binary over the source
  name in that directory, releases it and asserts that the caller starts the copy it pinned. Tests that need a
  mixed format 2 and format 3 directory build their own in a private tree from D12's helper. The evaluation
  bundle does not change (S5). `plugins:build` creates `build/` and `build/plugins/` with
  `install -d -m 700`, which also sets the mode of a `build/` that exists, since it is a build product.
  It never changes the checkout or its parents. Only live commands with plugin directories inside
  the checkout (`run` and the demo) check those parents and name the first unsafe one. Tests use
  private trees for layouts, sources and fixtures (C64). S3's first-party use of the command is this private-layout install step;
  `plugins:build` itself installs nothing. Tests that install or launch an executable (the bootstrap, fileless-worker, secret-store,
  supervision and fixture-suite tests that use `Directory.systemTemp` today, such as
  `test/plugin/support/plugin_fixture_suite.dart:32-44`) move their plugin directories to a shared
  helper. Callers to migrate: `test/unit/ingest/bootstrap_file_test.dart:18`, `:250-254`,
  `test/plugin/fileless_worker_test.dart:55-80`, `test/e2e/secret_store_e2e_test.dart:111`, `:559-566`,
  `test/plugin/plugin_supervision_test.dart:54-56` and its `plugin_dies_with_batch_unanswered` test, which
  copies `<scratch>/bin/supervision-fixture` by its own path (`:652-656`), `plugin_fixture_suite.dart:32-44`
  and the workspace
  `tool/test/plugin_build_test.dart`, whose `plugin_tier_on_clean_clone` and `module_checksum_mismatch`
  tests build in a checkout under `Directory.systemTemp` (`:41-51`, `:59-66`, `:76-82`) and run in
  `mise run check` (`mise.toml:132`). Its `_copyRepository` (`:5-24`) copies every tracked and untracked
  file, prose included. It now copies tracked files only (`git ls-files --cached`), limited to a named
  list of build inputs, with every Markdown file left out. The list covers what `mise run test` in the
  copy needs: `mise.toml` (whose `setup` and `test` run `dart run tool/bin/tool.dart`,
  `mise.toml:22-24`, `:82-86`); the root workspace `pubspec.yaml` and its `pubspec.lock`, the one
  lockfile of the workspace; every workspace member's `pubspec.yaml` and the sources resolution needs
  (`correlia_server/pubspec.yaml` has `resolution: workspace` and a path dependency on
  `../correlia_client`), that is `tool/` (`bin/`, `lib/`, `pubspec.yaml`, `natsdev/`),
  `correlia_client/`, and in `correlia_server/` its `lib/`, `bin/`, `config/`, `test/plugin/` and
  `test/support/`; and `plugins/`. A test asserts the copy holds no `.md` file and no untracked file,
  and both existing tests must pass under creation masks 0022 and 0002: `plugin_tier_on_clean_clone`
  runs its sentinel, and `module_checksum_mismatch` shows the Go module checksum failure in the build
  output and that the sentinel did not run.
  `_copyRepository` creates every directory of the copy, the checkout root and `correlia_server/`
  included, with mode 0700 set by `chmod` after creation, so the copy meets D17 under mask 0002.
  Both tests run under creation masks 0022 and 0002.
- **Test isolation (owner, item 537, 2026-12-19):** Only live commands and evidence runs may depend
  on the checkout's modes. All tests, including workflow probes, demo command tests and browser
  tests, use temporary trees for mode checks. No test checks or changes a real checkout's modes (C64).
  For paths subject to D17, the helper makes a unique temporary directory directly under the
  invoking user's trusted home, outside the checkout and `/tmp`. The name `.correlia-test-<16 characters>`
  identifies leftovers. It checks every parent from `/` before creation and names the first unsafe
  one. It sets the directory to 0700. The creator removes it after the test, including failed setup.
  `tool/lib/src/private_tree.dart` defines `createPrivateTree`. `package:correlia_tool/correlia_tool.dart`
  exports it, and `correlia_server` takes `correlia_tool` as a workspace dev dependency so both
  packages' tests share the same parent check. The helper accepts an explicit base for tests that create
  their own unsafe parent. Fixture inputs may come from the working tree, but tests stage their
  own copies before install, verification or launch. Tests of `run`, demo and build commands use
  scratch checkouts. A test of group-write refusal sets the bit on a directory inside its own
  temporary tree and never relies on the runner's umask. The production paths still enforce D17.
  `PluginFixtureSuite` today derives its scratch paths and its binary directory `<root>/bin`
  from one root (`plugin_fixture_suite.dart:54-75`, `:100-109`). It now keeps two directories: the
  scratch root stays in its short temporary path for sockets, including the Unix control socket, and
  other scratch files, and the binary directory moves to a unique 0700 directory from the test helper,
  since `plugin_supervision_secrets_test.dart:34-39`, `:103-108` passes it as `CORRELIA_PLUGIN_DIR`.
  The suite builds with `go build -o` and registers the files without setting their modes
  (`:100-141`); it now sets each built executable to 0700 and checks its mode, owner and type before it
  returns the binary map, so a launch check from that directory passes under creation mask 0002.
  `PluginFixtureBinary` (`:228-251`) gains `supervisionFixture`, and every consumer reads a binary
  through the suite's lookup, never by a path under `scratchDirectory`; the unanswered-batch test moves
  to it. The suite creates both directories, and its existing `dispose()` (`:209-218`, which
  `plugin_supervision_test.dart:50`, `plugin_supervision_secrets_test.dart:146` and
  `fileless_worker_test.dart:54` already call) removes both after its children are reaped, as does the
  cleanup of a failed build; a test asserts that both roots are gone after `dispose()`, including after
  a fixture build fails (C60). `TMPDIR` does not change. The migration's verification runs
  `plugin_dies_with_batch_unanswered` and the secrets test from the new binary directory. The enrichment demo builds
  `output-nats` into its run directory under `<checkout>/.serverpod/demo/<id>`
  (`tool/demo/enrichment_demo.dart:211-223`, `:516-526`, `tool/demo/run_directory.dart:61-76`), whose
  helper accepts group-writable directories for the checkout and `.serverpod`
  (`tool/demo/demo_os.py:44-57`, `:369-373`); the catalog, the run roots and the locks are owner-only.
  The demo keeps its plugins inside the run root, at `<run root>/plugins/`, a directory it creates with
  mode 0700 and sets to exactly 0700, so they stay under the run's identity record, exclusive lock,
  retirement and bounded recovery (`demo_os.py:369-391`, `:451-505`, `enrichment_demo.dart:94-109`):
  normal cleanup, a killed run's later sweep, an interrupted build and concurrent runs all treat the
  binaries as part of their own run root, and the retained-run bound covers them. The D17 rule is
  checked in three places. Before `DemoRun.reserve` (`enrichment_demo.dart:58`, which starts the helper
  that creates the catalog directories and locks and sweeps earlier runs, `demo_os.py:354-373`,
  `:390-407`), the demo checks every existing directory from `/` through the checkout and, when they
  exist, `.serverpod`, `.serverpod/demo` and `.serverpod/demo-locks`, and stops naming the first unsafe
  one and saying to remove its group and other write bits, with no catalog change, sweep or
  reservation. The helper's `directory()` checks each component it creates or opens, with the D17 rule
  for the checkout and `.serverpod` in place of today's group-write allowance (`demo_os.py:44-57`). The
  finished run root and its `plugins/` directory are checked again before the build. It never changes
  `.serverpod` or the checkout itself. A `tool`-tier test makes an existing `.serverpod` group-writable
  beside a retained run and asserts that the demo stops naming it and that the catalog, its locks and
  the retained run are unchanged.
  `.serverpod/` is already ignored by Git (`.gitignore:14`, `correlia_server/.gitignore:21`).
  A `tool`-tier test runs `plugins:build`'s directory steps and the test helper in a scratch checkout
  copy under creation mask 0002 and asserts that `build/`, `build/plugins/`, the private test root and the
  fixture suite's `bin` end with mode 0700, and that a launch verification from that `bin` passes.
- **Supervisor test deadlines:** the new positive supervisor tests (real launch, readiness,
  historical-version and mixed-format delivery) go through `OutputPluginConnection.start` and its
  health check, which cap startup at 10 seconds and health at 2 seconds whatever the caller passes
  (`output_plugin_connection.dart:235-237`, `:453-455`). The supervisor gains a test-only
  `connectionDeadlinesForTest`, honoured only in test mode, that `start` and the health call use in
  place of those caps, so these tests run with generous hang guards; production keeps both caps. A
  timeout outcome in any test is reached through an explicit trigger, never by waiting for a cap.
  Four existing cases in `plugin_supervision_test.dart:335-360` share a three-second startup limit
  (`:423-426`). Today `startup-status` waits for backoff before the stopped-thread check
  (`:473-497`). A slow startup can expire before the intended stall. Instead all four cases wait for
  the PID marker and for every thread to reach `T` (`:852-865`). The fixture writes the marker and
  stops itself in `Configure` or before its handshake (`output-production/main.go:48-53`, `:155-163`).
  Only then does the test fire the deadline. These four cases set `startTimeout` and both
  `connectionDeadlinesForTest` values to two minutes. The supervisor's start budget
  (`plugin_supervisor.dart:368-371`) and the connection cap (`output_plugin_connection.dart:235-237`)
  guard against hangs only. A guard firing fails the test. The tests verify that the trigger caused
  the failure. They poll for stopped threads with a yield and the same generous guard, instead of the
  15-second limit. For a stalled handshake the trigger ends the outer wait first with
  `plugin_start_timeout`, then releases the core's handshake read so cleanup can proceed. For a
  stalled `Configure` it ends the pending call with `plugin_start_timeout` (C63).
  Ending only the outer wait could leave cleanup waiting for the serialized start to finish
  (`plugin_host.dart:241-252`, `:385-387`, `:448-475`, `output_plugin_connection.dart:391-422`).
  The tests check cleanup order, the recorded failure and reaping. Production ignores the trigger.
- **Namespace harness:** the bind-mount tests of D7 and D8 need a mount namespace, but the existing
  pattern, `unshare --user --map-root-user --map-auto` (`plugin_host_test.dart:64-76`,
  `.github/workflows/ci.yml:129-138`), shows host-root-owned directories as the overflow user, so
  D17 would reject `/` before the mount under test. The harness therefore gives the test its own
  trusted ancestors. It runs `unshare --user --map-root-user --mount --pid --fork`, makes every mount
  private (`mount --make-rprivate /`), mounts a tmpfs with `mode=0755` (owned by the namespace's root,
  which is the invoking user and so the server's user; a tmpfs root is 1777 by default, which D17
  refuses), creates `/plugins` in it with mode 0700, and binds only what the probe needs: `/usr`, `/lib` and
  `/lib64` with recursive binds (`mount --rbind`, then a read-only remount), a `/bin -> usr/bin` link
  (the core runs `/bin/sh`, `plugin_host.dart:307-315`), a private writable `/tmp` on the tmpfs at mode
  1777 with `TMPDIR=/tmp` (the socket directory comes from `/usr/bin/mktemp` under
  `Directory.systemTemp`, `:599-610`), the files `/dev/null`, `/dev/zero` and `/dev/urandom` one by one, never the `/dev` or `/proc` trees whose locked submounts a
  plain bind cannot take, and a fresh `proc` mounted inside the new PID namespace. It adds an
  AOT-compiled probe (`dart compile exe`), `pivot_root`s into the tmpfs and runs the probe, whose plugin directory is `/plugins` on that tmpfs; only `/` and `/plugins` are its
  ancestors, and both pass D17. Every namespace case first runs an otherwise identical control without
  the bind mount, which must pass, and then asserts that the mounted case fails naming the intended
  component and rule. Assumption A7 proves the whole harness on the CI runner before any mount
  scenario depends on it.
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
| D15 | Install sources | Refuse sources owned by others or under a directory others can write (exit 64) | Accept any readable source | low | yes | user |
| D16 | Wrong installed executable | Refuse and name it, never change it; multiply linked files refused | Quarantine and rewrite | low | yes | user |
| D17 | Parents of the plugin directory | Owned by root or the server's user, not writable by others, at startup, install, verify and launch | Documented gap, later change | low | yes | user |
| D7 | Atomic install | Identity-checked non-truncating lock, read-only preflight, owner-only staging directory, renames, every sync before the lockfile names the entry | In-place write; blocking lock; per-platform checks; clean first; truncating lock; chmod after creation | low | no | agent |
| D8 | Startup and launch checks | One library; lockfile read before publication; background checksum report; status names the pinned plugin; install never replaces an existing file's bytes | Hash all before startup; re-read lockfile at launch | low | no | agent |
| D9 | Conformance session | Production-cookie test factory, raw clients, shared wire-rule functions, pipe and forwarded-stdio observers kept through a stdin-only shutdown, raw wrong-cookie launch, raw secret scan, entry check first | `OutputPluginConnection`; copied rules; Go harness | low | no | agent |
| D10 | Waits in the suite | Event waits; 2-minute hang guards, `natsdev` limits included; triggers fired after arrival | Production 2 s deadline in CI | low | no | agent |
| D11 | Version source | `plugins/output-nats/VERSION` embedded and passed to install | `-ldflags -X` | low | no | agent |
| D12 | Development build and supervisor tests | Private layouts beside the flat build. Trigger startup failures after the fixture stops, with two-minute hang guards | Shared layout, immediate format 3 cutover, three-second startup timer | low | no | agent |
| D14 | `output-nats` configure limits | Bounded by the `Configure` call deadline, old values as fallback | Test-only knob; requiring acks | low | no | agent |

## Assumptions

- **A1:** Stock go-plugin, given a wrong magic cookie, prints a message and exits with a non-zero code
  without writing to stdout. Not checked because no current test starts a production plugin with a wrong
  cookie. Depends on it: the wrong-cookie check (D9) and its test.
- **A2:** On Ubuntu 24.04 (glibc 2.39, kernel 6.x), `RENAME_NOREPLACE` works on the filesystems a
  plugin directory uses (ext4, xfs, btrfs, tmpfs, overlayfs); `O_TMPFILE` works there and an anonymous
  file can be linked to a name through `/proc/self/fd/<n>` with `AT_SYMLINK_FOLLOW`, failing with
  `EEXIST` on an existing name; `statx` reports `STATX_MNT_ID` (Linux 5.8 or later); and a file created
  with mode 0600 in a directory with a default ACL gets an ACL mask with no permissions, so named
  entries grant nothing, while `fchmod` on the creating descriptor then sets the exact mode whatever the
  mask removed. The repository already calls libc `renameat2` with flag 1 (`RENAME_NOREPLACE`) from the
  demo catalog (`correlia_server/tool/demo/demo_os.py:509-513`) and opens files relative to directory
  descriptors there, and `correlia_server/lib/src/ingest/private_bootstrap_file.dart:3-116` is the
  `dart:ffi` libc precedent the adapter follows. Not yet checked: the filesystem coverage, `O_TMPFILE`
  linking, `STATX_MNT_ID` and the default ACL behaviour, which no current code relies on. Depends on
  it: D7 steps 2, 4, 5 and 7. The A2 task checks each before the installer is written. A filesystem that
  rejects `RENAME_NOREPLACE` or `O_TMPFILE` makes install exit 1 naming the operation; there is no
  fallback that could replace a file or leave a named lock without its final mode.
- **A3:** On Linux, `flock(2)` locks belong to the open file description, so a process keeps its lock
  when it closes another descriptor of the same file, and a second process's `LOCK_NB` attempt fails at
  once with `EWOULDBLOCK`. The demo catalog already takes non-blocking exclusive `flock` locks
  (`correlia_server/tool/demo/demo_os.py:129-136`, `:455`), which shows the second point for Python's
  binding; the installer needs both through `dart:ffi`, and needs the first, which the demo never
  relies on. Depends on it: D7 step 2 and C28. The A3 task proves both with two processes before the
  installer is written.
- **A4:** Ubuntu 24.04's kernel (6.x) and glibc 2.39 provide `pidfd_open` and `pidfd_send_signal`,
  which the demo launcher already binds from `libc.so.6` through `dart:ffi` (the library is opened at
  `correlia_server/tool/demo/run_directory.dart:476`, the bindings are at `:477-511`), closing the descriptor when done. The
  session reuses those bindings: they move to a shared `correlia_server/lib/src/os/linux_libc.dart`
  that the demo launcher, the installer adapter and the session import, with no raw syscall numbers.
  Not yet checked: that Ubuntu's `/bin/sh` (dash) blocked in `read` on its stdin pipe keeps its PID
  through the later `exec`, consumes no byte past the line it read, and exits on end of file when the
  writer dies, so a pidfd opened during the block signals the plugin and a dead parent leaves no gated
  orphan. Depends on it: D9's `forceStop` and `LaunchGate`. The A4 task checks each before the session
  is written.

- **A5:** `dart:io` completes `Process.exitCode` only after its exit handler has reaped the child with
  `waitpid`, so a completed exit future means the PID may already be free for reuse. Not checked
  because no current test depends on that order; the existing identity helper only warns about PID
  reuse. Depends on it: D9's explanation of why signalling by PID is unsafe and C42. The A5 task
  checks it against the Dart SDK's process implementation for the pinned SDK before the session is
  written; if the order differs, nothing in the gate design changes, since the gate never relies on it.

- **A6:** Stock go-plugin v1.8.0 sends each forwarded stdio message as an envelope with the channel in
  field 1 (1 stdout, 2 stderr, 0 invalid) and the bytes in field 2, and its `Shutdown` controller stops
  the gRPC server before it returns, after which `plugin.Serve` returns and a plugin whose `main` ends
  there exits 0. Checked: read in the pinned module's `internal/plugin/grpc_stdio.proto`,
  `grpc_controller.go` and `server.go`. Depends on it: D9's stdio decoder and controller session. The
  A6 task confirms it with a stock fixture run that writes one stdout and one stderr line through the
  redirected streams and one controller shutdown, before the decoder and session are written.
- **A7:** On the CI runner (`ubuntu-24.04`, `.github/workflows/ci.yml:120-122`; namespace prerequisites
  at `:129-138`) and Ubuntu 24.04 under
  WSL, an unprivileged user can run the namespace harness of D12: the user, mount and PID namespaces,
  `--make-rprivate`, the tmpfs, the recursive read-only binds, the device file binds, a fresh `proc`
  and `pivot_root`. Not checked: the existing prerequisite proves only user-namespace creation. Depends
  on it: every bind-mount scenario of D7 and D8. The A7 task runs the harness's positive control in CI
  first; it asserts that `/` is 0755 and `/plugins` 0700, both owned by the server's user, and then
  completes the real launch path the mount tests use (verification, `/bin/sh`
  gate, socket directory, handshake and a health answer from a fixture plugin), not only the probe's
  start; if it fails, the mount scenarios stop for an owner decision rather than being dropped.

## Carried constraints

- **C64:** Tests never check or change modes of the real checkout or its parents. Only live commands
  and evidence runs may. Every test path subject to D17 uses a private 0700 tree directly under the
  user's home after checking every parent from `/`, or a base inside such a tree. Group-write tests
  set the bit inside their own tree. Creation-mask tests set the mask only in child processes.
  Kind: invariant. Destination: doc comment: `tool/lib/src/private_tree.dart` `createPrivateTree`

- **C63:** The supervisor honours `connectionDeadlinesForTest` and the startup deadline trigger only
  in test mode. Production keeps the 10-second start and 2-second health caps of `OutputPluginConnection`.
  A supervision test fires the trigger after it observes the fixture's PID marker and stopped threads.
  It never relies on a cap or a wall-clock `startTimeout` to produce the failure. Kind: invariant.
  Destination: doc comment: `correlia_server/lib/src/plugin/plugin_supervisor.dart`
  `PluginSupervisor.connectionDeadlinesForTest`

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
- **C13:** The layout lives under `_installed`, and the lockfile, the lock file and the staging
  directories have fixed names that the plugin name pattern cannot produce, so a format 2 file never collides with them. Kind: invariant.
  Destination: ADR 0045
- **C16:** `correlia-plugins install` never replaces the bytes of an existing file in the layout; it
  only writes missing files and sets mode 0700 on existing ones no other user can write, and refuses
  the rest. Launch relies on this between its check and its start,
  whatever the current lockfile entry says. Kind:
  invariant. Destination: doc comment: `correlia_server/lib/src/plugin/plugin_executable.dart`
  `verifyPluginExecutable`
- **C17:** Install refuses before it changes anything except creating a missing lock file, and it checks
  the trusted path to the plugin directory before that: the whole read-only preflight runs before
  cleanup or any other write; the recovery walk that follows may restore the owner permissions of
  leftover staging directories before it refuses (for example on a source alias it finds), and changes
  nothing else before a refusal; it never changes an existing lock file; and every
  executable of the entry, every directory on its paths and the plugin directory are synced before a
  lockfile names the entry and before any success is reported.
  Kind: invariant. Destination: doc comment: `correlia_server/lib/src/plugin/install/installer.dart`
  `PluginInstaller.install`
- **C18:** Startup never hashes the installed executables; hashing runs in the background report and at
  launch, so a large or unused executable cannot delay intake. Kind: rejected alternative. Destination:
  doc comment: `correlia_server/lib/src/plugin/install/checksum_report.dart` `ChecksumReport`
- **C19:** Conformance checks that read output decide only after the session's shutdown boundary (a
  stdin-only close, or the controller request in the controller session), the plugin's own
  exit and the end of both pipes and the forwarded stdio stream; the diagnostic tail is never their
  source. The one terminal exception is the drain guard: when output stays open after the observed
  exit, the checks fail with `output not drained after exit` and the session cancels, never counting a
  cancelled stream as observed. The wrong-cookie check is the one exception: it keeps stdin open and decides after the exit
  and both pipes' end, under a guard that starts with the process. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/plugin/plugin_host.dart` `PluginHostTestControls`
- **C20:** `plugins/output-nats/VERSION` is the only version source, read by the Go code and the
  private-layout install step (D12);
  a version injected only at build time is rejected because a plain `go build` would report none. Kind:
  rejected alternative. Destination: comment: `plugins/output-nats/version.go`
- **C21:** Install refuses a source that resolves to the lockfile, the lock file, a path inside a staging
  directory or a path under `_installed`, or that has the lock file's device and inode, because cleanup
  or staging would otherwise remove or overwrite its own input, and the lock file must never be opened
  as anything but the lock.
  Kind: invariant. Destination: spec: `specs/plugin-installation/spec.md` → Requirement: Install
  sources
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
- **C26:** Install opens the lock file once without truncating it, never changes it, and compares every
  other file it opens with the lock file's device and inode, because a hard link or bind mount can make
  the lock file another name for an executable. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/plugin/install/installer.dart` `PluginInstaller.install`
- **C28:** Install takes its lock without waiting and exits 1 when it is held, because a blocking lock
  would hang the next install behind a stuck one with no message. Kind: rejected alternative.
  Destination: doc comment: `correlia_server/lib/src/plugin/install/install_lock.dart` `InstallLock`
- **C29:** Install creates everything owner-only from the start: the lock file with `openat(O_TMPFILE, 0600)`,
  the staging directory with `mkdirat(0700)`, and every other file and directory inside that staging
  directory before it is renamed into place. It never narrows a default mode afterwards, because a descriptor
  opened in between survives the chmod. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/plugin/install/staging.dart` `InstallStaging`
- **C30:** A session classifies the forwarded stream's error by its phase relative to its shutdown
  boundary (the stdin close, or the controller request's dispatch in the controller session), never by
  whether the exit notification arrived first, because nothing orders the two; a malformed frame fails
  in any phase. Kind: invariant.
  Destination: doc comment: `correlia_server/test/plugin/conformance/conformance_session.dart`
  `ConformanceSession.finish`
- **C31:** Negative tests fire a deadline or guard through an injected trigger only after observing the
  event that puts the plugin in the stage under test, never after elapsed time. Kind: invariant.
  Destination: doc comment: `correlia_server/test/plugin/conformance/conformance_suite.dart`
  `ConformanceTriggers`
- **C32:** A lockfile platform value is an object (`{"sha256": ...}`), not a bare checksum string, so a
  later format can add a field, such as a signature, without reshaping existing platform entries. Adding
  any field still needs a new format number, because format 1 readers reject unknown keys (D2). Kind: rejected alternative.
  Destination: ADR 0045
- **C36:** Every directory from `/` down to the plugin directory is owned by root or the server's user
  and not writable by group or others, checked at startup, install, verify and each launch (D17).
  Kind: invariant. Destination: spec: `specs/plugin-installation/spec.md` → Requirement: Trusted
  parents of the plugin directory
- **C37:** Install walks a leftover staging tree completely, without following links and refusing any
  directory on another mount, before it removes anything from it. Kind: invariant. Destination: spec:
  `specs/plugin-installation/spec.md` → Requirement: Leftover staging cleanup
- **C38:** Every role that runs plugins or publishes a config must run a version that reads format 3
  definitions before the first format 3 publication, and none may be downgraded below it while format 3
  work can still be replayed, because an older worker reads `definition['sha256']` as a string
  (`plugin_supervisor.dart:331-335`) and cannot launch a versioned definition. This is an operational
  prerequisite with no gate: the publisher version stays 6 (`config_repository.dart:14`, `:182`,
  `schema/0024_incident_pipeline.sql:3-6`), so an older publisher can still activate a format 2
  snapshot at a higher revision under the ordinary activation rules (`config_repository.dart:206-255`);
  D13's same-revision conflict only stops two hosts publishing different bytes for one revision.
  Kind: deliberate gap. Destination: ADR 0045
- **C39:** Install publishes only into destinations on the plugin directory's mount and changes the mode
  only of single-link executables on that mount, refusing in preflight otherwise. Kind: invariant.
  Destination: spec: `specs/plugin-installation/spec.md` → Requirement: Install destinations on one
  mount
- **C40:** Install publishes each staged part with one atomic no-replace rename and never through a
  transient second name such as a hard link, because an interruption would leave a multiply linked
  executable that the next install must refuse. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/plugin/install/install_fs.dart` `InstallFs.publish`
- **C41:** The delivery check requires each batch's answer while the request stream is still open, and
  treats a completion before the host's half-close as a violation, because production keeps one
  `Deliver` stream open and treats its end as a connection failure. Kind: invariant. Destination: spec:
  `specs/plugin-protocol-conformance/spec.md` → Requirement: Delivery answer rules
- **C43:** Install publishes a new lock file only by linking an anonymous, fully prepared `O_TMPFILE`
  file to the lock name without replacing, never by creating the lock name directly and never through a
  named temporary file, because a direct create interrupted under a restrictive mask leaves a lock no
  install can open, and a named temporary file needs a cleanup that can race a live creator. Kind:
  invariant. Destination: doc comment: `correlia_server/lib/src/plugin/install/install_fs.dart`
  `InstallFs.createLock`
- **C44:** Staging recovery trusts a leftover directory only after it showed the server's owner, no
  group or other write and the plugin directory's mount id, and restores a child's owner permissions
  only from such a directory and after the child's own mount check, because an exposed directory lets
  another user swap a name and a restore before the mount check would change a bind-mounted directory
  outside the layout. Kind:
  invariant. Destination: doc comment: `correlia_server/lib/src/plugin/install/install_fs.dart`
  `InstallFs.cleanStaging`
- **C45:** Install reads sources only from files whose every directory from `/`, along the path as
  given and through each link, is owned by root or the server's user and not writable by group or
  others (D15), expanding at most 40 links per source. Kind: invariant. Destination: spec:
  `specs/plugin-installation/spec.md` → Requirements: Install sources (the trust rule) and Source link
  expansion (the 40-link bound)
- **C46:** The supervisor reads a key's pinned plugin name and version in the same query that admits or
  selects it, never in a later lookup, because a separate lookup can fail or find its queued row gone
  after a slot was taken, leaving rows without identity or forcing extra admission rules. Kind:
  rejected alternative. Destination: doc comment:
  `correlia_server/lib/src/plugin/plugin_admission_repository.dart` `PluginAdmissionRepository.next`
- **C47:** The conformance session records frame failures per RPC path and per direction (request or
  answer), because the connector keeps one failure field, and one stream's error must never be reported
  against another. Kind: invariant. Destination: doc comment:
  `correlia_server/test/plugin/conformance/conformance_session.dart` `ConformanceSession.frameFailuresByPath`
- **C48:** Launch of a flat executable checks every directory from the plugin directory down to the
  link's resolved target, not only the final file, because a link into a writable subdirectory lets
  another user replace the target between the check and the start. Kind: invariant. Destination: doc
  comment: `correlia_server/lib/src/plugin/plugin_executable.dart` `verifyPluginExecutable`
- **C49:** Install closes every writable descriptor of a staged executable before publishing it,
  because a launch of a file still open for writing fails with `ETXTBSY` even when its bytes are
  synced. Kind: invariant. Destination: doc comment:
  `correlia_server/lib/src/plugin/install/staging.dart` `InstallStaging.stage`
- **C51:** Install refuses a source whose device and inode match any file found in a leftover staging
  tree or any existing destination executable, before it removes or changes anything other than the
  owner permissions of leftover staging directories, because a bind
  mount made from the layout to an outside path hides the alias from path checks. Kind: invariant.
  Destination: spec: `specs/plugin-installation/spec.md` → Requirement: Install sources
- **C52:** The conformance secret scan reads every raw answer field before sanitising and every output
  chunk before the capture bound discards anything, keeping a tail across chunks and the bound, because
  scanning only retained or sanitised output would miss a secret past the bound or split across writes.
  Kind: invariant. Destination: doc comment:
  `correlia_server/test/plugin/conformance/secret_scanner.dart` `SecretScanner`
- **C53:** The wrong-cookie check passes only a positive exit code outside the reserved 97, 126 and 127,
  and the lifecycle check passes only exit code 0 after stdin close; reserved codes and signal deaths
  fail, because they show a launch failure or a crash, not a plugin that enforced its cookie or watched
  stdin. Kind: invariant. Destination: spec: `specs/plugin-protocol-conformance/spec.md` → Requirements:
  Wrong cookie check (the reserved codes) and Lifecycle checks (exit 0 after stdin close)
- **C54:** A fixture mode that ignores stdin connects to its `LaunchGate` lease socket before it
  becomes uncooperative and exits on the lease's end or on a failed connect, and the gate listens before
  it authorizes and accepts after, because a pidfd only helps a living launcher. Kind: invariant.
  Destination: doc comment: `correlia_server/test/plugin/support/launch_gate.dart` `LaunchGate`
- **C56:** Startup, `verify` and directory-mode conformance read the lockfile without the install lock,
  so they validate the descriptor they opened (type, owner, mode, size, hash) and never require it to
  match an earlier name lookup; only the installer, under its lock, compares the two. Launch never opens
  the lockfile: it validates its opened executable against the pinned checksum (C2). A test holds a reader
  between its lookup and its open, replaces the lockfile atomically with another valid generation,
  releases it and asserts the reader accepts the complete new generation, and with no replacement the
  old one. Kind: invariant. Destination: doc comment: the lockfile library's shared reader,
  `readPluginLockfile`
- **C57:** Every development test that pins and launches a built plugin uses its own private copy: a
  private layout for format 3, a private flat copy for format 2, and never deletes or rewrites a copy
  another run may read; `plugins:build` replaces each flat file by rename, and the development server
  launches from its own private directory, never from `build/plugins/`, even when that directory was
  absent at startup. Kind: invariant. Destination: doc comment: the conformance
  test helper that makes the private layout
- **C58:** The controller shutdown check accepts a lost answer (`UNAVAILABLE` or a closed connection)
  as well as OK, because the stock controller stops its server before answering, and judges the plugin
  by its own exit with stdin still open. The session sends exactly one controller request, and every
  path after it (accepted, refused, lost, or ended by a forced kill) releases through
  `releaseWithoutShutdownForTest()`, which sends no controller RPC. Kind: invariant. Destination: doc
  comment: `PluginLaunchCore.requestControllerShutdownForTest`
- **C62:** Launch checks an executable by path and then starts it by path, so it does not protect
  against another writer running as the server's user who replaces a checked path between the check
  and the start; install never does (C16), and any other same-user writer, such as a future updater,
  must not replace a checked executable path while launches can run. Kind: deliberate gap.
  Destination: ADR 0045
- **C61:** The delivery check never requires every valid event to be acknowledged: a retryable outcome
  passes, because `output-nats` keeps fixed publish limits that a slow runner can reach (D10, D14), and
  the invalid event must still be rejected. Kind: rejected alternative. Destination: spec:
  `specs/plugin-protocol-conformance/spec.md` → Requirement: Health and delivery checks
- **C59:** A launched executable, versioned or flat, is never reached through an install staging
  directory, by name or through a mount inside the plugin directory, and a flat target is never the
  lockfile or the lock file, because the recovery walk removes those trees and install replaces the
  lockfile. Kind: invariant. Destination: spec: `specs/plugin-supervision/spec.md` →
  Requirement: Verified plugin launch
- **C60:** `PluginFixtureSuite` keeps a short scratch root for Unix sockets and a separate trusted 0700
  root for binaries, and `dispose()` removes both, because socket paths have a length limit and
  `CORRELIA_PLUGIN_DIR` must meet D17. Kind: invariant. Destination: doc comment:
  `correlia_server/test/plugin/support/plugin_fixture_suite.dart` `PluginFixtureSuite`
- **C55:** The admission identity projection reads `correlia_queue_snapshot`, never a direct `jsonb`
  cast of the snapshot, because a NUL in opaque plugin config would fail every sweep. Kind: invariant.
  Destination: doc comment: `correlia_server/lib/src/plugin/plugin_admission_repository.dart`
  `PluginAdmissionRepository.next`
- **C42:** Test cleanup signals a plugin child only through a pidfd opened while the child is held at
  the session's launch gate, before the plugin runs, never by PID alone, by a parent check or by reading
  `/proc` after the plugin started; a launch whose pidfd cannot be opened is released to exit by itself
  and signals nothing. Kind: invariant. Destination: doc
  comment: `correlia_server/lib/src/plugin/plugin_host.dart` `PluginLaunchCore.killAndReapForTest`
- **C34:** Credentials a conformance test hands to a child process (the broker token of `natsdev serve`
  and `natsdev stream`) go through the child's environment, never its arguments, because any local user
  can read a process's arguments. Kind: invariant. Destination: doc comment:
  `correlia_server/test/plugin/support/natsdev.dart` `NatsTestServer`
- **C35:** Install checks a source on the descriptor it reads from (`statx` after a no-follow open), and
  hashes and copies only through that descriptor, never by reopening the path, and re-hashes the staged
  copy against the preflight digest before anything is published, because a descriptor pins the file,
  not its contents. A test changes a source's bytes without changing its length at a barrier between
  the preflight and staging, and asserts exit 1 with the lockfile and the layout unchanged.
  Kind: invariant. Destination: doc comment: `correlia_server/lib/src/plugin/install/installer.dart`
  `PluginInstaller.install`
- **C33:** Conformance sessions launch through `PluginLaunchCore` with the production cookie key and
  value (`CORRELIA_PLUGIN=correlia.plugin.v1`), application protocol 1, an environment that does not
  inherit the parent's, and the authenticated AutoMTLS channel, never through a separate harness;
  the wrong-cookie launch differs from a valid one only in the cookie value. Kind: invariant.
  Destination: doc comment: `correlia_server/lib/src/plugin/plugin_host.dart`
  `PluginLaunchCore.forConformanceTesting`
- **C27:** The evaluation image and bundle keep the flat format 2 layout in this change (format and
  flat pin in `tool/evaluation/bundle/ingest.example.yaml:1-17`, executable and checksum in
  `tool/evaluation/build.sh:45-48`); change 2 moves
  them, because it replaces that packaging and would redo the work (S5). Kind: deliberate gap.
  Destination: ADR 0045
- **C14:** Each test run or `plugin:conformance` run installs into its own private layout made for
  it and removed after it, never into a kept or shared one, because entries are immutable, a rebuilt
  binary under the same version would be refused, and a shared layout lets one run replace the
  executable another run already checked. Kind: rejected alternative. Destination: comment: `mise.toml`
  `plugins:build` task
- **C15:** The conformance session never goes through `OutputPluginConnection`, whose deadline caps
  and sanitising hide violations, and shares the host's wire rules through `validateMetadataAnswer`,
  `validateConfigureAnswer`, `validateHealthAnswer` and `validateDeliverAnswer` instead of copying
  them. Kind: rejected alternative. Destination: doc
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
  I->>FS: open / and each path component no-follow; parents owned by root or the server user, none writable by others
  alt unsafe parent or plugin directory
    I-->>Op: exit 1, names the directory, nothing created
  end
  alt no lock file
    I->>FS: openat O_TMPFILE (0600), fchmod 0600, fsync, linkat to the lock name (no replace)
    I->>FS: flock(LOCK_EX | LOCK_NB) on that descriptor
  else lock file exists, or linkat failed with EEXIST
    I->>FS: statx lock name no-follow: regular, one link, owner, no group/other write, same mount; then open O_RDONLY
    I->>FS: flock(LOCK_EX | LOCK_NB)
  end
  alt lock held or lock file unsafe
    I-->>Op: exit 1, names the lock file
  end
  I->>I: walk each source's parents; statx its name no-follow; refuse unsafe parents, non-regular files and aliases of installer files before any open (exit 64); then open it
  I->>FS: preflight (read only): lockfile, hash sources by descriptor, destination checks, one mount id
  alt any check fails, entry differs (D13), or a file holds other bytes or is exposed to another writer
    I-->>Op: exit 1, nothing changed
  end
  I->>FS: walk leftover staging trees (refuse another mount), remove them, mkdirat a new one (0700)
  I->>FS: build missing directories and executables inside it (0700, bounded copy, re-hash), fsync them
  I->>FS: renameat2 RENAME_NOREPLACE each staged part into place (commit boundary)
  I->>FS: fchmod 0700 accepted single-link existing files with another mode
  I->>FS: fsync every entry executable, entry directory and the plugin dir
  alt unchanged or repaired
    I->>FS: remove staging directory
    I-->>Op: exit 0, unchanged or repaired (lockfile untouched)
  else installed
    I->>FS: lockfile in staging dir, 0600, sync, rename, sync plugin dir, remove staging dir
    I-->>Op: exit 0, installed
  end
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
| Staging directory `._correlia-plugins.install-<16 characters>` | The `install` run that created it, under the lock | One run | Removed by its run, or by the next install under the lock | n/a |
| Private test trees `~/.correlia-test-<16 characters>` (conformance layouts, fixture binaries, flat copies, scratch checkouts) | The creating test or task (`setUpAll`, `PluginFixtureSuite`, `privateFlatPluginCopy` callers, build, `run` and demo tests, `plugin:conformance`) | One test or run | Creator removes it, including after failed setup. A killed run leaves its tree for manual removal | n/a, disposable |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| `install` | Before the lockfile rename: a staging directory or executables no entry names remain | Repeat the same install; it removes the staging directory and adopts matching bytes | yes | The operator, from the exit code |
| `install` after a machine crash | A rename not yet synced can be lost | The next install of that entry, whatever its outcome, syncs every directory on the entry's paths before any new lockfile, and the plugin directory (D7 steps 7 and 8) | yes | The operator, from `verify` |
| Lockfile on disk | Malformed or unsafe | Startup fails with a config error naming it; the active snapshot is unchanged | n/a | The operator, at startup |
| Installed binary | Bytes changed, missing or unsafe | Its outputs do not launch; work stays queued; the operator stops the outputs that use a changed or group- or other-writable file, removes it, and `install` of the same entry writes it again | yes | Background report log line, `plugin_executable_rejected` with plugin and version in status, `verify` |
| Publication | Version not installed for this platform | Activation fails with a field error on `version`; the old snapshot stays | yes, after install | The operator, at startup |
| Publication across hosts | Lockfiles differ in an entry the config references | The second publisher fails with the activation conflict or `snapshot_mismatch` (D13); unreferenced differences change nothing | yes, after copying the shared lockfile | The operator, at that host's startup |
| Background report | Process shuts down mid-hash | Starts no entry after `_stopping`; the supervisor's stop awaits the current one; nothing is written | n/a | nobody needs to |
| Conformance suite | A plugin hangs | The hang guard ends the check; the suite stops the process and awaits its exit | yes | CI, with the failed rule |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Private test trees in the home directory | One set per live test process. No bound after kills | Killed runs can leave all fixture binaries and scratch builds | none | Disk use grows with killed runs until a developer removes the abandoned trees as described in the development runbook |
| Lockfile size | 64 KiB, 256 entries, 2 platforms each | Malformed; install refuses to add past it | none | 256 entries is far above the one first-party plugin and a few third-party ones per install |
| Executable size | 256 MiB | `unsafe` in verify and the report; launch rejected; install refuses | none | Hashing is streamed; 256 MiB hashes in seconds |
| Installed versions on disk | Referenced versions: at most 256 entries. Unreferenced version directories: no bound; an install interrupted after step 7 publishes a version directory that no lockfile entry names, and only an install of that same entry adopts it, so repeated interrupted installs of distinct versions add directories without limit | Old and orphaned versions stay until the operator removes them by hand (C4); verify lists each `unreferenced` version directory | none | Disk use grows with kept and orphaned versions; verify streams the `_installed` scan one directory at a time and prints each `unreferenced` name as it finds it, keeping only the lockfile's entries and a count in memory |
| Startup lockfile read | One read of at most 64 KiB | n/a | none | n/a |
| Background report | One entry at a time, at most 256 entries of at most 256 MiB | n/a | none; stops between entries at shutdown | Runs after startup and does not delay intake |
| Launch verification | One streamed hash per launching instance, at most the instance limit (16, ADR 0025 D7) at once, since `_launch` is tracked, not awaited (`plugin_supervisor.dart:222-258`); a versioned executable stops at 256 MiB, a flat format 2 file keeps today's uncapped stream (`plugin_executable.dart:41-44`) | Versioned: launch rejected | Shutdown waits for every tracked launch, as today | 16 concurrent 256 MiB hashes read 4 GiB at startup; the background report is a single reader, one entry at a time, and yields between entries |
| Conformance output capture | 1 MiB of stdout and 1 MiB of stderr per session, across pipes and forwarded stdio | Check fails with `output over bound`; further bytes discarded | Profile deadlines (D10) | n/a, test-only |
| Install staging directory | One per run, holding one staged file per platform and one new lockfile | Removed by the run itself, or by the next install under the lock (D7 step 5) | none | n/a |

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
  definition. A different entry for an existing version cannot come from `install` (D13). Published
  definitions are immutable: intents already pinned to one keep its checksum (C2). The installer's
  write-once rule is a separate policy, and a hand edit bypasses it: a canonical hand-edited checksum
  for an existing version can enter a new definition when the next snapshot at a higher revision
  passes activation (`config_repository.dart:206-255`), and new intents then launch the new bytes under
  the same name and version. The operator guide says so: hand edits are unsupported (C4), and recovery
  is reinstalling a new version, never editing the lockfile.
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
  stops startup with an error naming the file, and `verify` shows it; a canonical edit of an existing
  version's checksum can reach new intents through a new definition, which the operator guide states.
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
  and D13, with C4, C7, C9, C11, C12, C13, C24, C27, C32, C38 and C62. It supersedes none; ADR 0020's distribution line stays in
  force and this ADR fills it in.
