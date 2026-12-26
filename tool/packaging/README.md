# Linux candidate images

This directory builds and checks one Correlia image for Linux x86-64 and one for Linux arm64. The [Compose bundle](../evaluation/bundle/README.md) uses the same image. Nothing here pushes an image to a registry or a release.

## Pack a source release

```console
mise run package:build -- /tmp/correlia-release
```

This packs the current commit as `correlia-<version>-source.tar.gz` and writes `SHA256SUMS` beside it. Name another commit as the second argument. Local edits and untracked files are never packed. The archive leaves out the paths marked `export-ignore` in `.gitattributes`.

`VERSION` names the product version. A new version also needs reviewed notes in `changes/<version>.md` and the same default image tag in `../evaluation/bundle/compose.yaml`. Packing fails if they do not match.

## Build the inputs

Run this on Linux x86-64 with the toolchain from `mise.toml` and Docker with Buildx:

```console
mise run package:candidate -- build/packaging/candidate.tar
```

The command builds the server, the `correlia-plugins` command, the `output-nats` plugin and a test helper for both CPUs. The web console, migrations and schema are shared. It writes one tar archive and refuses to replace an existing one.

Only files that Git tracks take part in the build. Commit or `git add` a new file before you expect to see it in the archive. Ignored and untracked files, such as `passwords.yaml`, are left out.

`check.py` then rejects the inputs if a file is missing or was built for the wrong CPU.

## The plugin tree

`plugins.Dockerfile` installs `output-nats` for both CPUs with one `correlia-plugins install` call. Both images get the same tree and the same lockfile, so a config that names a version works on either CPU.

An installed version never changes its bytes. If a change gives the plugin different bytes, raise `plugins/output-nats/VERSION` before you ship it, and set the same version in `../evaluation/bundle/ingest.example.yaml`. A new Go toolchain or dependency also changes the bytes. Correlia refuses to run an installed version whose checksum differs from the published one.

## Build and check one image

On an x86-64 or arm64 machine, this builds the image for that machine's CPU, checks it and loads it into the local Docker:

```console
bash tool/packaging/image.sh build/packaging/candidate.tar correlia-candidate:local
```

You need Docker Engine 28.3.3 or newer with the containerd image store. The check runs before the image is loaded. It requires one image manifest for the right CPU, compares every file under `/opt/correlia` with the staged file, checks owners and modes, and reads every layer.

## Assemble the Compose bundle

`mise run package:build` builds the inputs, the image for this machine's CPU and the bundle in `build/evaluation/bundle`. To use inputs you already have, name an output folder and the archive:

```console
mise run package:build -- build/evaluation/bundle build/packaging/candidate.tar
```

The bundle holds the shipped files, the image archive and the image name. The image stays loaded in the local Docker.

## What the image needs at run time

The server and the plugin run as user and group `10001`. The bundle's `compose.yaml` is a working example. It starts the container with an init process, no capabilities, `no-new-privileges` and a read-only root.

| Path | Mount | Contents |
|---|---|---|
| `/run/correlia` | read-only | `passwords.yaml`, plus the secrets and storage key that the `CORRELIA_*` variables name. User `10001` must own the secrets and the storage key, and no one else may read them. |
| `/tmp` | private tmpfs, `mode=1777,nosuid,nodev,noexec` | A scratch directory for each plugin start. Delivery fails without it. |

The image does not choose a run mode. It contains `config/production.yaml` only, so pass `--mode production`, as the bundle does. `passwords.yaml` needs a `production:` section. [Production on one machine](../../docs/sign-in.md#production-on-one-machine) lists the private values, the mail settings and the address to open.

## The listening address

In production mode the server listens on `127.0.0.1` only, with the API on port 18080 and the console and webhooks on port 18082. Leave `CORRELIA_LISTEN_ADDRESS` unset to keep that.

The only other accepted value is `0.0.0.0`. It is for a container whose ports Docker publishes on the host's `127.0.0.1` only, as in the bundle. **Never use it for a server that runs directly on a host.** It would let other machines reach the server without HTTPS or a network check ([ADR 0049](../../docs/adr/0049-local-production-listeners.md)). Open it to them [over HTTPS](../../docs/sign-in.md#https-for-other-computers) instead. Other run modes ignore the setting.

## Limits

- The console calls `http://127.0.0.1:18080/`, so on its own it works only from the machine that runs the server. The [HTTPS site](../evaluation/bundle/nginx.conf.example) answers the console's `config.json` with its own address instead.
- A candidate is for testing. We do not publish images yet.
- An arm64 image must be built and tested on an arm64 machine. An emulator does not count as a test.

## Test

```console
python3 tool/packaging/test/image_inputs.py
mise run package:candidate:check -- build/packaging/candidate.tar
```

The first command checks the build. It starts with tiny broken inputs, then builds everything in a separate clone with private test values in it. Expect a few minutes.

The second command assembles the Compose bundle for this machine's CPU and runs it twice, each time under its own project name. The first run uses the bundle as shipped. It requires that the server listens on every address in its container and that Docker publishes only `127.0.0.1:18080` and `127.0.0.1:18082`. The second run removes the published ports and the listen address, and requires that the server listens on `127.0.0.1` only. Both runs claim the first admin, sign in with a mailed code, send an alert and read the event and incident back from the stream. A third stack proves that the server does not start when another user owns the storage key. Ports 18080 and 18082 must be free.

Both commands remove their containers, volumes and images. If you interrupt the second one, find its project name and remove only that project:

```console
docker compose ls --all --filter name=correlia-candidate
docker compose --project-name <name> down --volumes
docker image ls correlia
```

Then remove the image of that run by its tag, and its folder `/tmp/correlia-candidate-*`.

## CI

`evaluation-build.yml` runs the first command once on x86-64 and passes the checked archive to three jobs in the same run. One assembles the bundle that both Docker Engine jobs test. `linux-image-amd64` runs the second command on `ubuntu-24.04`, and `linux-image-arm64` runs it on `ubuntu-24.04-arm`. `Linux verification` fails if either job fails, is skipped or cancelled, or does not report its check as successful. The jobs have read-only access, use no secrets and push nothing to a registry or a release.

The repository is public, so any signed-in GitHub user can download the checked archive from the run. It holds the full runtime for both CPUs and no secrets. GitHub deletes it after one day. To run a native job again later, run the whole workflow again.
