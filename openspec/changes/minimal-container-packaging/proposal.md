# Proposal

## Why

M3 needs a way to run Correlia outside a development checkout. This change covers the M3 exit criterion for the image and Compose: run against PostgreSQL, send a real Alertmanager webhook, see its incident in the console, and prove that another machine cannot reach any enabled Correlia listener. The owner judges the grouping of recorded traffic at milestone close; this change provides the local receiver for that replay.

## What Changes

- Build one evaluation OCI image with the Linux server (`all` role), the built Flutter web console and the first-party `output-nats` plugin.
- Ship a Compose file that runs the image with PostgreSQL 16, NATS JetStream and private runtime files, including the Serverpod passwords file. Provide clean-folder setup, shutdown and offline upgrade instructions.
- Open the console at `http://127.0.0.1:18082` and accept authenticated webhooks from this computer only. The stack cannot reach external services. Preserve the existing console access policy in and out of Compose.
- Support two Linux Docker Engine and Compose version pairs. Include one setup command and require the operator to start the stack again after a crash or reboot.
- Keep one Compose project per machine and upgrade in its existing folder. Finish work that needs the previous NATS plugin before switching to a new executable.
- Add Linux CI coverage for the image, the real Alertmanager-to-console path, and the separate-peer network check.

## Capabilities

### New Capabilities

- `evaluation-packaging`: local installation, listener isolation, credentials, and the lifecycle of the evaluation stack.

### Modified Capabilities

- `workspace-tooling`: require evaluation image and Compose verification in the Linux CI gate.

## Impact

The build adds Linux image and bundle tasks and a Compose verification job. Packaging uses the existing HTTP webhook, Serverpod API, Flutter console, SQL migrations and Go plugin. It adds no product API, console feature or database format. The existing native development and test paths keep their settings and embedded PostgreSQL.

## Build approval

On 2026-12-17, the owner approved the reviewed plan, including backup and restore, and authorized implementation, review, branch pushes and opening the pull request: "Yes, build it." Merge still requires a separate owner decision through Ormy.

## Review scope

Check who can reach each listener, where credentials can appear, and what happens to data at startup, shutdown, upgrade and restore. Check that the runbook commands work as written and that the specs describe the same behavior. The evaluation does not include M10 production hardening.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Evaluation package and access boundary

- **Choice:** Apply D12 and D32. Ship one slim Linux image and a Compose stack with PostgreSQL 16, NATS JetStream and a passwords file. Keep every enabled Correlia listener unreachable from another machine until the console has sign-in.
- **Rejected:** A development checkout as the only way to run Correlia does not meet the M3 exit criterion. Production packaging, non-root hardening, multi-arch, signing, TLS, systemd and Helm belong to M10. Sign-in, roles and API keys belong to M4.
- **Reversal cost:** medium.
- **Important:** yes, this defines what operators can run and who can connect.
- **Chosen by:** user, in D12 and D32.

### S2: Local build, no publication

- **Choice:** Build the image locally and in CI. The clean-folder handoff uses local artifacts, without a registry push.
- **Rejected:** Publishing to a registry adds a distribution and maintenance commitment that this evaluation does not need.
- **Reversal cost:** low.
- **Important:** yes, this defines how operators can obtain the image.
- **Chosen by:** user, as stated in the task brief.

### S3: Replay is a milestone check

- **Choice:** Verify the webhook, incident and restart path with generated test traffic here. Leave the recorded-day replay and the judgement of whether incidents group correctly to the owner at M3 close.
- **Rejected:** Using the owner's recordings as the package test would entangle a repeatable installation check with a manual grouping check and require access to private data.
- **Reversal cost:** low.
- **Important:** yes, this defines which part of the M3 exit the owner checks here.
- **Chosen by:** user, as stated in the task brief.
