# Correlia Roadmap

Strategy: openspec/strategy.md · Architecture: openspec/architecture.md

<!-- Status is derived: a change is done when archived; a milestone is done when its changes are done and its exit criteria pass. Do not add status checkboxes for changes. -->

The long-form feature plan for every milestone up to 1.0 is in `docs/plan/milestones.md`. The integration
backlog is in `docs/plan/integrations.md`, the named acceptance scenarios in
`docs/plan/acceptance-scenarios.md`, and the owner's open decisions in `docs/plan/open-decisions.md`.

**Pre-ship review cap** (owner, 2026-11-22): every change gets at most 4 pre-ship review rounds. After
round 4, the owner decides whether to continue, ship or rework. The cap is `review.max_preship_rounds` in
`openspec/specwright.yaml`.

**The push to 1.0** (owner, 2026-12-18): until the new year, Correlia goes as close to a production-ready
1.0 as it can, ahead of the owner's other projects. The 1.0 bar is the console (M4 and M4b), the static
CMDB import (M9) and the hardening (M10). Noise control (M5), notifications and routing (M6), workflows
and ticketing (M7) and the rest of M9 (the NetBox enricher, the service model, topology-aware correlation
and context panels) move after 1.0, into 1.x. M10 is split in two:
- the **foundations**, hardening that the remaining 1.0 features do not change, run as a parallel lane
  next to M4 (below);
- the **final pass** comes last, after every 1.0 feature is in, so nothing in it is done twice.

1.0 order: M4 (Now), then M4b, then M9, then the M10 final pass. The M10 foundations lane runs beside
them from now on; it does not hold back M4b or M9, and it must be done, with its exit criteria passing,
before the final pass starts.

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
1. Sign-in, in four pull requests (owner, 2026-12-22; one change, `accounts-and-sign-in`, until then).
   Teams and the later identity work depend on 1d.
   - **1a.** `people-and-code-sign-in` - invite people by API as viewer, operator or admin. Claim the
     first admin with the server log token and an emailed code. The last active admin cannot leave. Use
     Serverpod for code sign-in, expiring sessions and cookies. Supply private mail and setup inputs and
     upgrade existing data. Existing callers keep working (SEC-6). Prerequisites: none.
   - **1b.** `console-code-sign-in` - build the approved code and first-admin pages. Show email and role
     and let people sign out. Prerequisites: change 1a.
   - **1c.** `signed-in-operators` - require current operator access for incident actions and queue
     operations. Migrate their callers, tests and maintenance instructions together. Keep source
     credentials separate. Prerequisites: change 1b.
   - **1d.** `signed-in-console-access` - enforce current roles on all remaining calls and live views,
     deny unlisted access, end removed users' views within one minute and sign in the demo and remaining
     tests (SEC-4). Keep listeners local (ADR 0048). Production mode, public names and HTTPS belong to
     packaging, which keeps the whole list of calls. After 1d merges, close pull request #132 without
     merging it. Prerequisites: change 1c.
2. `teams-and-team-scope` (proposed: 2a `admin-only-dead-letters`, 2b `team-access-and-actions`, 2c `team-scoped-reads`, 2d `team-scoped-live-views`, 2e `team-assignment`, 2f `teams-and-team-scope`) - teams and their members, managed through the API until M4b adds
   the screens. A grouping rule may name a team, and an incident belongs to the team of the rule version
   that opened it. One access check decides whether a caller may take an action on a resource, and every
   read and action asks it; no query, screen or endpoint compares teams itself. In M4 the check grants
   access through team membership, so a team sees and acts only on its own incidents and alerts. A later
   change can add other grants, such as one team sharing with another, by extending this check alone.
   The existing reads and actions move onto it: the incident list and its live updates, members, notes,
   the alert list and its live updates, the counts of groups below their threshold, and the operator
   actions. A read the check refuses answers as if the incident did not exist (SEC-7). Incident
   actions record the person who made them. From M4b the audit log also records who changes a team or its
   members. Team scope is built for a large company: hundreds or thousands of
   teams, and a person in several. The check runs inside the database query as a condition on indexed
   team IDs, never as a filter in Dart after rows are loaded and never as one query per team. Live
   updates and the change feed are scoped by team without one subscription per team. Every team picker,
   filter and view searches teams by name and never lists all of them, so the console looks the same
   with 2 teams or 2,000. Prerequisites: change 1d (`signed-in-console-access`).
