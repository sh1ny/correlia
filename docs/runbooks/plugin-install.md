# Install a plugin

Run `correlia-plugins` as the account that runs Correlia. Build the command from the repository root:

```sh
(cd correlia_server && mise exec -- dart build cli --target=bin/correlia_plugins.dart)
```

Install the resulting `bundle/bin/correlia_plugins` as `correlia-plugins` on your `PATH`.

## Choose trusted directories

Create a private plugin directory owned by the server account, for example `/srv/correlia/plugins`
with mode `0700`. Every parent from `/` down must belong to root or that account. None may allow
writes by group or others. A sticky directory such as `/tmp` fails this check. Use a real path,
not a symbolic link. Keep the installed directories and files on the plugin directory's mount.

Use trusted sources. Copy the binaries to a directory the server account controls before installing.
Each source file and every directory on its path must belong to root or the server account, with no
group or other write access. This includes the directories containing symbolic links and each link's
target path. Keep sources outside `_installed` and the installer's staging directories.

## Install an entry

Supply all platforms for a version in one command. `--dir` defaults to `CORRELIA_PLUGIN_DIR`.

```sh
export CORRELIA_PLUGIN_DIR=/srv/correlia/plugins
correlia-plugins install --name output-nats --version 1.0.0 \
  --platform linux_amd64=/srv/correlia/releases/amd64/output-nats \
  --platform linux_arm64=/srv/correlia/releases/arm64/output-nats
```

The command writes `_installed/<name>/<version>/<platform>/<name>` at mode `0700`. It prints
`installed` when it adds an entry to `_correlia-plugins.lock.json`, `unchanged` when the entry and
files already match, or `repaired` when it restores missing files or corrects their modes. All three
exit with code 0. Exit 64 means an invalid argument or source. Exit 1 means a refusal or an operation
failed. If another install holds `.correlia-plugins.lock`, wait for it to finish. Never delete that
lock file. After an interruption repeat the command. The installer checks the layout before removing
leftover staging directories.

## Verify installed plugins

Run `correlia-plugins verify --dir /srv/correlia/plugins` on each host. You can omit `--dir`
when `CORRELIA_PLUGIN_DIR` is set. Verify never changes the layout. It checks each lockfile entry
for the host platform and skips other platforms.

- `ok`: the executable passed the filesystem checks and its bytes match the lockfile.
- `mismatch`: the bytes differ. Stop the affected outputs and investigate before reinstalling.
- `missing`: a directory or executable is absent.
- `unsafe`: verify could not safely read the executable. Check its path, ownership, permissions and size.
- `unreferenced`: no entry names this version directory. This alone does not fail verification.
  Check for interrupted installs and queued work before removing any files.

Exit 0 means all applicable entries passed. A missing, unsafe or malformed lockfile stops the check
before it examines any executable and returns 1, as does a failed entry check.
## Use one lockfile across hosts

Copy the same lockfile unchanged to every host that runs plugins or publishes configuration,
including API-only publishers. Keep it owned by the server account at mode `0600`. Use the same
platform set and binaries everywhere. A new build or an additional platform needs a new version.
Hand edits are unsupported. Even a canonical edit that changes a checksum can make new delivery
intents trust different bytes. Queued work still uses its original checksum, so retain older versions.

## Publish format 3 outputs

Upgrade every role, including API-only publishers, to a release that reads format 3 **before**
publishing the first format 3 config. Do not downgrade any role below that release while you can
still replay format 3 work. Keep `CORRELIA_PLUGIN_DIR` set on every role. API-only hosts need
the lockfile but not the executables.

Set `format_version: 3` and replace each plugin output's `sha256` with its installed `version`.
Keep the rest of the format 2 configuration. For example:

```yaml
outputs:
  - id: 22222222-2222-4222-8222-222222222222
    kind: plugin
    plugin: output-nats
    version: 1.0.0
    config:
      server: nats://127.0.0.1:4222
      stream: CORRELIA_EVENTS
    secret_refs: {}
```

Publication pins all platform checksums for that version. A missing version or missing host
platform prevents activation. If two publishers disagree on the checksums at the same revision,
restore the shared lockfile before restarting the second host. A malformed or unsafe lockfile
also stops workers with format 2 plugin outputs. A checksum mismatch on disk does not prevent
startup.

## Diagnose a refused launch

A worker verifies each executable immediately before launch against the checksum pinned to the
queued work. Changing the lockfile does not change that pin. The worker refuses a missing or
mismatched file, a missing platform checksum, an unsafe owner or mode, a writable parent, or a
mount inside the plugin directory. An installed file cannot be larger than 256 MiB or reached
through symbolic links. A flat file may link inside the directory, but never into staging or to
either lock file.

Look for `plugin_executable_rejected` in the worker log. It names the output, plugin, version
when pinned, and the failed check. The worker leaves the work queued and backs off without making
a delivery attempt. While disconnected, the status row shows the pinned name and version, or just
the name for a flat file. While connected it shows the plugin's reported name and version. A
difference between the reported and installed versions does not by itself stop launch.

## Repair a missing or wrong executable

For a missing executable, repeat the install with the original files. If owner read permission is
missing, restore it so the installer can check the bytes. The installer refuses a file with different
bytes, an unexpected owner, multiple hard links or group or other write access. Narrowing permissions
cannot revoke a writer's open descriptor. Stop every output using that executable before removing it,
then reinstall the original entry. Alternatively, install a new version and move the outputs to it.

## Check the plugin protocol in a development checkout

Run `mise run plugins:build` to build `output-nats` and the local JetStream test broker. Then run:

```sh
mise run plugin:conformance
```

The task installs `build/plugins/output-nats` in a private directory for this run, using the
version in `plugins/output-nats/VERSION`. It removes the directory even if a check fails.

To check an installed executable against the same NATS profile, supply its absolute directory,
name and version. The task reads the installed lockfile and leaves the directory alone. It does
not compare the installed version with the checkout's `VERSION`.

```sh
mise run plugin:conformance -- --dir /srv/correlia/plugins --name output-nats --version 1.0.0
```

Use only trusted executables. The suite starts the plugin with a local test broker, not your
production broker. It exits nonzero on failure. A missing or mismatched entry stops the run before
launch. A protocol failure names the check and the rule, for example `lifecycle: no exit after
stdin close`. A failed identification check can mean you rebuilt a different version.

### Remove an abandoned test directory

A killed run can leave `~/.correlia-test-` directories with a 16-character suffix. The default
task prints the exact path after `Private layout:`. Match that path to the stopped run and check
its owner and contents. Wait until all tests, builds and conformance commands under your account
have stopped, including their child processes. If you cannot confirm that a directory is unused,
leave it alone. Remove only the confirmed directory by its full name. Never delete all matches
with a wildcard.
