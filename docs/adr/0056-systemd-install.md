# 0056. A server without Docker runs the same build under systemd

- Status: accepted (2026-12-26)
- Extends: [ADR 0045](0045-plugin-install-layout-lockfile-and-config-format-3.md), [ADR 0049](0049-local-production-listeners.md), [ADR 0051](0051-production-compose-stack.md), [ADR 0052](0052-restricted-https-access.md) and [ADR 0054](0054-source-releases.md)
- Chosen by: user (change `systemd-install`: S1 to S3, D5, D6, Q1 and Q2). S4 and the other D decisions are agent choices.

## Context

Some operators run PostgreSQL and NATS JetStream themselves and do not want Docker on their servers. ADR 0054
already promised them an install from the same signed source.

## Decision

### One private folder from the same build (C1)

The Dockerfile has one more target, `native`. It exports the installed files of the Compose image as a
folder for the CPU that builds it. The operator copies the folder privately to servers of that CPU type.
Docker is a build tool here, and the server does not need it. No release or CI job offers the folder.

It runs on Debian 12 and newer, Ubuntu 24.04 and newer, and RHEL 9 and its clones, with glibc 2.34 or newer
and OpenSSL 3.

### One plain unit (Q1, Q2)

systemd starts the server program itself, as the account `correlia`, with no capabilities and read-only
files. Correlia starts by itself after a reboot. After a crash it starts again, about every 10 seconds and
without end while it keeps failing. An explicit stop leaves it stopped. Compose is still started by hand.

The unit does not check the plugin or the stream before a start. The operator does that once for each
version. A check at boot could fail only because NATS is slow, and the server and the plugin already wait
for PostgreSQL and NATS.

### One selected folder, and data that matches it (C2)

Each version has its own folder, and the link `current` selects one. systemd enters the real folder, so the
plugin path of ADR 0045 contains no link. An update stops Correlia, backs up both stores and then changes the
link. The link alone cannot go back. As in ADR 0051, an older version needs the stopped backup of its own
data.

### Only the operator's nginx lets other computers in (C3)

Both listeners stay on `127.0.0.1`. Remote access uses the site file and the two browser settings of ADR 0052.

## Consequences

- The operator installs, updates and backs up PostgreSQL, NATS and nginx.
- PostgreSQL needs a cluster of its own, because the backup copies the whole cluster.
- glibc 2.34 leaves no margin for the bundled SQLite library. CI fails if a library needs a newer one.
- CI runs the service on Ubuntu 24.04 for both CPUs. Debian 12, a RHEL 9 clone with SELinux enforcing and a
  reboot are checked by hand before a stable release.

Reversal cost: high for the paths and the backup rule once operators use them. Low for the unit's settings.
