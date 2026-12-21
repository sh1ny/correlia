# Milestones to 1.0: detailed feature plan

`openspec/roadmap.md` is the Specwright roadmap: short, and it splits into changes only the current
milestone and a Next milestone whose split the owner agreed. The current milestone is M4, and Next is
M4b. The owner agreed the splits of both on 2026-12-18. The M10 foundations run as a parallel lane next to
M4, also split into changes in the roadmap (owner, 2026-12-18). This document is the long form behind it.
It lists every feature planned for each milestone up to a stable 1.0, so nothing discussed is
lost. When a milestone becomes Now, `specwright-roadmap close`/`next`
splits its features into changes. The split may move features between milestones, and this file is updated
when it does.

Related: [integrations](integrations.md) · [acceptance scenarios](acceptance-scenarios.md) ·
[open decisions](open-decisions.md).

Each milestone ends with something demoable. Exit criteria are marked **[agent]** (checked by tests or
commands) or **[user]** (the owner checks).

**Owner cuts, 2026-11-22.** Four decisions changed this plan:
1. The M8 integration wave and the Go and Python SDKs move after 1.0, into 1.x
   ([below](#1x-integration-wave-and-plugin-sdks)). The number M8 is retired, not reused: M9 and M10 keep
   their names, so references to them in ADRs and archived changes stay right.
2. Pre-ship review is capped at 4 rounds per change; after round 4 the owner decides whether to continue,
   ship or rework (`review.preship_max_rounds` in `openspec/specwright.yaml`).
3. A minimal container image and a compose file move from M10 to the end of M3 (decision D32).
4. M3 gets a read-only incident list in the console, so the M3 replay check is done in the UI (D34).

The owner accepted the follow-up decisions D32-D36 on 2026-11-23 (`open-decisions.md`).

**Owner's M4 split, 2026-12-18.** M4 keeps sign-in, teams, the incident list and page, and the grouping
rules with the reopen-window comparison. The other console features move to a new milestone, M4b, which
comes right after M4 and before M5. M5 keeps its number. The incident "reopen" action leaves the plan,
because a closed incident stays closed. (Since the push to 1.0 below, M9 follows M4b and M5 is in 1.x.)

**Owner's push to 1.0, 2026-12-18.** Until the new year Correlia goes as close to a production-ready 1.0
as it can. Four decisions changed this plan:
1. The 1.0 bar is the console (M4 and M4b), the static CMDB import (M9) and the hardening (M10). M5, M6,
   M7 and the rest of M9 (the NetBox enricher, the service model, topology-aware correlation and context
   panels) move after 1.0, [into 1.x](#1x-milestones-moved-after-10), with their features kept.
2. M10 is split into the foundations, run as a parallel lane next to M4, and a final pass that comes last,
   after every 1.0 feature is in ([M10](#m10-hardening-for-10)).
3. The static CMDB import stays in 1.0 as a small milestone of its own after M4b
   ([M9](#m9-static-cmdb-import)).
4. Sign-in is built in two layers: an identity mapping layer and generic OIDC on top, so the owner's
   company sign-in can be added after 1.0 as a small adapter (D13).

1.0 order: M4 (Now), then M4b, then M9, then the M10 final pass. The M10 foundations lane runs beside
them from now on; it does not hold back M4b or M9, and it must be done, with its exit criteria passing,
before the final pass starts.

---

## M1: Walking skeleton

**Outcome:** An Alertmanager webhook arrives. It becomes a canonical event, updates alert state, is
published to NATS by an external Go plugin, and shows up live in a minimal Flutter web alert list. Everything
runs on embedded Postgres, developed and tested inside WSL (ADR 0014).

**Retires the riskiest assumptions:**
- Serverpod 4.1 with embedded Postgres in dev/test, tiered tests on Linux.
- The durable staged pipeline with `SKIP LOCKED` claims and a transactional outbox.
- A Dart host speaking the go-plugin handshake and the Correlia plugin protocol to a Go process.
- The canonical event contract (protobuf, buf, CloudEvents).

**Features:**
- **Workspace:**
  - `serverpod create` layout (`correlia_server`, `correlia_client`, `correlia_flutter`);
  - mise tasks (`check`, `test`, `generate`, `analyze`, `proto`);
  - the Serverpod CLI pinned;
  - the Serverpod MCP server added to the agent configs;
  - Go and buf toolchains via mise;
  - `dart analyze` clean with strict lints.
- **Test tiers:** `mise run test` runs `dart test` by tag on Linux and cleans up its embedded Postgres without
  touching any other Postgres on the machine (ADR 0014).
- **Roles:** `role=api|worker|all` in one binary (ADR 0001); health endpoints `/livez`, `/readyz`, `/startupz`.
- **Canonical event v1:**
  - `proto/correlia/event/v1`: identity, time fields (source, observed, ingested), observer and resource
    split, severity and status enums, labels/annotations, links, raw reference, `pipeline` metadata;
  - generated Dart types;
  - a JSON Schema export;
  - the `buf lint` and `buf breaking` gates;
  - the CloudEvents envelope;
  - deterministic UUIDv5 event ids.
- **Ingest:**
  - `/hooks/alertmanager/<instance>` with a per-instance bearer token;
  - a body limit;
  - `raw_inbox` insert, then 202.
- **Pipeline v0:**
  - decode, normalize and route stages with claims;
  - no processing order: the alert ordering fence (ADR 0017) is the only ordering;
  - dead-letter rows (no UI yet).
- **Alert state v0:**
  - firing/resolved per fingerprint with ordering fencing (ORD-1..3, ORD-5);
  - the activity ledger rows.
- **Schema step:** Correlia's own forward-only SQL scripts for the tables Serverpod cannot express
  (`activity` first), run at startup after Serverpod's migrations on fresh and upgraded databases alike
  (`openspec/architecture.md`, Database). The first change that adds such a table adds the step.
- **Outbox and relay:** one outbox per output; retry with backoff; attempts recorded.
- **Plugin host v0:**
  - spawn, magic-cookie handshake, gRPC over protected Unix sockets with stock AutoMTLS through
    in-process OpenSSL 3 and grpc-dart's custom connector (D24 and native dependencies accepted by
    the owner on 2026-11-11);
  - `GetMetadata`, `Configure`, `CheckHealth`;
  - a batched output stream with credit windows;
  - restart with backoff; status rows.
- **output-nats (Go):**
  - stock `plugin.Serve()` wrapped with a stdin watcher that exits on stdin close (ADR 0018);
  - JetStream publish with `Nats-Msg-Id`;
  - the subject scheme;
  - structured CloudEvents JSON.
- **Console v0:**
  - a Flutter web alert list fed by a Serverpod stream;
  - served by the api role;
  - no auth yet: dev mode only, bound to localhost.
- **Scenarios:** ORD-1, ORD-2, ORD-3, ORD-5, ID-4, ID-6, ID-7 (b, c), DUR-1, DUR-2, DUR-3, DUR-8, UI-3, SEC-1, SEC-5, UPG-3.

**Exit criteria:**
- [agent] `mise run check` and every test tier except `load` pass from a clean clone in WSL.
- [agent] Scenarios above pass.
- [agent] Kill -9 of the worker during a 1,000-alert burst loses nothing: every accepted alert is
  either in NATS or dead-lettered.
- [user] The owner points a real Alertmanager at a dev instance and sees alerts in the console and on a NATS
  subscriber.

---

## M2: Icinga2, Thanos and the ingest track

**Outcome:** The owner's two real sources flow in, are enriched by rules that can be tested in a
simulator, and failures are visible and replayable.

**Features:**
- **Icinga2:**
  - webhook (notification command) and Event Streams API consumer (`StateChange`,
    `AcknowledgementSet`, `AcknowledgementCleared`, `DowntimeStarted`, `DowntimeRemoved`, `Flapping`);
  - state sync on startup (pull);
  - soft vs hard state policy per source.
- **Thanos:** Ruler via the Alertmanager decoder; tenant headers; documented setup.
- **Generic webhook:**
  - a declarative mapping document with a versioned format;
  - a preview against a pasted sample.
- **Sources model:**
  - source instances with their own credentials (bearer or HMAC; rotation with overlap);
  - a namespace setting (D3);
  - per-source rate and body limits.
- **Enrichment:**
  - matcher rules (ADR 0008): set labels/tags, severity mapping, owner/team, runbook and dashboard links,
    hostname/CIDR → site/environment tables, regex extraction with timeouts;
  - rule versions with atomic activation and rollback (RUL-4);
  - YAML provisioning.
- **Prometheus/Thanos query enricher:** a PromQL query adds context values; per-rule deadlines.
- **Classification:** event kind (alert, state change, heartbeat, info), noise class hints.
- **Rule simulator:** run a sample or a stored event through the active or a draft rule set and show every
  decision (RUL-1, RUL-2). Exposed through the API; the console UI comes in M4.
- **Dead letters:** an API to list and replay pipeline failures and outbox deliveries; replay in bulk by
  filter.
- **Backpressure:** inbox lag bounds with 503 and `Retry-After` (DUR-9).
- **Secrets:** encrypted plugin config secrets (SEC-3).
- **Retention jobs:** raw inbox and events partitioning; drop by age.
- **Scenarios:** ORD-4, ORD-6, ID-2, ID-3, DUR-4, DUR-5, DUR-9..13, ORD-7, RUL-1..4, SEC-2, SEC-3.

**Exit criteria:**
- [agent] Golden fixtures for Icinga2 (both paths), Alertmanager and Thanos pass.
- [agent] Scenarios above pass.
- [user] The owner's real Icinga2 and Alertmanager/Thanos feed a dev instance for a day; the owner checks
  that the enriched events look right.

---

## M3: Correlation and incidents

**Outcome:** Related alerts become incidents with a correct lifecycle under storms. The legacy defects are
proven fixed.

**Features:**
- **Correlation rules:**
  - matcher selection;
  - structured group-by keys (canonical tuple hash plus display parts);
  - threshold policy per rule (D4);
  - no age cap by default; an optional observed-time cap stops admitting new incident members without ending the incident (COR-5);
  - priority order;
  - a per-rule simulator.
- **Incident lifecycle:** open → resolved/closed; acknowledgement orthogonal to status; manual close policy
  (D6); cap transition and reopen-or-link policy.
- **Data model:** `incidents`, relational `incident_alerts`, one incident admitting new members per group
  enforced by a partial unique index, and the activity ledger for every change.
- **Concurrency:** one transaction per event batch; serialization retries; hot-group handling (COR-6).
- **Severity:** current severity (the max of active members) vs peak severity, shown separately.
- **Incident outputs:** incident events on NATS (`correlia.v1.incident.*`) and webhook out.
- **Manual operations:** merge incidents, split an alert out, link incidents, set owner, add a note. These go
  through the API; the UI comes in M4.
- **Topology-free grouping helpers:** same host, same service across hosts, same label set.
- **Console incident list (owner, 2026-11-22):** a read-only list of incidents in the console, beside the
  M1 alert list, with no actions and no auth (dev mode, behind M1's loopback access policy: a request is served only when
  its TCP peer is loopback; the listeners themselves bind every address, so network isolation is D32's job). What it shows is
  decision D34. M4 extends it into the full incident views.
- **Minimal packaging (owner, 2026-11-22), the last change of M3:** a minimal container image and a compose
  file that run Correlia against a real Postgres, pulled forward from M10. What "minimal" includes is
  decision D32. M10 hardens both for production.
- **Scenarios:** ID-1, COR-1..7 and COR-9.

**Exit criteria:**
- [agent] All correlation scenarios pass, including the 10k/60s hot-group correctness run.
- [agent] The compose file starts Correlia from the minimal image, and an Alertmanager webhook sent to it
  shows up as an incident in the console's incident list; a probe from a separate network peer reaches
  no listener the image enables (API, web server and console, Insights), neither through host-published
  ports nor at the container's own addresses, on the supported Docker versions.
- [user] Replaying a recorded day of the owner's traffic gives incidents the owner agrees with, checked in
  the console's incident list.

**Closed on 2026-12-17.** The owner agreed with the incidents from a recorded day. The day came from a
simulated company, not from the owner's own traffic, and was replayed 20 times faster. The
[recorded-day report](../verification/m3-recorded-day/README.md) has the results and what that replay cannot
show.

---

## M4: Console v1 and access control

**Outcome:** People sign in and work incidents in a secure console. Operators find, take over, note, link,
merge, split and close incidents. Operators draft grouping rules and compare reopen windows; admins
activate them. A person reads and acts only on incidents of their teams.

**Features:**
- **Auth:**
  - sign-in by an emailed code, run by Correlia itself, for invited addresses, with its own mail setting
    (mail channels come in M6);
  - the first admin through a one-time token from the server log or a command;
  - sessions that expire and end at sign-out; people see and end their own, and admins can end all
    sessions of a person;
  - roles viewer/operator/admin, checked on every RPC and stream;
  - teams, through one access check (below);
  - an audit of every action with the actor (SEC-4).
- **Team scope** (owner, 2026-12-18): to start with, a team sees and acts only on its own incidents and
  alerts. Every read and action asks one access check that takes the caller, the action and the resource.
  In M4 it grants access through team membership. A later change may let a team reach other teams'
  incidents and alerts by adding grants to that check alone. The rules of the check:
  - an incident belongs to the team named by the grouping rule version that opened it, and keeps that
    team for life; an incident without a team is open to everyone, and a person in no team reaches only
    those;
  - admins reach every team;
  - a merge needs access to both incidents and keeps the target's team; a split keeps the source's team;
  - a link to an incident the person cannot reach shows only that a link exists; making a link needs
    access to both incidents;
  - an alert is reachable through any incident it belongs or belonged to; an alert in no incident
    follows its `team` label from enrichment, and is open to everyone without one;
  - the counts of groups below their threshold cover only rules the person reaches;
  - everyone reads every rule; operators draft only rules of their teams or without a team;
  - a refused read answers as if the incident did not exist (SEC-7);
  - teams limit people only: outputs get every incident, and the opt-in machine credential files reach
    every team until M4b replaces them with API keys;
  - scale: hundreds or thousands of teams and a person in several. The check is a condition on indexed
    team IDs inside the database query; live updates and the change feed are scoped without one
    subscription per team; team pickers search by name and never list all teams.
- **Incident views** (extending M3's read-only incident list):
  - a new frame with left navigation in three groups (Watch, Set up, Run);
  - a live incident list with filters, saved views, grouping, sorting and keyboard navigation; ended
    incidents below the open ones; sources by name;
  - incident detail: severity now and peak, why the alerts are together, alerts as bars on one time axis,
    the history from the activity ledger, related incidents, notes for operators and admins, deliveries;
  - actions: acknowledge, take over, note, link, merge, split, close. Nobody hands an incident to someone
    else. There is no reopen: a new alert after a close opens a new linked incident.
- **Change feed:** a monotonic record version per entity and stream invalidation (UI-1); optimistic
  concurrency on actions (UI-2).
- **Grouping rules:** drafts on the server, draft → simulate → activate with only admins activating,
  diff, versions and restore; provisioned rules shown read-only (RUL-5); a new install starts with one
  grouping rule (three alerts on the same host).
- **Reopen-window comparison:** one rule's incidents of the last 14 days replayed with other reopen
  windows, changing nothing.
- **UX:**
  - responsive layout;
  - light and dark themes;
  - English only, with localization scaffolding (D19);
  - accessibility basics (focus order, contrast, screen reader labels).
- **Scenarios:** ID-5, COR-8, UI-1, UI-2, RUL-5, SEC-4, SEC-6, SEC-7.

**Exit criteria:** in [the roadmap](../../openspec/roadmap.md). Every listener stays unreachable from other
machines through M4 and M4b; access from other machines comes with encryption in M10 (owner,
2026-12-18), in its final pass.

---

## M4b: Console v1, setup and operations

**Outcome:** The rest of the console: API keys, alert pages, the system, sources and plugins pages,
enrichment rules, source setup and the REST API.

**Features:**
- **API keys:** scopes and teams, checked by the same access check; they replace the machine credential
  files. People, invitations, roles, teams, keys, the audit log and your own sessions as screens.
- **Alert views:** all alerts, the reason an alert is in no incident, the history of one fingerprint, the
  raw payload with `raw:read`.
- **System page:** pipeline lag, outbox depth with a 24-hour growth chart, dead letters with replay by
  admins, retention status (read-only).
- **Plugins and sources pages:** status, health, version, restarts, last problem; replacing a plugin
  secret.
- **Enrichment rule editor:** versioning, diff, rollback, a test on one stored alert.
- **Source setup:** a wizard per source type (credentials, URL, copy-paste config snippet for the sender,
  test event); the field mapping of a generic webhook, changed by admins.
- **REST `/api/v1/`:** incidents, alerts, actions, rule import/export; OpenAPI document.
- **Scenarios:** UI-4.

**Exit criteria:**
- [agent] Widget and integration tests for the main flows; scenarios pass.
- [user] The owner adds a source with the wizard, maps a generic webhook sample and changes an enrichment
  rule, against real senders that a worker runs in Docker.

---

## M8: Moved after 1.0

The owner moved this milestone, the integration wave and the plugin SDKs, after 1.0 on 2026-11-22. Its
features are in [1.x: integration wave and plugin SDKs](#1x-integration-wave-and-plugin-sdks). The number is
retired so that M9 and M10 keep their names.

---

## M9: Static CMDB import

The owner kept only this part of M9 in 1.0 on 2026-12-18. The owner has no NetBox at work, so the NetBox
enricher, the service model, topology-aware correlation and the context panels move after 1.0, into
[1.x: topology and context](#1x-topology-and-context-the-rest-of-m9). The milestone keeps its number, so
references to M9 stay right.

**Why a milestone of its own:** the import is a feature with its own owner check, not hardening, so it
does not belong in M10, and the M10 final pass must come after it. M4b's split is agreed and is console
work; adding the import there would amend that split. A small milestone after M4b keeps both plans as
they are.

**Outcome:** Incidents carry host and service context from the company's own inventory file, for teams
with no NetBox.

**Features:**
- **Static CMDB import:** CSV or YAML. In 1.0 the imported records feed enrichment only; the service model
  that could also use them comes in 1.x.

**Exit criteria:**
- [agent] Import and enrichment specs pass for a CSV file and a YAML file.
- [user] The owner imports a file of their hosts and sees its context on real incidents.

---

## M10: Hardening for 1.0

**Outcome:** Correlia is safe to run in production, upgrade and recover.

**Split (owner, 2026-12-18):** M10 has two parts. The **foundations** are the hardening that the
remaining 1.0 features (M4, M4b, M9) build on but do not change; they run as a parallel lane next to M4.
The **final pass** is the hardening those features would change; it comes last, after every 1.0 feature
is in, so nothing in it is done twice. The lane's changes, in order with their prerequisites, are in
[the roadmap](../../openspec/roadmap.md), section "Parallel lane: M10 foundations". Specwright's `next`
does not read that section yet ([specwright#381](https://github.com/sh1ny/specwright/issues/381)), so each
lane change starts by hand.

### M10 foundations (parallel lane)

**Features:**
- **Plugins** (kept from M8, D33): the plugin install directory layout; a plugin lockfile with checksums;
  a protocol conformance suite that the first-party external plugins (`output-nats`) pass. *Why here:* 1.0
  freezes only the output part of `correlia.plugin.v1` (D36), and M4, M4b and M9 add no external plugin.
- **Packaging:** the production container image and docker compose, hardening M3's minimal ones; systemd
  unit for a single binary; versioned releases with changelogs. *Why here:* the image packages the binary,
  the console build and the plugins; later features change what is built, not how it is packaged. Every
  listener stays unreachable from other machines until the final pass.
- **Observability:** OpenTelemetry traces and metrics for the pipeline, relays and plugins; Prometheus
  metrics endpoint; structured logs; Correlia monitors itself (heartbeat alerts). *Why here:* the
  pipeline, relays and plugin host are done, and later features add their metrics through the same setup.
- **Data:**
  - backup and restore guide with a tested drill (UPG-2). *Why here:* it covers the whole database, so
    tables that M4, M4b and M9 add are covered without new work. It follows D31 (owner, 2026-12-18):
    the key stays outside the database and the drill checks that a restore needs it;
  - partition maintenance for every growing table, through one registry that a later table joins by
    declaring itself. *Why here:* the mechanism does not change when a table is added;
  - [incident operator storage limits](https://github.com/sh1ny/correlia/issues/120) to protect alert
    intake: a storage share, the accounting and the retention for notes, committed request receipts and
    the incident activity ledger. *Why here:* M4 change 4 settles the operator writes, and the retention
    is what partitioning carries out for those tables, so it is one change with partition maintenance.
- **Identity** (D13, owner, 2026-12-18): sign-in in two layers.
  - An identity mapping layer: an outside identity becomes a Correlia account on first sign-in, the
    outside groups map to teams (D38), and the layer owns sessions and sign-out. Who may sign in this way
    follows the invite-only admission of D21 unless the owner decides otherwise when the change is
    designed. The change also decides how an OIDC identity links to an account that already exists from
    the emailed code (for example a verified email claim that matches the invited address) and tests it.
  - Generic OIDC provider on top, with automated tests against Keycloak and Authentik containers (Entra ID
    best-effort); session hardening.
  - The owner's company has its own sign-in, to be connected after 1.0, and what it speaks is not known
    yet. A custom adapter for it is then a small 1.x change on the same mapping layer.
  - ADR 0009 is accepted and says only that OIDC is a custom identity provider. The change records the two
    layers in a new ADR that supersedes it.
  - *Why here:* it builds on M4's accounts (change 1) and teams (change 2), and M4b and M9 do not change
    sign-in.

**Exit criteria:** in [the roadmap](../../openspec/roadmap.md), section "Parallel lane: M10 foundations".

### M10 final pass

**Features:**
- **Scale:**
  - multi-instance api and worker (Redis for Serverpod streams where needed). *Why last:* M4 and M4b add
    the streams, the change feed and M4b's once-a-minute queue sample, which must run on one instance;
  - the Helm chart (D12), with multi-instance, so it is written once for more than one replica;
  - a request limit per operator credential across replicas, if the foundations change for issue #120
    finds it needed. *Why last:* it needs multi-instance and M4b's API keys;
  - the 10k/60s storm target with p95 < 5 s on the reference node (COR-6);
  - long-running soak tests. *Why last:* they qualify the finished 1.0 feature set.
- **Data:**
  - retention settings in the console. *Why last:* they extend M4b's read-only retention panel;
  - migration tests on populated databases (UPG-1). *Why last:* they run on the final 1.0 schema;
  - a check that every growing table is registered for partition maintenance.
- **Identity:** API key rotation. *Why last:* API keys come in M4b.
- **Security** (*why last:* the review and the audit cover the finished code, and CSP and rate limits
  cover every screen and sign-in path that M4, M4b and the foundations add):
  - security review;
  - dependency audit;
  - least-privilege DB roles;
  - TLS everywhere: on every connection, including the database and NATS, and with access from other
    machines. *Why last:* M4b's API keys must first replace the machine credential files (owner,
    2026-12-18: access from other machines comes with encryption in M10);
  - CSP for the console;
  - rate limits on auth.
- **Docs:** operator guide, integration guides, plugin author guide, API reference, upgrade notes,
  architecture overview. *Why last:* they describe what 1.0 ships.
- **Licence:** chosen and applied (D10).
- **1.0 declaration:** the release candidate run below, then the stable contracts declared.

**Exit criteria:**
- [agent] Load, soak, upgrade and restore runs pass and are recorded.
- [agent] Every scenario in `acceptance-scenarios.md` whose "First in" milestone is part of 1.0 passes
  (scenarios first in M5, M6, M7 or the rest of M9 pass when that milestone ships in 1.x).
- [agent] The protocol conformance suite passes for every first-party external plugin.
- [user] The owner runs a release candidate on real traffic for two weeks without a data-loss or
  wrong-state bug.

---

## 1.0 release

1.0 means (owner, 2026-11-03, D27; narrowed by the owner on 2026-12-18):
- every P0 integration;
- the console (M4 and M4b), the static CMDB import (M9) and the hardening (M10). Noise control (M5),
  notifications and routing (M6), workflows and ticketing (M7) and the rest of M9 ship in 1.x;
- a public API, canonical event and plugin protocol declared stable under semver; for the plugin protocol
  that is the subprocess handshake, `PluginService` (`GetMetadata`, `Configure`, `CheckHealth`) and
  `OutputService` (`Deliver`); the other plugin kinds join `correlia.plugin.v1` as additive minor versions in 1.x (D36);
- every acceptance scenario of a 1.0 milestone green;
- documented upgrade and restore.

The P1 integrations and the plugin SDKs are not 1.0 blockers, except M9's static CMDB import, which is
part of 1.0 (owner, 2026-12-18). The other P1 integrations ship in 1.x point releases, apart from M2's
basic Prometheus/Thanos query enricher, already shipped. "Every P0 integration" means their capabilities
that 1.0 milestones deliver; the Icinga2 sync and action capabilities and the notify and action
capabilities of webhook out come with M5, M6 and M7, in 1.x (`integrations.md`). The former M8 wave and
the SDKs ship in 1.x (owner, 2026-11-22). Each ships when it meets the definition of done in
`integrations.md`.

From 1.0 on, breaking changes to `correlia.event.v1`, `correlia.plugin.v1` or `/api/v1/` need a new major
version.

## 1.x: integration wave and plugin SDKs

Moved from M8 by the owner on 2026-11-22. Planned after 1.0, in 1.x point releases. The plugin install
layout, the lockfile and a protocol conformance suite stay in M10 (D33).
The source, decoder and enricher services join `correlia.plugin.v1` here, as additive minor versions (D36).

**Outcome:** The P1 monitoring sources work, and third parties can write plugins in Go or Python.

**Features:**
- **P1 sources:** Grafana, Zabbix, Nagios, Checkmk, Uptime Kuma, VictoriaMetrics, Datadog, Elastic/Kibana,
  Loki, Sentry, CloudWatch, Azure Monitor, GCP Monitoring, Kubernetes events, syslog, SNMP traps, IMAP
  email-in.
- **Event bus:** Kafka output and consume; NATS consume.
- **Plugin SDKs:**
  - Go (stock go-plugin) and Python, with docs, templates and a conformance test suite that every plugin
    must pass, extending M10's protocol conformance suite;
  - a signed-manifest option.
- **Plugin catalog page:** installed plugins, capabilities, versions and docs links.

**Exit criteria:**
- [agent] Each integration meets the definition of done in `integrations.md`; the conformance suite passes
  for all first-party external plugins.
- [user] The owner writes or reviews a toy Python plugin from the SDK docs.

## 1.x: milestones moved after 1.0

The owner moved M5, M6, M7 and the rest of M9 after 1.0 on 2026-12-18, so that 1.0 is the console, the
static CMDB import and the hardening. Their features and exit criteria are kept below as planned. They keep
their numbers, so ADRs and archived changes that name them stay right. A custom sign-in adapter for the
owner's company also comes in 1.x, on the identity mapping layer of the M10 foundations.

### M5: Noise control

**Outcome:** Operators can silence, schedule maintenance and suppress flapping, and see how much noise
Correlia removes.

**Features:**
- **Silences:** matcher-based, with a start, end and author; preview of what they would match; expiry.
- **Maintenance windows:**
  - one-off and recurring (RRULE);
  - per source, host or label set;
  - sync from Icinga2 downtimes (both ways, optional).
- **Flapping detection:** per alert, state-change rate over a window; suppress notifications, keep state.
- **Inhibition:** a firing alert suppresses matching alerts (Alertmanager-style), with the inhibiting alert
  shown.
- **Deduplication insight:** per-source dedup and correlation ratio; top noisy alerts; "would have been
  silenced" previews.
- **Suppressed but kept:** suppressed alerts stay in state and in the ledger, and remain visible behind a
  filter.

**Exit criteria:**
- [agent] Silence, maintenance, flapping and inhibition specs pass, including recurring windows across DST
  changes.
- [user] The noise ratio page on the owner's traffic.

---

### M6: Notifications and routing

**Outcome:** The right people get told, once, through their channel, with retries and visible delivery
state.

**Features:**
- **Routing tree:** matcher-based routes to notification policies; continue/stop semantics; per-team
  defaults.
- **Notification policies:**
  - fire on open, escalation and resolve, with reminders while unacknowledged (D7);
  - quiet hours;
  - rate limits;
  - grouping of notifications.
- **Templates:** a safe template language (logic-less, with filters); per-channel templates; preview;
  subject folding (DUR-7).
- **Channels (P1):** email (SMTP transports), Slack, Microsoft Teams, Mattermost, Telegram, PagerDuty
  (Events v2), webhook out.
- **Delivery:** outbox-backed; at-least-once; delivery state on the incident (DUR-6); dead letters and
  replay.
- **Contacts:** users, teams and channel targets; simple on-call schedules (weekly rotation with overrides).
  Full on-call management is out of scope.
- **Escalation:** time-based escalation steps until acknowledged.

**Exit criteria:**
- [agent] Each channel passes against a local fake or a sandbox; DUR-6 and DUR-7 pass.
- [user] The owner receives Slack/Teams/email notifications from a simulated outage.

---

### M7: Workflows and ticketing

**Outcome:** Incidents can open and update tickets, and simple automations run safely.

**Features:**
- **Workflows:**
  - triggered by incident events (opened, escalated, acknowledged, resolved, label matched);
  - steps are typed plugin actions with inputs from the incident;
  - conditions with the matcher language;
  - durable execution in Postgres (never in memory), with retries and per-step history;
  - manual run;
  - a dry run.
- **Ticketing:** Jira (Cloud and Data Center) and ServiceNow. Create, comment and transition; ticket status
  syncs back to the incident; links shown in the console.
- **Two-way sync:** Icinga2 ack/downtime, PagerDuty ack/resolve, Slack/Mattermost interactive buttons.
- **Runbooks:** links and inline markdown per rule or label; no code execution.
- **Declared actions and approval:** plugins declare their actions in the manifest, marked read-only or
  state-changing. Only declared actions can be called. State-changing actions need a human approval when
  they are proposed by automation that reads untrusted alert text (and always when AI is added later).

**Exit criteria:**
- [agent] Workflows survive a worker restart mid-run; each action has contract tests.
- [user] The owner creates a Jira ticket from an incident and sees its status sync back.

---

### 1.x: topology and context (the rest of M9)

Moved after 1.0 by the owner on 2026-12-18; the static CMDB import stays in 1.0 as M9.

**Outcome:** Incidents carry context about what is affected, and correlation can use dependencies.

**Features:**
- **NetBox enricher:** device, site, tenant, role and owner by hostname or IP; cached with a TTL.
- **Service model:** services, components and dependencies (manual plus imported, including M9's
  static CMDB import).
- **Topology-aware correlation:** group by service; suppress symptoms downstream of a known root cause
  (suggested, not automatic, in its first release).
- **Context panels:** Prometheus graphs, Loki logs around the incident time, recent changes from webhook
  sources (deploy events).

**Exit criteria:**
- [agent] Enrichment cache and topology correlation specs pass.
- [user] The owner's NetBox enriches real incidents.

## After 1.0 (not planned in detail)

- CEL rules.
- Multi-tenancy.
- AI-suggested correlations, as suggestions only, never committed automatically.
- P2 integrations.
- A full on-call management product.
- A mobile app (Flutter makes it cheap).
- Status pages.
- Postmortem documents.
- Change correlation from CI/CD events.
