# Correlia evaluation

Use Linux x86-64 with rootful Docker Engine 29.6.0 and Compose 5.1.4, or Engine 29.10.2 and Compose 5.8.1. Keep the bundle together in one install folder outside the development checkout. Preserve the shipped permissions when copying bundle files, including on upgrade and restore (`cp -p` for files or `cp -a` for the directory). Load its local image before starting:

```sh
docker load -i correlia-image.tar
```

Compose uses the image named in `image-reference`. It does not pull or build that image.

Prepare the private files and start the stack:

```sh
./setup
docker compose up --wait
```

Open `http://127.0.0.1:18082/incidents`. If the first Windows request fails, check that the Linux stack is ready and retry: WSL may not have registered the IPv4 port yet. Do not forward the ports to another machine.

Use the bundle's `correlia-eval` project. Leave `COMPOSE_PROJECT_NAME` unset and do not pass `-p` to Compose. Run setup as the install folder's owner with access to Docker. Do not run `sudo ./setup` in a folder owned by your normal account. Keep `.private/` and `ingest.yaml` in that folder. Setup will not rotate credentials or replace missing credentials for an existing data volume. Restore the matching files from backup if they are missing.

`.private/passwords.yaml` holds two values for sign-in, `emailSecretHashPepper` and `serverSideSessionKeyHashPepper`. Setup makes both once and never changes them. If only one is there, or one is damaged, setup and startup both stop and name it. Put the original file back. Without the original session value, everyone has to sign in again. Without the original email value, only codes that are still waiting stop working.

If a first setup was interrupted and setup reports `ingest.yaml` without `.private/` or any data volumes, move `ingest.yaml` aside and remove any `.setup-*` scratch directories from this install folder. They may contain unused credentials. Then rerun `./setup`.

Stop the stack and inspect its exit status:

```sh
docker compose stop
docker compose ps -a
```

Docker does not restart this evaluation automatically. To start again after a crash or daemon restart, remove the stopped containers without removing their volumes:

```sh
docker compose down
docker compose up --wait
```

Do not add `-v` to `docker compose down`. The existing installation owns the PostgreSQL and JetStream volumes.

## Send an alert

Run `./send-example`. This starts a real Alertmanager on `127.0.0.1:19093`, submits a fixture to Alertmanager, and lets it send the authenticated webhook. Open the console and look for `CorreliaEvaluation`. The sample rule opens an incident on the first alert and groups by `labels.alertname`. Stop the sender when finished:

```sh
docker compose -f compose.yaml -f compose.alertmanager.yaml stop alertmanager
```

A sender or replay process on the same computer can post to `http://127.0.0.1:18082/hooks/alertmanager/<source-id>`. Read the source's bearer from a private file. The bundled Alertmanager reads `.private/alertmanager.bearer`; do not put that value in a URL, command argument or log.

Remote senders cannot connect. Correlia can publish to its own JetStream, but it has no outbound network access. It cannot pull from a real Icinga2, query a remote enrichment service or publish to an outside NATS broker.

To edit sources or rules, read the current revision and snapshot ID:

```sh
docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At -U postgres -d correlia \
  -c 'SELECT c.revision, c."snapshotId" FROM ingest_active_config a JOIN ingest_config_snapshot c ON c."snapshotId"=a."snapshotId" WHERE a.singleton=1;'
```

Stop the stack with `docker compose down` before publishing changes. Set `revision` to the next integer and `expected_active_snapshot` to the ID you just read. For a new source, generate its own 32-byte random credential in unpadded base64url form. Add its reference and value to the private import JSON file and give the value to the sender through a private file. Do not copy the value into `ingest.yaml`. Run `docker compose up --wait`. If the guard is stale, reconcile with the actual current revision rather than forcing publication. A restart with no config change preserves the current revision.

To replay a recorded day, keep the original and replay a private copy through the matching local sources. Observations more than seven days old do not change alert or incident state. If necessary, shift the real firing and recovery times by the same offset so the latest timestamp is at or before replay start. Keep their order, spacing and any absent or sentinel values. On `429` or `503`, honor `Retry-After` and retry that request before sending the next one.

## Sign in

Everything in the console works without signing in for now. To try sign-in, start the stack with the bundled mailbox:

```sh
docker compose -f compose.yaml -f compose.mail.yaml up --wait
```

The mailbox runs inside the private network. It opens no port on this computer and sends nothing onward. It keeps mail only until its container is removed. Pass both files to `docker compose stop` and `down` as well. If you restart the stack without the mailbox, Correlia can no longer reach it. Read the newest message with:

