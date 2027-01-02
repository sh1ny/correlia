# Correlia with Docker Compose

This folder installs Correlia on one Linux server, with its own PostgreSQL and NATS JetStream. The console, the API and the webhooks are open only on that server, at `127.0.0.1` ports 18080 and 18082. You can open them to one network of other computers over [HTTPS](#open-correlia-to-your-network-over-https). Correlia can connect out to your mail server and to other systems.

There is no upgrade path from the evaluation bundle. Install production in a new, empty folder. The two do not share data, but they use the same ports, so stop the evaluation first. Its folder and data stay as they are.

## Before you install

You need Linux on x86-64 or arm64. The build makes an image for that CPU only. You also need Docker Engine 28.3.3 or newer running as root, and Docker Compose. We test Engine 29.6.0 with Compose 5.1.4 and Engine 29.10.2 with Compose 5.8.1. `./setup` refuses an older Engine, because older versions can open a port to the network that should stay on this server. Check the version again if you ever install another Docker.

Use Docker's normal bridge network with NAT. Do not use host networking, direct routing or your own Compose override for this stack, because they can open Correlia to other machines. Do not forward the two ports or put another proxy in front of them. The only supported way in from other machines is nginx with the site file from this folder. It checks the caller's network and limits sign-in requests.

Correlia needs its own PostgreSQL server, and this stack starts one. Another application's long write transaction can delay live lists. Do not let other software use this server.

Do not set `COMPOSE_PROJECT_NAME`, do not pass `-p` to Compose and do not copy a `.env` file from another installation. Do not set `COMPOSE_FILE` or `COMPOSE_PROFILES` in your shell either, because the shell wins over `.env`. The project name `correlia-production` decides which data the stack uses.

## Install

1. [Check the download](https://github.com/sh1ny/correlia/blob/main/README.md#install-with-docker-compose) and unpack it in its final place, outside a development checkout. Go to its `tool/evaluation/bundle` folder. Then build the image and create the private files, as the owner of the folder and without `sudo`:

   ```sh
   docker compose build correlia
   ./setup
   ```

   Setup creates `.private/` and `ingest.yaml` once and never replaces them. The server's own files in `.private/server/` belong to user 10001, so you need `sudo` to read or change them.

2. [Choose your setup once](#choose-your-setup-once) and save it in `.env`.
3. Start the stack from this folder:

   ```sh
   docker compose up -d --wait
   ```

4. [Become the first admin](#sign-in).

If this server is too small for the build, build the same version on another computer of yours with the same CPU type. From its `tool/evaluation/bundle` folder, run `docker save -o correlia.tar "correlia:$(cat ../../../VERSION)"`. Copy the file privately and run `docker load -i correlia.tar` here. The image must have the version of this folder, and you must not pass it on to anyone else.

If Docker reports that a port is in use, find out what uses it. Correlia has no other ports to fall back to.

If setup says that an earlier setup did not finish and no data volume exists, run `sudo rm -rf .private ingest.yaml` and then `./setup` again. If setup says that a data volume exists, new files cannot open it. Restore the matching `.private` folder and `ingest.yaml` from your backup.

## Choose your setup once

Correlia sends sign-in codes by email, so without mail nobody can sign in. To use your mail server, follow [Send codes through your mail server](#send-codes-through-your-mail-server). To try Correlia without one, use the demo mailbox.

Write your choice in the file `.env` in this folder, one `NAME='value'` per line:

| Installation | `COMPOSE_FILE` | `COMPOSE_PROFILES` |
|---|---|---|
| No mail | leave out | leave out |
| Demo mailbox | `'compose.yaml:compose.mail.yaml'` | `''` |
| Your mail server | `'compose.yaml:compose.smtp.yaml'` | `''` |
| Your mail server, HTTPS with your own nginx | `'compose.yaml:compose.smtp.yaml:compose.https.yaml'` | `''` |
| Your mail server, HTTPS with the packaged nginx | `'compose.yaml:compose.smtp.yaml:compose.https.yaml'` | `'https'` |

For example, for your mail server:

```sh
COMPOSE_FILE='compose.yaml:compose.smtp.yaml'
COMPOSE_PROFILES=''
```

There is only one `.env`. The mail settings and the HTTPS origin go into the same file. Without mail and HTTPS you do not need the file. Never combine the two mail files.

Every `docker compose` command in this guide reads the choice, also after a reboot. Do not add `-f`, because it replaces the saved file list for that command.

## Start again after a reboot or a crash

**After a host reboot, a Docker restart or a Correlia crash, Correlia takes no alerts until you start it.** From this folder, run `docker compose up -d --wait`. It starts everything you chose, the packaged nginx included.

If you use the demo mailbox and Correlia restarted on its own, the mailbox has lost its connection. Create it again:

```sh
docker compose up -d --force-recreate --no-deps mail
```

From the second start on, the log says `The database does not match the target database`. If every entry under a table says `Missing Column` or `Missing Index`, this is expected and harmless. They exist. Correlia adds them itself, and the check does not know them. Any other entry, such as `Table "..." is missing`, is a real fault. In both cases, do not run the repair migration that the log suggests.

To stop the stack, run `docker compose stop`.

Never add `-v` to `docker compose down`. It deletes the database and the stream.

## Send codes through your mail server

Add these four settings to `.env`, below the two lines of [your choice](#choose-your-setup-once), each value in single quotes:

```sh
CORRELIA_SMTP_HOST='mail.example.com'
CORRELIA_SMTP_PORT='587'
CORRELIA_SMTP_SENDER='correlia@example.com'
CORRELIA_SMTP_USERNAME='correlia'
```

Do not put the password in this file. Write the password on one line in `.private/smtp.password` with an editor, then give the file to the server's user:

```sh
chmod 600 .private/smtp.password
sudo chown 10001:10001 .private/smtp.password
```

Then start the stack. Compose stops if a setting or the password file is missing. If the server cannot use a value, it logs the name of the setting, sends no codes and runs everything else. [Mail settings](https://github.com/sh1ny/correlia/blob/main/docs/sign-in.md#mail-settings) lists the rules for each value.

To change the password later, edit the file with `sudo`, keep its owner and mode, and run:

```sh
docker compose up -d --wait --force-recreate --no-deps correlia
```

With the packaged nginx, also run `docker compose restart nginx`. It otherwise keeps sending to the old container.

## Open Correlia to your network over HTTPS

You need nginx, a DNS name for this server, and a certificate and key for that name. You get and renew the certificate yourself. nginx is either your own on this server or the packaged one, which runs in Docker beside Correlia. Both use the site file `nginx.conf.example`. It serves the console, the API, the live updates and the webhooks under one name on port 443. Only the network you list gets in. Everyone else gets 403.

Each address can make ten sign-in calls a minute, with room for five more at once. People behind one NAT address share that limit. Do not list an address that hides strangers.

1. Add the public name to `.env`, with `https://` and without a path or a slash at the end:

   ```sh
   SERVERPOD_ALLOWED_ORIGINS='https://alerts.example.org'
   ```

   Set `COMPOSE_FILE` and `COMPOSE_PROFILES` as in the [table](#choose-your-setup-once). `compose.https.yaml` also makes the session cookie HTTPS only.

2. Prepare the site. For the packaged nginx:

   ```sh
   mkdir -m 700 tls
   cp nginx.conf.example nginx.conf
   ```

   Put the certificate with its chain in `tls/fullchain.pem` and the key in `tls/key.pem`, and run `chmod 600 tls/key.pem`. In `nginx.conf` replace `127.0.0.1` with `correlia` in the three `proxy_pass` lines.

   For your own nginx, copy `nginx.conf.example` into its `http` configuration, for example `/etc/nginx/conf.d/correlia.conf`. Keep `127.0.0.1` and set your own certificate paths.

3. In your copy, set the network of your computers in the `geo` block and your name in `server_name`. Never list Docker's own gateway address. If the network uses IPv6, add its range on a second line.

4. Run `docker compose up -d --wait`. Check the site with `docker compose exec nginx nginx -t`, or `sudo nginx -t` for your own nginx, and then reload your own nginx.

   If Docker reports that port 443 is in use, stop the other program, then run `docker compose up -d --force-recreate --no-deps nginx`. A plain `docker compose up -d` can leave nginx running without a network.

5. From another computer on that network open `https://alerts.example.org/sign-in`. A browser on this server can get 403 from the packaged nginx, because Docker can show it the gateway address instead of yours. If other computers get 403 too, read `docker compose logs nginx`. If every line shows the same Docker address, Docker hides the callers. Then use your own nginx.

The first admin can also be claimed at `https://alerts.example.org/first-admin`. The page at `http://127.0.0.1:18082` can no longer sign in, but `./dead-letters` and senders on this server still work. A browser sends the session cookie to every HTTPS port of the same name, so do not run other services under this name.

The site keeps no error log, because nginx writes full addresses there and a webhook address can hold a token. The access log shows the caller, the method, a safe path, both statuses and the duration.

To renew the certificate, replace the files inside `tls/`, then run:

```sh
docker compose exec nginx nginx -t && docker compose exec nginx nginx -s reload
```

If you replace `nginx.conf` with a new file, run `docker compose up -d --force-recreate --no-deps nginx` instead.

Senders on the listed network post to `https://alerts.example.org/hooks/...` with the credential of their source. Prefer a header to a token in the address. To let in only webhooks, keep the two `if` lines, remove the `location` blocks and add these. With the packaged nginx write `correlia` instead of `127.0.0.1` here too:

```nginx
    location /hooks/ { proxy_pass http://127.0.0.1:18082; }
    location / { return 404; }
```

To go back to this server only:

1. Sign out everywhere. Changing the origin does not end sessions.
2. Remove the packaged nginx while its settings are still saved, with `docker compose rm -sf nginx`, or disable the site in your own nginx.
3. Remove `compose.https.yaml` and `SERVERPOD_ALLOWED_ORIGINS` from `.env` and set `COMPOSE_PROFILES=''`.
4. Run `docker compose up -d --wait`.

## Sign in

Everyone signs in before they can read Alerts or Incidents. [Team roles](../../../docs/sign-in.md#who-may-do-what) decide who can read and work on a team's incidents. Installation admins can work on all incidents. Only they can list and replay failed deliveries.

To become the first admin, take the setup token from the log. Each start prints a new one until someone has used it:

```sh
docker compose logs correlia | grep 'First admin setup token' | tail -n 1
```

Open `http://127.0.0.1:18082/first-admin` on this server, paste the token and enter your address. Read the code from your mail and enter it. The console then opens Incidents. Look for your address and the role "Admin" at the bottom of the navigation. On a small screen, open the menu at the top left. Health checks do not test sign-in, so this is the proof that it works.

Later you sign in at `http://127.0.0.1:18082/sign-in` with the same address and a new code. Use exactly `127.0.0.1`. Sign-in does not work at `localhost`.

The demo mailbox opens no port on this server and sends nothing onward. It forgets its mail when its container is removed. Any address works with it, such as `you@example.test`. Read the newest message with:

```sh
docker compose exec mail \
  wget -q -O - http://127.0.0.1:8025/view/latest.txt
```

## Send an alert

Run `./send-example` while the stack is running. It starts a real Alertmanager inside the stack and gives it one alert, which Alertmanager sends to Correlia's webhook. Look for `CorreliaExample` in the console. The sample rule opens an incident on the first alert and groups by `alertname`. Stop the sender when you are done:

```sh
docker compose -f compose.yaml -f compose.alertmanager.yaml stop alertmanager
```

This is the one command that needs `-f`, because the example sender is not part of your saved choice.

A sender on the same server can post to `http://127.0.0.1:18082/hooks/alertmanager/<source-id>` with the source's bearer. The bearer of the sample source is in `.private/alertmanager.bearer`. Do not put it in a URL, a command argument or a log. Senders on other machines need [HTTPS](#open-correlia-to-your-network-over-https).

## Change sources or rules

1. Read the current revision and snapshot ID:

   ```sh
   docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At -U postgres -d correlia \
     -c 'SELECT c.revision, c."snapshotId" FROM ingest_active_config a JOIN ingest_config_snapshot c ON c."snapshotId"=a."snapshotId" WHERE a.singleton=1;'
   ```

2. Run `docker compose down`.
3. Edit `ingest.yaml`. Set `revision` to the next integer and `expected_active_snapshot` to the ID you just read.
4. For a new source, generate its own 32-byte random credential in unpadded base64url form. Add its reference and value to `.private/server/secrets.json` with `sudo`, and keep the file's owner (10001) and mode (600). Give the value to the sender through a private file. Do not copy the value into `ingest.yaml`.
5. Start the stack with `docker compose up -d --wait`.

If the log says that the guard is stale, someone published another revision. Read the revision and ID again and merge your change with it. A restart without a config change keeps the current revision.

To replay a recorded day, keep the original and replay a private copy through the matching local sources. Observations more than seven days old do not change alert or incident state. If necessary, shift the real firing and recovery times by the same offset so the latest timestamp is at or before replay start. Keep their order, spacing and any absent or sentinel values. On `429` or `503`, honor `Retry-After` and retry that request before sending the next one.

## What the stream keeps

Correlia publishes events and incident changes to the stream `CORRELIA_EVENTS` in the bundled JetStream. The stream keeps the newest 900 MiB. When it is full, it drops the oldest messages first, and a consumer that has not read them cannot get them back. Incidents and alerts are stored in PostgreSQL, so this does not affect them.

## Replay a failed delivery

`./dead-letters` lists and replays failed deliveries. It needs Python 3 on this computer and nothing else. Give it the address of an admin. Each run asks for a new code, does one thing and signs out again:

```sh
./dead-letters you@example.test list
```

It prints `Code requested.` and waits. Read the code from the mailbox in a second terminal and type it at the prompt. The prompt does not show what you type. Never put the code in the command itself.

The reply is one page of up to ten failures. `--limit` changes the page size. If the reply has a `continuation`, pass it to see the next page:

```sh
./dead-letters you@example.test list --continuation VALUE
```

Repair the destination first. Then replay one failure by its `occurrence` number:

```sh
./dead-letters you@example.test replay NUMBER
```

`"queued": 1` means that Correlia sends the original delivery again. Check that it reached the destination. If the script says that Correlia did not answer, list the failures again before you repeat a replay.

A script can pipe the code in. It starts `./dead-letters`, waits for the line `Code requested.` on standard error, reads the new message for that address and writes the code to standard input. A script without access to the mailbox cannot sign in.

## Set up teams

An admin creates teams and gives people a role in them with an example script. It needs Python 3 on this computer and nothing else:

```sh
python3 ../../../correlia_server/tool/team_session.py
```

The script asks for your address and a new code. Then it takes one call per line, prints each reply and signs out on an empty line. Follow [Create a team, step by step](../../../docs/sign-in.md#create-a-team-step-by-step), because a new team hides the alerts that carry its key from everyone else at once. An alert that is or was in an incident of another team follows that team instead, once the incident has crossed its threshold. Run the query of its first step from this folder, with `psql` replaced by `docker compose exec -T --user postgres postgres psql -U postgres`.

On a new installation, start with rules that name no team. After you have become the first admin, create the teams and add their members. Then set `team` in the rules as in [Change sources or rules](#change-sources-or-rules). If a rule names a team that does not exist, Correlia does not start.

## Back up

A backup needs three things from the same moment: the database volume, the stream volume and this folder with its hidden files. Make it while the stack is stopped. Set `backup` to a new file outside this folder:

```sh
set -euo pipefail
umask 077
backup=/srv/backup/correlia-$(date +%Y%m%d-%H%M%S).tar
test ! -e "$backup"
docker compose stop
sudo tar --numeric-owner -cpf "$backup" -C / \
  "${PWD#/}" \
  "$(docker volume inspect -f '{{.Mountpoint}}' correlia-production_postgres-data | cut -c2-)" \
  "$(docker volume inspect -f '{{.Mountpoint}}' correlia-production_nats-data | cut -c2-)"
sudo tar -tf "$backup" | grep -E '/(PG_VERSION|jetstream/|storage\.key)$'
```

`sudo` is necessary because `tar` cannot otherwise read `.private/server`. The last command must list a `PG_VERSION` file, a `jetstream` folder and `storage.key`. The archive holds every password, so keep it private. After a routine backup, start the stack again. During an update or a restore, leave it stopped.

Correlia needs this physical copy of PostgreSQL. A dump from `pg_dump` loses internal numbers that Correlia stores.

## Restore

Restore into empty places only, with the image from the backup. Never start an older image on newer data.

1. Choose the archive to restore, for example the one from before a failed update. Put its exact name in `restore`, and check that the list shows the three entries from [Back up](#back-up):

   ```sh
   restore=/srv/backup/correlia-20261225-101500.tar
   sudo tar -tf "$restore" | grep -E '/(PG_VERSION|jetstream/|storage\.key)$'
   ```

2. If a failed installation is still here, stop it and [back it up](#back-up) too. That makes a second archive with a new name. Do not restore from it. Move the folder away. Then remove its containers and its two volumes by their exact names, `correlia-production_postgres-data` and `correlia-production_nats-data`.
3. Create the two empty volumes and unpack the archive. This puts the folder and both volumes back where they were:

   ```sh
   docker volume create --label com.docker.compose.project=correlia-production \
     --label com.docker.compose.volume=postgres-data correlia-production_postgres-data
   docker volume create --label com.docker.compose.project=correlia-production \
     --label com.docker.compose.volume=nats-data correlia-production_nats-data
   sudo tar --numeric-owner --same-owner -xpf "$restore" -C /
   ```

4. If the image of that version is gone, unpack the checked source of the same version in a fresh folder and run `docker compose build correlia` in its `tool/evaluation/bundle` folder. Then, in the restored folder, start the stack with `docker compose up -d --wait`.
5. Sign in and check an incident you know before you resume the senders.

## Update

Read the release notes first. For 0.2.0, [allow time for the firing-alert index](../../../docs/ingest-pipeline.md#upgrade-for-team-reads).
Let workers finish pending work after you pause the senders. Reload open consoles after the upgrade.

If you installed before the choice was saved in `.env`, [save it there](#choose-your-setup-once) first. Otherwise the commands below start Correlia without your mail file, and nobody can sign in.

1. While the old version still runs, [check and unpack](https://github.com/sh1ny/correlia/blob/main/README.md#install-with-docker-compose) the new release beside it. In the new `tool/evaluation/bundle` folder run `docker compose build correlia`, but not `./setup`. The old image and the old folder stay.
2. Go back to the old folder and stay there until the backup in step 4 is made. A backup from the new folder would miss your passwords and keys. Pause the senders. Read the current revision and snapshot ID as in [Change sources or rules](#change-sources-or-rules).
3. Only if the release notes say that `output-nats` has a new version, finish the queued work with the old release. Repair and replay failed deliveries, then check:

   ```sh
   docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At -U postgres -d correlia -c "
     SELECT (SELECT count(*) FROM raw_inbox WHERE status = 'pending') AS pending,
            (SELECT count(*) FROM outbox WHERE output_kind = 'plugin'
               AND status IN ('queued', 'delivering', 'dead')) AS unfinished;"
   ```

   Both numbers must be 0. Stop only Correlia with `docker compose stop correlia` and check again, because work can arrive late. If a number is not 0, start the old release again and finish the work. Do not delete it. Waiting work needs the old plugin version, and an image contains only one.

4. [Back up](#back-up), and do not start the stack again yet.
5. Go to the new `tool/evaluation/bundle` folder and copy your own files into it. Set `old` to the folder that ran until now:

   ```sh
   old=/srv/correlia-0.1.0/tool/evaluation/bundle
   for name in .env .private ingest.yaml nginx.conf tls; do
     if sudo test -e "$old/$name"; then sudo cp -a -- "$old/$name" .; fi
   done
   ```

   `.env` holds your choice of mail and HTTPS. Compare your site with the new `nginx.conf.example` and take over what changed. If `output-nats` has a new version, set it in `ingest.yaml`, set the next `revision` and set `expected_active_snapshot` to the ID from step 2.
6. Start the stack with `docker compose up -d --wait`. The new folder has the same project name, so it uses the same data, and it updates the database by itself. With your own nginx, reload it if you changed the site.
7. Sign in, check an incident, send one alert and check that it reaches its destination. With HTTPS, also open the site from another computer. Then resume the senders.

If the update fails, stop the stack and [restore](#restore) the archive from step 4. It brings back the old folder with the old data. Do not start the old image on the updated data. Keep the old image and folder until you trust the new version, and never run both at once.