3. `incident-list-in-new-frame` - six parts in order (owner, 2026-12-29). Prerequisite: change 2.
   Changes 4 and 5 depend on all six. Each later part has its own plan and drawings.
   - A `incident-list-in-new-frame` moves both live lists under Watch, Incidents first, then Alerts.
     The left navigation becomes a menu on phones. The confirmed email, role and Sign out sit at the
     bottom. Enter and Space still toggle the row. Keep every fact on narrower screens. Include both
     themes, accessibility basics and localization setup in English only.
   - B `console-source-names` shows sources by name on both lists.
   - C `incident-list-controls` adds server filters for status and severity, sorting and shareable
     addresses. Apply access in the query. Show the first 500 matches, open before ended, and how
     many were left out. Hide both lines about hidden groups under any filter. On phones put filters
     behind one button.
   - D, in two pull requests: `incident-search-and-times` adds server search and an opening time
     range with a field error for a malformed time (ID-5). `incident-grouping` adds grouping by team,
     rule or owner.
   - E `incident-name-filters` adds server searches for team, owner, rule and source names.
   - F `personal-incident-views` adds three built-in views and up to ten saved views per person on
     the server. The views show no numbers (owner, 2027-01-02): a number would show only while the
     box with the views is open, one click from the real total, and counting a busy source was too slow.

   Add each entry with its page. Set up starts with Grouping rules in M4 change 5. Run starts with
   People and access in M4b change 1, which also adds Your sessions under the account. M4b change 3
   adds Sources under Set up and System and Plugins under Run. M4b change 4 adds Enrichment under Set up.
4. `incident-page-and-actions` - Enter opens the incident page. Space still expands or collapses the
   row. The incident page shows severity now and peak, why the alerts are together,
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

## Parallel lane: M10 foundations

