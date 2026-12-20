# Alertmanager compatibility captures and end-to-end check

## Retries under pressure

Correlia returns `503` with `Retry-After` for shared inbox, storage and blocking-output
pressure and when an `alertmanager` source exceeds its per-process rate budget.
Alertmanager 0.35.1 retries the webhook on `5xx` within the current notification flush.
It uses jittered exponential backoff and does not honor `Retry-After` for this receiver.
A `429` is final for that flush.

If many groups fire at once, they retry independently and still compete for admission.
Group related alerts, monitor `reason=rate_limit` on each Correlia API replica, and size
the source's rate and burst for its expected notification traffic. A long outage or an
overly small source budget can still outlast the notification's retry window. The
protected queue status distinguishes inbox and storage pressure; the ingress log gives
the reason for an individual refusal.

## Thanos Ruler through Alertmanager

Send Ruler alerts to Alertmanager using its v2 API, then configure
Alertmanager's webhook receiver to send firing and resolved notifications to
`/hooks/alertmanager/<source-uuid>` using that source's bearer credential.
Use an `alertmanager` source, not `thanos`: Ruler does not post directly to
Correlia. Set `--alert.query-url` on Ruler and `--web.external-url` on
Alertmanager to their valid HTTP(S) URLs so notifications carry usable links.
See [the capture matrix](../../tool/README.md#thanos-ruler-captures) for the
four Ruler releases verified through Alertmanager.

For Ruler HA, give each replica a distinct external label, for example
`--label='replica="a"'` and `--label='replica="b"'`. On both Rulers, add
`--alert.label-drop=replica` so the label is removed before Alertmanager
receives the alert. With the other identity labels equal, both replicas then
produce one Correlia fingerprint. A second option is to keep the label in
the notification and set `"excluded_identity_labels": ["replica"]` on the
Correlia source. Without either setting, the two replica values produce two
fingerprints for the same rule.

For multi-tenant Thanos, configure one Correlia `alertmanager` source per
tenant with its own credential and distinct namespace. Route each tenant's
notifications to that source, for example by giving each tenant a separate
Alertmanager. The default `THANOS-TENANT` header (for example,
`THANOS-TENANT: team-a`) belongs on Ruler's query requests to Thanos Query or
on Ruler's remote writes to Thanos Receive when those services use header
tenancy. Match the header name configured on Query (`--query.tenant-header`)
or Receive (`--receive.tenant-header`). Do not forward it to select a Correlia
tenant or namespace: Correlia does not read it, and a header on a delivery
changes neither identity nor routing.

## Reproduce the captures

The supported matrix is the latest patch of each minor from 0.16 through 0.35. The change's evidence contains one firing and one resolved notification per minor. They came from `prom/alertmanager:<version>` Docker images on Linux host networking, each on a separate local port, with clustering disabled. A loopback Python receiver recorded the actual webhook. The route groups by `alertname`, waits 1 second, uses a 2-second group interval and sends resolved notifications. `CapTest` was posted to `/api/v2/alerts`, then posted again with an explicit past `endsAt`. JSON keys were sorted and indented, and only `externalURL` was normalized to `http://alertmanager.example:9093`; timestamps remain actual capture times.

From the repository root, with Docker, Python 3 and curl available, add a release's pair to a scratch directory:

```sh
mkdir -p /tmp/my-am-captures
tool/alertmanager_capture.sh /tmp/my-am-captures v0.35.0 v0.16.2
```

The script removes its own `amcap-*` container and temporary files on normal exit, failure or interruption. It does not remove Docker images. Compare against the fixtures in `correlia_server/test/unit/ingest/fixtures/alertmanager/` (the original captures are archived in `openspec/changes/archive/2026-11-13-alertmanager-webhook-compat/evidence/alertmanager-captures/`) after ignoring only alert `startsAt` and `endsAt` timestamps. To extend the supported matrix, capture the new release, review both actual payloads and copy them into the fixture directory used by the version-matrix test. Do not hand-author a payload. Delete the scratch output and any images you pulled for this check when finished.

## Isolated real-Alertmanager check

This is a local development-only demonstration, not a production deployment. It uses a private test-mode embedded PostgreSQL, loopback-only Alertmanager, an unauthenticated loopback NATS server and test credentials. It does not use PostgreSQL port 5432 or existing Correlia listeners. Commands below are run from the repository root in one Bash session. Pick unused ports before starting; these examples use 18080–18082, 19093, and 19025–19026 for a local mail catcher that receives the sign-in codes. Build the console into this demo's private directory, not the running server's web directory.

```bash
mise run setup
mise run plugins:build
export DEMO_DIR="$(mktemp -d /tmp/correlia-am-e2e-XXXXXXXX)"
chmod 700 "$DEMO_DIR"
(cd correlia_flutter && mise exec -- flutter build web --base-href / \
  --output "$DEMO_DIR/web" --dart-define=SERVER_URL=http://localhost:18080/)
mkdir -m 700 "$DEMO_DIR/plugins"
cp build/plugins/output-nats build/plugins/natsdev "$DEMO_DIR/plugins/"
chmod 700 "$DEMO_DIR/plugins/"*
export CORRELIA_PLUGIN_DIR="$DEMO_DIR/plugins"
export CORRELIA_INGEST_CONFIG="$DEMO_DIR/ingest.json"
export CORRELIA_INGEST_SECRETS="$DEMO_DIR/secrets.json"
export AM_CONTAINER="am-e2e-${DEMO_DIR##*-}"
export MAIL_CONTAINER="mail-e2e-${DEMO_DIR##*-}"
docker run -d --name "$MAIL_CONTAINER" --network host axllent/mailpit:v1.35.1 \
  --smtp 127.0.0.1:19025 --listen 127.0.0.1:19026
# Keep natsdev stdin open; it shuts down when stdin reaches EOF.
mkfifo "$DEMO_DIR/nats.stdin"
exec 9<>"$DEMO_DIR/nats.stdin"
"$CORRELIA_PLUGIN_DIR/natsdev" serve --port 0 --store "$DEMO_DIR/nats" \
  <"$DEMO_DIR/nats.stdin" 9>&- >"$DEMO_DIR/nats.log" 2>&1 &
NATS_PID=$!
```

Wait for `ready nats://127.0.0.1:<port>` in `"$DEMO_DIR/nats.log"`, then use the printed URL (do not guess it):

```bash
export NATS_URL="$(awk '/^ready nats:\/\// {print $2; exit}' "$DEMO_DIR/nats.log")"
test -n "$NATS_URL" || { echo 'NATS is not ready yet'; false; }
"$CORRELIA_PLUGIN_DIR/natsdev" stream --url "$NATS_URL"
"$CORRELIA_PLUGIN_DIR/natsdev" sub --url "$NATS_URL" 9>&- >"$DEMO_DIR/sub.log" 2>&1 &
SUB_PID=$!
```

The server sends sign-in codes through a `signInMail` block in its run-mode config. Add one for this check to the test config. The commands keep a copy of the file as it was, so teardown puts back exactly that file, with any edits you had before the check. Do not commit the block.

```bash
! grep -q '^signInMail:' correlia_server/config/test.yaml || { echo 'test.yaml already has a signInMail block'; false; }
cp correlia_server/config/test.yaml "$DEMO_DIR/test.yaml.before"
cat >> correlia_server/config/test.yaml <<'EOF'
signInMail:
  host: 127.0.0.1
  port: 19025
  sender: correlia@demo.invalid
  security: none
EOF
cp correlia_server/config/test.yaml "$DEMO_DIR/test.yaml.with-mail"
```

Wait for `ready` in `"$DEMO_DIR/sub.log"` before sending alerts: the subscriber is live-only. Create a source token and a separate encryption key for this private database. The token file is mounted read-only into Alertmanager. Keep both files and the secret import out of Git and logs.

```bash
umask 077
openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n' > "$DEMO_DIR/token"
(set -o noclobber; openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n' > "$DEMO_DIR/correlia-secret.key")
export PLUGIN_SHA="$(sha256sum "$CORRELIA_PLUGIN_DIR/output-nats" | cut -d' ' -f1)"
python3 - <<'PY'
import json, os
from pathlib import Path
p = Path(os.environ['DEMO_DIR'])
source = '11111111-1111-4111-8111-111111111111'
output = '22222222-2222-4222-8222-222222222222'
(p / 'secrets.json').write_text(json.dumps({'alertmanager-token-v1': (p / 'token').read_text()}))
config = {'format_version': 1, 'revision': 1,
  'sources': [{'id': source, 'enabled': True, 'token_ref': 'alertmanager-token-v1',
               'path_token_enabled': False, 'body_limit_bytes': 1048576,
               'excluded_identity_labels': [], 'output_ids': [output]}],
  'outputs': [{'id': output, 'kind': 'plugin', 'plugin': 'output-nats',
               'sha256': os.environ['PLUGIN_SHA'],
               'config': {'server': os.environ['NATS_URL'], 'stream': 'CORRELIA_EVENTS'},
               'secret_refs': {}}]}
(p / 'ingest.json').write_text(json.dumps(config))
PY
chmod 600 "$DEMO_DIR/token" "$DEMO_DIR/secrets.json" "$DEMO_DIR/correlia-secret.key"
```

Start the server in a **second terminal**, from the repository root. Replace `DEMO_DIR` with the path printed by `echo "$DEMO_DIR"` in the first terminal; it contains no credential itself. Keep this terminal open and wait for startup and migrations to finish. Server output is redirected to a file so the process does not lose its logging pipe.

```bash
export DEMO_DIR=/tmp/correlia-am-e2e-REPLACE_ME
export CORRELIA_PLUGIN_DIR="$DEMO_DIR/plugins"
export CORRELIA_INGEST_CONFIG="$DEMO_DIR/ingest.json"
export CORRELIA_INGEST_SECRETS="$DEMO_DIR/secrets.json"
export CORRELIA_SECRET_KEY_FILE="$DEMO_DIR/correlia-secret.key"
export SERVERPOD_API_SERVER_PORT=18080 SERVERPOD_INSIGHTS_SERVER_PORT=18081
export SERVERPOD_WEB_SERVER_PORT=18082 SERVERPOD_DATABASE_PORT=0
export SERVERPOD_DATABASE_DATA_PATH="$DEMO_DIR/pgdata"
export SERVERPOD_ALLOWED_ORIGINS=http://localhost:18082
export CORRELIA_TEST_CONSOLE_DIR="$DEMO_DIR/web"
(cd correlia_server && mise exec -- dart bin/main.dart --mode test --apply-migrations) >"$DEMO_DIR/server.log" 2>&1
```

Back in the first terminal, check `"$DEMO_DIR/server.log"` for successful startup, then run each of 0.35.0 and 0.27.0 in turn. The container uses host networking, and the token file is mounted at the same absolute path. Replace `AM_VERSION` to repeat after removing the previous container.

```bash
export AM_VERSION=v0.35.0
cat > "$DEMO_DIR/am.yml" <<EOF
route:
  receiver: correlia
  group_by: [alertname]
  group_wait: 1s
  group_interval: 2s
  repeat_interval: 1h
receivers:
  - name: correlia
    webhook_configs:
      - url: http://127.0.0.1:18082/hooks/alertmanager/11111111-1111-4111-8111-111111111111
        send_resolved: true
        http_config:
          authorization:
            type: Bearer
            credentials_file: $DEMO_DIR/token
EOF
docker run -d --name "$AM_CONTAINER" --user 0:0 --network host \
  -v "$DEMO_DIR/am.yml:/etc/alertmanager/alertmanager.yml:ro" \
  -v "$DEMO_DIR/token:$DEMO_DIR/token:ro" "prom/alertmanager:$AM_VERSION" \
  --config.file=/etc/alertmanager/alertmanager.yml --storage.path=/alertmanager \
  --web.listen-address=127.0.0.1:19093 --cluster.listen-address=
```

Wait until `curl -fsS http://127.0.0.1:19093/-/ready` succeeds. Post a firing alert, then inspect the console **before** resolving it:

```bash
export STARTS_AT="$(date -u -d '1 minute ago' +%Y-%m-%dT%H:%M:%SZ)"
python3 - <<'PY' | curl -fsS -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:19093/api/v2/alerts
import json, os
print(json.dumps([{'labels': {'alertname': 'CompatibilityDemo', 'instance': 'demo-' + os.environ['AM_VERSION'] + ':9100', 'severity': 'warning'},
                   'annotations': {'summary': 'compatibility demo'}, 'startsAt': os.environ['STARTS_AT']}]))
PY
```

Sign in before you read the console: every console read needs a signed-in person. In the first terminal, ask the new installation for its one-time first-admin token. It prints `First-admin token: <token>`; keep the token out of evidence and logs.

```bash
(cd correlia_server && SERVERPOD_DATABASE_PORT=0 \
  SERVERPOD_DATABASE_DATA_PATH="$DEMO_DIR/pgdata" \
  SERVERPOD_ALLOWED_ORIGINS=http://localhost:18082 \
  mise exec -- dart bin/main.dart access first-admin-token --mode test)
```

Open <http://localhost:18082/first-admin> in a local browser. The console shows the first-admin page: enter the token and an address of your choice, then read the code from the mail catcher at <http://127.0.0.1:19026/> and enter it. Open the catcher only at that `127.0.0.1` address, so the console's `localhost` cookie never reaches it. The console then shows the incident list, signed in as the first admin. If a sign-in reply is lost or the console reports a changed session, see [Sign-in and sessions](../console-feed.md#sign-in-and-sessions).

Confirm the `compatibility demo` summary appears in the firing alert list, and `"$DEMO_DIR/sub.log"` contains its `correlia.v1.ev...` canonical CloudEvent. A 202 from ingress alone is not proof of processing. The release-specific instance label prevents the preceding release's resolved fence from making a quick second run's firing evidence stale. Resolve the same alert and confirm a resolved event reaches the subscriber and the firing alert disappears from the console:

```bash
export ENDS_AT="$(date -u -d '1 second ago' +%Y-%m-%dT%H:%M:%SZ)"
python3 - <<'PY' | curl -fsS -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:19093/api/v2/alerts
import json, os
print(json.dumps([{'labels': {'alertname': 'CompatibilityDemo', 'instance': 'demo-' + os.environ['AM_VERSION'] + ':9100', 'severity': 'warning'},
                   'annotations': {'summary': 'compatibility demo'}, 'startsAt': os.environ['STARTS_AT'],
                   'endsAt': os.environ['ENDS_AT']}]))
PY
```

Use restricted SQL against **only this demo's** embedded PostgreSQL Unix socket. Automatic startup uses a socket, not a TCP listener. The test database is `correlia_test`, user `postgres`. The socket lives in the sibling `run` directory of the data path. Each completed delivery must have `unknown_top_level_fields: []` and `unknown_top_level_overflow: 0`; inspect `pipeline_failures` if not. Do not include raw bodies or credentials in evidence.

```bash
read -r PGHOST PGPORT PSQL < <(python3 - <<'PY'
import os, pathlib, shlex
p = pathlib.Path(os.environ['DEMO_DIR'])
socket = next(s for s in (p / 'run').iterdir() if s.is_socket())
psql = pathlib.Path(shlex.split((p / 'pgdata' / 'postmaster.opts').read_text())[0]).with_name('psql')
print(socket.parent, socket.name.rsplit('.', 1)[1], psql)
PY
)
export PGHOST PGPORT
mise exec -- "$PSQL" -U postgres -d correlia_test \
  -c "SELECT status, outcome_json FROM raw_inbox ORDER BY observed_at;"
mise exec -- "$PSQL" -U postgres -d correlia_test \
  -c 'SELECT "errorClass", "fieldPath" FROM pipeline_failures;'
```

Remove the container (`docker rm -f "$AM_CONTAINER"`), set `AM_VERSION=v0.27.0`, and repeat the container and alert commands for the older release. Use fresh timestamps so the second firing is a new observation.

## Teardown

Stop the server in its terminal with Ctrl-C and wait for it and its embedded PostgreSQL to exit before deleting its data. In the first terminal, remove only this demo's containers and images, restore the test config, stop the subscriber and close natsdev's stdin, and remove its private directory:

```bash
docker rm -f "$AM_CONTAINER" "$MAIL_CONTAINER" 2>/dev/null || true
# Put back test.yaml as it was before the check, unless it changed after the block was added.
if cmp -s correlia_server/config/test.yaml "$DEMO_DIR/test.yaml.with-mail"; then
  cp "$DEMO_DIR/test.yaml.before" correlia_server/config/test.yaml
else
  echo 'test.yaml changed during the check: remove its signInMail block by hand'
fi
# Remove only images pulled by this check and not needed by other users:
# docker image rm prom/alertmanager:v0.35.0 prom/alertmanager:v0.27.0 axllent/mailpit:v1.35.1
kill "$SUB_PID" 2>/dev/null || true
wait "$SUB_PID" 2>/dev/null || true
exec 9>&-
wait "$NATS_PID"
rm -rf -- "$DEMO_DIR"
```

Only remove images that this check pulled and that are not needed by other users. The capture script's images, if separately pulled, can likewise be removed with `docker image rm prom/alertmanager:<version>`.
