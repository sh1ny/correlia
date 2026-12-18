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

**Outcome:** People sign in with an emailed code and work incidents in the new console. Operators find an
incident in a filtered list, take it over, write notes, link, merge, split and close it, and see what
others do without a reload. Operators draft grouping rules and compare reopen windows over the last 14
days, and only admins activate a change. The server checks the role and the teams of every person on
every request, and a person reads and acts only on incidents of their teams.

**Exit criteria:**
- SEC-4, SEC-6, SEC-7, COR-8, UI-1, UI-2, ID-5 and RUL-5 pass in CI. (agent)
- An access test calls every RPC and stream method in the generated protocol with no session, as a
  viewer, an operator and an admin, and as a person outside the team of the incident it names. It
  compares each answer with a table kept as a test fixture. A method that is missing from the table
  fails the test. (agent)
- Every read and action asks one access check, which takes the caller (a person, later an API key), the
  action (such as read or act) and the resource. A test runs every read and action with an access check
  that refuses everything, and fails when any of them still returns or changes an incident, alert,
  member, note, history entry, count or feed entry. Each read also has its own test that a person outside
  the team gets none of them. (agent)
- With 1,000 teams, 20,000 people and a person in 50 teams, the incident list, the incident page and the
  change feed stay within the limits that change 2 sets for them. A named local run of the load tier
  checks it. (agent)
- The reopen-window comparison returns the expected counts and pairs for fixture histories that hold
  chains, closed and merged incidents, groups below their threshold, incidents of another team and more
  incidents than the read limit. The tests use an injected clock. (agent)
- Widget tests cover these flows at desktop and phone width, in both themes: sign-in, the first admin, a
  filtered list with a saved view, taking over an incident, a merge that meets a newer version, and a
  grouping rule that an operator drafts and simulates and an admin activates. (agent)
- The evaluation bundle checks still pass. No Correlia listener is reachable from another machine, and a
  new install starts with one grouping rule: three alerts on the same host make an incident. (agent)
- The owner works a simulated outage in the console. A worker runs real Alertmanager and Icinga 2 in
  Docker against the evaluation bundle, with a local mail catcher for the sign-in codes. The worker drives
  the outage and hands the owner a console with an admin, operators and a viewer in two teams, and a
  short checklist. (user)

**Changes** (in order; each about one PR):
1. `accounts-and-sign-in` - people accounts and roles (viewer, operator, admin). Admins invite an email
   address with a role, through a command or the API until M4b adds the screens. Sign-in by emailed code
   works only for invited addresses (SEC-6), with its own mail setting, since mail channels come in M6.
   The first admin uses a one-time token from the server log or a command (ADR 0009). Sessions expire and
   end at sign-out. Every RPC and stream checks the role, and a method without a declared role is refused
   (SEC-4). The shipped lists and the operator actions require a session. Sign-in and first-admin pages.
   Every listener stays unreachable from other machines. Prerequisites: none.
2. `teams-and-team-scope` - teams and their members, managed through a command or the API until M4b adds
   the screens. A grouping rule may name a team, and an incident belongs to the team of the rule version
   that opened it. One access check decides whether a caller may take an action on a resource, and every
   read and action asks it; no query, screen or endpoint compares teams itself. In M4 the check grants
   access through team membership, so a team sees and acts only on its own incidents and alerts. A later
   change can add other grants, such as one team sharing with another, by extending this check alone.
   The existing reads and actions move onto it: the incident list and its live updates, members, notes,
   the alert list and its live updates, the counts of groups below their threshold, and the operator
   actions. A read the check refuses answers as if the incident did not exist (SEC-7). Every write
   records the person who made it. Team scope is built for a large company: hundreds or thousands of
   teams, and a person in several. The check runs inside the database query as a condition on indexed
   team IDs, never as a filter in Dart after rows are loaded and never as one query per team. Live
   updates and the change feed are scoped by team without one subscription per team. Every team picker,
   filter and view searches teams by name and never lists all of them, so the console looks the same
   with 2 teams or 2,000. Prerequisites: change 1.
