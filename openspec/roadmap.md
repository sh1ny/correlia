# Correlia Roadmap

Strategy: openspec/strategy.md · Architecture: openspec/architecture.md

<!-- Status is derived: a change is done when archived; a milestone is done when its changes are done and its exit criteria pass. Do not add status checkboxes for changes. -->

The long-form feature plan for every milestone up to 1.0 is in `docs/plan/milestones.md`. The integration
backlog is in `docs/plan/integrations.md`, the named acceptance scenarios in
`docs/plan/acceptance-scenarios.md`, and the owner's open decisions in `docs/plan/open-decisions.md`.

**Pre-ship review cap** (owner, 2026-11-22): every change gets at most 4 pre-ship review rounds. After
round 4, the owner decides whether to continue, ship or rework. The cap is `review.preship_max_rounds` in
`openspec/specwright.yaml`.

## Now: M4 - Console v1 and access control

Add invite-only email OTP, roles, teams and API keys. Extend M3's read-only list into live incident and
alert views with operator actions. Add rule editors and the simulator UI, source setup wizards, plugin
and system pages, and the REST API under `/api/v1/`.

M4 has no agreed changes or exit criteria here yet. The owner agrees the split separately, and no M4 change
starts before that. The planned features and draft exit criteria are in
[the milestone plan](../docs/plan/milestones.md#m4-console-v1-and-access-control).

## Next: M5 - Noise control

Add silences, maintenance windows (including Icinga2 downtime sync), flapping detection, inhibition and
noise-ratio insight.

## Later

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
- M3 - Correlation and incidents (2026-12-17): All six changes are archived. ID-1, COR-1 through COR-5,
  COR-7, COR-9 and the image and Compose checks passed in CI. COR-6 passed in a local load run with 10,000
  alerts in 59.8 seconds. The owner checked the incident list after a replay of a recorded day and answered
  "Yes, the grouping is right". The day came from a simulated company, not from the owner's own monitoring,
  and the replay ran 20 times faster with rule windows 20 times shorter. It therefore does not show the
  normal 30-minute reopen window, once-a-day work, the midnight partition change or long-term memory use.
  The [recorded-day report](../docs/verification/m3-recorded-day/README.md) holds the evidence and all limits.
  Learned: Correlia decides reopening by the time it receives an alert, so a faster replay needs shorter
  rule windows.
