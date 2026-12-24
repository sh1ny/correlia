# Correlia Strategy

## Purpose
Correlia turns the alert noise of many monitoring systems into a small number of trustworthy incidents. It
does three jobs:
1. **Normalizes** every inbound alert format (Icinga2, Prometheus Alertmanager/Thanos and many more) into
   one canonical, versioned, enriched event, and publishes it to outputs such as NATS.
2. **Correlates** related alerts into incidents with a correct lifecycle.
3. **Notifies and automates** around those incidents. This job comes after 1.0, in 1.x (owner,
   2026-12-18).

It is a self-hosted, Postgres-only alert-management and correlation service. It is built for correctness under alert
storms rather than for breadth of shallow integrations.

## Users
- **Operators / on-call engineers:** watch the console during an outage, acknowledge and close incidents,
  silence noise, follow links to runbooks and dashboards. They need fast, live, dense views and actions
  they can trust.
- **Monitoring / platform engineers:** connect sources, write enrichment, correlation, routing and
  notification rules, and publish canonical events to their event bus. They need rules they can test
  before activating (simulator), versioned config and clear failure visibility.
- **Integrators / plugin authors:** consume the canonical event stream (NATS, webhooks), or write plugins
  in any language over gRPC.

## Boundaries
- Self-hosted only. No SaaS and no telemetry by default.
- Linux is the supported platform (owner, 2026-11-03; ADR 0014). Windows is not a target; if it is ever
  added, it is added as a CI job.
- PostgreSQL 16+ is the only database, in every mode. Embedded Postgres for development and tests.
- Single tenant in 1.0. The tenant is in the event format, fixed to `default`.
- Not a metrics, log or trace store. It never evaluates time series; it reacts to alerts and can query
  sources for context.
- No arbitrary code execution integrations (bash/python/ssh steps). Automation calls typed plugin actions.
- AI/LLM correlation is out of scope for 1.0. The data model keeps room for suggested-vs-committed
  correlations later.
- Plugins never redefine event identity, severity or status; the core owns those semantics.

## Success measures
- **No silent loss:** every accepted inbound alert is either in an incident/alert view, in an output's
  delivery record, in a visible dead-letter entry with replay, or in a recorded, policy-driven discard
  (dead-letter expiry or output overflow under `discard_new`). Verified by crash and restart tests.
- **Storm behaviour:** a burst of 10,000 alerts in 60 seconds on a reference single node (4 vCPU, 8 GB,
  local Postgres) is accepted without 5xx. It is processed with p95 ingest-to-console latency under 5 s
  once the burst ends, and yields one incident per correlation group.
- **1.0 bar** (owner, 2026-12-18): 1.0 is the console (M4 and M4b), the static CMDB import (M9) and the
  hardening (M10), with the 1.0 contracts of D27. Notifications and routing (M6), noise control (M5),
  workflows and ticketing (M7) and the rest of M9 come in 1.x.
- **Noise reduction** (a 1.x measure since the owner's 1.0 bar of 2026-12-18; the noise ratio comes with
  M5): the console shows the deduplication and correlation ratio per source. On the owner's real Icinga2 +
  Alertmanager traffic, operators work incidents, not alerts.
- **Integration reach at 1.0:** the P0 integrations (docs/plan/integrations.md) work end to end, each with a
  mapping table, fixtures from real payloads and a setup guide. This covers the P0 capabilities that 1.0
  milestones deliver; the Icinga2 sync and action capabilities and the notify and action capabilities of
  webhook out come in 1.x. P1 integrations meet the same definition of
  done, but ship in milestones or 1.x point releases and do not hold back 1.0 (owner, 2026-11-03, D27).
  The one exception is the static CMDB import, which is part of 1.0 (owner, 2026-12-18).

## Tracks
- **Ingest and normalization:** sources, decoders, the canonical event, enrichment.
- **Correlation and lifecycle:** alert state, incidents, noise control (silences, maintenance, flapping;
  noise control in 1.x).
- **Delivery and automation:** outputs, notifications, workflows, ticketing (notifications, workflows and
  ticketing in 1.x).
- **Console and access:** Flutter web console, auth, RBAC, rule editors and simulators.
- **Platform:** plugin host and SDKs, operations, performance, packaging, upgrades.

