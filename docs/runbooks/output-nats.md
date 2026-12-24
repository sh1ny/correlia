# NATS JetStream output

The first-party `output-nats` plugin sends canonical structured CloudEvents to an **operator-owned** JetStream stream. It never creates or modifies streams. The development server embeds nats-server **2.15.3**; the plugin uses nats.go **1.55.0**. Use a private, durable production JetStream deployment and provision its stream before enabling the output.

## Local development stream

From the repository root, start the development server in one terminal:

```sh
mise run nats:dev
```

It prints `ready nats://127.0.0.1:<port>`; keep this terminal open and use that exact URL below. In another terminal, create the development stream:

```sh
mise run nats:stream -- --url nats://127.0.0.1:<port>
```

This creates `CORRELIA_EVENTS` with a ten-minute duplicate window. It captures both
`correlia.v1.ev.>` and `correlia.v1.incident.>`. Subscribe before sending events:

```sh
mise run nats:sub -- --url nats://127.0.0.1:<port>
```

For production, provision a stream through the NATS operator's own tooling with the same subject capture and an appropriate duplicate window. Ten minutes exceeds the 30-second outbox lease and allows redelivery after an interrupted worker to be deduplicated; choose a window covering the actual recovery interval. Deduplication outside that window is not guaranteed. The plugin reports the capturing `stream` and `duplicate_window_ms` as configuration information; a missing capturing stream rejects configuration with `stream_missing`.

## Configure Correlia

