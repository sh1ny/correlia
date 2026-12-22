# Linux candidate images

This directory builds and checks one Correlia image for Linux x86-64 and one for Linux arm64. They are candidates for testing. Nothing here publishes an image, and the [evaluation bundle](../evaluation/bundle/README.md) does not use them.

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

## Limits

- The console calls `http://127.0.0.1:18080/`. It works only from the machine that runs the server.
- The server runs in development mode. Do not use a candidate in production.
- An arm64 image must be built and tested on an arm64 machine. An emulator does not count as a test.

## Test

```console
python3 tool/packaging/test/image_inputs.py
```

The first tests take seconds and use tiny broken inputs. The last ones build everything in a separate clone with private test values in it, which takes several minutes.
