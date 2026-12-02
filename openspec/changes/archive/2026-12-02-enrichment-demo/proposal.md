# Enrichment demo

## Why

M2 has focused tests for its ingest scenarios, but no single command checks the webhooks, enrichment, output and recovery paths together. This change adds that check and a `[user]` task for the live console. The captured-fixture and named acceptance tests remain the milestone evidence for their individual contracts. The owner checks the day-long run with real feeds at milestone close.

## What Changes

- Add `mise run demo:enrichment` and a noninteractive `--check` mode. Both run the real development server, its own embedded PostgreSQL, the NATS output plugin and a private JetStream server. A local fixture answers instant queries. No real monitoring account or feed is needed.
- Send firing and recovery fixtures through Alertmanager, Thanos Ruler, the Icinga2 webhook and the generic webhook. Print expected rows and compare them with the canonical events stored in JetStream. Check matcher actions, decoder-owned kind, noise classification, an isolated matcher error, the simulator CLI and query enrichment.
- Use the protected queue RPCs to list and replay a raw failure and a failed delivery. Check `429` and `503` backpressure with `Retry-After`, then prove recovery. The focused tests retain partition cutover and age-based expiry coverage.
- Isolate each run's files, configuration and children. Verify that HTTP requests use connections accepted by the current Serverpod attempt. Shut down the children on failure, Ctrl-C or parent death. Keep and report any abandoned run that cannot be proved stopped.
- Authenticate the run-owned JetStream broker on every connection. A retained read fails if the stream is recreated while the command is still reading it.
- Publish the `localhost` console URL and a JetStream consume command. The runbook tells the owner which firing rows to check from a Windows browser when the demo runs in WSL, and how to send recoveries without reloading the console.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workspace-tooling`: the simulated enrichment demo, its delivered-event and queue checks, its run ownership and its JetStream inspection command.
- `process-roles`: opt-in shutdown on stdin EOF, including when EOF arrives during startup.
- `integration-nats`: an optional private TLS trust root for the output plugin; existing connections use their current trust settings when it is omitted.

## Impact

The change affects the mise task, Dart demo, shared child-process code, `natsdev`, the NATS output plugin, server startup and shutdown, end-to-end tests, and the runbooks. A separate CI test runs the compiled console in headless Chrome after an API port retry and checks live recovery. The demo command does not require Chrome. The change modifies no event format, database schema, NATS protocol or console view.

The standard branch gate stopped because Orca had already created `feat/enrichment-demo`. The manual check found a clean worktree, the planning root in that same worktree, and no active or archived change by this name. `HEAD` matched freshly fetched `origin/main` at `ec2187ce9fc6d91106400be3222747afa8ce262a`. Local `main` was an ancestor at `7c42491` and was left untouched in its other worktree. The installed pinned `sw` reported version `0.39.1`, interface `3`; no reinstall was needed.

## Decision Making

DECISION_MAKING: important

Source: setting

The owner approved the initial proposal and design on item 224, event `e6072`: "Approve (recommended)". The owner approved four design revisions on `e6083`, connected-socket verification on `e6115`, and implementation on `e6151`. After a private boot probe found a Serverpod bind error rethrown at shutdown, the owner approved the separately proved bind rollback in D15 on `e6254`: "Proven rollback, retry (recommended)". On `e6344` the owner chose D16, "Per-run TLS certificate (adds plugin setting)", and approved rejecting a recreated stream during a retained read.

| ID | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Place and scope of the simulated demo | Finish M2 with one simulated run, carrying all decisions and findings from change 6's [demo handoff](../archive/2026-11-27-rule-simulator-and-classification/design.md#handed-to-enrichment-demo). Use the four webhook variants; do not simulate Icinga2 Event Streams, which needs a live Icinga2 API. | Ship the demo with the simulator change or require live monitoring services. | Medium | yes: integration scope and acceptance | user (2026-11-25) |
| S2 | Queue and retention coverage | Exercise raw and delivery dead-letter listing and replay, and HTTP 429/503 backpressure with recovery. Leave partition cutover and age-based expiry to the focused tests. The demo does not advance time or mutate PostgreSQL to force expiry. | Force a retention expiry in the demo by advancing time or backdating state. | Low | yes: rows the operator sees and verifies | user (item 224, event `e6029`: "Leave it to the focused tests (recommended)") |
| S3 | Console and real-feed checks | Have the owner check the existing live console for the simulated run. Leave the day-long check with real feeds to the milestone owner. | Treat a synthetic run as evidence for the real-feed criterion or add a new console screen for queue operations in M2. | Low | yes: changes what the owner accepts and what the console must show | user |

## Release Notes

### Added

- Run `mise run demo:enrichment` to send simulated alerts through Correlia, check delivered events and queue recovery, and watch firing alerts clear from the live console.
- Set `config.tls_ca_pem` on an `output-nats` connection to `tls://` to trust a private CA instead of the system roots.
