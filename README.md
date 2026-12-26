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

Correlia is published as source only. You check the download, and one command builds the image on the server that will run it. The commands below use `0.1.0` as an example. Replace it with the version you want from the [releases page](https://github.com/sh1ny/correlia/releases).

You need a Linux server on x86-64 or arm64, such as Debian 12, Ubuntu 24.04 or RHEL 9, with Docker Engine 28.3.3 or newer running as root and Docker Compose. You do not need Git, Dart, Flutter or Go. The [build guide](tool/packaging/README.md#build-the-image) lists how much time, memory and disk space the build took on our machines.

To check the download you need [GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) 2.81.0 or newer. Sign in with `gh auth login` first, because the check needs an account even for a public repository. In an empty folder outside a development checkout, run these commands and stop if one fails:

```bash
gh release download v0.1.0 -R sh1ny/correlia -p correlia-0.1.0-source.tar.gz -p SHA256SUMS
gh release verify-asset v0.1.0 SHA256SUMS -R sh1ny/correlia
sha256sum --strict -c SHA256SUMS
```

The second command checks GitHub's signature on `SHA256SUMS`. The third checks the archive against it. Do not use the "Source code" files on the release page, because the signature does not cover them. You can run the first two commands on another computer you trust. Then copy both files to the server privately and run the third command there.

To run Correlia as a systemd service without Compose, unpack the archive and continue with the [systemd guide](docs/systemd.md). For Compose, unpack it and follow the [guide](tool/evaluation/bundle/README.md) in its `tool/evaluation/bundle` folder:

```bash
tar -xzf correlia-0.1.0-source.tar.gz
cd correlia-0.1.0/tool/evaluation/bundle
```

Each guide explains the build, setup, mail, backup and updates. The console and webhooks open only on the same computer until you set up [HTTPS for one network](tool/evaluation/bundle/README.md#open-correlia-to-your-network-over-https), and Correlia can connect out to your mail server and other systems. There is no upgrade path from the evaluation bundle.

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