3. `incident-list-in-new-frame` - the new frame: left navigation in three groups (Watch, Set up, Run)
   with your name and sessions at the bottom. The shipped incident and alert lists move into it. The
   server filters, sorts and groups the incidents the access check allows and stores saved views per person;
   the address holds the filters. A malformed time in a filter gets a field error (ID-5). Sources show by
   name. Ended incidents stay below the open ones. The two lines about hidden groups are hidden while a
   filter is set. Enter opens an incident and Space expands its row. On a phone the filters fold behind
   one button. Both themes, accessibility basics and localization setup (English only). Prerequisites:
   change 2.
4. `incident-page-and-actions` - the incident page: severity now and peak, why the alerts are together,
   every alert as a bar on one time axis, related incidents, one ordered history, notes for operators and
   admins, and deliveries. Each of these reads asks the access check. On a phone, "why these alerts are
   together" comes before the history. Actions: acknowledge, take over (COR-8), note, link, merge in a
   dialog, split and close. Nobody hands an incident to someone else, and there is no reopen: closed is
   final. Every action sends the version the person saw (UI-2), and the page follows changes without a
   reload (UI-1). A viewer sees the actions off with the reason. A refused action says that nothing
   changed. Prerequisites: change 3.
5. `rule-drafts-and-grouping-editor` - drafts kept on the server, so an admin can open what an operator
   wrote. The simulator and the mapping preview become available to signed-in people instead of loopback
   only. Operators draft only rules the access check lets them change: rules of their teams or without a
   team. Only admins activate a draft,
   and restoring an earlier revision is a new publish. Rules from the configuration file are read-only in
   the console (RUL-5); this change decides how file rules and console rules are ordered. The grouping
   rule list and editor: conditions, team, grouping, threshold, reopen window, a simulation on one alert,
   the comparison with the active revision, and earlier versions. A new install starts with one grouping
   rule: three alerts on the same host. Prerequisites: change 3.
6. `reopen-window-comparison` - a read for signed-in people that replays one rule's incidents of the last
   14 days with one or more reopen windows and changes nothing. It joins resolved incidents whose next
   matching alert came inside the window, counts groups that stayed below the threshold, leaves closed and
   merged incidents apart, follows chains, and reports the first failure of each joined pair. It reads
   only incidents the access check allows and says when it left others out. It has a read limit and says
   when the 14 days hold more. The result shows in the grouping rule editor. The simulator command reads a
   rule preview from a server that does not send `reopenSeconds` (issue #108). Prerequisites: change 5.

## Next: M4b - Console v1, setup and operations

The rest of the console: API keys, alert pages, the system, sources and plugins pages, enrichment rules,
source setup and the REST API. API keys replace the machine credential files, the last way to read
incidents without the team check.

**Split agreed:** 2026-12-18

**Changes** (in order; each about one PR):
1. `api-keys-and-access-screens` - API keys with scopes and teams, checked by the same access check,
   shown once, stored as digests and revocable at once. They replace the two machine credential files for incident and dead-letter
   operations and keep the machine names already in the ledger. The people, invitations, roles and teams
   screens, the API keys screen, the audit log with filters, and your own sessions. Prerequisites: M4.
2. `alerts-and-alert-history` - the alert list with the reason an alert is in no incident; the history of
   one alert, with the rule that set each label; the raw payload for admins and people given `raw:read`
   (ADR 0009); UI-4. Every read asks the access check.
3. `system-sources-and-plugins-pages` - reads of status, dead letters, plugin state and source health for
   signed-in people. The system page with step delays, output queues, a queue growth chart from one
   sample per output each minute kept 24 hours, dead letters (only admins replay), and a read-only
   retention panel. The sources and plugins pages, including replacing a plugin secret.
4. `enrichment-rule-editor` - the enrichment rule list and editor: one level of "all" or "any", all
   11 action types, a test on one stored alert, changes and versions. A rule with nested conditions opens
   as read-only YAML.
5. `source-setup-and-field-mapping` - adding a source of each type: name, address and credential to
   copy, and a wait for the test alert. The field mapping of a generic webhook, with a try-out on a
   sample. Only admins change a mapping. The first-use page. Prerequisites: change 3, for source health.
6. `rest-api-v1` - `/api/v1/` for incidents, alerts, actions and rule import and export, with API keys
   and the access check on every read and action, and the OpenAPI document. Prerequisites: changes 1 and 2.

## Later

- M5 - Noise control: silences, maintenance windows (including Icinga2 downtime sync), flapping
  detection, inhibition and noise-ratio insight.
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
