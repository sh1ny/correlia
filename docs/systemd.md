# Run Correlia as a systemd service

This guide installs one Correlia server directly on Linux, without Compose. PostgreSQL and NATS run on the same computer as their own services. The console opens only on that computer until you [open it over HTTPS](#open-it-to-your-network-over-https). A systemd install starts empty. You cannot move an installation between Compose and systemd.

Correlia starts automatically after a reboot. After a crash Correlia restarts, and if it keeps failing it starts again about every 10 seconds, without end. After `systemctl stop` it stays stopped.

## What you need

- A server on x86-64 or arm64 with Debian 12 or newer, Ubuntu 24.04 or newer, or RHEL 9 or one of its clones. It needs glibc 2.34 or newer, OpenSSL 3, `libgcc` and the usual CA certificates.
- PostgreSQL 16 in a cluster that only Correlia uses, because a backup copies the whole cluster. Debian 12 ships an older version, so use PostgreSQL's own package repository there. On RHEL 9 enable the module stream `postgresql:16`.
- [NATS Server 2.15.3](https://github.com/nats-io/nats-server/releases/tag/v2.15.3) with more than 900 MiB of free disk for its store.
- A mail server for the sign-in codes.
- Docker with Buildx to build, on this server or on another computer with the same type of CPU. The service itself does not use Docker.

## Build the folder

[Check the download and unpack it](../README.md#install-with-docker-compose). Docker normally needs root. Run the build with `sudo` or from an account in the `docker` group. That group gives an account the same power as root. In the unpacked folder run:

```sh
docker build -f tool/packaging/Dockerfile --target native \
  --output type=local,dest=../correlia-native .
```

This writes the whole server to `../correlia-native` and makes no image. The folder must not exist yet, because Docker mixes new files into an old one. If the build fails, delete the folder and build again. If you built with `sudo`, you also need `sudo` to delete it. If you built on another computer, copy the folder and the unpacked source to the server over a connection you trust, and keep the file modes.

## Install the files

Run the rest of this guide on the server, in the unpacked source folder. Stop at the first command that fails. Create the account, then copy the build to its own folder:

```sh
sudo useradd --system --user-group --no-create-home --home-dir /nonexistent \
  --shell /usr/sbin/nologin correlia
release=/opt/correlia/releases/$(cat VERSION)
sudo install -d -m 0755 /opt/correlia /opt/correlia/releases
sudo mkdir -m 0755 "$release" &&
sudo cp -a --no-preserve=ownership ../correlia-native/. "$release/" &&
sudo chmod 0755 "$release" &&
sudo chown -R correlia:correlia "$release/plugins" &&
sudo ln -s /etc/correlia/.private/server/passwords.yaml "$release/config/passwords.yaml"
```

`mkdir` stops if the release folder exists, because two builds must never mix. If it is left over from an interrupted copy and `/opt/correlia/current` does not point to it, delete it with `sudo rm -r "$release"` and start again at `release=`.

Root owns everything except `plugins`. Correlia refuses plugin files that belong to anyone else, and files or parent folders that others can write.

Create the private files once, for a new installation only:

```sh
bundle=$PWD/tool/evaluation/bundle
sudo install -d /etc/correlia
(cd /etc/correlia && sudo "$bundle/make-private")
sudo chown root:correlia /etc/correlia /etc/correlia/.private
sudo chmod 0710 /etc/correlia /etc/correlia/.private
sudo chown -R correlia:correlia /etc/correlia/.private/server
```

`make-private` stops if `.private` exists. If an installation has lost some of these files, restore them from its backup. New ones do not fit the old data.

Add the settings and the unit:

```sh
sed 's|nats://nats:4222|nats://127.0.0.1:4222|' "$bundle/ingest.example.yaml" |
  sudo install -m 0640 -g correlia /dev/stdin /etc/correlia/ingest.yaml
sudo install -m 0600 tool/packaging/systemd/correlia.env.example /etc/correlia/correlia.env
sudo install -o root -g root -m 0644 tool/packaging/systemd/correlia.service \
  /etc/systemd/system/correlia.service
```

On RHEL and its clones, correct the SELinux labels now, before you run anything from these folders. Files copied from a home folder keep a label that systemd may not execute:

```sh
sudo restorecon -RF /opt/correlia /etc/correlia
```

## Prepare PostgreSQL and NATS

PostgreSQL must run and listen on `127.0.0.1:5432`. On Debian and Ubuntu, start its cluster:

```sh
sudo systemctl enable --now postgresql@16-main
```

On RHEL 9 and its clones the service of the `postgresql:16` stream is called `postgresql`, and a new installation has no cluster yet. Create it once, and never run the first command on a server that already has PostgreSQL data:

```sh
sudo postgresql-setup --initdb
sudo systemctl enable --now postgresql
```

Create the login and the database. When `createuser` asks for a password, enter the one that the first command shows:

```sh
sudo cat /etc/correlia/.private/postgres.password
sudo -u postgres createuser -P correlia
sudo -u postgres createdb -O correlia correlia
```

`pg_hba.conf` must accept a password for this login. RHEL does not by default. Put this line above the other `host` lines and reload PostgreSQL, with `sudo systemctl reload postgresql@16-main` or on RHEL `sudo systemctl reload postgresql`:

```text
host  correlia  correlia  127.0.0.1/32  scram-sha-256
```

For NATS, install the program as `/usr/bin/nats-server`. Create a system user `nats` and the folder `/var/lib/nats`, which that user must own. Write `/etc/nats-server.conf`:

```text
listen: 127.0.0.1:4222
jetstream { store_dir: /var/lib/nats }
```

Use the [unit from the NATS project](https://github.com/nats-io/nats-server/blob/v2.15.3/util/nats-server.service) with the program path changed to `/usr/bin/nats-server`. NATS asks for no login here, so every program on this computer can read and write the stream.

Tell systemd to start Correlia after both services and stop it before them. Run `sudo systemctl edit correlia` and enter the names of your units. On RHEL write `postgresql.service` instead of `postgresql@16-main.service`:

```ini
[Unit]
After=postgresql@16-main.service nats-server.service
```

This sets only the order and does not start them. Enable both yourself, or Correlia has no database or broker after a reboot:

```sh
sudo systemctl enable --now postgresql@16-main nats-server
systemctl is-enabled postgresql@16-main nats-server
```

Neither line of the second command may say `disabled`. On RHEL write `postgresql` instead of `postgresql@16-main` here too. Correlia waits for a database or broker that comes up late.

## Set up mail

Set the mail server in `/etc/correlia/correlia.env`. [Mail settings](sign-in.md#mail-settings) explains each value. For a mail server on this computer that needs no login, set only `CORRELIA_SMTP_PORT` and `CORRELIA_SMTP_SENDER`. Otherwise set all five, and put the password in a file that only the service can read:

```sh
sudo install -o correlia -g correlia -m 0600 /dev/null /etc/correlia/.private/server/smtp.password
sudoedit /etc/correlia/.private/server/smtp.password
```

Never put a password in `correlia.env`.

## Start

With PostgreSQL and NATS running, check the plugin and prepare the stream. Do this before the first start of every version. If you opened a new shell, set `release` to the installed folder for that version first:

```sh
cd "${release:?Set release to the installed folder}"
sudo -u correlia bin/correlia-plugins verify --dir plugins
sudo -u correlia ./evaluation stream-init --local
```

If either one fails, do not start Correlia. The second command creates the stream `CORRELIA_EVENTS` if it is missing. It never changes an existing stream and fails if that stream has other settings. The stream keeps the newest 900 MiB. A consumer that falls further behind loses the oldest messages, but incidents stay in PostgreSQL.

Select the version and start it:

```sh
sudo ln -s "$release" /opt/correlia/current
sudo systemctl daemon-reload
sudo systemd-analyze verify /etc/systemd/system/correlia.service
sudo systemctl enable --now correlia
```

`active` in `systemctl status` means only that the program runs. The console is ready when the first two addresses return 200. Before you send alerts, the third one must return 200 too:

```sh
for url in 18080/startupz 18082/incidents 18080/readyz; do
  curl --noproxy '*' -s -o /dev/null -w "%{http_code} $url\n" "http://127.0.0.1:$url"
done
```

`/readyz` can return 200 before `/startupz`. It checks only the database and its storage, while `/startupz` also waits for the other parts of Correlia to start.

If an address does not return 200, read `sudo journalctl -u correlia -b`. The log can hold a setup token, so do not share it. With a wrong database password the service stays active and tries again every ten seconds. Set the right password with `sudo -u postgres psql -c '\password correlia'`. Ignore the log's advice to remove a Docker volume. When only `/readyz` fails, the database storage can be full. The console still works then.

From the second start on, the log says `The database does not match the target database`. If every entry under a table says `Missing Column` or `Missing Index`, this is expected and harmless. They exist. Correlia adds them itself, and the check does not know them. Any other entry, such as `Table "..." is missing`, is a real fault. In both cases, do not run the repair migration that the log suggests.

Now [become the first admin](sign-in.md#become-the-first-admin) at `http://127.0.0.1:18082/first-admin`, with the newest token from this log:

```sh
sudo journalctl -u correlia -b | grep 'First admin setup token' | tail -n 1
```

If the server has no screen, forward both ports with `ssh -L 18080:127.0.0.1:18080 -L 18082:127.0.0.1:18082 <server>` and open the same address on your own computer.

Senders on this server post to `http://127.0.0.1:18082/hooks/alertmanager/<source-id>`. The bearer of the sample source is in `/etc/correlia/.private/alertmanager.bearer`. To list or repeat failed deliveries, run [`dead-letters`](../tool/evaluation/bundle/README.md#replay-a-failed-delivery) from the unpacked source.

To change sources or rules, read the revision and snapshot ID with the [command in step 2 below](#update), then run `sudo systemctl stop correlia`. Edit `/etc/correlia/ingest.yaml`, set the next `revision` and set `expected_active_snapshot` to that ID. Add the credential of a new source to `/etc/correlia/.private/server/secrets.json`, which must keep the owner `correlia` and mode 600. The [Compose guide](../tool/evaluation/bundle/README.md#change-sources-or-rules) explains the credential's format. Then run `sudo systemctl start correlia`.

## Open it to your network over HTTPS

Never open ports 18080 and 18082 to other computers. nginx on this server lets in one network over HTTPS. You need a DNS name for this server and a certificate that you renew yourself.

1. Copy `tool/evaluation/bundle/nginx.conf.example` into nginx's `http` configuration, for example as `/etc/nginx/conf.d/correlia.conf`. Change only the network in the `geo` block, the `server_name` and the two certificate paths. Keep `127.0.0.1`.
2. In `/etc/correlia/correlia.env` set `SERVERPOD_ALLOWED_ORIGINS=https://<name>`, without a slash at the end, and `SERVERPOD_AUTH_COOKIE_SECURE=true`.
3. On RHEL and its clones, allow web services to connect to Correlia with `sudo setsebool -P httpd_can_network_connect on`. This applies to every confined web service on the server.
4. Open TCP port 443 in the firewall, only for that network.
5. Run `sudo systemctl restart correlia`, then `sudo nginx -t`. If the test passes, run `sudo systemctl enable --now nginx` and then `sudo systemctl reload nginx`. The first command also starts nginx after a reboot. The second applies the new settings if nginx was already running.
6. Sign in from another computer at `https://<name>/sign-in`. A computer outside the network must get 403 or no answer. Check the site again after the next reboot.

From now on only this name can sign in, not `http://127.0.0.1:18082`. The [Compose guide](../tool/evaluation/bundle/README.md#open-correlia-to-your-network-over-https) explains the site's limits. To go back, sign out everywhere, disable the site, remove both settings and restart Correlia.

## Update

Read the release notes first. Keep the old folder until you trust the new version.

For 0.2.0, [allow time for the firing-alert index](ingest-pipeline.md#upgrade-for-team-reads).
Let workers finish pending work after you pause the senders. Reload open consoles after the upgrade.

1. Build the new version. In the new unpacked source folder, run the seven lines under [Install the files](#install-the-files) that start at `release=`. Do not run `make-private` again.
2. Pause the senders. Save the revision and the snapshot ID that are in use:

   ```sh
   sudo -u postgres psql -X -v ON_ERROR_STOP=1 -At -d correlia -c 'SELECT c.revision, c."snapshotId"
     FROM ingest_active_config a JOIN ingest_config_snapshot c ON c."snapshotId" = a."snapshotId"
     WHERE a.singleton = 1;'
   ```

3. Only if the release notes name a new `output-nats` version, finish the waiting work first. It needs the old plugin. Repair and replay failed deliveries until this prints `0|0`:

   ```sh
   sudo -u postgres psql -X -v ON_ERROR_STOP=1 -At -d correlia -c "
     SELECT (SELECT count(*) FROM raw_inbox WHERE status = 'pending'),
            (SELECT count(*) FROM outbox WHERE output_kind = 'plugin'
               AND status IN ('queued', 'delivering', 'dead'));"
   ```

   A failed delivery that you do not replay counts for 14 days by default. After that it expires and is lost. Run the command again after step 4. If it no longer prints `0|0`, start the old version again and finish the work.

4. Stop Correlia. Also disable it, so that a reboot cannot start a half-finished update:

   ```sh
   sudo systemctl disable --now correlia
   systemctl show correlia -p ActiveState -p Result
   pgrep -u correlia -l
   ```

   It must show `inactive` and `success`, and the last command must print nothing.

5. [Back up](#back-up), then start PostgreSQL and NATS again.
6. Compare the unit, `correlia.env.example` and `nginx.conf.example` of the new version with your files and take over what changed. If `output-nats` has a new version, set it in `ingest.yaml`, set the next `revision` and set `expected_active_snapshot` to the ID from step 2. On RHEL run `sudo restorecon -RF /opt/correlia /etc/correlia`.
7. Run the [two checks](#start) in the new release folder. Then switch and start:

   ```sh
   sudo ln -s releases/<version> /opt/correlia/current.new
   sudo mv -Tf /opt/correlia/current.new /opt/correlia/current
   sudo systemctl daemon-reload
   sudo systemctl enable --now correlia
   ```

8. Check the three addresses, sign in, open an incident you know, and send one alert that reaches its destination. With HTTPS, first run `sudo nginx -t` and `sudo systemctl reload nginx`, then check the site. Then resume the senders.

If the update fails, [restore](#restore) the backup. The old version cannot run on data that the new one has changed.

## Back up

A backup needs the database, the stream and the private files from the same moment, so all three services must be stopped. Correlia needs a copy of the whole PostgreSQL cluster. A `pg_dump` loses internal numbers that Correlia stores.

While PostgreSQL runs, find its folders:

```sh
sudo -u postgres psql -X -At -c 'SHOW data_directory' -c 'SHOW config_file' -c 'SHOW hba_file' \
  -c "SELECT pg_tablespace_location(oid) FROM pg_tablespace WHERE pg_tablespace_location(oid) <> ''"
```

Stop Correlia, then NATS, then PostgreSQL, and check that all three are inactive. Name your own paths in the archive. These are Debian's. Leave out what you do not have, and add extra tablespaces, the target of any link, your NATS unit and your nginx site with its key:

```sh
umask 077
sudo mkdir -p -m 0700 /srv/backup
backup=/srv/backup/correlia-$(date +%Y%m%d-%H%M%S).tar
sudo test ! -e "$backup" &&
sudo tar --numeric-owner -cpf "$backup" -C / \
  var/lib/postgresql/16/main etc/postgresql/16/main var/lib/nats etc/nats-server.conf \
  etc/correlia opt/correlia etc/systemd/system/correlia.service etc/systemd/system/correlia.service.d &&
sudo tar -tf "$backup" | grep -E '/(PG_VERSION|jetstream/|storage\.key)$'
```

`tar` must report no error, and the list must show a `PG_VERSION` file, a `jetstream` folder and `storage.key`. The archive holds every password. Write down the versions of PostgreSQL and NATS with it. After a routine backup start PostgreSQL, NATS and Correlia again.

## Restore

Restore everything from one archive, on the same server and with the same PostgreSQL version. You lose what changed after the backup. Deliveries that already left Correlia stay delivered.

1. Pause the senders. If you may need the failed state, list PostgreSQL's folders first, as in [Back up](#back-up), because that needs a running server. Then stop and disable Correlia, and stop NATS and PostgreSQL.
2. Back up the failed state to a second archive if you want to keep it. Move each folder and file that the archive contains out of the way. Never unpack over existing data.
3. Unpack with `sudo tar --numeric-owner --same-owner -xpf <archive> -C /`. This also brings back the old release and the `current` link.
4. On RHEL run `sudo restorecon -RF` on `/opt/correlia`, `/etc/correlia` and every other path you restored.
5. Run `sudo systemctl daemon-reload`. Start PostgreSQL and NATS, run the [two checks](#start) in the old release folder and enable Correlia with `sudo systemctl enable --now correlia`.
6. With HTTPS, nginx still uses the settings from before the restore. Run `sudo nginx -t` and `sudo systemctl reload nginx`. Check that a computer on your network can sign in and that one outside it cannot.
7. Sign in and open an incident you know before you resume the senders.

## Remove

```sh
sudo systemctl disable --now correlia
sudo rm /etc/systemd/system/correlia.service /opt/correlia/current
sudo rm -rf /etc/systemd/system/correlia.service.d
sudo systemctl daemon-reload
```

If you use HTTPS, first remove the site and reload nginx. Then delete the release folders you no longer need under `/opt/correlia/releases`. This keeps the account, `/etc/correlia`, your backups, the database and the stream. Delete those only when you are sure that you no longer need the data.
