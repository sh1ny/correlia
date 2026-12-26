# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Compose and the native exporter share the plugin build, `tool/packaging/Dockerfile:67-89`. |
| T2 State | No | The same empty file already ships, `tool/packaging/check.py:102-121`. |
| T3 Concurrency | No | The preparation precedes the only install. No new worker, retry or lock. |
| T4 Boundaries | Yes | The hosted job selects a different Ubuntu package repository, `tool/evaluation/install-ci-docker.sh:13-26`. |
| T5 Volume | No | One empty file, two fixed binaries, no input growth. |
| T6 Risk | Yes | The installer depends on trusted ownership and a stable lock inode, `correlia_server/lib/src/plugin/install/install_lock.dart:15-54`. |

TIER: FULL

## Context

The coordinator runs the independent Opus 5.6 design review, at most two rounds. No review or implementation approval is implied by the task list.

Paths below use `P = tool/packaging`, `I = correlia_server/lib/src/plugin/install`, `B = tool/evaluation/bundle`, `W = .github/workflows` and `F = correlia_flutter`.

`I/install_lock.dart:29-54` calls `createLock` only for an absent `.correlia-plugins.lock`. That path opens an unnamed inode, sets 0600, syncs and links it (`I/install_fs.dart:135-148,291-298,362-377`). [#180](https://github.com/sh1ny/correlia/issues/180) reports errno 95 at this step. For an existing lock the installer checks ownership, mount, mode, type, link count and opened identity, then takes the same nonblocking flock. The checksum file is a different file that only the installer publishes (`I/installer.dart:54-78`).

Compose has no live plugin install path. Its plugin tree already has the lock. The service root is read-only and no writable volume covers it (`B/compose.yaml:65-95`, `P/Dockerfile:85-92`). Even an attempted new install cannot publish there. Operators rebuild the image and switch releases after draining work for a retiring version (`B/README.md:296-311`). Only that build hits #180. A custom writable, empty overlay directory on an affected kernel would still fail. Do not change that policy or suggest changing mounts.

## Decisions

### D1: Prepare the empty lock alongside the directory

- **Choice:** In `P/Dockerfile:68`, use the existing coreutils `install` to create the private directory and then `install -o 10001 -g 10001 -m 0600 /dev/null plugins/.correlia-plugins.lock`. Do this only in the fresh `plugins` stage, before `USER`, never against a mounted or existing installation. Keep the two platform inputs, checksums, non-root install and verify commands intact. Explain the missing-lock branch in a short comment.
- **Rejected:** [BuildKit tmpfs](https://docs.docker.com/reference/dockerfile/#run---mounttypetmpfs) would work with extra preparation. Docker documents target and size, not owner or mode. A default 1777 ancestor fails `I/layout.dart:20-35,50-78` even with the sticky bit. A private mount would need permissions set before dropping privileges, then a same-step copy including dotfiles and verification of the copy. Neither that copy nor an installer fallback is needed.
- **Reversal cost:** low, one build instruction.
- **Important:** no, the published layout, lock acquisition and installer contract stay the same.
- **Chosen by:** agent

### D2: Move the Compose-only job

- **Choice:** Move `packaging-x64-engine-29-10` to `ubuntu-22.04` now. Keep both native/systemd jobs on 24.04 (`W/ci.yml:199-230`, ADR 0056). Keep the exact Engine and Compose pairs, source download and success checks. Log `uname -r` alongside `docker info --format '{{.Driver}}'`. After the Compose build, run `python3 tool/packaging/test/systemd_install.py "$RUNNER_TEMP/source" Export` on this job only. It builds the native target from the same cached stages and checks the moved folder without installing a service (`P/test/systemd_install.py:52-100`).
- **Rejected:** A separate guest job duplicates the build. Relying on release checks alone now would miss regressions before merge.
- **Reversal cost:** low, restore the runner label and its test expectation.
- **Important:** yes, binds future release checks.
- **Chosen by:** user, option A as relayed by the coordinator.

Record [GitHub's retirement schedule](https://github.com/actions/runner-images/issues/14254) in the runner table in `P/README.md`. GitHub will fail 22.04 jobs from 14:00 UTC until midnight on 23 and 30 March and 6 and 13 April 2027. It retires the image on 17 April 2027. Move this job back to 24.04 **before 23 March 2027** in a later change. After that, the Debian check below supplies the old-kernel proof.

The [runner list](https://github.com/actions/runner-images#available-images) on 2026-12-26 reports x64 [22.04](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2204-Readme.md) image `20261213.390.1` with `6.8.0-1077-azure`. [24.04](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2404-Readme.md) and [26.04](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2604-Readme.md) report 7.0. No new job or cold build. The existing job took 16 min 20 s in [run 52002619320](https://github.com/sh1ny/correlia/actions/runs/52002619320). Estimate less than one additional runner minute for the cached export, not measured. The manual check costs zero runner minutes.

Use `VERSION_CODENAME` and `VERSION_ID` from `/etc/os-release` for the apt suite and package suffix instead of hard-coded Noble values. [Docker's Jammy index](https://download.docker.com/linux/ubuntu/dists/jammy/stable/binary-amd64/Packages.gz) lists `5:29.10.2-1~ubuntu.22.04~jammy` for engine and CLI and `5.8.1-1~ubuntu.22.04~jammy` for Compose. Preserve the hosted-only guard and version checks. For the Chrome step (`W/packaging-verify.yml:88-91`), set the existing sysctl only where its `/proc/sys` entry exists. Do not ignore a failed write.

`remote_https_only` uses the runner's `python3` for the WebSocket probe (`tool/evaluation/test/https_access_test.dart:962-972`, `tool/evaluation/test/network_probe.py:219-236`). Jammy's Python 3.10.12 requires a byte order. In `tool/evaluation/test/network_probe.py:160,166` use `len(opening).to_bytes(2, 'big')` and `int.from_bytes(frames.read(2), 'big')`. This keeps the same network byte order as Python 3.11 and later.

A runner label does not guarantee a kernel or exclude backports. In `docs/releases.md`, put the Debian 12 check in the general publication steps between hash verification and approval, outside the 0.1.0 checklist. Before **every release**, build both packages on Debian 12 with affected 6.1 overlayfs from that run's checked archive. Do not copy a folder from another builder. Record kernel, storage driver, Docker versions, commit, hashes and outcomes. Either failure blocks publication. For 0.1.0 reuse that native build in the existing drill and keep the clone build and all other checks. Changed hashes restart the checks (`docs/releases.md:79-85`).

### D3: Remove the label in all modes

- **Choice:** Follow the owner's preference when no server mode is available. `F/lib/client.dart:9-34` obtains a URL, not a server mode. Remove the label, style, width term, its extra gap and redundant inner wrap in `F/lib/main.dart:430-433,460-484,509-540`. Keep the caption, connection indicator, account and tabs. Use the BK4 sentence in `F/web/index.html:21` and `F/web/manifest.json:8`.
- **Rejected:** Flutter build mode and host name cannot establish the server mode. A setting would add a second source of truth.
- **Reversal cost:** low.
- **Important:** yes, visible change. The owner preferred removal over a setting in the planning brief.
- **Chosen by:** user

The shared list header at `065f0e7b` is the binding visual reference except for the label and the space it used. At 320 px with enlarged text the header may take fewer lines once the label is gone. The approved `console.html` forms are separate and unchanged (`openspec/changes/archive/2026-12-24-signed-in-console-access/tasks.md:131-139`). Compare matching signed-in screens side by side before a walk or PR. Fix any other difference or ask for approval individually.

At `4bb568e7` and `c8e898e2`, `team-scoped-reads` overlaps only at the eventual `openspec/specs/operator-console/spec.md` merge. Keep both added requirements. Neither `F/lib/main.dart` nor `F/test/console_shell_test.dart` overlaps.

### Guide corrections

In `docs/systemd.md:13-24,75-114,146-155,175-179`:

- Explain that the usual rootful Docker build needs root via sudo or docker group access, which grants root-equivalent control. If you built with `sudo`, use `sudo` to delete a failed export.
- On RHEL 9 and clones with the distribution's `postgresql:16` stream, run `sudo postgresql-setup --initdb` only for a fresh, uninitialized cluster. Enable and start `postgresql` before `createuser` and `createdb`. Use `postgresql.service` for ordering, reload and boot checks. Keep Debian's `postgresql@16-main` distinct and running before role creation.
- After `nginx -t` succeeds, `sudo systemctl enable --now nginx`, then reload to apply the configuration even when nginx was running. Check HTTPS after reboot.
- `/readyz` can return 200 before `/startupz`. Serverpod's `HealthCheckService` runs separate indicator lists. Correlia adds shutdown registration and subsystem startup to startup only, and the storage watermark to database readiness for the combined role (`correlia_server/lib/server.dart:124-140`, `correlia_server/lib/src/runtime/startup_state.dart:3-55`, `openspec/specs/process-roles/spec.md:59-74`). This is expected. Require 200 from `18080/startupz` and `18082/incidents` for the console, plus `18080/readyz` before sending alerts. No ordering promise or server change.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Release | Fix 0.1.0 | New minimum kernel | low | yes | user |
| S2 | Compose | Rebuild image | Writable runtime | low | no | agent |
| D1 | Lock | Prepare empty file | tmpfs and copy | low | no | agent |
| D2 | Proof | Temporary Jammy job and Debian builds every release | Manual only now | low | yes | user |
| D3 | Label | Remove | Mode setting | low | yes | user |

## Assumptions

- **A1:** The hosted Jammy image still runs 6.8 and supports the pinned pair and browser checks when the PR runs. Planning cannot run that job. Depends on it: hosted proof in D2. Verify the image and package listings before editing and confirm the actual job log before merge. A newer kernel does not count as old-kernel proof.

## Carried constraints

- **C1:** Both outputs must build without overlayfs anonymous files and keep installer checks. Kind: invariant. Destination: spec: specs/linux-image/spec.md → Requirement: Build without anonymous files on overlayfs

## Diagrams (FULL)

T1, shared build:

```mermaid
flowchart LR
  P[Private directory and empty lock] --> I[Install and verify as 10001]
  I --> N[Native export]
  I --> C[Compose image]
```

T4, hosted environment:

```mermaid
flowchart LR
  U[Runner OS release] --> A[Matching Docker apt suite]
  A --> V[Verify exact pair]
  V --> B[Build checked source]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Rebuild | Authority |
|---|---|---|---|---|
| Empty lock | Build step | One tree | Fresh layer | Installer checks the opened inode |
| Installed bytes and checksum file | Installer | One version | Rebuild from source | Reviewed plugin pins |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Visible to |
|---|---|---|---|---|
| Build | Failed command stops the layer | Correct cause and use a new export directory | Yes, fresh destination | Operator and CI log |
| Runner | Setup or proof fails | Correct the job, never skip a receipt | Fresh run only | Linux verification |

## Resource Bounds (FULL)

| Work | Bound | At limit | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Extra export | One per Jammy job, one empty lock per build | Disk exhaustion fails the build | Existing 60 minute job limit | Independent runners, no shared state |

## Flow & State Gaps (FULL)

No other writer can see a partially prepared layer. A failed export can leave local files. Discard only that run's destination. Never reuse an earlier image as proof of a failed build.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Reconsider if |
|---|---|---|---|
| Prepare the install lock | Yes | The only failing call creates this file | The installer changes its existing-lock contract |
| Installer fallback or extra mount | No | No runtime requirement | A supported writable install needs it |

## Risks / Trade-offs

The Dockerfile names the lock directly. `P/check.py:102-137` already checks its exact name, contents, owner and mode. The before/after builds must show that no other operation needs `O_TMPFILE`.

## ADRs

- **In force, constraining this change:** 0045, 0051, 0054, 0056.
- **To record during apply:** none.
