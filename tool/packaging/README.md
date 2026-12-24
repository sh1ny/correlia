# Linux candidate images

This directory builds and checks one Correlia image for Linux x86-64 and one for Linux arm64. They are candidates for testing. Nothing here pushes an image to a registry or a release, and the [evaluation bundle](../evaluation/bundle/README.md) does not use them.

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

An installed version never changes its bytes. If a change gives the plugin different bytes, raise `plugins/output-nats/VERSION` before you ship it, and set the same version in `test/ingest.yaml`. A new Go toolchain or dependency also changes the bytes. Correlia refuses to run an installed version whose checksum differs from the published one.

## Build and check one image

On an x86-64 or arm64 machine, this builds the image for that machine's CPU, checks it and loads it into the local Docker:

```console
bash tool/packaging/image.sh build/packaging/candidate.tar correlia-candidate:local
```

Docker must use the containerd image store. The check runs before the image is loaded. It requires one image manifest for the right CPU, compares every file under `/opt/correlia` with the staged file, checks owners and modes, and reads every layer.

## What the image needs at run time

The server and the plugin run as user and group `10001`. `test/compose.yaml` is a working example. It starts the container with an init process, no capabilities, `no-new-privileges` and a read-only root.

| Path | Mount | Contents |
|---|---|---|
| `/run/correlia` | read-only | `passwords.yaml`, plus the config, secrets and storage key that the `CORRELIA_*` variables name. User `10001` must own the secrets and the storage key, and no one else may read them. |
| `/tmp` | private tmpfs, `mode=1777,nosuid,nodev,noexec` | A scratch directory for each plugin start. Delivery fails without it. |

The image does not choose a run mode. It contains `config/production.yaml` only, so pass `--mode production`, as the test does. `passwords.yaml` needs a `production:` section. [Production on one machine](../../docs/sign-in.md#production-on-one-machine) lists the private values, the mail settings and the address to open.

## The listening address

In production mode the server listens on `127.0.0.1` only, with the API on port 18080 and the console and webhooks on port 18082. Leave `CORRELIA_LISTEN_ADDRESS` unset to keep that.

The only other accepted value is `0.0.0.0`. It is for a container on its own private network whose ports are published on the host's `127.0.0.1`. **Never use it for a server that runs directly on a host.** It would let other machines reach the sign-in, which is not ready for that ([ADR 0049](../../docs/adr/0049-local-production-listeners.md)). Other run modes ignore the setting.

## Limits

- The console calls `http://127.0.0.1:18080/`. It works only from the machine that runs the server.
- A candidate is for testing. Run it in production mode with test data only. There is no supported install yet.
- An arm64 image must be built and tested on an arm64 machine. An emulator does not count as a test.

## Test

```console
python3 tool/packaging/test/image_inputs.py
mise run package:candidate:check -- build/packaging/candidate.tar
```

The first command checks the build. It starts with tiny broken inputs, then builds everything in a separate clone with private test values in it. Expect a few minutes.

The second command builds the image for this machine's CPU and runs it with PostgreSQL 16, JetStream and a mailbox. These services share one private network that has only its own loopback address. The test runs in production mode. It requires that the server listens on `127.0.0.1` only. It claims the first admin, signs in with a mailed code, sends an alert and reads the event and incident back from the stream. A second stack proves that the server does not start when another user owns the storage key. Expect about a minute.

Both commands remove their containers, volumes and images. If you interrupt the second one, find its project name and remove only that project:

```console
docker compose ls --all --filter name=correlia-candidate
docker compose --project-name <name> down --volumes
docker image ls correlia-candidate
```

Then remove the listed `correlia-candidate` image by its tag.

## CI

`evaluation-build.yml` runs the first command once on x86-64 and passes the checked archive to two jobs in the same run. `linux-image-amd64` runs the second command on `ubuntu-24.04`, and `linux-image-arm64` runs it on `ubuntu-24.04-arm`. `Linux verification` fails if either job fails, is skipped or cancelled, or does not report its check as successful. The jobs have read-only access, use no secrets and push nothing to a registry or a release.

The repository is public, so any signed-in GitHub user can download the checked archive from the run. It holds the full runtime for both CPUs and no secrets. GitHub deletes it after one day. To run a native job again later, run the whole workflow again.