The owner decided on 2026-12-18 that the M10 foundations run as a second lane next to M4. Specwright's
`next` reads only the Now milestone and does not read this section yet
([specwright#381](https://github.com/sh1ny/specwright/issues/381)). Until it does, each lane change starts
by hand: `specwright-branch`, then `opsx:propose`, once its prerequisites are done (archived and merged,
as Specwright derives done). The lane and M4 work in separate worktrees and branches.

**Outcome:** Operators build Correlia from signed source and run it with Compose or systemd. Correlia
exposes its own metrics, traces and logs, backs up and restores the whole database, keeps its growing tables in bounds,
protects alert intake from operator writes, and signs people in through OIDC on the same accounts as the
emailed code. Each item here is something the remaining 1.0 features (M4, M4b, M9) build on but do not
change. Work that those features would change waits for the M10 final pass.

**Exit criteria:**
- UPG-2 passes: a backup of the whole database restores into a new install, and no background job
  changes data before the restore is verified. (agent)
- The protocol conformance suite passes for `output-nats`, and an install with a tampered plugin binary
  is refused by its lockfile checksum. (agent)
- An e2e test signs a person in through OIDC against Keycloak and Authentik containers. The person gets
  the account and the teams the identity mapping gives them, and their session ends at sign-out. A
  person who already has an account from the emailed code signs in through OIDC to that same account,
  and an identity that matches no admitted account gets none. (agent)
- The Prometheus metrics endpoint answers in the production image, and a pipeline batch has a trace from
  ingest to output. (agent)
- Under an injected clock across midnight, partition maintenance creates the next partition of every
  table registered with it, drops a partition that is past its table's retention and holds only finished
  work, and keeps partitions of tables kept indefinitely (such as the activity ledger, D11) and
  partitions that still hold unfinished work. (agent)
- Operator writes that fill their storage share leave room for alert intake: alerts are still accepted
  (issue #120). (agent)
- The owner builds both installs from the signed source archive, runs the local image with Compose
  and the native folder with systemd, then backs up and restores from the guide. (user)

**Changes** (in order; each about one PR):
1. `plugin-install-layout-and-conformance` - the plugin install directory layout, a plugin lockfile with
   checksums, and a protocol conformance suite that `output-nats` passes (D33). In this lane because 1.0
   freezes only the output part of `correlia.plugin.v1` (D36), and M4, M4b and M9 add no external
   plugin. Prerequisites: none.
2. `production-packaging` - versioned source releases with reviewed changelogs, checksums and a GitHub
   signature. No published image or compiled server (owner, 2026-12-25). On Linux x86-64 or arm64,
   operators build the non-root image with Compose or build the native folder for systemd from the
   same source. Both include the server, its libraries, the console and change 1's plugin layout.
   Correlia stays on loopback on the host. Only optional nginx opens HTTPS to the listed network
   after the sign-in limit and early reply for [#148](https://github.com/sh1ny/correlia/issues/148).
   The seven parts (owner, 2026-12-23) are the image, sign-in mail, local production (ADR 0049),
   Compose, HTTPS, `signed-source-releases` and `systemd-install`. Parts 1 to 6 have merged.
   Part 7 exports the same build for a host service with local PostgreSQL 16 and JetStream,
   optional host nginx and stopped upgrades. CI runs it on Ubuntu 24.04 on both CPUs.
   Before 0.1.0, check Debian 12 and a RHEL 9 clone with SELinux enforcing on x86-64 by hand.
   The first stable release waits for part 7 and those checks. The owner approves each publication.
   Helm stays in the final pass with multi-instance. Prerequisites: change 1.
3. `observability` - OpenTelemetry traces and metrics for the pipeline, relays and plugins, a Prometheus
   metrics endpoint, structured logs, and Correlia monitoring itself with heartbeat alerts. In this lane
   because the pipeline, relays and plugin host are done, and later features add their own metrics through
   the same setup. The metrics endpoint follows the same rule as every listener. Prerequisites: none.
4. `backup-and-restore` - a guide and a tested drill (UPG-2) for backing up and restoring the whole
   database, for the compose and systemd installs. In this lane because it covers the whole database, so
   tables that M4, M4b and M9 add are covered without new work. It follows D31 (owner, 2026-12-18): the
   plugin-secret key stays outside the database, backups hold only ciphertext, and the drill checks that
   a restore needs the same key. Prerequisites: change 2.
5. `partition-maintenance-and-operator-storage` - partition maintenance for every growing table through
   one registry that a later table joins by declaring itself; retention, a storage share and the
   accounting for operator writes (notes, committed request receipts and the incident activity ledger),
   so operator writes cannot stop alert intake
   ([issue #120](https://github.com/sh1ny/correlia/issues/120)). The two are one change because
   the retention that #120 decides for notes, receipts and the ledger is what partitioning carries out for
   those tables. A request limit per operator credential across replicas, if this change finds it
   needed, waits for the final pass with multi-instance and M4b's API keys. In this lane because the
   mechanism does not change when a table is added; the final pass only checks that every growing table
   is registered. Prerequisites: M4 change 4 (`incident-page-and-actions`), which settles the operator
   writes.
6. `oidc-and-identity-mapping` - sign-in in two layers (D13, owner, 2026-12-18). The identity mapping
   layer turns an outside identity into a Correlia account on first sign-in, maps the outside groups to
   teams, and owns sessions and sign-out. Who may sign in this way follows the invite-only admission of
   D21 and ADR 0009 unless the owner decides otherwise when this change is designed. The change also
   decides how an OIDC identity links to an account that already exists from the emailed code (for
   example a verified email claim that matches the invited address) and tests it. Generic OIDC sits
   on top, tested against Keycloak and Authentik containers (Entra ID best-effort). A custom adapter for
   the owner's company sign-in, after 1.0, is then a small change on the same mapping layer. Session
   hardening comes with it. ADR 0009 (accepted) says OIDC is a custom identity provider; this change
   records the two layers in a new ADR that supersedes it. In this lane because it builds on M4's
   accounts and teams and M4b and M9 do not change sign-in.
   Prerequisites: M4 changes 1d (`signed-in-console-access`) and 2 (`teams-and-team-scope`).

The lane is done when every lane change is done and every exit criterion above passes; the owner checks
the user-verified one, as at a milestone close. It then moves to Done by hand with one line on what it
taught. The M10 final pass does not start before that. M4's close does not wait for the lane, and M4b
may start while the lane is still running.

## Next: M4b - Console v1, setup and operations

The rest of the console: API keys, alert pages, the system, sources and plugins pages, enrichment rules,
source setup and the REST API. API keys give automation its own access, under the same
team check as people.

**Split agreed:** 2026-12-18

**Changes** (in order; each about one PR):
1. `api-keys-and-access-screens` - API keys with scopes and teams, checked by the same access check,
   shown once, stored as digests and revocable at once. They give machines their own way to incident and dead-letter
   operations again, which need a signed-in person since ADR 0047 and an admin for dead letters since
   ADR 0053, and leave the old machine names in the ledger as they are. The people, invitations, roles and teams
   screens, the API keys screen, the audit log with filters, and your own sessions. Prerequisites: M4.
2. `alerts-and-alert-history` - the alert list with the reason an alert is in no incident; the history of
   one alert, with the rule that set each label; the raw payload for admins and people given `raw:read`
   (ADR 0009); UI-4. Every read asks the access check.
3. `system-sources-and-plugins-pages` - reads of status, plugin state and source health for
   signed-in people, and of dead letters for admins only (ADR 0053). The system page with step delays,
   output queues, a queue growth chart from one sample per output each minute kept 24 hours, dead letters
   (only admins see and replay them), and a read-only retention panel. The sources and plugins pages,
   including replacing a plugin secret.
4. `enrichment-rule-editor` - the enrichment rule list and editor: one level of "all" or "any", all
   11 action types, a test on one stored alert, changes and versions. A rule with nested conditions opens
   as read-only YAML.
5. `source-setup-and-field-mapping` - adding a source of each type: name, address and credential to
   copy, and a wait for the test alert. The field mapping of a generic webhook, with a try-out on a
   sample. Only admins change a mapping. The first-use page. Prerequisites: change 3, for source health.
6. `rest-api-v1` - `/api/v1/` for incidents, alerts, actions and rule import and export, with API keys
   and the access check on every read and action, and the OpenAPI document. Prerequisites: changes 1 and 2.

## Later

- M9 - Static CMDB import (owner, 2026-12-18: the only part of M9 kept in 1.0): host and service context
  imported from a CSV or YAML file and used by enrichment, for teams with no NetBox. It stays a small
  milestone of its own after M4b rather than a change of M4b or M10: it is a feature with its own owner
  check, not hardening; M4b's split is agreed; and the M10 final pass must come after it.
- M10 final pass - the hardening that the 1.0 features would change, done once after all of them:
  - multi-instance api and worker (Redis for Serverpod streams where needed) and the Helm chart (D12),
    after M4b adds its streams and its once-a-minute queue sample; a request limit per operator credential
    across replicas if the foundations change for issue #120 finds it needed;
  - retention settings in the console, after M4b's read-only retention panel;
  - migration tests on a populated database (UPG-1), on the final 1.0 schema, and a check that every
    growing table is registered for partition maintenance;
  - load and soak qualification: the 10,000 alerts in 60 seconds target with p95 under 5 seconds (COR-6);
  - security: a security review, a dependency audit, least-privilege database roles, TLS on every
    connection (including the database and NATS), CSP for the console, rate limits on every sign-in and
    API key path, API key rotation; a fair share per person for all incident reads (snapshot, feed,
    members and the name menus), so that one signed-in person cannot hold both read slots, with its own
    plan and load test that measures the menus again, because in the 2027-01-01 test only 10 of 45 menu
    requests (`incidentConsole.choices`) without text and 6 of 45 with `db` returned names
    (the owner chose "In the security step before 1.0" on 2026-12-31, after the
    [finding on pull request 206](https://github.com/sh1ny/correlia/pull/206#discussion_r5111612890));
  - docs: operator guide, integration guides, plugin author guide, API reference, upgrade notes and
    architecture overview;
  - the licence (D10); a release candidate on real traffic for two weeks; the 1.0 declaration.
- 1.0 - Stable release (owner, 2026-11-03, D27; bar narrowed by the owner, 2026-12-18): the P0
  integrations; the console (M4 and M4b), the static CMDB import (M9) and the hardening (M10); event
  format, plugin protocol and `/api/v1/` declared stable under semver; every acceptance scenario of a 1.0
  milestone green; documented upgrade and restore. The P1 integrations ship in 1.x point releases, apart
  from M2's basic Prometheus/Thanos query enricher, already shipped, and M9's static CMDB import.
- M8 - Moved after 1.0 (owner, 2026-11-22): the integration wave and the Go and Python SDKs are now the
  1.x integration wave below. The number M8 is retired, not reused, so M9 and M10 keep their names.
- 1.x - Moved after 1.0 by the owner on 2026-12-18. They keep their numbers, so ADRs and archived changes
  that name them stay right:
  - M5 - Noise control: silences, maintenance windows (including Icinga2 downtime sync), flapping
    detection, inhibition and noise-ratio insight.
  - M6 - Notifications and routing:
    - a routing tree and policies, templates, reminders and escalation;
    - email, Slack, Teams, Mattermost, Telegram, PagerDuty and webhook-out.
  - M7 - Workflows and ticketing: durable typed-action workflows, Jira and ServiceNow, two-way sync and
    runbooks.
  - The rest of M9, topology and context: the NetBox enricher, a service model, topology-aware
    correlation and context panels.
  - A custom sign-in adapter for the owner's company, on the identity mapping layer of the M10
    foundations.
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
