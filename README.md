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
live incidents, their member alerts and related incidents. The console is read-only and
does not require sign-in. To change an incident today, use the separate
[incident operator RPC](docs/ingest-pipeline.md#incident-operator-rpc), which requires
operator credentials and is off by default. Invited people can [sign in with an emailed
code](docs/sign-in.md) at `/sign-in`, and the console shows who they are. Access rules and
browser actions are planned for M4.

The [offline walkthrough](docs/project-preview.html) shows the alert lifecycle as of 12 November
2026, before Icinga2 ingestion and incident correlation.

The earlier Python implementation is kept on the local branch `legacy/python`.

The canonical event payload contract is generated and checked with
`mise run proto` and `mise run proto:check`. See
`docs/event-contract-tooling.md` for the generation, compatibility and offline
cache behavior.

## Container evaluation

Run `mise run package:build` on Linux x86-64 to create a local image archive and a Compose bundle. Copy the bundle to a folder outside the development checkout and follow its [setup and upgrade instructions](tool/evaluation/bundle/README.md). The console and webhooks are accessible only from the same computer. The evaluation can send output to its own JetStream but cannot connect to external systems.

Images for Linux x86-64 and arm64 are being prepared separately. They are test candidates and are not published. See [how to build and check them](tool/packaging/README.md).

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

Third-party files with their own licence notices keep those licences.