## Assumptions
Decided without the owner's answer (owner instruction 2026-11-02: plan the roadmap autonomously). Each one
is a candidate question.
1. First users are the owner's own environments: Icinga2 and Prometheus/Alertmanager/Thanos at work-like
   scale, about 1-5k monitored hosts.
2. There is no legacy data to migrate. The Python version's database is disposable, and no consumer needs
   its `/v1` or Vigilo-compatible API (legacy audit, owner questions 1 and 9).
3. Monitored-object identity is scoped per source instance by default. An operator can declare sources
   that share a namespace (legacy question 2; ADR 0019).
4. The threshold policy is selectable per correlation rule: distinct active alerts (default), distinct
   hosts, or event count (legacy question 3).
5. Ordering authority is effective source time (source time clamped to observed time + 5 min skew), then
   observed time, then event id, per alert. An older event never overrides a newer state. Events older than
   a 7-day lateness horizon are kept as evidence but change no state (legacy question 4; ADR 0017).
6. Notifications fire on incident open, on escalation and on resolve, with reminders while unacknowledged.
   They are delivered at least once, and duplicates are possible and documented (legacy question 5).
   Notifications come with M6, after 1.0.
7. Acknowledgement means "someone owns it": it records an owner, can be removed or transferred, and never
   changes status (legacy question 7).
8. Rules are edited in the console with versioning and rollback, and can also be provisioned from YAML
   files (GitOps). Provisioned rules are read-only in the UI (legacy question 12).
9. Licence: open source, to be chosen by the owner before the first public release.
10. Manual close of an incident with still-firing alerts keeps them attached and does not reopen it; a new
    transition of one of them opens a new incident linked to the closed one (legacy question 6).
11. Sign-up is invite-only; the first admin comes from a one-time bootstrap token (ADR 0009).

## Decision summary
<!-- Written by roadmap runs in every mode. One run line per run, then one table; rows are never deleted. -->
<!-- Run line: `- <run> <YYYY-MM-DD>: <mode> (source: setting)` or `(source: user, "<words>")`; <run> is `init`, `close M<n>` or `pack <name>`. -->
<!-- Chosen by: `agent`, `user`, or `pending` (awaiting the owner). A pending or agent row the owner later settles is updated in place to `user` with the answer. -->

- close M1 2026-11-18: autonomous (source: setting)
- roadmap cuts 2026-11-23: autonomous (source: setting); the owner's four cuts of 2026-11-22, relayed by the coordinator
- close M2 2026-12-02: important (source: setting)
- close M3 2026-12-17: important (source: setting)
- split M4 2026-12-18: important (source: setting); the owner's answers relayed by the coordinator
- push to 1.0 2026-12-18: important (source: setting); the owner's decisions relayed by the coordinator (PR #126)

