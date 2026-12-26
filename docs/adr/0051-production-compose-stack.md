# 0051. Production runs as one Compose stack on Docker's own bridge

- Status: accepted (2026-12-25)
- Supersedes: [ADR 0044](0044-local-container-evaluation.md).
- Extends: [ADR 0014](0014-linux-first-platform.md) and [ADR 0049](0049-local-production-listeners.md).
- Superseded in part by: [ADR 0052](0052-restricted-https-access.md), which lets an optional nginx service publish port 443.
- Extended by: [ADR 0054](0054-source-releases.md), under which the operator builds the image from released source.
- Chosen by: user (change `production-compose`: S1 to S5, Q1 and Q2). D1 to D7 are agent choices.

## Context

ADR 0044 put every service of an evaluation in one namespace with only loopback. Two relays forwarded the
host ports over Unix sockets, and nothing could connect out. ADR 0049 since gave production its own
listeners and sign-in, so the server no longer needs a loopback peer. A production installation also has to
reach a mail server and other systems.

## Decision

### One stack on the default bridge (S1, S2, D1, D2)

The shipped Compose file runs Correlia, PostgreSQL 16 and NATS JetStream on the project's default bridge
with normal NAT. The services find each other by name. Correlia listens on `0.0.0.0` in its container, and
Docker publishes only `127.0.0.1:18080` and `127.0.0.1:18082`. No other service publishes a port.
Publishing on loopback does not limit outbound connections.

This needs Docker Engine 28.3.3 or newer, and setup refuses an older one. Direct routing, host networking
and trusted external interfaces are not supported, because they can open the bridge to other machines.
CI tests Engine 29.6.0 with Compose 5.1.4 and Engine 29.10.2 with Compose 5.8.1.

### Production starts empty and keeps its own data (S4, D5, D6)

The project is `correlia-production`, so it cannot adopt an evaluation's volumes. There is no upgrade from
the evaluation bundle. Setup creates the private files once. It refuses to make new ones when a data volume
exists. The server's files belong to user 10001 and are mounted read-only.

Updates keep the installation. A backup is a physical copy of both stopped volumes and the folder, because
Correlia retains PostgreSQL table OIDs and transaction IDs that a logical dump loses. Never start an older
image on updated data. Before an update that changes a plugin version, finish the work that still needs the
old version. This is an instruction, not a check in the software.

### One mail destination, chosen by file (S5, D7)

`compose.smtp.yaml` sends codes through a real mail server and `compose.mail.yaml` starts a demo mailbox.
The base file passes no mail setting.

### An operator starts it again by hand (Q1)

No service has a restart policy. After a reboot, a Docker restart or a crash, Correlia takes no alerts until
someone starts it.

### The bundled stream keeps the newest 900 MiB (Q2)

When the stream is full, JetStream drops the oldest messages. Stream setup creates the stream only when it is
absent and refuses one with other settings.

## Consequences

- An alert that arrives while the stack is down reaches Correlia only if its sender tries again.
- A consumer that is slower than the stream's 900 MiB loses messages. Incidents in PostgreSQL stay.
- The Docker host and containers on the project's bridge can reach the internal services. We trust them.
- The image, the bundle and the tests use the same build for x86-64 and arm64. Nothing is published yet.

Reversal cost: high for the project name, the volumes and the stream's retention. Medium for the rest.
