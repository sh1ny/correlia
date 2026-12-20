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

## Sign in

The console asks you to sign in with a code sent by mail. The bundle runs its own mail catcher, so codes never leave this computer and the stack keeps no mail after it stops.

1. Get a first-admin token. The command's output stays out of the container log:
   ```sh
   docker compose exec -T correlia /opt/correlia/bin/main access first-admin-token --mode development
   ```
2. Open the printed address, enter the token and your mail address, and ask for a code.
3. Read the code in the inbox at `http://localhost:18025`. Sign in to the inbox as `evaluation` with the password after `evaluation:` in `.private/inbox.password`. Use `localhost` for the inbox and `127.0.0.1` for the console: the browser then never sends the console's session cookie to the inbox.
4. Enter the code. You are now the first admin. The console has no people page yet. Invite other people with the `access invite` command, giving a role of `viewer`, `operator` or `admin`; they sign in the same way with their own address:
   ```sh
   docker compose exec -T correlia /opt/correlia/bin/main access invite <address> <role> --mode development
   ```

A signed-in admin can read the people list and end a person's sessions through the API: `people.list` and `people.endSessions` are JSON `POST` requests to `http://127.0.0.1:18080/people/list` and `http://127.0.0.1:18080/people/endSessions`. A request must carry the session cookie, `Origin: http://127.0.0.1:18082` and `x-serverpod-auth-mode: cookie`. Keep the cookie in a private file and pass the headers with `curl --header @<file>`, never on the command line.

Setup writes the inbox password with the other private files and never prints it. If the file is missing, Compose stops the start before any container runs, with `bind source path does not exist` and the path of `.private/inbox.password`. If the file is unreadable, the start stops in its preflight, which names the file. In either case, remove the file if it exists and run `./setup`: it adds a new inbox password and changes no other file or volume.

The evaluation host is for one person. Loopback does not separate the users of this computer. This is what a local program can do with each thing it may hold:

| A local program holding | Can |
|---|---|
| nothing | reach the console and the inbox's sign-in prompt, ask for a code for any address, spend the shared wrong-entry budget, and, until a later change gives them roles, run the rule simulator (which shows a stored event's labels and diagnostics) and the mapping preview |
| an unused code | sign in its own address while the code is live |
| the first-admin token, while no admin exists | start the first-admin claim with any mailbox |
| a session cookie | act as that session until it ends |
| a session's public handle alone | nothing: it signs nobody in |
| the inbox password | read every code in the inbox |
| the service secret | verify codes and open Insights |
| a machine credential, such as the webhook bearer or the queue-tools token | act within that credential's scope |
| read access to `.private/`, or the account that runs Docker | all of the above: `.private/` holds both the inbox password and the service secret, and that account acts as the server itself, including standing in for the database the `access` commands use |

A program that only reaches the inbox port gets no mail without the inbox password. These conditions also apply:

- A service on another port of the same host name receives the console's cookie. A different cookie name does not stop that.
- Script running on the console's origin can make calls through the browser without reading the cookie.
- Any local caller can spend the shared wrong-entry budget of 100 wrong codes per 10 minutes. Every code entry is then refused until the window ends, for up to 10 minutes. Wait for the window to end. If it keeps happening, find and stop the local program that sends wrong codes.
- A code request gives the same answer for every address, but not in the same time.
- Raising a person's role also raises their live sessions and any pending code. If you suspect a copied session or code, end that person's sessions first with `people.endSessions`, which also voids the pending code, and then raise the role. This does not help when someone else controls the person's mailbox.

Sessions end after 12 hours without use, at sign-out, or when an admin ends them with `people.endSessions`.

Use the bundle's `correlia-eval` project. Leave `COMPOSE_PROJECT_NAME` unset and do not pass `-p` to Compose. Run setup as the install folder's owner with access to Docker. Do not run `sudo ./setup` in a folder owned by your normal account. Keep `.private/` and `ingest.yaml` in that folder. Setup will not rotate credentials or replace missing credentials for an existing data volume. Restore the matching files from backup if they are missing.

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

## Upgrade without losing data

Use the existing installation folder and the fixed `correlia-eval` project. Stage the new bundle in a different folder and load its image there. Do not run setup or start the staged stack. Keep the old image, public bundle files, `ingest.yaml` and `.private/` together as a private backup.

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
4. Save the two stopped data volumes as described below. Then run `docker compose down` without `-v`. Replace only shipped bundle files in the original installation, then run `./setup`: an install made before sign-in gains its inbox password, and setup changes no other file or volume. If the plugin checksum changed, set the output definition's `sha256` in the retained `ingest.yaml` to `digest`, set the next revision, and use the recorded snapshot ID as its guard. Run `docker compose up --wait` without the queue-tools override. The new image applies migrations before opening the two local ports. Step 0026 rejects the old writer markers. It does not prevent an old process from starting, so never start an old binary against migrated volumes.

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

### Restore a backup taken with this bundle

A restore brings back the backup's people and roles as they were when the backup was made. A person removed or given a lower role after the backup is back as they were then, and can ask for a code again. Ending sessions does not change that. A later restore change will bring people and roles in line with changes made after the backup. Until then, check the people with `people.list` after a restore.

Which steps to follow depends on the backup:

- **Rolling back to the previous bundle** with its pre-upgrade backup, image and private files: follow the steps above. That bundle has no sign-in, and no session reset runs.
- **A backup from before sign-in, restored onto this bundle:** restore the volumes with the backup's `ingest.yaml` and `.private/` and this bundle's shipped files in place. Run `./setup` before starting: the backup's private files have no inbox password, and setup adds one and changes no other file or volume. Then run `docker compose up --wait`. The start adds the people tables. Create the first admin with a new token, as in [Sign in](#sign-in).
- **A backup taken with this bundle, restored onto it:** restore the volumes with the backup's `ingest.yaml` and `.private/`, then start only PostgreSQL and end every restored session before anything else runs:
  ```sh
  docker compose up --wait postgres &&
    docker compose run --rm --no-deps --entrypoint /bin/sh correlia /install/reset-sessions &&
    docker compose up --wait
  ```
  The `&&` starts the stack only if `reset-sessions` exits 0. The script ends every session and voids every sign-in code and first-admin claim in the restored database. It runs no migration and no server, and needs neither NATS nor the mail catcher.

  If it refuses and says nothing changed, fix what it names and run it again. A key-check refusal means the private files do not belong to this backup: restore the matching `.private/`.

  If it says the outcome is unknown, the reset may or may not have ended the restored sessions, and nothing you can read now proves which. Keep Correlia stopped. Choose one: restore the volumes again, or decide to end every session that exists now and run `reset-sessions` for that.
