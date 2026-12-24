# M2 real-feeds exit check

All 13 lab scenarios passed. The run found two gaps in the setup docs and no product mismatch. For this exit check, "a day" meant covering the requested scenarios with released monitoring software, not running the feeds for 24 hours. Individual scenarios took seconds to minutes. The owner accepted this run as the [M2 real-feeds exit result](../../../openspec/roadmap.md) on 2026-12-02.

## Versions and setup

Correlia ran from `3083f882948e485bde4d03760e6fef6876cc8af3` (`origin/main` at the start), with Serverpod 4.1.0, Dart 3.13.7 and embedded PostgreSQL 16.13. Docker Engine 29.6.0 and Compose 5.1.4 ran in Ubuntu 24.04 WSL2 on x86-64.

| Service | Image | Manifest digest |
| --- | --- | --- |
| Icinga 2 | `icinga/icinga2:2.16.6` | `sha256:2748b8d8166435f3419de68b704d5eac7671e74d97f7dea6ffa1f04738c74902` |
| Prometheus | `prom/prometheus:v3.9.1` | `sha256:1f0f50f06acaceb0f5670d2c8a658a599affe7b0d8e78b898c1035653849a702` |
| Alertmanager | `prom/alertmanager:v0.35.0` | `sha256:e638797febd034838eca8b98cdbd46f951e9bf7f178777aa8669167406a9946c` |
| Thanos Sidecar and Query | `quay.io/thanos/thanos:v0.42.5` | `sha256:0a546b98a8dd47735456ab389983675ee363d68127e334937a9fceeea10da5e7` |

Icinga 2 accepted passive check results through its HTTPS API. It ran the shipped `correlia-host` and `correlia-service` notification commands against the webhook source ending in `111`. The lab sender and both command fragments matched the qualified linux-x64 publication byte for byte. The sender's SHA-256 was `1d42c2056d55735319235d8ed3cfe650e12e2ab2c6befc00b3f457ac51c5bb51`. Correlia connected to Icinga's Event Streams over HTTPS as the separate `112` source. The lab used the generated Icinga CA and `hard_only` policy. The two sources kept their default, separate namespaces.

Prometheus scraped the lab metric once a second and evaluated two thresholds. Alertmanager sent firing and resolved notifications to source `113`. Correlia posted instant queries to Thanos Query, which read Prometheus through the Sidecar. The matcher also set `owner=m2-lab-on-call` on alert events. Direct HTTP probes for rate, queue limits and malformed bodies used sources `114` and `115`, separate from the monitoring feeds. The lab configured no output plugin. Evidence came from retained canonical events, raw outcomes, the alert ledger, operator RPCs and the live console.

[Console screenshot](firing-alerts.png). The two Alertmanager rules fired together. The two Icinga paths showed one CRITICAL card each for `lab-host!disk`, as expected with separate namespaces. The console shows source severity and last-observed time. The SQL below shows matcher labels and source times.

## Scenario results

Times are UTC on 2026-12-02. The table uses eight-character prefixes for fingerprints and some event IDs.

