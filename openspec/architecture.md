# Correlia Architecture

The current system shape. Change designs read this first. Detail lives in the ADRs (`docs/adr/`), the
research (`docs/research/`) and the change designs.

## System triage

- **T1 Components: yes.** The system has an api role, a worker role with pipeline stages and relays, a
  plugin host, external plugin processes, a Flutter web console and Postgres.
- **T2 State: yes.** It holds the alert state, the incident lifecycle state machine, rule versions,
  outbox/delivery state and plugin supervision state.
- **T3 Concurrency: yes.** Workers are claim-based and run on several instances and isolates, in no
  processing order; only the per-alert ordering fence orders state (ADR 0016, 0017). Relays and supervisors
  run in the background.
- **T4 Boundaries: yes.** These are versioned contracts:
  - the canonical event format (CloudEvents + protobuf/JSON);
  - the plugin gRPC protocol;
  - the public REST/webhook API;
  - NATS subjects;
  - the DB schema and its migrations.
- **T5 Volume: yes.** Raw inbox, events, activity and outbox grow without bound unless partitioned and
  retained. Alert storms create hot correlation groups.
- **T6 Risk: yes.** Ingest credentials, user auth, secrets in plugin configs, and sensitive data in alert
  text that goes out to external systems.

## Components

```mermaid
flowchart LR
  subgraph Sources
    I2[Icinga2]:::ext
    AM[Alertmanager / Thanos Ruler]:::ext
    GW[Any tool via generic webhook]:::ext
  end
  subgraph API[correlia_server role=api]
    WH[Webhook routes /hooks/kind/instance]
    EP[Serverpod endpoints + streams]
    WEB[Static Flutter web bundle]
  end
  subgraph WRK[correlia_server role=worker]
    PIPE[Pipeline stages: decode, normalize, enrich, classify, route]
    COR[Alert state + correlation engine]
    REL[Outbox relays, one per output]
    PH[Plugin host + supervisor]
    SCH[Scheduled jobs: pull sources, expiry, retention, reminders]
  end
  PG[(PostgreSQL 16+)]
  subgraph Plugins[External plugin processes, gRPC]
    PN[output-nats Go]
    PX[other plugins, any language]
  end
  NATS[(NATS JetStream)]:::ext
  UI[Flutter web console]

  I2 -- webhook / event stream --> WH
  AM -- webhook --> WH
  GW --> WH
  WH -- raw inbox insert --> PG
  PIPE -- claim / commit --> PG
  COR -- same transaction --> PG
  REL -- claim outbox --> PG
  REL -- gRPC stream --> PH
  PH -- spawn, handshake, gRPC --> PN
  PH --> PX
  PN --> NATS
  SCH -- pull via source plugins --> I2
  UI -- endpoints + streams --> EP
  EP -- read / write --> PG
  classDef ext fill:#eee,stroke:#999
```