```sh
docker compose -f compose.yaml -f compose.mail.yaml exec mail \
  wget -q -O - http://127.0.0.1:8025/view/latest.txt
```

To become the first admin, take the setup token from the log. Each start prints a new one until someone has used it:

```sh
docker compose logs correlia | grep 'First admin setup token' | tail -n 1
```

Put the token and your address in the first call, then the emailed code in the second:

```sh
curl --fail-with-body --header 'Content-Type: application/json' --data @- \
  http://127.0.0.1:18080/firstAdmin/requestCode <<'JSON'
{"token": "TOKEN", "email": "you@example.test"}
JSON
curl --fail-with-body --header 'Content-Type: application/json' --data @- \
  http://127.0.0.1:18080/firstAdmin/claim <<'JSON'
{"token": "TOKEN", "email": "you@example.test", "code": "CODE"}
JSON
```

The second reply contains your session token. Treat it like a password. Health checks do not test sign-in, so a completed claim is the proof that it works in this image.

`CORRELIA_SMTP_PORT` and `CORRELIA_SMTP_SENDER` in the environment of `docker compose` change the port and the sender address. The defaults are `1025` and `correlia@localhost`. The mail server must be inside the private network. Without one, no codes arrive and everything else keeps working.

## Upgrade without losing data

Use the existing installation folder and the fixed `correlia-eval` project. Stage the new bundle in a different folder and load its image there. Do not run setup or start the staged stack. Copy the old image, public bundle files, `ingest.yaml` and `.private/` together to a private backup before you change anything. You need the old `.private/` if you have to go back, because the previous release rejects a `passwords.yaml` that has the sign-in values.

1. Pause senders and other incident writers. Keep the old stack running while it finishes queued work. In the existing install folder, set `staged` to the absolute path of the new bundle and read its plugin checksum:
   ```sh
   candidate=$(cat "$staged/image-reference")
   digest=$(docker run --rm --pull never --network none --entrypoint sha256sum \
     "$candidate" /opt/correlia/plugins/output-nats | cut -d ' ' -f 1)
   docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At \
     -v candidate_sha256="$digest" -U postgres -d correlia < "$staged/upgrade-check.sql"
   ```
   Do not replace the old executable while the check reports pending work or a replayable delivery that still needs it. A full JetStream volume can leave work queued. Restore space or repair the original destination without deleting pending work, then rerun the check.
2. If a failed delivery still blocks the upgrade, fix its destination and replay it on the **old** stack. Enable the existing queue tools only for this maintenance:
   ```sh
   ./setup queue-ops
   docker compose down
   docker compose -f compose.yaml -f compose.queue-ops.yaml up --wait
   curl --fail-with-body --header @.private/queue-authorization.header \
     --header 'Content-Type: application/json' --data '{"filter":{"kind":"delivery"},"limit":10}' \
     http://127.0.0.1:18080/deadLetter/list
   ```
   Use the numeric `occurrence` from that reply. Replace `NUMBER` below with the occurrence you intend to replay:
   ```sh
   curl --fail-with-body --header @.private/queue-authorization.header \
     --header 'Content-Type: application/json' --data '{"kind":"delivery","occurrence":NUMBER}' \
     http://127.0.0.1:18080/deadLetter/replay
   ```
   To list more results, pass the returned `continuation` string in the next list request. Wait for the delivery to reach JetStream and rerun the check. If the destination cannot be repaired, wait for normal dead-letter expiry. The default is 14 days. Expiry records an undelivered output and does not remove its incident. Do not delete queue rows or reduce the retention period.

   If queue setup was interrupted and reports an incomplete pair, stop Correlia. Remove only `.private/queue-auth.json` and `.private/queue-authorization.header`, then rerun `./setup queue-ops`. This replaces the maintenance token, not the database password, webhook bearer or storage key.