| Scenario | Expected | Observed | Result |
| --- | --- | --- | --- |
| Icinga host DOWN then UP | [Icinga2 status and severity mapping](../../../openspec/specs/integration-icinga2/spec.md#requirement-icinga2-status-and-severity-mapping): DOWN fires critical; UP resolves with info severity. [ID-2](../../plan/acceptance-scenarios.md#identity-and-bounds): each source owns a separate alert. | Both paths stored `lab-host DOWN` and `lab-host UP` with check output as the description. DOWN source time was `15:21:04.171493` on both paths; receipts were `15:21:04.184615` and `15:21:04.178571`. Recovery kept the respective fingerprints `c91179d4` and `462a660a` and cleared both cards. | PASS |
| Icinga service WARNING, CRITICAL, OK | [ID-7a WARNING to CRITICAL updates one alert](../../../openspec/specs/integration-icinga2/spec.md#scenario-id-7a-warning-to-critical-updates-one-alert): keep identity, advance version once on escalation and write `severity_changed`. | Webhook alert `10` (`fd753626`) advanced v1 to v2; stream alert `2` (`b8d02511`) advanced v2 to v3. Each wrote one `severity_changed` entry. Both then stored a resolved/info `lab-host!disk OK` and left the firing list. The webhook warning kept the first WARNING transition time (`15:21:19.609534`); the stream used the HARD check start (`15:22:05.737416`). These are different source clocks by design. | PASS |
| SOFT WARNING before HARD WARNING | [SOFT states from the webhook are informational](../../../openspec/specs/integration-icinga2/spec.md#requirement-soft-states-from-the-webhook-are-informational) and [Soft problem under hard_only](../../../openspec/specs/icinga2-event-streams/spec.md#scenario-soft-problem-under-hard_only): Icinga sends no webhook for a SOFT transition; the stream does not retain a SOFT problem under `hard_only`. | The Icinga API showed service state `1`, type `0`, and output `lab disk SOFT warning`. Correlia showed no firing `disk` card and no retained SOFT problem. After the second result, Icinga reported type `1` and both paths produced WARNING. This checks native SOFT behavior, not a delayed webhook sampling a SOFT state. | PASS |
| Unchanged Icinga reminders | [Re-notification of an unchanged problem](../../../openspec/specs/integration-icinga2/spec.md#scenario-re-notification-of-an-unchanged-problem): distinct receipts for one state observation produce no extra event or alert version. | Icinga sent a WARNING reminder at `15:22:16`. The webhook had one WARNING event (`86110194`), one duplicate at that point, and alert `10` stayed at v1. Its last-seen time advanced from `15:22:05.748760` to `15:22:16.839580`. | PASS |
| Icinga acknowledgement | [Acknowledgement is published without state change](../../../openspec/specs/integration-icinga2/spec.md#scenario-acknowledgement-is-published-without-state-change) and [Acknowledgement set](../../../openspec/specs/icinga2-event-streams/spec.md#scenario-acknowledgement-set): retain informational `ack` evidence without changing the firing alert. | `notify: true` yielded webhook `ACKNOWLEDGEMENT` and stream `AcknowledgementSet`. Both stored `info`/`info`, author `lab-operator` and comment `ack lab disk`. The webhook kept `severity_original=CRITICAL` and notification time `15:24:05.668665`. Stream clearing also produced `AcknowledgementCleared` without an author. Alert versions stayed at 2 and 3. | PASS |
| Icinga downtime | [Acknowledgement, downtime and flapping events](../../../openspec/specs/integration-icinga2/spec.md#requirement-acknowledgement-downtime-and-flapping-events) and [Captured downtime removal](../../../openspec/specs/integration-icinga2/spec.md#scenario-captured-downtime-removal): retain informational events; the webhook calls both triggered removal and expiry `DOWNTIMEEND`. | Icinga started a fixed downtime and removed it by API. The webhook recorded `DOWNTIMESTART`/`DOWNTIMEEND`; the stream recorded `DowntimeStarted`/`DowntimeRemoved`. All four were `downtime`, status and severity `info`, with comment `lab window`. The stream source times were `15:22:38.767021` and `15:24:06.570240`; the firing alert remained critical. | PASS |
| Icinga flapping | [Acknowledgement, downtime and flapping from the stream](../../../openspec/specs/icinga2-event-streams/spec.md#requirement-acknowledgement-downtime-and-flapping-from-the-stream) and the [webhook mapping](../../ingest-pipeline.md#mapping): flapping is informational `state`, not a severity update. | Twenty-four alternating results followed by 24 OK checks produced two stream `Flapping` events and webhook `FLAPPINGSTART`/`FLAPPINGEND`. The first pair's source times were `15:23:12.923382` and `15:23:12.923489`. All four stored status and severity `info`. The service finished OK. | PASS |
| Icinga restart and stream reconnect | [Icinga 2 restarts](../../../openspec/specs/icinga2-event-streams/spec.md#scenario-icinga-2-restarts) and [Same service through stream and sync](../../../openspec/specs/icinga2-event-streams/spec.md#scenario-same-service-through-stream-and-sync): reconnect, sync, and avoid reapplying matching results. | Recreated the Icinga container with its data volume. The consumer logged `backoff transport`, `connecting`, `syncing`, `connected`; sequence 1 became 2 and gaps 0 became 1. Sync completed at `15:23:55.321449` with two rows done, zero failed, two confirmations and two duplicate observations. | PASS |
| Stream recovers a state missed during disconnect | [Recovery missed while disconnected](../../../openspec/specs/icinga2-event-streams/spec.md#scenario-recovery-missed-while-disconnected): one recovery event repairs the existing alert when the consumer reconnects. | Stopped Correlia with `gap` firing. Icinga accepted HARD OK at `15:25:15.097067` while Correlia was down. After Correlia resumed `all`, sequence 3/gaps 2, sync recorded `repaired: 1` and stored one `gap OK` event (`5fc1b284`, observed `15:26:05.932667`). Alert `4` (`b1c3d3fd`) resolved at v3. The separate webhook alert stayed firing: [Lost recovery](../../../openspec/specs/integration-icinga2/spec.md#scenario-lost-recovery) documents that Icinga does not retry the failed command. | PASS |
| Alertmanager warning + critical, then resolve | [ID-7b and ID-7c severity labels](../../../openspec/specs/integration-alertmanager/spec.md#scenario-id-7b-and-id-7c-severity-labels) and [Firing zero end and resolved end](../../../openspec/specs/integration-alertmanager/spec.md#scenario-firing-zero-end-and-resolved-end): default identity includes severity; source time is `startsAt` when firing and `endsAt` on resolution. | At 75 then 95, warning alert `7` (`86bf0e1d`) and critical alert `12` (`47eca530`) fired together. Lowering to 75 resolved only critical, with source time `15:22:56.439`; lowering to 10 resolved warning at `15:23:55.439`. Each severity kept its fingerprint across firing and resolution and wrote two different event IDs. Firing events had no `ends_at`. Retained links named Alertmanager and the Prometheus rule expression. | PASS |
| Thanos query succeeds, then fails, then recovers | [Instant queries contribute one label atomically](../../../openspec/specs/matcher-rules/spec.md#requirement-instant-queries-contribute-one-label-atomically): stage the sample as a matcher label on success; a query failure leaves no query effect and does not stop the event. | The four Alertmanager events stored `metrics.disk_fill` as `"75"`, `"95"`, absent, then `"10"`. The successful label origin was `matcher`; Thanos sample metadata did not appear in the event. The loopback connection was refused after Query stopped. The critical resolution still committed with `owner=m2-lab-on-call` and fixed diagnostic `query_transport` for `lab-disk-fill`. Restarting Query restored enrichment on the warning resolution. | PASS |
| Rate limit, inbox pressure and disk watermark | [Budget exceeded](../../../openspec/specs/source-ingress/spec.md#scenario-budget-exceeded), [DUR-9 inbox limits and recovery](../../../openspec/specs/source-ingress/spec.md#scenario-dur-9-inbox-limits-and-recovery), [Retry while capacity is exhausted](../../../openspec/specs/source-ingress/spec.md#scenario-retry-while-capacity-is-exhausted), and [Database pressure degrades readiness](../../../openspec/specs/source-ingress/spec.md#scenario-database-pressure-degrades-readiness). | Eight concurrent distinct requests produced two `202` and six `429` with `Retry-After: 1` at 1 request/s and burst 2. In `api` mode, the inbox accepted three new rows, refused two with `429`/`Retry-After: 1`, then returned `202` for an exact retry without adding a fourth row or receipt. All three rows became three alerts after `all` resumed; a new request got `202`. Size pressure at the configured 1-byte budget returned `503`/`Retry-After: 1` and readiness `503`; liveness stayed `200`. Raising the budget restored admission and readiness. | PASS |
| Raw dead letter | [Bounded durable admission](../../../openspec/specs/source-ingress/spec.md#requirement-bounded-durable-admission) and [Bounded dead-letter listing](../../../openspec/specs/dead-letter-operations/spec.md#requirement-bounded-dead-letter-listing): a malformed observation can be accepted as raw bytes, then fail visibly without producing an event. | The malformed alert got `202` and no event. The authorized `deadLetter.list` returned occurrence `3`, raw ID `b79ad5dd-4de2-4297-8fa6-34778fd0fa03`, `invalid_type` at `alerts[0].labels`, received `15:24:22.799585` and failed `15:24:23.038516`. The response did not contain the body. Two earlier rate-probe drafts missing `annotations` also failed; the reported rate result uses corrected probes that produced alerts. | PASS |

This lab did not test Thanos Ruler as a sender, retention expiry, sustained capacity, the dead-letter replay API, or output delivery failures. The milestone's named automated tests are separate from this live coverage.

## Setup findings and fixes

1. The [real Alertmanager runbook](../../runbooks/alertmanager-compatibility.md#isolated-real-alertmanager-check) now generates a private encryption key and passes `CORRELIA_SECRET_KEY_FILE` to the server. It previously set only `CORRELIA_INGEST_CONFIG` and `CORRELIA_INGEST_SECRETS`, though [Bootstrap and rotation](../../ingest-pipeline.md#bootstrap-and-rotation) requires the key.
2. The [Icinga sender setup](../../ingest-pipeline.md#trigger-an-acknowledgement-through-the-icinga-api) now shows how to trigger a webhook acknowledgement from the API. Without `notify: true`, `acknowledge-problem` produced only a stream event. With `notify: true`, Icinga also ran the webhook sender. The guide also names the grant the lab driver needs for manual downtime removal and keeps it separate from the stream consumer's grants.

## Rerun

Use a trusted Linux development host with Docker host networking, the pinned mise tools, Python 3, curl and jq. Reserve ports `15665`, `18080`–`18082`, `19090`, `19093`–`19094` and `19101`–`19104`. Docker services and the metric server bind to loopback. Serverpod's development listeners are not limited to loopback. Do not forward them or expose the lab credentials.

From the repository root:

```bash
export FIXTURES="$PWD/docs/verification/m2-real-feeds"
export LAB="$(mktemp -d /tmp/correlia-m2-real-feeds-XXXXXXXX)"
export COMPOSE_PROJECT_NAME="correlia-m2-$(basename "$LAB" | tr '[:upper:]' '[:lower:]')"
chmod 700 "$LAB"
mise exec -- flutter --version
mise exec -- dart pub get
mise run setup
mise run release:icinga2-notify
install -D -m 755 build/icinga2-notify/release/linux-x64/correlia-icinga2-notify \
  "$LAB/bin/correlia-icinga2-notify"
(cd correlia_flutter && mise exec -- flutter build web --no-pub --base-href / \
  --output "$LAB/web" --dart-define=SERVER_URL=http://localhost:18080/)
mise exec -- python3 "$FIXTURES/prepare.py"
cd "$FIXTURES"
mise exec -- docker compose config --quiet
mise exec -- docker compose run --rm --no-deps --user 0:0 --entrypoint /bin/sh icinga -ec \
  'install -d -o 5665 -g 5665 -m 700 /data/lab;
   install -o 5665 -g 5665 -m 600 /run/lab-input/token /run/lab-input/private.conf /data/lab/'
mise exec -- docker compose up -d
mise exec -- docker compose exec -T icinga icinga2 daemon -C -c /fixtures/icinga2.conf
mise exec -- docker compose exec -T icinga cat /var/lib/icinga2/certs/ca.crt > "$LAB/icinga-ca.pem"
mise exec -- python3 prepare.py --import-ca
```

The lab needs a mailbox you control, because you sign in with an emailed code. In every terminal that runs `server.sh`, export the [mail settings](../../sign-in.md#mail-settings). For a mail server on this computer, that is `CORRELIA_SMTP_PORT` and `CORRELIA_SMTP_SENDER`. For your own mail server, also export the host, the username and the password file. The lab does not start a mail server.

Run `mise exec -- python3 -m http.server 19094 --bind 127.0.0.1 --directory "$LAB/metrics"` in one terminal. Run `bash "$FIXTURES/server.sh" all` in another and keep its stdin open. Export `LAB` and `FIXTURES` in both terminals. Wait for `Ready to serve` in `$LAB/server-all.log`, then [become the first admin](../../sign-in.md#become-the-first-admin) at <http://localhost:18082/first-admin>. The setup token is in `$LAB/server-all.log`. Check that the console shows your address with the role "admin".

Define these helpers in the fixture directory. Wait for each stated observation before moving on. `d status --email you@example.test` reports sync state and `d snapshot --email you@example.test` shows current firing alerts. Use the address of the lab admin. Each run asks for a new emailed code and signs out at the end. `p -f evidence.sql` reports stored events and ledger entries without dumping raw bodies.

```bash
d() { mise exec -- python3 drive.py "$@"; }
c() { mise exec -- docker compose "$@"; }
p() {
  local -a pg
  local psql
  readarray -t pg < "$LAB/pgdata/postmaster.pid" || return
  [[ "${pg[1]}" == "$LAB/pgdata" && -S "$LAB/run/.s.PGSQL.${pg[3]}" ]] || return 1
  psql=$(mise exec -- python3 -c '
from pathlib import Path
import shlex
import sys

opts = Path(sys.argv[1]).read_text()
print(Path(shlex.split(opts)[0]).with_name("psql"))
' "$LAB/pgdata/postmaster.opts") || return
  mise exec -- "$psql" -X -v ON_ERROR_STOP=1 -h "$LAB/run" -p "${pg[3]}" -U postgres -d correlia "$@"
}
```

1. Icinga: send `d check host 0 'initial host OK'`, then `d check <service> 0 'initial OK'` for `disk`, `flap` and `gap`. Use host exit statuses 1 then 0 for DOWN and UP. Use disk exit status 1 twice for SOFT and HARD WARNING. Check `d inspect disk` after each. Wait for an Icinga reminder in its log after the HARD result. Submit disk exit status 2, wait for both CRITICAL alerts, then run `d ack`, `d clear-ack`, `d downtime`, another disk exit status 2, and `d end-downtime`. Submit disk exit status 0 and wait for both paths to resolve. Run `d flap` to send the alternating and stable checks.
2. Use `c restart icinga` and wait for `d status --email you@example.test` to show a completed sync at a new connection sequence.
3. While `all` is running and the inbox is empty, send `d metric 75`, then `d metric 95`. Wait for the warning and critical alerts in turn. Use `curl -fsSG http://127.0.0.1:19104/api/v1/query --data-urlencode query=lab_disk_fill_percent` to check the sample. Stop Query with `c stop query`, send `d metric 75`, and check the critical resolution and its sanitized enrichment error. Run `c start query`, wait for the instant query to return 75, then send `d metric 10` and check the warning resolution.
4. Run `d rate` and `d dead` while `all` is running and the lab is otherwise idle. Then run `d dead-list you@example.test` with the address of the lab admin. It asks for a new emailed code, prints the page and signs out. Check that the page contains the malformed row. If it is not there yet, run the command again.
5. Submit exit status 2 to `gap` and wait until both sources show CRITICAL. Stop the `all` runtime with Ctrl-C and wait until it has exited. Submit `d check gap 0 'lab gap recovery while Correlia stopped'`. Start Correlia with `bash "$FIXTURES/server.sh" api`, which accepts webhooks but runs no worker. Run `d queue`. Read the pending and transport counts with `p -f evidence.sql`.
6. Stop the `api` runtime and start `all` again. Wait until `d status --email you@example.test` shows a complete sync. Check that `d snapshot --email you@example.test` shows only the webhook path's stale `gap` alert for that service and three `QueueLab` alerts. Run `d probe` for a new `202`.
7. Read the active snapshot ID with the query below. Write a higher revision that sets `disk_budget_bytes` to `1`, stop the current process, and start with `CORRELIA_INGEST_CONFIG="$LAB/disk-pressure.yml" bash "$FIXTURES/server.sh" all`. Run `d probe` and check `/readyz` and `/livez` on `http://127.0.0.1:18080`. Repeat from the new snapshot ID with revision 3 and budget `1000000000` to clear the watermark.

```bash
# Run this while the prior revision is still serving; for recovery set rev=3 and bytes=1000000000.
rev=2 bytes=1
snapshot=$(p -Atc 'SELECT "snapshotId" FROM ingest_config_snapshot ORDER BY revision DESC LIMIT 1;')
awk -v id="$snapshot" -v rev="$rev" -v bytes="$bytes" \
  '/^revision:/ {$0="revision: " rev} /^expected_active_snapshot:/ {$0="expected_active_snapshot: " id}
   {print} /^pipeline_operations:/ {print "  disk_budget_bytes: " bytes}' \
  ingest.yml > "$LAB/disk-pressure.yml"
```

Stop Correlia with Ctrl-C and wait for the private embedded PostgreSQL to exit. Stop the metric server. Run `c down --volumes` in the same Compose project. Remove only the new Docker tags this run pulled and that no other stack uses; leave pre-existing images alone. Delete `$LAB` and any build artifacts this run created. No production source, broker or database is needed.