Build with `mise run plugins:build`, place the executable in the owner-controlled `CORRELIA_PLUGIN_DIR`, and pin its SHA-256 in the output definition. See [bootstrap and rotation](../ingest-pipeline.md#bootstrap-and-rotation) for the complete source, output and secret-file configuration and filesystem permissions. The build task protects `build/plugins` and `output-nats` with owner-only permissions. `mise run run` defaults `CORRELIA_PLUGIN_DIR` to that directory; an explicitly supplied value takes precedence.

The output-specific fields are:

```json
{
  "kind": "plugin",
  "plugin": "output-nats",
  "config": {
    "server": "nats://127.0.0.1:4222",
    "stream": "CORRELIA_EVENTS"
  },
  "secret_refs": {}
}
```

Add the required output `id` and `sha256`. Route sources to the output for alerts, or list
the output in `incident_output_ids` for incident changes, or do both. `server` is a single
NATS URL with no userinfo or credentials. Use `tls://` and operator-managed TLS where appropriate.

`stream` must capture `correlia.v1.ev.>`. Before subscribing to incidents, provision
`correlia.v1.incident.>` on that **same** stream. A separate stream or coverage of only
some statuses fails configuration with `stream_missing`. Event-only outputs need no
change. The plugin checks stream ownership on publish and never changes the stream.

Authentication is optional. For token authentication, set `secret_refs` to `{"token":"nats-token-v1"}`. For NATS credentials-file authentication, use `{"creds":"nats-creds-v1"}` and store the complete credentials file contents as that secret's bytes. These forms are mutually exclusive. Entries may use the bootstrap secret file's `{"bytes":"<unpadded base64url>"}` representation; see the bootstrap documentation for its bounds and rotation rules. Never put credentials in the server URL, plugin config, command line, environment, or logs. Configure sends resolved secret bytes separately to the plugin. Wrong credentials are reported as `nats_auth_failed` without the credential.

### Trust a private CA

For a TLS listener whose certificate chains to a private CA, set `config.server` to its `tls://` URL and `config.tls_ca_pem` to the contents of the public CA bundle. Use the hostname or IP address listed in the broker's certificate. For example, update an output definition stored as JSON:

```sh
jq --rawfile ca nats-ca.pem \
  '.config.server = "tls://nats.example.net:4222" | .config.tls_ca_pem = $ca' \
  nats-output.json > nats-output-with-tls.json
```

In YAML, use a literal block (`tls_ca_pem: |`) to preserve the PEM line breaks. The field holds only public CA certificates, not a path, private key or client credential. It replaces the system roots on the first connection and every reconnect. Omit it to keep system trust for TLS; do not set it on a `nats://` URL. Configure tokens and credentials separately in `secret_refs` as usual.

With `tls_ca_pem`, connect and reconnect use only the configured NATS URL. The plugin does not follow other endpoints advertised by the broker. Omit the field to keep the default discovery behavior.

## Delivery and operations

Event subjects are `correlia.v1.ev.<tenant>.<kind>.<source_kind>.<severity>`.
Incident subjects are `correlia.v1.incident.<tenant>.<status>` with status `open`,
`resolved` or `closed`. Each token must contain only ASCII letters, digits, `_` or `-`
and cannot be empty. The plugin sends the stored CloudEvent bytes and copies the
attributes into headers. `Nats-Msg-Id` is the CloudEvent ID. For an incident this is
the effect UUID, not the alert ID. Deduplicate by that UUID and compare versions within
each incident. JetStream must acknowledge storage or a duplicate within the batch's
ten-second deadline.

`nats_unavailable`, `publish_timeout` and `stream_mismatch` are retryable. `payload_too_large` and `invalid_subject_token` reject only the affected event. Investigate stream ownership and capture on mismatch, server/network availability on retryable failures, and the source data or NATS payload limit for rejected events. Health is serving only while connected.

An intent whose stored payload alone exceeds the plugin's negotiated batch byte limit is retained
as dead with `payload_too_large` during acquisition, without starting a transport attempt. Later
fitting intents can proceed. Filling a batch's aggregate byte budget only defers another fitting
event; it does not reject that event.

Inspect the managed `plugin_instance_status` table through restricted SQL. Filter by
`hostInstanceId`, `outputId` and `definitionDigest`: a replacement worker has a new host identity,
while historical definitions remain pinned to their own work. Ready instances refresh heartbeats
every 15 seconds; starting rows are written at launch, and backoff/degraded rows are rewritten at
transitions and the next start or probe. A row older than 60 seconds is stale by the freshness rule,
but a non-ready row can legitimately age while its worker is alive. A stale row alone does not prove
worker death. A killed worker's unchanged `ready` row is not evidence of a live instance.

Cleanup runs every 60 seconds. A worker removes its own stopped rows older than 60 seconds only when
their key has no health row; retained rows anchor later history cleanup. Another worker removes rows
only after 24 hours without a heartbeat, cascading health when that host's last status row expires.

- `waiting` with `lastErrorClass = instance_limit` means fair slot admission is pending. Limits are sixteen instances per worker and four per output; idle release and rotation prevent historical definitions from starving newer work.
- `backoff` means a launch or running instance failed. Restart delay doubles from one to sixty seconds and resets after ten minutes continuously ready.
- `degraded` means more than five failures in ten minutes opened the circuit. Probes run every five minutes; sixty seconds continuously ready closes the circuit. Inspect the bounded failure history and next start/probe times in `plugin_definition_health`.
- `lastErrorClass` is the host's classification. On configuration rejection it stays `plugin_config_rejected`; nullable `lastPluginErrorClass` holds a separately validated, secret-scrubbed reason such as `stream_missing` or `nats_auth_failed`. Configuration information and field-error messages are not automatically logged or persisted.
- `plugin_degraded` and `plugin_recovered` activity entries record circuit changes, not alerts. A graceful worker stop drains the relay before stopping plugins and records `stopped`; force termination is bounded by the five-second grace.

Missing or mismatched historical plugin secrets leave that definition unavailable and its intents queued without new attempts. Other outputs continue. Restore the matching secret reference or pinned executable; never redirect old rows to a new definition manually.

## Alertmanager-to-console demonstration

1. Complete the local stream setup above and keep the NATS server running.
2. Set the bootstrap configuration and secret-file environment variables described in the ingest guide. Route the Alertmanager source to this plugin output, using the printed NATS URL and `CORRELIA_EVENTS`.
3. Start the [local mailbox](../sign-in.md#a-mailbox-for-local-development) and export its two settings. With no other Correlia process occupying the configured ports, start the configured development instance:

   ```sh
   mise run run
   ```

4. Start the subscriber from the first section **before** sending an alert; it is live-only. Wait for its `ready` line.
5. Point Alertmanager at `/hooks/alertmanager/<source-id>` on the instance's web listener, using the source bearer token as described in the ingest guide. Open the development console, [sign in](../sign-in.md#sign-in) and choose Alerts. On a new installation [become the first admin](../sign-in.md#become-the-first-admin) instead. Then send a firing alert.
6. Verify the alert appears in the console feed and the subscriber prints its canonical event on the corresponding `correlia.v1.ev.…` subject. Resolving the alert updates the same console identity; downstream consumers deduplicate by event id, not arrival order.

The automated demo test exercises the same ingress → persisted alert/feed → real `natsdev sub` path. The owner's real-Alertmanager milestone-close check remains separate.