| Component | Responsibility | Owns (state) | Talks to via (contract) |
|---|---|---|---|
| Webhook routes (api) | Authenticate the source instance, bound the body size, store raw input and return 202. Return 503 for shared pressure and Alertmanager rate limits; other source rate limits return 429. | nothing (writes `raw_inbox`) | HTTP: per-source formats; DB |
| Endpoints + streams (api) | Console and automation API; live change feed; people, roles and the first-admin claim | `person`, `team_member`, `incident_view`, `first_admin_setup`; the Serverpod auth module owns its users, email accounts, codes and sessions (ADR 0046) | Serverpod protocol (generated client); DB |
| Pipeline stages (worker) | Raw → canonical events: decode, split, normalize, enrich, classify, route | stage cursors and claims | In-process plugin interfaces; DB |
| Correlation engine (worker) and incident writer | Apply fenced alert changes, operator actions, incident membership, first-crossing work and delivery intents | `alerts`, `incidents`, `incident_alerts`, `incident_hosts`, `incident_links`, `incident_notification_intents`, `activity` | DB: one transaction per raw batch or operator action (ADRs 0039, 0040, 0042) |
| Outbox relays (worker) | Deliver routed events and notifications per output, with retry, backlog budget and dead letters | `outbox` delivery state, `delivery_attempts` | Output plugin interface; DB |
| Plugin host (worker) | Spawn, handshake, configure, health-check and restart external plugins; adapt them to the Dart interfaces | plugin runtime state (memory) and plugin status rows | go-plugin handshake + Correlia plugin protocol v1 (gRPC) |
| Scheduler (worker) | Pull sources, incident expiry, reminders, retention, partition maintenance | job rows (Serverpod future calls) | DB. Future calls run in every Serverpod monolith, so the api role sets `futureCall.executionEnabled: false` (present in Serverpod 4.1.0's config); the first change that adds a future call applies it |
| External plugins | Source, decoder, enricher or output in any language | their own | Correlia plugin protocol v1 |
| Flutter web console | Operators' and engineers' UI | client-side view state only | Generated Serverpod client + streams |
| PostgreSQL | System of record | everything durable | SQL (Serverpod ORM + raw SQL for claims) |

**Roles.** Every role runs Serverpod as a monolith (bootstrap-workspace D11), so Serverpod's own services
run in every role unless they are switched off:
- future calls would also execute in the api role; it sets `futureCall.executionEnabled: false`, applied by
  the first change that adds a future call;
- the generated RPC endpoints are served on the API port in the worker role too, beside the health
  endpoints. Every call refuses there. In every role the server drops all calls outside the access list
  before it serves the first request ([ADR 0048](../docs/adr/0048-signed-in-console-access.md)).

### Local production

In production mode the API and web server listen on `127.0.0.1` in every role. `CORRELIA_LISTEN_ADDRESS`
can select `0.0.0.0` for a private container network, and nothing else. The database is a local
PostgreSQL 16, Insights is off, and people sign in as in every other mode. See
[ADR 0049](../docs/adr/0049-local-production-listeners.md).

Each API process works on at most four sign-in calls and refuses more without a queue. The ordinary code
request is answered before the lookup and the mail, so its work can outlive the call.

### HTTPS access

Another machine reaches Correlia only through one HTTPS name in stock nginx, either the operator's own or
the optional service of the Compose stack. nginx admits only the operator's client network, limits sign-in
calls per client address, and forwards RPCs and live updates to the API listener and everything else to the
web listener. The two listeners stay private. The HTTPS origin replaces the local browser origin, and the
session cookie is Secure. See [ADR 0052](../docs/adr/0052-restricted-https-access.md).

### Production containers

The Compose stack runs the `all` role in production mode with its own PostgreSQL 16 and NATS JetStream on
the project's default bridge. Services find each other by name. Correlia listens on `0.0.0.0` in its
container, and Docker publishes only `127.0.0.1:18080` and `127.0.0.1:18082`, which needs Engine 28.3.3 or
newer. The optional nginx service publishes 443 as well. Outbound connections use normal NAT. The project `correlia-production` keeps both data volumes,
starts empty and never adopts an evaluation's data. An operator starts it by hand after a reboot or crash.
The bundled stream keeps the newest 900 MiB. This and the systemd install are the two exceptions to the
embedded development and test services. See [ADR 0051](../docs/adr/0051-production-compose-stack.md).

A release is a signed source archive of one commit. The operator checks it and builds the image or the
native folder from it. CI never offers a compiled server. See [ADR 0054](../docs/adr/0054-source-releases.md).

### Production under systemd

The native folder holds the same files as the image. One restricted unit runs it in the `all` role on the
host, with the operator's own local PostgreSQL 16 and JetStream and both listeners on `127.0.0.1`. It starts
after a reboot and after a crash. The link `current` selects one version, and the plugin directory is found
from the real folder. See [ADR 0056](../docs/adr/0056-systemd-install.md).

## State ownership

| State | Sole writer | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| `raw_inbox` | Webhook routes, pull sources (insert); pipeline, operator replay, maintenance (state) | `done` and `discarded`: configurable retention (default 30 d). Pending rows stay; failures become discardable only after dead-letter expiry | Query-bearing pins use an expiring evaluation lease (ADR 0036). Automatic retries keep the pin; operator replay pins the active compatible snapshot ([ADR 0035](../docs/adr/0035-durable-queue-operations.md)) | Postgres |
| `events` (canonical) | Pipeline normalize/enrich stage for sender events; overflow-notice worker for Correlia notices | Retention (configurable, default 90 d), partitioned; kept while referenced by a pending or dead-lettered outbox row | Evidence, not state. Sender events can be derived from retained `raw_inbox` rows. Overflow notices reference `activity` evidence and have no raw row | Postgres |
| `alerts` (state per fingerprint, with ordering fence and `last_observed_at`) | `StateMutationService` | Firing: indefinite. Resolved: kept as tombstone at least the lateness horizon (default 7 d) | **Authoritative, never rebuilt** from events (ADR 0017) | Postgres |
| `incidents`, `incident_alerts`, `incident_hosts`, `incident_links` | Incident writer | Indefinite (archival policy later) | The activity ledger explains every change. One incident per group admits new members. A capped predecessor can remain open under the same group lock while its alerts clear (ADR 0037) | Postgres |
| `incident_notification_intents` | Incident writer on first crossing | M10 decides retention with incidents and ledger | M6 reads the cause UUID or operator activity ID without assuming event retention (ADRs 0040, 0042) | Postgres |
| `incident_notes`, `incident_operator_requests` | Incident operator action transaction | With incident history until M10 defines retention | Private note reads; committed request receipts return the original result on retry (ADR 0042) | Postgres |
| `activity` ledger (also the change feed, cursor `(txid, id)`) | `StateMutationService`, endpoints; supervisor for plugin degraded/recovered entries in the status transaction | Indefinite (feed retention configurable; older cursors get `cursor_expired`) | Append-only | Postgres |
| Configuration versions (rules of every kind, source mappings, routing, plugin config) | M1 ingest publication repository; later endpoints and provisioning loader | Versioned forever | Immutable; M1 activation requires increasing revision; revert by publishing earlier content at a higher revision | Postgres; M1 bootstrap files are inputs |
| Source instances and namespaces | M1 ingest publication repository; later endpoints (admin) | Until removed | Admission state atomically follows the active snapshot | Postgres (ADR 0024) |
| `outbox`, `delivery_attempts` | Pipeline, `StateMutationService` and overflow-notice worker (intent inserts); relays, operator replay and maintenance (state) | Delivered/discarded: configurable retention from terminal time (default 7 d). Dead rows stay until replay or dead-letter expiry | Only durable delivery queue; plugin batches pin one definition and complete under claim/lease fences. Replay keeps the intent and history and gives a fresh attempt allowance | Postgres |
| Plugin configs and secrets | Publication owns configuration and sealed records; operator owns the external key and import file | Configurations are versioned; sealed records are immutable | Rotate under a new reference; missing historical plugin material blocks only its definition | PostgreSQL ciphertext and commitments; the external key never enters PostgreSQL (ADR 0028) |
| Plugin process state and admission cursor | Plugin supervisor | Process lifetime | Restart and re-handshake; memory holds only running instances and one keyset cursor | Memory |
| `plugin_instance_status` | Supervisor of the named host; periodic cross-host expiry only after >24 h without a heartbeat | Every 60 s: own stopped rows >60 s old only without health for their key; other hosts' rows >24 h old | Transitions; ready/waiting rows every 15 s, starting at launch; >60 s heartbeats read stale, not proof of death | Postgres mirror |
| `plugin_definition_health` | Supervisor of the named host | While failed definitions have queued/delivering work; cross-host expiry after >24 h silence and last status-row removal | Backoff, ≤6 failure times and circuit survive eviction; owning host prunes only without live work; stopped status rows with health remain as expiry anchors | Postgres |
| `person` (stable ID, module user, email, role, active flag) | People service; the first-admin claim inserts the first row | Indefinite. Removal clears the active flag; a new invite sets it again | Every protected call reads the current row. At least one active admin remains after the claim (ADR 0046) | Postgres |
| `first_admin_setup` (one row) | First-admin service | Indefinite. Never reopens once claimed | A restart before the claim replaces the token digest and clears the pending request | Postgres |
| Module users, email accounts, codes and sessions | Serverpod auth module | Codes 10 min; sessions 7 d, or 12 h idle. Expired rows are not swept | Sign-in uses a code up; sign-out or removal revokes sessions (ADR 0046) | Postgres |
| Console view state | Console | Session | Re-fetch after a stream invalidation | Browser memory |

## Boundaries and contracts

- **Canonical event** `correlia.event.v1` (ADRs 0004, [0021](../docs/adr/0021-canonical-event-v1-contract.md)):
  annotated protobuf in `proto/correlia/event/v1/` generates strict payload JSON Schema, Dart messages
  and bounds. A small handwritten CloudEvents structured-JSON codec derives/checks envelope attributes.
  Strict ProtoJSON, full boundary validation (including 256 KiB aggregate size) and exact frozen-v1
  domains precede acceptance; JSON Schema alone is insufficient. Raw size is uint32 referenced-body
  metadata, not a raised default ingress limit. Events above 64 KiB need transport-specific support.
  Buf FILE plus exact annotation/enum-domain checks use one committed v1.0 baseline; later-minor
  publication must extend compatibility coverage first. Newer-minor JSON is a known-core projection,
  while frozen protobuf backing retains unknown binary fields. Optional binary metadata controls scope;
  absent metadata means unknown scope, never an inferred minor. CloudEvents `type` carries the major
  version and `dataschema` the minor.
- **Plugin protocol** `correlia.plugin.v1` (ADRs 0020, [0025](../docs/adr/0025-plugin-protocol-v1-output-contract-and-supervision.md), [0026](../docs/adr/0026-plugin-configure-diagnostics.md)):
  `proto/correlia/plugin/v1/plugin.proto` defines the production output subset: metadata, Configure with
  separate secrets, health and credit-bounded delivery with per-event outcomes. Stock go-plugin handshake
  negotiates application protocol 1 with cookie `CORRELIA_PLUGIN=correlia.plugin.v1`. One stream is one
  epoch. Shared launch internals use the D24 transport; the spike remains experimental. Buf lint and
  generated Dart/Go drift checks apply now; the breaking baseline freezes at 1.0.
  Configure separates non-secret result information (≤ 8 entries, keys ≤ 64 ASCII bytes, values ≤
  256 UTF-8 bytes) from a validated plugin error class. Response/frame checks (64 KiB) precede diagnostic
  and accepted/rejected exclusivity checks. Host rejection stays `plugin_config_rejected`; the plugin
  class is exposed separately and mirrored in status only after exact secret-byte scrubbing. Information
  and field messages are not automatically logged or persisted.
- **Experimental output probe** `correlia.plugin.spike.v1`
  ([0023](../docs/adr/0023-native-openssl-plugin-probe.md)): `proto/correlia/plugin/spike/v1/`. A
  Correlia-owned, unstable, output-only probe that carries immutable canonical event bytes in bounded
  batches with epoch and sequence acknowledgements, used to prove ADR 0020's four Linux spike criteria
  against stock go-plugin. It is not `correlia.plugin.v1`, not a preview of it and not a plugin SDK: no
  compatibility promise, no durable queue, no supervision. Its delivery guarantee is at-least-once with
  pending work only in the surviving host. The experimental authenticated connector uses system OpenSSL 3
  in process, with TLS 1.3 and observed P-521 identities; the failed built-in TLS path is retained separately.
  Production transport (D24), acceptance of this custom-connector interpretation/native dependency and any
  security fallback stay owner decisions, not consequences of passing runtime tests.
- **Inbound formats:** one mapping spec per integration (`openspec/specs/integration-<name>/`), with fixture
  payloads captured from real systems.
- **NATS subjects** (ADR 0018): `correlia.v1.ev.<tenant>.<kind>.<source_kind>.<severity>` and
  `correlia.v1.incident.<tenant>.<status>`. There is no delivery order per alert: consumers order by the
  event's time fields and dedupe by event id.
- **Public API:** Serverpod endpoints for the console (generated client). Versioned REST under `/api/v1/` for
  automation and third parties: incidents, alerts, actions and rule import/export. API keys are scoped. Any
  malformed input (bad timestamp, naive datetime, unknown enum, oversize field) is a 400/422 with a field
  error (`application/problem+json`), never a 500 (legacy B7).
- **Queue operator API:** typed Serverpod methods for dead-letter inspection, replay and pressure status.
  Each call, reads included, needs a signed-in admin ([ADR 0053](../docs/adr/0053-admin-only-dead-letters.md)), who
  becomes the replay ledger actor ([ADR 0047](../docs/adr/0047-signed-in-operators.md)). Replies contain operational
  metadata, not raw bodies, delivery payloads or secrets ([ADR 0035](../docs/adr/0035-durable-queue-operations.md)).
- **Incident operator API:** close, merge, split, link, ownership and private notes, for a signed-in
  person with operator rights on every incident the call names. One SQL check covers them all before saved
  results and storage ([ADR 0055](../docs/adr/0055-team-access-and-actions.md)). Records name that person (ADR 0047). Mutations require the versions seen and a request UUID. Close and moves commit with all
  subscriber copies or fail without changing state ([ADR 0042](../docs/adr/0042-incident-operator-actions.md)).
- **Identities:** source, transport delivery, observation (event id) and alert (fingerprint), with one
  canonical encoding (ADRs [0024](../docs/adr/0024-identities-and-upstream-evidence.md), [0021](../docs/adr/0021-canonical-event-v1-contract.md)). The fixed UUIDv5
  namespace is `f36aac0f-16fa-46db-951b-bb578b323aed`, distinct from operator alert namespace strings.
- **Console reads and live updates:** a signed-in viewer reads what their teams allow in both
  lists, in their live updates, in incident details and, as an operator, in the simulator
  ([ADR 0057](../docs/adr/0057-team-scoped-reads.md), [ADR 0058](../docs/adr/0058-live-list-access.md)). Only an admin gets
  Correlia's own notices. Each list reply carries a stamp of the person's roles, and the console drops both
  lists when it changes. Icinga status, the mapping
  preview and the rule simulator need an operator or admin. The one stream carries wake-ups only, and the
  server ends it within a minute after its person or session loses access
  ([ADR 0048](../docs/adr/0048-signed-in-console-access.md)). Incident reads give every signed-in role the
  current address of the people an incident names and whether they were removed. Records keep the ID
  ([ADR 0050](../docs/adr/0050-addresses-of-incident-actors.md)).
- **Change feed:** `(txid, id)` cursors over the activity ledger with the xmin watermark (ADR 0017).
  A page, its lookahead and its held-back signal cover only entries the person may read, and a page that is
  not full moves the cursor to the watermark (ADR 0058).
  Processing keeps the ten-second deadline. Reserve eight seconds for required work if incidents
  can change and two otherwise. Never extend the deadline for a lock wait (ADR 0040).
- **Database:** Serverpod-managed migrations by default. SQL-owned exception tables that require composite
  identities have no generated table model: Serverpod requires a scalar model id. Correlia's own **schema step**
  creates them. Serverpod builds a fresh database from the latest `definition.sql`
  alone, which leaves out unmanaged tables, so SQL added only to a `migration.sql` would exist after an
  upgrade but never on a fresh install. The schema step:
  - is an ordered set of forward-only SQL scripts in the server package, each applied once and recorded in
    a Correlia versions table;
  - runs at startup right after Serverpod applies its migrations, on fresh installs and upgrades alike,
    under a Postgres advisory lock, and before any role starts work; test databases run it too;
  - is tested on both paths: an empty database, and a populated database at the previous release;
  - owns only the listed exception tables, which managed tables do not reference by foreign key.

  Each exception is a reviewed one listed here:
  - `activity`: schema step 0002 creates the ledger with its
    `txid xid8 DEFAULT pg_current_xact_id()` column (ADR 0017);
  - `events`, `raw_inbox`, `outbox`: SQL-owned time-qualified composite primary keys. The M2 partition
    cutover attaches populated heaps offline, then uses UTC daily children and a default child (ADRs 0016,
    0035). Raw writes still use the parent cutoff trigger. Schema step 0002 adds nullable
    `events.state_outcome` to distinguish applied and stale observations.
  - `ingest_query_matcher_snapshot`: publication writes one marker per immutable snapshot that contains a query action. Schema step 0019 also adds `raw_inbox.lease_token` and `lease_until` for evaluation ownership (ADR 0036).
  - `matcher_content_digest`, `matcher_content_digest_fill`: schema step 0015 creates both tables: the
    digest of every published matcher section (primary key `digest`) and a one-row fill state. Step 0016
    adds the row's `filled_through` watermark, the last snapshot ID the fill has read. Startup and
    publication fill the digests for every snapshot after the watermark, including one an older binary
    published during an offline downgrade, so an existing row does not mean the fill has no work left. The
    reserved-label check is one primary-key probe (ADR 0034).
  - `pipeline_icinga2_replay_floor`: receipt floor captured from the old admission cutoff at the M2
    cutover; earlier pre-upgrade Icinga2 replay cannot recreate firing state.
  - `pipeline_queue_policy`, `pipeline_pending`, `pipeline_disk_sample`, `pipeline_output_capacity`,
    `pipeline_output_demand`, `pipeline_output_commitment` and `pipeline_event_reference`: committed queue
    policy, pending reservations, sampled storage, output counts, deferred demand and historical references
    (ADR 0035).
  - The shared retained storage account tracks bytes by child and reserves completion capacity
    for pending raw rows. Its offline seed counts existing payloads in place with all Correlia
    writers stopped (ADR 0038).
  - `pipeline_overflow_notice`: durable overflow routing claims and sanitized evidence for
    Correlia-origin canonical alerts. No notice can bypass a destination's queue budget.
  - `pipeline_dead_letter`, `pipeline_retired_delivery`, `pipeline_retention_cursor`,
    `pipeline_maintenance_outcome`, `pipeline_partition_range` and `pipeline_partition_retry`:
    the active failure directory, bounded reclamation progress and daily partition state.
  - `pipeline_outbox_partition_count`: exact counts per outbox child and output. Retention uses these
    counts to prove a child is empty before dropping it without a payload heap scan.
  - `pipeline_legacy_delivery_terminal`: terminal times for outbox intents that were already dead or
    delivered at cutover. The upgrade records those times without rewriting the payload tuples.
  - `pipeline_wide_turn`: schema step 0024 reserves one transaction row for wide batches.
    Its timestamp lets smaller receipts go first for one second after wide work (ADR 0040).
  - `incident_notification_intents`: schema step 0024 records first-crossing work independently
    of subscriber outbox copies. Stop all writers and supervisors before upgrade (ADR 0040).
  - `incident_notes` and `incident_operator_requests`: step 0025 keeps notes outside the feed and
    records idempotent replies under a composite actor and request key. It also distinguishes event and
    operator activity origins in the outbox and crossing work. Stop all writers, relays and maintenance
    before applying step 0025 (ADR 0042).
  - Step 0026 stores exact reopen and member history for the console without a backfill.
    Stop every Correlia process before the upgrade and restart only upgraded binaries.
    The pending-work processor and operator receipt checks reject old writers (ADR 0043).
  - `incidents`, `incident_alerts`, `incident_hosts`, `incident_links`: schema step 0023 creates the
    incident tables, which keep one schema owner. `incidents` and `incident_alerts` need partial unique
    indexes with a `WHERE` clause (one open, admitting incident per group; one active membership per alert
    and rule), which models cannot declare; the other two use ordinary primary keys. `incident_alerts` references the managed `alerts` table by foreign key (ADR 0039).
  - `team` and `team_member`: step 0027 creates both empty, with a text key and a key of person and team.
    `team_member` references the managed `person` table. The step also adds the nullable
    `incidents.team_id`, which a new incident takes from its opening rule and nothing changes later. Only
    an installation admin creates a team, with `teams.create` (ADRs 0055, 0059, 0060).
  - `incident_view`: step 0031 creates it empty. Its key of person and view ID keeps each person's saved
    views apart, and it references the managed `person` table. A person's row stays after their removal, so
    the removal deletes the views itself.
  - `alerts.team_id` and `alerts_firing_id_idx`: step 0028 adds the exact key of a team and an index
    on the IDs of firing alerts for the alert list (ADR 0057). Step 0029 lets the alert state writer store
    the `team` label of a winning observation there. It requires publisher 7 and processor 3 (ADR 0059).

  `alerts` is a Serverpod-managed table with a unique tenant/fingerprint index.

  Every migration is forward-only and tested against a populated database. Serverpod repair migrations try
  to drop tables outside the migration system. Before applying a repair, remove operations against all SQL-owned
  queue objects, including metadata tables, indexes and constraints. See `docs/ingest-pipeline.md`.
- **Ingest configuration:** operator-owned JSON or YAML bootstrap files publish immutable public snapshots and
  credential rows atomically. Revisions only advance, including deliberate reverts. Credentials and
  signing material resolve from PostgreSQL records encrypted under an external key; the operator
  secret file is an import input, not a runtime dependency. Pending work pins its snapshot and secret
  commitments (ADRs 0028 and 0029).
- **Rule documents:** a versioned JSON/YAML format with a `language` field (ADR 0032).
  A query action uses a named target and one bounded instant result. Workers evaluate query-bearing
  rules before the processing transaction, which applies staged patches only to retained events
  (ADR 0036). Local-only rules keep the existing processing path.

## Resource bounds and failure visibility

| Flow / store | Bound | At the bound | On failure | Who finds out |
|---|---|---|---|---|
| Webhook body | 1 MiB default per source. Serverpod's `maxRequestSize` (512 KiB) is global and applies to endpoints; ingest webhooks are custom web routes that enforce their own per-source limit while reading the body (to be proven by the first webhook change, since Serverpod does not document whether web routes are bound by `maxRequestSize`) | 413 | n/a | The sender; an ingest-rejected counter |
| Raw inbox lag | Configurable age/count (default 30 s / 50k rows) | 503 + `Retry-After`; pull sources pause | n/a | Sender response; protected queue status; ingress refusal logs and counts |
| Decode | Per-event time budget | Raw row fails | `pipeline_failures` row with error | Protected dead-letter RPC; console in M4 |
| Enrichment | Per-rule regex timeout; per-plugin deadline | Rule skipped and recorded | Soft: `pipeline.enrichment_errors[]` | Event detail; per-rule error counter |
| Correlation group size | Unbounded membership, relational; display capped | n/a | Retry whole rows on contention with jitter, never split. Park after five charged failures. Ordered buckets serialize writers, exact keys authorize changes (ADR 0040) | Metrics: lock waits, retries, hot groups |
| Ingest storage | Retained payloads plus pending completion allowances, and a separate projection from sampled database size. Both use the same watermark (default 85% of the configured budget). | 503 + `Retry-After`; pull sources pause | Accepted work keeps its allowance; raw replay must reserve again | Protected queue status; `/readyz` degraded on storage pressure |
| Output storage | Per output: 500k rows / 1 GiB, queued, delivering and dead combined | `discard_new` (default) skips excess intents; `block_ingest` defers the raw transaction and returns 503 on new ingress | Other outputs still receive their intents under `discard_new` | Ledger, routed overflow notice, protected queue status |
| Observation dedup | `observation_keys` kept until max(first seen, source time) + 7 d + 5 min; source time at most 24 h ahead | Pruned by retention; later retries are `late`; far-future observations quarantined `future_dated` | n/a | `duplicate_observation` and `future_dated` counters |
| Dead letters | Retention 14 d (configurable) | Expired without replay: discarded, count written to the ledger | n/a | Ledger and protected dead-letter RPC |
| Change feed | Watermark lag bounded by the transaction timeout | Feed waits for the watermark; wake-up pushed when it advances; 10 s safety pull; Alerts reads its full list on every third pull, or on each one above 500 alerts | `cursor_expired` beyond feed retention, client re-snapshots | Metric: feed lag |
| Ingest dedup | Window 10 min | Older retries are new deliveries; event ids still dedupe them downstream (ADR 0024) | n/a | M1 process-local duplicate counter, reset at restart |
| Outbox per output | At most 20 started attempts per allowance, exponential backoff capped at 300 s | Intent becomes dead in `outbox` | Durable attempt record with error class | Protected dead-letter RPC; byte-identical replay |
| Plugin process | 16 starting/ready per worker, 4 per output; 10 s start, 5 s health interval / 2 s deadline; 3 failed checks count as a crash | Keyset round-robin; 60 s idle release and rotation in the blocking scope after the current ≤ 27 s batch; unfinished probes protected through startup and 60 s readiness | 1–60 s exponential backoff; > 5 failures / 10 min opens degraded circuit; 5 min probes; 5 s shutdown grace | SQL status with 15 s heartbeat / 60 s staleness; degraded/recovered activity; console page later |
| Tables over time | Retention per table, configurable (defaults: raw `done` 30 d, events 90 d, delivered outbox 7 d), only terminal rows (ADR 0016) | Partitions dropped only when they hold no unfinished row; otherwise eligible rows deleted | Maintenance records failure and retries | Protected `deadLetter.status` RPC; console system page later |
| Batch jobs (retention, partition maintenance, dead-letter expiry, reprocess-apply) | Short transactions over bounded batches (ADR 0016) | The next batch waits for the next transaction | Job retries from its last committed batch | Metrics: batch duration, feed lag |

## Correctness invariants (legacy defects and hazards)

Every legacy defect (`docs/research/legacy-audit.md` 6.1) and hazard (6.2) has a preventive contract here,
not only a future test. Scenario ids refer to `docs/plan/acceptance-scenarios.md`.

| Legacy | Preventive contract | Where | Scenario |
|---|---|---|---|
| B1 old recovery clears newer problem (and stale problem resurrects) | Per-alert ordering fence; stale events change nothing; tombstones at least as long as the lateness horizon | ADR 0017 | ORD-1, ORD-2 |
| B2 insert/close race gives a 500 | One mutation service; group locks first, discover-lock-revalidate; unique index as backstop | ADR 0017 | COR-2, COR-9 |
| B3 polling misses lifecycle changes | Change feed over the ledger with `(txid, id)` cursor and xmin watermark; entity versions | ADR 0017 | UI-1, UI-3 |
| B4 wrong recovery counts | Mutation results report counts per effect | ADR 0017 | COR-4 |
| B5 group key collisions | Structured group keys with length-prefixed canonical encoding | ADR 0017, 0024 | ID-1 |
| B6 valid input fails later on length | One bounds contract end to end; identity hashed, display truncated, renders limited | ADR 0004, 0024 | ID-3 |
| B7 naive datetime gives a 500 | All malformed API input gives 400/422 problem+json | Boundaries above | ID-5 |
| B8 empty registry skips validation | Atomic config versions validated against an explicit registry; empty is a registry | ADR 0032 | DUR-5 |
| B9 converter promises atomicity it lacks | Excluded: no legacy config converter in scope (assumption 2) | Strategy | n/a |
| B10 re-ack mixes first time and last actor | Ack = ownership; re-ack by another actor transfers; ledger keeps both | ADR 0017 | COR-8 |
| B11 multiline subject suppresses email | Rendered fields folded and limited per channel | ADR 0004 | DUR-7 |
| Future timestamps poison expiry | Effective source time clamped by skew allowance; expiry and windows use observed time | ADR 0017 | ORD-4 |
| Cross-source recovery | Namespace in every fingerprint; sharing only by explicit operator choice | ADR 0024 | ID-2 |
| Ambiguous fingerprint preimage | Canonical encoding | ADR 0024 | ID-4 |
| Threshold meaning mixes samples and objects | Explicit counting policy per rule; observations counted by event id | ADR 0017, 0024 | COR-1 |
| First crossing is not a successful notification | Commit one notification work item with the crossing regardless of output subscriptions | ADR 0040 | DUR-6 |
| Stale problem restores membership | Membership follows the fenced alert transition | ADR 0017 | ORD-2 |
| Severity never downgrades | Current and peak severity shown separately | ADR 0017 | COR-3 |
| Accepted work lost on crash (no outbox) | Raw inbox and transactional outbox; retention never deletes unfinished work | ADR 0016 | DUR-1, DUR-2 |
| Retries replay effects (no idempotency) | Durable observation dedup before any state effect | ADR 0024 | ORD-5 |

## In-force ADRs

Accepted ADRs only.

| ADR | Decision | Supersedes |
|---|---|---|
| [0001](../docs/adr/0001-serverpod-modular-monolith.md) | Serverpod 4.1 modular monolith; one binary with api/worker/all roles | none |
| [0002](../docs/adr/0002-postgresql-everywhere.md) | PostgreSQL in every run mode; embedded Postgres for development and tests | none |
| [0003](../docs/adr/0003-flutter-web-console.md) | Flutter web console | none |
| [0004](../docs/adr/0004-canonical-event-format.md) | Canonical event: CloudEvents envelope + `correlia.event.v1` protobuf; one bounds contract | none |
| [0016](../docs/adr/0016-durable-staged-pipeline.md) | Durable staged pipeline, transactional outboxes, retention by state, storage budgets, replay vs reprocess; no processing order; replay uses current config; short batch transactions | [0005](../docs/adr/0005-durable-staged-pipeline.md) |
| [0020](../docs/adr/0020-plugin-architecture.md) | Hybrid plugins: built-ins in process, external over go-plugin-compatible gRPC; spike gate on Linux with stdin-EOF exit and Unix-socket fallback | [0015](../docs/adr/0015-plugin-architecture-linux.md) |
| [0017](../docs/adr/0017-alert-and-incident-state-model.md) | Authoritative alert state with ordering fences and `last_observed_at`; one StateMutationService lock protocol; `(txid, id)` change feed. Partly superseded by 0058: a feed page and its held-back signal cover only readable entries | [0007](../docs/adr/0007-alert-and-incident-state-model.md) |
| [0009](../docs/adr/0009-identity-and-access.md) | Serverpod auth (invite-only) for people, scoped tokens for machines; redaction. Partly superseded by 0046: no domain auto-join, no token command, roles instead of scopes, audit in M4b | none |
| [0018](../docs/adr/0018-nats-output-as-go-plugin.md) | NATS output as the first external plugin, in Go; exits on stdin close; no delivery order per alert | [0011](../docs/adr/0011-nats-output-as-go-plugin.md) |
| [0024](../docs/adr/0024-identities-and-upstream-evidence.md) | Four identities and durable observation dedup; upstream fingerprint is extension evidence | [0019](../docs/adr/0019-identities.md) |
| [0014](../docs/adr/0014-linux-first-platform.md) | Linux-first platform (owner, 2026-11-03): develop and test in WSL, CI on Linux, Windows not a target; embedded Postgres in tiers; never touch another Postgres | [0013](../docs/adr/0013-develop-and-test-in-wsl.md) |
| [0021](../docs/adr/0021-canonical-event-v1-contract.md) | Additive v1 identity bytes/UUID namespace, strict wire and boundary validation, standard generation and single-baseline compatibility; parse-only future minors | none (clarifies 0004/0019) |
| [0023](../docs/adr/0023-native-openssl-plugin-probe.md) | Restated unstable output probe and four independent runtime gates; in-process system OpenSSL 3/TLS 1.3/P-521 custom connector, authenticated-only public API, isolated diagnostics and bounded native/surviving-host ownership; D24, criterion-2 interpretation and production adoption stay owner-only | [0022](../docs/adr/0022-experimental-output-plugin-probe.md) |
| [0025](../docs/adr/0025-plugin-protocol-v1-output-contract-and-supervision.md) | Production output protocol, readiness permits, atomic outbox batches, fair bounded instances, durable supervision history and kind-aware secret commitments | none |
| [0026](../docs/adr/0026-plugin-configure-diagnostics.md) | Typed bounded Configure diagnostics, validation precedence and exclusivity; secret-scrubbed plugin class separate from host classification | 0025 D1 Configure response (partial); other 0025 decisions remain in force |
| [0027](../docs/adr/0027-plugin-intent-byte-limit-admission.md) | Owner-chosen admission-time oversized-intent dead letters with unchanged bytes/counts, no new attempt, transactional readiness fencing and aggregate-only deferral | none (refines 0025 D4) |
| [0028](../docs/adr/0028-encrypted-secret-store.md) | Encrypted secret records and scheme-tagged commitments under an external key; bounded runtime resolution and historical imports | none |
| [0029](../docs/adr/0029-source-credentials-and-admission-limits.md) | Source kinds, credential overlap and transactional admission, HMAC input, declared namespaces and per-process rate budgets | none |
| [0030](../docs/adr/0030-pull-sources-leased-consumers.md) | Leased pull consumers, revision-fenced admission, bounded retained work, silent reconcile and receipt-safe tombstone reclamation | none (extends 0016, 0017, 0024, 0029) |
| [0031](../docs/adr/0031-generic-webhook-mapping-documents.md) | Versioned generic webhook mappings, pinned snapshots, bootstrap-only authoring and publisher version 2 rollout | none |
| [0032](../docs/adr/0032-matcher-rules-and-versions.md) | Typed matcher rules, Dart and SQL evaluation, guarded publication and operator rollback, pinned runtime failure counts | [0008](../docs/adr/0008-rule-language.md) |
| [0033](../docs/adr/0033-offline-matcher-upgrade.md) | Offline matcher upgrade with a manual drain before shutdown | 0032 rollout only; matcher behavior and publication are unchanged |
| [0034](../docs/adr/0034-rule-simulator-and-event-classification.md) | Read-only rule simulator over re-decoded stored events, decoder-owned kind, `classify` and the reserved noise label checked against new content, matcher content digest tables, stable duplicate order. Partly superseded by 0057: a stored event needs a readable alert, incident or key | none (extends 0032) |
| [0035](../docs/adr/0035-durable-queue-operations.md) | Scoped dead-letter operations, shared queue pressure, retention and offline partition cutover | none (refines 0016, 0030) |
| [0036](../docs/adr/0036-query-matcher-and-leased-processing.md) | Prometheus and Thanos instant matcher queries, active targets in the simulator, keyed bearer reuse and leased evaluation outside the processing transaction | none (extends 0032–0034) |
| [0037](../docs/adr/0037-correlation-rules-and-admission-caps.md) | Structured rule-group keys, opening policy, and an optional age cap on admitting new members | 0017 open-incident uniqueness and lookup only; the state and lock protocol remain in force |
| [0038](../docs/adr/0038-shared-retained-storage-budget.md) | Shared retained payload ceiling, pending completion allowance, projected database usage and stopped-writer seed | none (refines 0016 and 0035) |
| [0039](../docs/adr/0039-incident-storage-and-lifecycle.md) | SQL-owned incident tables, counters and a crossing latch, the reopen window, automatic links, the transaction-wide group lock set and the lock split with the pipeline | 0017 `threshold_contributions`, `incident_transitions` and `FOR UPDATE` on incident rows; extends 0037 observation counting |
| [0040](../docs/adr/0040-incident-batch-commit.md) | Atomic raw batches, ordered group buckets, exact rechecks, retry budgets and first-crossing work | 0017 lock mapping, retry limit, batch split and crossing outbox; 0039 lock mapping |
| [0041](../docs/adr/0041-retryable-webhook-refusals.md) | `503` for shared inbox pressure and Alertmanager source-rate refusals | Inbox HTTP status in 0016 and 0035, and Alertmanager rate-refusal status in 0029 only |
| [0042](../docs/adr/0042-incident-operator-actions.md) | Atomic manual incident actions, deadline, retry receipts, private notes and subscriber copies | One-incident operator limit in 0039 and 0040; fulfils the deadline handoff in 0039 |
| [0043](../docs/adr/0043-incident-console-history.md) | Exact prospective console history, activity visibility and member page ordering. Narrowed by 0057 to incidents the person may read | none (extends 0017, 0039, 0040 and 0042) |
| [0045](../docs/adr/0045-plugin-install-layout-lockfile-and-config-format-3.md) | Versioned plugin installs, a shared checksum lockfile and config format 3 with pinned platform checksums | none (extends 0020) |
| [0046](../docs/adr/0046-people-roles-and-code-sign-in.md) | People and roles live in Correlia and are read on every call; the module proves the mailbox and keeps sessions; invite only, one first-admin claim, at least one admin | 0009 domain admission, token command, scope-based permissions and audit timing only |
| [0047](../docs/adr/0047-signed-in-operators.md) | Incident and queue operator calls need a signed-in operator or admin, read on every call; new records name `person:<id>` and old machine records stay as they are. Partly superseded by 0053: queue calls need an admin. Partly superseded by 0055: a team role decides for an incident of a team | Machine credentials and machine attribution in 0035 and 0042 only (extends 0046) |
| [0048](../docs/adr/0048-signed-in-console-access.md) | One list of calls and live views with a minimum role; nothing else runs, even for an admin; live views end within a minute of lost access; local access still needs sign-in. Partly superseded by 0049 and 0052: production answers too, and other machines can use the HTTPS site. Partly superseded by 0053: queue calls are in the admin row. Partly superseded by 0055: a team role decides for an incident of a team. Partly superseded by 0057: teams also limit the alert and incident lists and details. Partly superseded by 0058: teams also limit live updates, and notices need an admin | Anonymous local reads in 0044, 0046 and 0047 only (extends 0046 and 0047) |
| [0049](../docs/adr/0049-local-production-listeners.md) | Production listens on `127.0.0.1` unless a private container network selects `0.0.0.0`; it uses the same sign-in and roles; code calls need POST and, from a page in production, a listed origin | The development and test limit in 0048 only (extends 0046 and 0048) |
| [0050](../docs/adr/0050-addresses-of-incident-actors.md) | Incident reads show every signed-in role the current address of the people an incident names and whether they were removed; records keep `person:<id>`. Narrowed by 0057 to incidents the person may read | none (extends 0046, 0047 and 0048) |
| [0051](../docs/adr/0051-production-compose-stack.md) | Production runs as one Compose stack on Docker's default bridge, published on loopback only, with Engine 28.3.3 or newer; it starts empty, is started by hand and keeps the newest 900 MiB of the stream | [0044](../docs/adr/0044-local-container-evaluation.md) (extends 0014 and 0049) |
| [0052](../docs/adr/0052-restricted-https-access.md) | Another machine uses one HTTPS name in stock nginx, limited to the operator's network; four sign-in calls at a time per process; an ordinary code request is answered before the lookup; the choice is saved once in `.env` | The pool stall and local-only limits in 0046, the local-only reach in 0048 and 0049, and the ban on another published port in 0051 only (extends 0046, 0048, 0049 and 0051) |
| [0053](../docs/adr/0053-admin-only-dead-letters.md) | Only an installation admin may list, read the status of or replay failed work; the role is read on every call | The minimum role for queue calls in 0047 and 0048 only (extends 0047 and 0048) |
| [0054](../docs/adr/0054-source-releases.md) | A release is a signed source archive of one commit; the Compose install and the later systemd install build it locally; no compiled server is published, and the owner approves every release; going back needs the matching stopped backup | None (extends 0014 and 0051) |
| [0055](../docs/adr/0055-team-access-and-actions.md) | A role per team decides incident actions and private notes, checked once per call for every named incident; a hidden incident answers like a missing one; teams are stored but cannot be created yet | The minimum role for assigned incidents in 0047 and 0048 only (extends 0039, 0046, 0047, 0048 and 0053) |
| [0056](../docs/adr/0056-systemd-install.md) | A server without Docker runs the folder exported from the same Dockerfile under one restricted unit; it starts after a reboot and a crash; one link selects the version, and going back needs the matching stopped backup; only the operator's nginx admits other computers | None (extends 0045, 0049, 0051, 0052 and 0054) |
| [0057](../docs/adr/0057-team-scoped-reads.md) | Lists, incident details and stored simulation show what the teams of a person allow, chosen in SQL before counts and limits; the teams of crossed incidents win over the key of an alert; hidden links are one flag; teams still cannot be created | Reading by every signed-in person in 0048 and of any stored event in 0034 only (extends 0043, 0050 and 0055) |
| [0058](../docs/adr/0058-live-list-access.md) | Feed pages, lookahead and held-back signals cover only what a person may read; notices need an admin and note entries the right to act; a stamp of the roles in each list reply resets both lists; Alerts reads its full list every 30 seconds and no longer warns about held-back entries; teams still cannot be created | The global feed and held-back signal in 0017 and feed reading by every signed-in person in 0048 only (extends 0055 and 0057) |
| [0059](../docs/adr/0059-team-assignment.md) | A new incident keeps the team its opening rule names by exact key, an alert the `team` label of its last winning observation; the key must exist at publication; keys never pass to another team; no backfill, and teams still cannot be created | none (extends 0055 and 0057) |
| [0060](../docs/adr/0060-team-administration.md) | Installation admins create, rename and search teams and set members by five API calls; keys are permanent; a role edit takes the locks of People; a query in the guide explains a hidden alert | Only the temporary ban on creating teams in 0055, 0057, 0058 and 0059 (extends 0046, 0055 and 0059) |
| [0061](../docs/adr/0061-explicit-team-role-removal.md) | `teams.setMember` requires a role; only an explicit `remove` takes a team role away | none (extends 0060) |

### Superseded ADRs

| ADR | Superseded by |
|---|---|
| [0005](../docs/adr/0005-durable-staged-pipeline.md) | [0016](../docs/adr/0016-durable-staged-pipeline.md) |
| [0006](../docs/adr/0006-plugin-architecture.md) | [0015](../docs/adr/0015-plugin-architecture-linux.md) |
| [0007](../docs/adr/0007-alert-and-incident-state-model.md) | [0017](../docs/adr/0017-alert-and-incident-state-model.md) |
| [0008](../docs/adr/0008-rule-language.md) | [0032](../docs/adr/0032-matcher-rules-and-versions.md) |
| [0011](../docs/adr/0011-nats-output-as-go-plugin.md) | [0018](../docs/adr/0018-nats-output-as-go-plugin.md) |
| [0012](../docs/adr/0012-identities.md) | [0019](../docs/adr/0019-identities.md) |
| [0019](../docs/adr/0019-identities.md) | [0024](../docs/adr/0024-identities-and-upstream-evidence.md) |
| [0015](../docs/adr/0015-plugin-architecture-linux.md) | [0020](../docs/adr/0020-plugin-architecture.md) |
| [0010](../docs/adr/0010-testing-strategy.md) | [0013](../docs/adr/0013-develop-and-test-in-wsl.md) |
| [0013](../docs/adr/0013-develop-and-test-in-wsl.md) | [0014](../docs/adr/0014-linux-first-platform.md) |
| [0022](../docs/adr/0022-experimental-output-plugin-probe.md) | [0023](../docs/adr/0023-native-openssl-plugin-probe.md) |
| [0044](../docs/adr/0044-local-container-evaluation.md) | [0051](../docs/adr/0051-production-compose-stack.md) |
