# Correlia Roadmap

Strategy: openspec/strategy.md · Architecture: openspec/architecture.md

<!-- Status is derived: a change is done when archived; a milestone is done when its changes are done and its exit criteria pass. Do not add status checkboxes for changes. -->

The long-form feature plan for every milestone up to 1.0 is in `docs/plan/milestones.md`. The integration
backlog is in `docs/plan/integrations.md`, the named acceptance scenarios in
`docs/plan/acceptance-scenarios.md`, and the owner's open decisions in `docs/plan/open-decisions.md`.

**Pre-ship review cap** (owner, 2026-11-22): every change gets at most 4 pre-ship review rounds. After
round 4, the owner decides whether to continue, ship or rework. The cap is `review.preship_max_rounds` in
`openspec/specwright.yaml`.

## Now: M3 - Correlation and incidents

**Outcome:** Related alerts become incidents with a correct lifecycle, even under a storm on one
correlation group. Operators can inspect those incidents in a read-only console.

**Exit criteria:**
- ID-1, COR-1 through COR-7, and COR-9 pass, including the 10,000-alert, 60-second run on one hot
  group. (agent)
- The minimal image and Compose file run Correlia against PostgreSQL. An Alertmanager webhook
  appears as an incident in the console. On supported Docker versions, a separate network peer
  cannot reach any enabled Correlia listener through host-published ports or at the container's own
  addresses. (agent)
- The owner replays a recorded day of traffic and checks that the incident list groups the right
  alerts. (user)

**Changes** (in order; each about one PR):
1. `correlation-rules-and-group-keys`: rule selection and priority, structured group keys, topology-free
   grouping helpers, per-rule thresholds (D4), an optional age cap on admitting new members, and a rule simulator.
2. `incident-state-and-lifecycle`: open, resolved and closed states; acknowledgement separate from
   status; manual close (D6), the cap transition and reopen-or-link policy; relational membership, one
   incident admitting new members per group, the activity ledger, and current and peak severity.
3. `incident-correlation-pipeline`: apply each event batch in one transaction, including membership,
   incident state, and delivery intents for NATS and webhook outputs. Cover concurrent mutations,
   serialization retries and hot groups.
4. `incident-operator-api`: manual merge, split, link, ownership and notes. Prove these operations
   preserve membership when they race with automatic correlation.
5. `read-only-incident-console`: live list and member details (D34), for the owner's replay check.
6. `minimal-container-packaging`: the evaluation image and Compose file (D32), moved forward from M10
   so the owner can run Correlia outside a dev checkout. Keep every enabled Correlia listener out of
   reach of other machines until M4 adds sign-in.

## Next: M4 - Console v1 and access control

Add invite-only email OTP, roles, teams and API keys. Extend M3's read-only list into live incident and
alert views with operator actions. Add rule editors and the simulator UI, source setup wizards, plugin
and system pages, and the REST API under `/api/v1/`.

## Later

- M5 - Noise control: silences, maintenance windows (including Icinga2 downtime sync), flapping, inhibition
  and noise-ratio insight.
- M6 - Notifications and routing:
  - a routing tree and policies, templates, reminders and escalation;
  - email, Slack, Teams, Mattermost, Telegram, PagerDuty and webhook-out.
- M7 - Workflows and ticketing: durable typed-action workflows, Jira and ServiceNow, two-way sync and
  runbooks.
- M8 - Moved after 1.0 (owner, 2026-11-22): the integration wave and the Go and Python SDKs are now the
  1.x integration wave below. The number M8 is retired, not reused, so M9 and M10 keep their names.
- M9 - Topology and context: the NetBox enricher, CMDB import, a service model, topology-aware
  correlation and context panels.
- M10 - Hardening for 1.0:
  - multi-instance; load and soak qualification; partition maintenance;
  - backup and restore; OIDC; OpenTelemetry;
  - packaging: the production image and compose (hardening M3's minimal ones), systemd and Helm;
  - the plugin install layout, a plugin lockfile with checksums and a protocol conformance suite for the
    first-party external plugins (kept from M8, D33);
  - [incident operator storage limits](https://github.com/sh1ny/correlia/issues/120) to protect alert intake;
  - a security review, docs and the licence.
- 1.0 - Stable release (owner, 2026-11-03, D27): the P0 integrations; event format, plugin protocol and
  `/api/v1/` declared stable under semver; every acceptance scenario green; documented upgrade and restore.
  The P1 integrations planned in M2, M6, M7 and M9 ship there or in 1.x point releases (M2's is the basic
  Prometheus/Thanos query enricher); the former M8 wave ships in 1.x.
- 1.x - Integration wave and plugin SDKs (moved from M8 by the owner, 2026-11-22):
  - the P1 monitoring sources;
  - Kafka;
  - NATS consume;
  - Go and Python SDKs with a conformance suite;
  - the signed-manifest option and the plugin catalog page (D33).
  At 1.0 only part of `correlia.plugin.v1` is frozen: the subprocess handshake, `PluginService`
  (`GetMetadata`, `Configure`, `CheckHealth`) and `OutputService` (`Deliver`); the other plugin kinds join it as additive minor versions in 1.x (D36).

## Done
- M1 - Walking skeleton (2026-11-18): Alertmanager to canonical event to NATS and the live console, on
  embedded Postgres in WSL. Learned: real releases differ from the documented payload (0.32+ fields), so
  decoders start from captured fixtures; and full-suite load exposed timing, port and shutdown races that
  took three gap-closing changes, so e2e and plugin tests get explicit deadlines and retries from the start.
- M2 - Icinga2, Thanos and the ingest track (2026-12-02): All nine changes are archived. The golden
  fixtures from released versions and the named acceptance tests passed. The owner accepted the
  [Docker real-feeds run](https://github.com/sh1ny/correlia/pull/99) as meeting the live exit criterion
  on 2026-12-02. The run showed that Event Streams state sync recovered a missed Icinga transition
  that the webhook could not repair, and that Correlia kept the alert event when Thanos was down.