3. Stop and verify the exit of **every** old Correlia process sharing this database. For this stack, run `docker compose stop host-relay inside-relay correlia` and inspect `docker compose ps -a`. Rerun the same drain check while PostgreSQL is still running. Record the current revision and snapshot ID. Keep old writers stopped. The new image checks again before migration, but it does not support a mixed-version upgrade.
4. Save the two stopped data volumes as described below. Then run `docker compose down` without `-v`. Replace only shipped bundle files in the original installation. If the plugin checksum changed, set the output definition's `sha256` in the retained `ingest.yaml` to `digest`, set the next revision, and use the recorded snapshot ID as its guard. Run `./setup`. On the first upgrade to a release with sign-in it adds the two sign-in values and leaves every other value alone. Startup never adds them. Then run `docker compose up --wait` without the queue-tools override. The new image applies migrations before opening the two local ports. Step 0026 rejects the old writer markers. It does not prevent an old process from starting, so never start an old binary against migrated volumes.

   After the upgrade, prove sign-in as described in [Sign in](#sign-in). A healthy stack does not show that sign-in works.

If the new release stops with `upgrade blocked` or another refusal from the drain check, it has not changed the database. To finish the old work, run `docker compose down` and put back the old bundle files, `ingest.yaml` and `.private/` from your private backup, all three together. The old release rejects a `passwords.yaml` with the sign-in values. Start the old stack, finish the work, then repeat the steps from the drain check, including `./setup`. Once the log shows `Applied database migration`, never start the old release on these volumes. Use the restore steps below instead.

### Back up the stopped volumes

Use Bash for the commands below. Set `backup_dir` to a new private directory outside the installation. Keep the previous image and the matching bundle, `ingest.yaml` and `.private/` there. Run the following in the installation folder. Verify both services exited before making the archives.

```sh
set -euo pipefail
umask 077
set -o noclobber
old_image=$(cat image-reference)
docker compose stop nats postgres
docker compose ps -a nats postgres
docker volume inspect correlia-eval_postgres-data correlia-eval_nats-data >/dev/null

archive_volume() {
  docker run --rm --pull never --network none --user 0:0 --entrypoint tar \
    --mount "type=volume,source=$1,target=/state,readonly" "$2" \
    --numeric-owner -cpf - -C /state . > "$3"
}

archive_volume correlia-eval_postgres-data "$old_image" "$backup_dir/postgres-before.tar"
archive_volume correlia-eval_nats-data "$old_image" "$backup_dir/nats-before.tar"
(
  cd "$backup_dir"
  tar -tf postgres-before.tar >/dev/null
  tar -tf nats-before.tar >/dev/null
  sha256sum postgres-before.tar nats-before.tar > volumes.sha256
)
```

Keep both archives. Correlia stores PostgreSQL table OIDs and transaction IDs, which a logical restore does not preserve. Do not use `pg_restore` for this recovery.

### Restore the pre-upgrade backup

This replaces both current data volumes with the saved pair, not just the database. Leave senders stopped. Use the `archive_volume` function from the backup steps and the same project in the same install folder.

1. With the **current** bundle still in place, run `docker compose down` without `-v`. Confirm the selected Docker context and the exact `correlia-eval_postgres-data` and `correlia-eval_nats-data` volumes. Check both pre-upgrade archives and save separate copies of the **current** volumes before removing either one:
   ```sh
   set -euo pipefail
   umask 077
   set -o noclobber
   (
     cd "$backup_dir"
     sha256sum --check volumes.sha256
     tar -tf postgres-before.tar >/dev/null
     tar -tf nats-before.tar >/dev/null
   )
   upgraded_image=$(cat image-reference)
   docker volume inspect correlia-eval_postgres-data correlia-eval_nats-data >/dev/null
   archive_volume correlia-eval_postgres-data "$upgraded_image" "$backup_dir/postgres-upgraded.tar"
   archive_volume correlia-eval_nats-data "$upgraded_image" "$backup_dir/nats-upgraded.tar"
   tar -tf "$backup_dir/postgres-upgraded.tar" >/dev/null
   tar -tf "$backup_dir/nats-upgraded.tar" >/dev/null
   ```
   If any archive is missing, unreadable or has the wrong checksum, stop. Keep the current volumes intact.
2. Put back the previous bundle files, `ingest.yaml` and `.private/`. Load the retained image if necessary and set `old_image=$(cat image-reference)` using that bundle. Confirm that you intend to replace both volumes with the backups. Then remove only the two exact volumes:
   ```sh
   docker volume rm correlia-eval_postgres-data correlia-eval_nats-data
   docker compose create --no-build --pull never postgres nats
   ```
   `create` does not start either service.
3. Restore both archives before starting anything:
   ```sh
   restore_volume() {
     docker run --rm -i --pull never --network none --user 0:0 --entrypoint tar \
       --mount "type=volume,source=$1,target=/state" "$old_image" \
       --numeric-owner --same-owner -xpf - -C /state < "$2"
   }

   restore_volume correlia-eval_postgres-data "$backup_dir/postgres-before.tar"
   restore_volume correlia-eval_nats-data "$backup_dir/nats-before.tar"
   docker compose up --wait
   ```
   Verify the pre-upgrade incident and retained delivery. If extraction or startup fails, leave Correlia stopped and keep all the archives.
