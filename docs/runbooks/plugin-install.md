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

## Repair a missing or wrong executable

For a missing executable, repeat the install with the original files. If owner read permission is
missing, restore it so the installer can check the bytes. The installer refuses a file with different
bytes, an unexpected owner, multiple hard links or group or other write access. Narrowing permissions
cannot revoke a writer's open descriptor. Stop every output using that executable before removing it,
then reinstall the original entry. Alternatively, install a new version and move the outputs to it.