| # | Run | Decision | Choice | Rejected | Reason | Important | Chosen by |
|---|---|---|---|---|---|---|---|
| R1 | close M1 | Split of M2 | Six changes: source model and secrets; Icinga2 ingest; Thanos and generic webhook; matcher rules and versions; rule simulator and query enricher; dead letters, backpressure and retention | One change per source; a single enrichment change | Sources, namespaces and credentials come first because every source and rule depends on them; the rule engine is split from the simulator and enricher to keep each change about one PR | yes | agent |
| R2 | close M1 | Order of the M2 changes | The source model first, then the two source changes, then rules, then the simulator, then dead letters and retention | Dead letters before the sources | Replay with the configuration active at replay time (DUR-13) needs the declarative mapping of change 3 to exist | no | agent |
| R3 | close M1 | Golden fixtures in M2 | Captured from real Icinga2 and Thanos releases, never hand-authored | Fixtures written from the documentation | M1's real-Alertmanager check failed on fields the documentation omitted (0.32+), which cost a gap-closing change | yes | agent |
| R4 | close M1 | M1 user criterion evidence | Real Alertmanager v0.35.0 in Docker against a dev instance, seen by the owner in the console and on a NATS subscriber, firing and resolved | A production Alertmanager | The owner has no production Alertmanager; the runbook's isolated check uses the real release binary, and the owner chose it ("we have to fake it") and verified the result on 2026-11-18 | no | user |
| R5 | roadmap cuts | M8 integration wave and plugin SDKs | Moved after 1.0, into 1.x | Keeping them in M8 | Owner's cut of 2026-11-22 | yes | user |
| R6 | roadmap cuts | Pre-ship review rounds | At most 4 per change; after round 4 the owner decides whether to continue, ship or rework | Specwright's built-in stop after 2; no cap | Owner's cut of 2026-11-22 | yes | user |
| R7 | roadmap cuts | Minimal container image and compose file | Pulled forward from M10 to the end of M3 | Leaving all packaging in M10 | Owner's cut of 2026-11-22 | yes | user |
| R8 | roadmap cuts | M3 console | A read-only incident list, so the M3 replay check is done in the UI | Checking the replay through the API | Owner's cut of 2026-11-22 | yes | user |
| R9 | roadmap cuts | Milestone numbering after M8 leaves | M8 is retired, not reused; M9 and M10 keep their names | Renumbering M9 and M10 to M8 and M9 | Accepted ADR 0018 and archived changes name M8 and M10, and they are never edited; renumbering would make them point at the wrong milestone | no | agent |
| R10 | roadmap cuts | Where the review cap lives | `review.preship_max_rounds: 4` in `openspec/specwright.yaml`, read by a patched `specwright-review` skill, with the rule in `AGENTS.md` | Prose in the roadmap only | Specwright 0.19.0 has no round-cap setting and hard-codes 2; only a key the skill reads changes what the review loop does | no | agent |
| R11 | roadmap cuts | M3 exit check for the packaging | An agent check that compose starts Correlia from the image and an Alertmanager webhook shows up as an incident in the list | No new exit criterion | The pulled-forward packaging needs a test that proves it runs | no | agent |
| R12 | roadmap cuts | Questions the cuts force | D32 (what the minimal image includes), D33 (which M8 plugin items stay in M10), D34 (what the incident list shows), D35 (what a review round counts), D36 (the plugin protocol surface frozen at 1.0): each as its recorded default | Deciding them in the plan without the owner | The owner accepted every default on 2026-11-23 | yes | user |
| R13 | close M2 | M2 user criterion evidence | The owner accepted the [Docker real-feeds run](https://github.com/sh1ny/correlia/pull/99) on 2026-12-02 | A 24-hour run against the owner's monitoring feeds | The owner had no working feeds. The lab used released Icinga 2, Prometheus, Alertmanager and Thanos to cover the requested scenarios. | yes | user |
| R14 | close M2 | M3 change order | Rules and group keys, incident state, correlation pipeline, manual operations, read-only console, then minimal packaging | A single PR for incident correlation, operations and the console | Group the existing M3 scope by what each change needs. D32 keeps packaging last. | no | agent |
| R15 | close M3 | M3 user criterion evidence | The owner checked the incident list of the [72-minute trial](../docs/verification/m3-recorded-day/README.md) on 2026-12-17 and answered "Yes, the grouping is right" | A 24-hour replay at real speed with the normal rule windows | The owner chose not to run the 24-hour replay after the trial matched all 29 expected incidents. The report lists what the trial cannot show. | yes | user |
| R16 | close M3 | Split of M4 | M4 becomes Now without changes or exit criteria. The owner agrees the split separately, and no M4 change starts before that | Splitting M4 during the close | Relayed by the coordinator on 2026-12-17 | yes | user |
| R17 | split M4 | Split of M4 | Six changes: accounts and sign-in; teams and team scope; the incident list in the new frame; the incident page and actions; rule drafts and the grouping rule editor; the reopen-window comparison | One M4 of about 12 changes; alert and system pages in M4 with the rule work in M4b | The roadmap allows six changes per milestone, and decision 5 of the console design keeps the reopen-window comparison in M4 | yes | user |
| R18 | split M4 | M4b | A new milestone right after M4 with six changes agreed now: API keys and access screens; alert pages; system, sources and plugins pages; the enrichment rule editor; source setup and field mapping; the REST API. M5 keeps its number | Splitting M4b at M4's close | The owner agreed the list on 2026-12-18 | yes | user |
| R19 | split M4 | Team scope | People read and act only on incidents and alerts of their teams, through one access check (caller, action, resource) that grants by team membership in M4 and takes other grants later. Built for thousands of teams: the check is a condition on indexed team IDs in the query, and team pickers search by name | Operators act only in their teams while everyone reads; teams only filter the list | The first pilot is two teams in a company of over 20,000 people and may grow to many teams | yes | user |
| R20 | split M4 | Access from other machines | None in M4 or M4b; it comes with encryption in M10 | An opt-in at the end of M4b behind an HTTPS proxy; opening after the team scope lands | Sign-in codes and session tokens would cross the network unencrypted | yes | user |
| R21 | split M4 | When the shipped list gets the new frame | With the incident list (change 3), the first screen inside the navigation | With sign-in in change 1 | The sign-in and first-admin pages stand outside the navigation in the console design | yes | user |
| R22 | split M4 | Console design decisions | Transfer means take over only; only admins activate rules and replay dead letters; notes for operators only; raw payloads with `raw:read`; no reopen action, closed is final; ended incidents below open ones; a new install starts with one grouping rule (three alerts on one host); the reopen-window comparison over 14 days in M4 | The design's other options | The owner answered these while approving the console design on 2026-12-17 and 2026-12-18 | yes | user |
| R23 | split M4 | API keys | M4b change 1, with the access screens; the opt-in machine credential files stay until then | API keys in M4 change 2 with teams | Teams with the access check on every read already fill one pull request, and nothing in M4 needs keys. The coordinator accepted it on 2026-12-18. Partly superseded by ADR 0047: change 1c of M4 retired the two operator credential files on 2026-12-23. Alert sources keep their own credentials | no | agent |
| R24 | split M4 | Rules of the access check | The rules of the access check in `docs/plan/milestones.md` (M4, team scope), such as: an incident without a team is open to everyone, admins reach every team, a refused read looks like a missing incident (SEC-7) | Showing a refused incident as forbidden | Each case follows from the owner's team answer. The coordinator accepted them on 2026-12-18 | no | agent |
| R25 | split M4 | The remaining open picks of the console design | Admins change field mappings; people see and end their own sessions and admins can end all of a person's; the first-admin token stops working once the mailed code is entered; the lines about hidden groups disappear while a filter is set | Operators changing mappings; a token that expires when the mail is sent | Mappings are source configuration (ADR 0009); a lost mail must not use up the token | no | agent |
| R26 | split M4 | Open issues | #108 goes into the reopen-window comparison; #124 gets a docs pull request before the M4 outage check; the others stay outside M4 | Folding #124 into sign-in | The outage check follows the evaluation README | no | agent |
| R27 | split M4 | Teams from a company directory and nested teams | Not in M4 or M4b; open decision D38 | Building them in M4 | Relayed by the coordinator on 2026-12-18 | yes | user |
| R28 | push to 1.0 | The 1.0 bar | The console (M4 and M4b), the static CMDB import (M9) and the hardening (M10). M5, M6, M7 and the rest of M9 (the NetBox enricher, the service model, topology-aware correlation, context panels) move to 1.x | The earlier 1.0 with M5, M6, M7 and all of M9 | The owner's push to 1.0 until the new year | yes | user |
| R29 | push to 1.0 | M10 | Split into foundations, a parallel lane next to M4 with six changes, and a final pass after every 1.0 feature | All of M10 after M9 | Work that the 1.0 features would change is done once, in the final pass | yes | user |
| R30 | push to 1.0 | How the parallel lane is written | A labelled section after Now whose changes start by hand until sh1ny/specwright#381 is fixed | Appending the lane to M4's changes; a sequential milestone | Specwright 0.39.1 starts only changes of the Now milestone | yes | user |
| R31 | push to 1.0 | Where the static CMDB import lives | M9 keeps its number and narrows to the import, as a small milestone after M4b | A change in M4b or in M10 | It is a feature with its own owner check, M4b's split is agreed, and the final pass must follow it | no | agent |
| R32 | push to 1.0 | Sign-in layering (D13) | An identity mapping layer with generic OIDC on top, so a custom adapter for the owner's company sign-in after 1.0 is a small change; D38 partly answered (groups map to teams) | OIDC as one provider | The company sign-in protocol is not known yet | yes | user |
| R33 | push to 1.0 | The plugin-secret key (D31) | The default: a key-encryption key outside the database, named in the server config; backups hold ciphertext; restore needs the same key and the UPG-2 drill checks it; rotation re-encrypts in short batches | A key stored in Postgres | Answered by the owner on 2026-12-18 | yes | user |
