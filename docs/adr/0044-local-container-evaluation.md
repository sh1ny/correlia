# 0044. Keep container evaluation local and upgrades offline

- Status: superseded by [0051](0051-production-compose-stack.md) (2026-12-25), accepted 2026-12-17
- Extends: [0014](0014-linux-first-platform.md), [0035](0035-durable-queue-operations.md) and [0043](0043-incident-console-history.md).
- Chosen by: user (change `minimal-container-packaging`).

## Decision

Ship one Linux x86-64 image for evaluation. It contains the `all` server, the built web console and `output-nats`. The shipped Compose file adds PostgreSQL 16 and NATS JetStream. Build locally and in CI without publishing the Correlia image to a registry. This does not replace the embedded services in development or the existing test tiers. The evaluation check owns its external database, broker and volumes.

PostgreSQL owns a network namespace with only loopback. Correlia, JetStream and an inside relay share it. A host relay listens on `127.0.0.1:18080` for API requests and `127.0.0.1:18082` for the console and authenticated webhooks. It forwards through two private Unix sockets. The inside relay connects over loopback, so the existing console access policy sees a loopback peer and still checks Host and Origin. No Correlia container port is published. Insights does not start. No service in the private namespace can reach an external address. Other machines cannot reach the listeners. This does not restrict which people or processes on the Docker host can read the unauthenticated console.

Support rootful Docker Engine 29.6.0 with Compose 5.1.4 and Engine 29.10.2 with Compose 5.8.1. Both exact pairs run the package checks. Setup generates private credential files and a storage key once. Keep them with the data. Use the fixed `correlia-eval` project in the existing install folder so both named data volumes survive bundle replacement. Setup refuses to make new credentials if either data volume already exists and the private inputs are missing. After a crash or daemon restart, the operator starts the stack by hand.

## Upgrade and recovery

Stop all old Correlia processes before migrations, including schema step 0026. Restart only the upgraded binary. If the `output-nats` checksum changes, finish all input and delivery work that still pins the old executable before upgrading. This includes failed deliveries that can still be replayed. Repair the destination and replay on the old installation, or wait for normal dead-letter expiry. The default expiry is 14 days. Expiry records an undelivered output, not an acknowledgement, and does not remove its incident. Do not shorten retention or add a new discard operation to pass the upgrade check.

Back up both stopped data volumes and retain the old image, config and matching private files. Restore PostgreSQL as a physical volume because Correlia retains table OIDs and transaction IDs. A logical dump does not preserve those identities. Restore both volume archives before starting the old image. Do not downgrade against migrated volumes.

Production hardening and additional distribution targets remain in M10. Sign-in remains in M4.
