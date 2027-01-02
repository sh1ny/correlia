# Correlia

Correlia collects alerts from Prometheus Alertmanager and Icinga 2. It puts them in a common
event format and uses your rules to group related alerts into incidents. You can follow the
incidents in a web console and publish events and incident changes to NATS JetStream.

[Correlia 0.1.0](https://github.com/sh1ny/correlia/releases/tag/v0.1.0) is the first stable release.
Install it with Docker Compose, or run it as a [systemd service](docs/systemd.md) with your own
PostgreSQL and NATS.

## Install with Docker Compose

The release contains source only. Verify the download, then build it on the server that will run it.
To install another version, use its tag and filenames from the [releases page](https://github.com/sh1ny/correlia/releases).

You need a Linux server on x86-64 or arm64, such as Debian 12, Ubuntu 24.04 or RHEL 9,
with Docker Engine 28.3.3 or newer running as root and Docker Compose. You do not need
Git, Dart, Flutter or Go. The [build guide](tool/packaging/README.md#build-the-image)
lists measured build times, memory use and disk use.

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

Each guide covers the build, setup, mail, backup and updates. Other computers cannot reach
the console or webhooks until you set up [HTTPS for one network](tool/evaluation/bundle/README.md#open-correlia-to-your-network-over-https).
Correlia can still connect to your mail server and other systems. You cannot upgrade an
evaluation installation to production or move an installation between Compose and systemd.

## Try the console

1. Follow the [Compose install guide](tool/evaluation/bundle/README.md#install). Choose the
   [demo mailbox](tool/evaluation/bundle/README.md#choose-your-setup-once) if you do not have a mail server.
2. On the Compose server, open `http://127.0.0.1:18082/first-admin` and
   [create the first admin](docs/sign-in.md#become-the-first-admin) with the setup token and an
   emailed code. Use `http://127.0.0.1:18082/sign-in` for later sign-ins. Use `127.0.0.1`,
   not `localhost`.
3. [Send the example alert](tool/evaluation/bundle/README.md#send-an-alert). Find `CorreliaExample`
   in **Incidents** and select its row to see why it grouped and which alerts belong to it.

![The console lists six open incidents and one resolved incident from fictional alerts](docs/screenshots/incidents-list.png)

The console described here is in 0.2.0. Open `/` or `/incidents` for **Incidents**.
Under **Watch**, choose **Alerts** for firing alerts, or go to `/alerts`. On a small
screen, open the menu at the top left. Your address, installation role and **Sign out**
are at the bottom. Both lists show [source names](docs/ingest-pipeline.md#name-a-source)
when configured. You can filter Alerts by name or ID.

To find an incident, type part of an alert summary and press Enter. Choose **Any opening time**
to set a time range. Filter by status, severity, team, owner, rule or source. You can order
open incidents by severity, opening time or last change, then group them by team, rule or
owner. This changes the list, not which alerts belong together.

The button beside **Incidents** opens your [views](docs/console-feed.md#choose-or-save-a-view).
Try **Waiting for my teams**, or save your own choices. The menu shows names without counts.
Check the address before you share it. It includes your search text.

Without teams, everyone who signs in can read all incidents and alerts. An admin can
[create teams](docs/sign-in.md#create-a-team-step-by-step) and assign roles through the API.
[Name a team in a correlation rule](docs/ingest-pipeline.md#define-correlation-rules) to
assign new incidents to it. Only team members and installation admins can read those
incidents. An alert can belong to several incidents. [How Correlia checks access](docs/console-feed.md#what-teams-change)
explains when its team label matters.

To acknowledge, close, merge, split or link incidents, or to read and add private notes,
use the [incident operator API](docs/ingest-pipeline.md#incident-operator-rpc). You need
operator rights on each incident. The browser has no controls for those actions.
Only installation admins can manage people and teams or replay failed deliveries.

## How it works

The [offline walkthrough](docs/project-preview.html) follows an alert from intake through
correlation, console updates and output delivery. See the [ingest pipeline guide](docs/ingest-pipeline.md)
to set up senders, enrichment and correlation rules or to subscribe to incident changes.

## Local ingest setup

Correlia is built with Dart, Serverpod, Flutter and PostgreSQL. The earlier Python
implementation is on the local branch `legacy/python`.

To work on the image, see [how to build and check it](tool/packaging/README.md).
The [event contract tooling guide](docs/event-contract-tooling.md) covers `mise run proto`,
`mise run proto:check` and the offline cache.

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
