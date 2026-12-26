# Both builds pass on Debian 12 with the fix

Built on 2026-12-26 in a throwaway Debian 12 virtual machine. The machine ran in an ordinary container that got `/dev/kvm` and nothing else.

| | |
|---|---|
| Source | `065f0e7b` plus the plan commits and this change, packed with `tool/evaluation/build.sh`, as CI does |
| `correlia-0.1.0-source.tar.gz` | `bd6cc0bab6e209457aff0bc35f55d6dd40995e54c48ab9b4333747b554aef4d1` |
| `tool/packaging/Dockerfile` in it, Git blob | `fa133bcf04f6aa31ade629155c2043609fdfcd18` |
| Kernel and storage driver | `6.1.0-59-cloud-amd64`, `overlayfs` |
| Versions | Docker Engine 29.10.2, Buildx 0.39.1, Compose 5.8.1 |

After packing, only one sentence in `docs/releases.md` and the plan files changed. The Dockerfile, the installer and the plugin files are the same.

## Commands and results

Both builds ran in one fresh folder from the archive, one after the other. The Compose build ran twice. The first one reused every layer that the native build had made, so the second one ran with `--no-cache`.

| Command | Result |
|---|---|
| `docker build -f tool/packaging/Dockerfile --target native --output type=local,dest=../correlia-native .` | exit 0 after 171 s |
| `python3 tool/packaging/test/systemd_install.py <source> Export` | 2 tests, OK |
| `docker compose -f tool/evaluation/bundle/compose.yaml build --no-cache correlia` | exit 0 after 225 s |
| `python3 tool/packaging/check.py <image>` | `passed for linux/amd64` |
| `docker run --rm --read-only --entrypoint /opt/correlia/bin/correlia-plugins <image> verify` | `ok output-nats 1.0.0 linux_amd64` |

The changed step ran in both builds, before the installer:

```text
RUN install -d -o 10001 -g 10001 -m 0700 plugins     && install -o 10001 -g 10001 -m 0600 /dev/null plugins/.correlia-plugins.lock
```

## Plugin folder

`verify` ran as user and group 10001. In the image every file belongs to 10001:10001. The native folder has the same modes and sizes, and belongs to the user who built it.

| Path in `plugins/` | Mode | Bytes |
|---|---|---|
| The folder and every folder in it | 700 | |
| `.correlia-plugins.lock` | 600 | 0 |
| `_correlia-plugins.lock.json` | 600 | 296 |
| `_installed/output-nats/1.0.0/linux_amd64/output-nats` | 700 | 22867974 |
| `_installed/output-nats/1.0.0/linux_arm64/output-nats` | 700 | 21441380 |

Both programs in the native folder match `plugins/output-nats/SHA256SUMS`:

```text
1965058e14168f3429e0a103114f3fa766898d52d2e76ec0958276fd3be90335  linux_amd64/output-nats
0adcf6fa4b7b1145f418869ead846d5b75d61b35a53eb0dd6ec13aab6bf3fc14  linux_arm64/output-nats
```
