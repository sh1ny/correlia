# Linux image

This directory builds and checks the Correlia image for Linux x86-64 and Linux arm64. The [Compose bundle](../evaluation/bundle/README.md) builds it on the machine that runs it. We publish source only, so nothing here pushes, uploads or saves an image.

## Pack a source release

```console
mise run package:build -- /tmp/correlia-release
```

This packs the current commit as `correlia-<version>-source.tar.gz` and writes `SHA256SUMS` beside it. Name another commit as the second argument. Local edits and untracked files are never packed. The archive leaves out the paths marked `export-ignore` in `.gitattributes`.

`VERSION` names the product version. A new version also needs reviewed notes in `changes/<version>.md` and the same default image tag in `../evaluation/bundle/compose.yaml`. Packing fails if they do not match.

## Build the image

```console
cd tool/evaluation/bundle
docker compose build correlia
```

You need Docker with Compose. The build fetches Flutter, Dart and Go itself, so the machine needs none of them. It builds the server, the `correlia-plugins` command, the console and a test helper for the machine's own CPU. Set `CORRELIA_IMAGE=correlia:<tag>` to give a test build its own tag. Do not save that setting in an installation's `.env`.

The [systemd install](../../docs/systemd.md) builds the target `native` of the same Dockerfile. It exports the installed files as a folder and makes no image.

`Dockerfile.dockerignore` starts by leaving everything out and then names each kind of file that the build reads. If the build needs a new kind of file, add it there. Never add a whole folder that can hold private files.

The build stops if `pubspec.lock` would change. The base images and the Flutter commit are pinned. Debian package updates are not, so two builds of the same source can differ.

A build without any cache, measured on 2026-12-26:

| Machine | Time | Extra memory at the peak | Extra disk | Download | Image |
|---|---|---|---|---|---|
| x86-64, 6 cores, 15 GB of memory, base images already there | 126 s | 2.1 GiB | 3.2 GB | 594 MiB | 315 MB |
| x86-64, GitHub `ubuntu-24.04` runner, base images included | 98 to 161 s | 2.6 to 3.6 GiB | 3.9 GiB | 0.9 GiB | 215 MB |
| arm64, GitHub `ubuntu-24.04-arm` runner, base images included | 107 to 114 s | 2.7 to 3.7 GiB | 3.9 GiB | 0.9 GiB | 236 MB |

The first machine's Docker also counts the compressed layers in the image size. Docker keeps most of the disk space as build cache. `docker system df` shows it.

## The plugin tree

The build makes `output-nats` for both CPUs and compares both files with `plugins/output-nats/SHA256SUMS`. It installs them with one `correlia-plugins install` call. Images for either CPU get the same files and the same lockfile, so a config that names a version works on both.

An installed version never changes its bytes. If a change gives the plugin different bytes, the build prints the new checksums and stops. Then raise `plugins/output-nats/VERSION`, put the new checksums in `SHA256SUMS`, set the same version in `../evaluation/bundle/ingest.example.yaml` and tell operators in the release notes to finish queued work before they update. A new Go toolchain or dependency also changes the bytes. Correlia refuses to run an installed version whose checksum differs from the published one.

## Check an image

```console
python3 tool/packaging/check.py correlia:<tag>
```

It checks that every program was built for the right CPU, that the plugins match the reviewed checksums, and that owners and modes are right. It then searches the saved image for the test values that `image_inputs.py` plants, including files that a later layer deleted.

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
- We do not publish images.
- An arm64 image must be built and tested on an arm64 machine. An emulator does not count as a test.

## Test

Both tests take the folder of an extracted source release:

```console
mise run package:build -- /tmp/correlia-release
mkdir /tmp/correlia-source
tar -xzf /tmp/correlia-release/correlia-*-source.tar.gz -C /tmp/correlia-source --strip-components=1
python3 tool/packaging/test/image_inputs.py /tmp/correlia-source
python3 tool/packaging/test/native_image.py /tmp/correlia-source
```

The first test builds in a copy of the folder with private test values in it. It requires that none of them reaches the build or the image, and that a changed lockfile or plugin checksum stops the build.

The second test builds the image and runs the Compose bundle twice, each time under its own project name. The first run uses the bundle as shipped. It requires that the server listens on every address in its container and that Docker publishes only `127.0.0.1:18080` and `127.0.0.1:18082`. The second run removes the published ports and the listen address, and requires that the server listens on `127.0.0.1` only. Both runs claim the first admin, sign in with a mailed code, send an alert and read the event and incident back from the stream. A third stack proves that the server does not start when another user owns the storage key. Ports 18080 and 18082 must be free.

Both tests remove their containers, volumes and images. The build cache stays. If you interrupt the second one, find its project name and remove only that project:

```console
docker compose ls --all --filter name=correlia-native
docker compose --project-name <name> down --volumes
docker image ls correlia
```

Then remove the image of that run by its tag, and its folder `/tmp/correlia-native-*`.

## CI

`evaluation-build.yml` packs the commit once and passes `correlia-<version>-source.tar.gz` and `SHA256SUMS` to three jobs of the same run. Each job checks the sum, unpacks the archive outside Git and builds the image itself:

| Job | Runner | Docker Engine | What it proves |
|---|---|---|---|
| `packaging-x64-engine-29-6` | `ubuntu-24.04` | 29.6.0 | The image check and the Compose bundle |
| `packaging-x64-engine-29-10` | `ubuntu-22.04` | 29.10.2 | The Compose bundle and the exported native folder, both built on a kernel older than 6.10. Move it back to `ubuntu-24.04` before 23 March 2027 |
| `packaging-arm64` | `ubuntu-24.04-arm` | 29.6.0 | The image check |

Overlayfs lacks `O_TMPFILE` before Linux 6.10. Debian 12 and RHEL 9 have such kernels, and so does the `ubuntu-22.04` runner. GitHub [retires that runner](https://github.com/actions/runner-images/issues/14254) on 17 April 2027. Before that, its jobs fail on purpose on 23 and 30 March and 6 and 13 April 2027, from 14:00 UTC until midnight. After the move back, only the [Debian 12 builds before each release](../../docs/releases.md#publish) test an older kernel. A runner's kernel can change, so read it in the job's log.

The image check is the two Python tests above. `Linux verification` needs a separate result for each proof, so it also fails when a job is skipped or cancelled. The summary of each job shows how long the build took and how much memory and disk it used.

Only the two source files pass between jobs, and GitHub deletes them after one day. No job uploads, caches or pushes a compiled server. The jobs have read-only access and use no secrets. [Publish a release](../../docs/releases.md) describes the one job that can write.
