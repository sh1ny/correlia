# Correlia

Event/alert aggregator and correlator: ingest alerts from monitoring systems, normalize and enrich them
into one canonical versioned event, publish them to outputs such as NATS, and correlate them into incidents
worked in a Flutter web console. Built on Dart, Serverpod and PostgreSQL.

**Status:** M3 (Correlation and incidents) closed on 2026-12-17.
[M4 (Console v1 and access control)](openspec/roadmap.md) is the current milestone.
The worker applies alert and incident changes together. See
[correlation rules](docs/ingest-pipeline.md#define-correlation-rules) and
[incident subscriptions](docs/ingest-pipeline.md#bootstrap-and-rotation) for configuration.

Use the [local incident console](docs/console-feed.md#incidents) at `/incidents` to inspect
live incidents, their member alerts and related incidents. Everyone who opens it
[signs in with an emailed code](docs/sign-in.md), and a new installation starts at `/first-admin`.
The console is read-only. To change an incident today, use the separate
[incident operator RPC](docs/ingest-pipeline.md#incident-operator-rpc) as an operator or admin.
Browser actions are planned for M4.

The [offline walkthrough](docs/project-preview.html) shows the alert lifecycle as of 12 November
2026, before Icinga2 ingestion and incident correlation.

The earlier Python implementation is kept on the local branch `legacy/python`.

The canonical event payload contract is generated and checked with
`mise run proto` and `mise run proto:check`. See
`docs/event-contract-tooling.md` for the generation, compatibility and offline
cache behavior.

## Install with Docker Compose

Unpack a source release on the Linux server that will run Correlia, x86-64 or arm64, outside a development checkout. Then follow the [guide](tool/evaluation/bundle/README.md) in `tool/evaluation/bundle`. One command builds the image on that server. We publish source only, never an image. It explains setup, mail, backup and updates. You need Docker Engine 28.3.3 or newer. The console and webhooks open only on the same computer until you set up [HTTPS for one network](tool/evaluation/bundle/README.md#open-correlia-to-your-network-over-https), and Correlia can connect out to your mail server and other systems. There is no upgrade path from the evaluation bundle.

To work on the image itself, see [how to build and check it](tool/packaging/README.md).

## Local ingest setup

Use the pinned Linux toolchain through mise. `mise run setup` creates missing local Serverpod passwords;
`mise run run` starts the server. Setup never changes a passwords file that already exists. If yours was
made before sign-in existed, setup stops and names what is missing. Add `emailSecretHashPepper` and
`serverSideSessionKeyHashPepper` by hand to both the `development` and `test` sections of
`correlia_server/config/passwords.yaml`, each with its own random value of at least 32 characters
(`openssl rand -base64 32` prints one). You can also set `SERVERPOD_PASSWORD_emailSecretHashPepper` and
`SERVERPOD_PASSWORD_serverSideSessionKeyHashPepper` in the environment. Configure `CORRELIA_INGEST_CONFIG` and `CORRELIA_INGEST_SECRETS`
with absolute paths to operator-owned files before starting. See the
[ingest pipeline guide](docs/ingest-pipeline.md) for secret generation, immutable revisions, sender setup,
schema upgrades/repair, retry semantics and SQL-only failure inspection.
For a local JetStream stream, plugin configuration and the Alertmanager-to-console demonstration,
see the [NATS output runbook](docs/runbooks/output-nats.md).

`mise run test` runs fast tests; `mise run check` is the project gate and `mise run test:all` includes
the non-load database, process and plugin tiers. Tests use only their own embedded PostgreSQL.

## License

Correlia is licensed under the [Elastic License 2.0](LICENSE). Contributions require the [contributor licence agreement](CLA.md).

Third-party files with their own licence notices keep those licences. [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) lists the notices that are not in the files themselves.
