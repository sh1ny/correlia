# Proposal

## Why

M10 foundations, change 2, part 7 of 7. Operators who run PostgreSQL and JetStream themselves need to run Correlia under systemd without Docker on the server. The owner checks both installs from signed source and the restore drill at milestone close because publication and the change 4 drill come after this PR.

## What Changes

- Export the native folder from the Compose build. An operator can copy it privately to a server of the same CPU type.
- Ship a restricted unit and environment example. Keep the two production sockets local. Reuse the optional nginx site for access from the operator network.
- Share private file generation and stream setup with Compose. Describe a first install, stopped update, physical backup, recovery and removal.
- Require real systemd runs on both hosted Ubuntu CPUs. Give the release operator a separate Debian and enforcing RHEL clone check before 0.1.0.
- For [#178](https://github.com/sh1ny/correlia/issues/178), repeat the signature check for up to two minutes, because GitHub can publish the signature after the release. GitHub published `0.1.0-rc.1` during the rehearsal. Use the next version supplied by the owner through the coordinator.

## Capabilities

### New Capabilities

- `systemd-install`: export, configure, run and replace one native installation.

### Modified Capabilities

- `workspace-tooling`: require both systemd results in addition to the existing image and Compose checks.
- `source-releases`: repeat verification for a limited time without repeating publication. Require a successful check.

## Impact

Changes affect `tool/packaging`, `tool/evaluation`, the packaging, CI and release workflows, their tests, the install and release guides and the architecture index. No new application dependency, database change, public API or published asset. The new files travel in the existing source archive.

Protect against remote access outside the chosen HTTPS site, substituted downloads, unintended disclosure and writes by the service to its installation. The setup token in the private journal remains the one log exception. Trust the server, its users, database, config, secrets, GitHub account and build machine. No change to sign-in, plugin trust or outbound access.

## Decision Making

DECISION_MAKING: important

- **Source:** setting

### S1: One source, two installs

- **Choice:** Build locally for x86-64 or arm64. Support Debian 12+, Ubuntu 24.04+ and RHEL 9 and its clones. Keep only the source and `SHA256SUMS` in a release. Finish part 7 before 0.1.0.
- **Rejected:** A signed native download contradicts the owner's source-only decision. A separate native build could omit a library or use different plugins.
- **Reversal cost:** high
- **Important:** yes, release contract and supported hosts.
- **Chosen by:** user, 2026-12-22 to 26, ADR 0054.

### S2: One server, operator-owned dependencies

- **Choice:** Use systemd, local PostgreSQL 16 and JetStream, optional host nginx and stopped upgrades from 0.1.0. No evaluation import, package, repository, installer, unattended update, Helm, replicas, metrics, plugin signatures, full restore drill or issues #165 and #170.
- **Rejected:** Bundling infrastructure would duplicate Compose. Public application ports would bypass nginx.
- **Reversal cost:** medium
- **Important:** yes, changes what operators install.
- **Chosen by:** user, packaging brief and part 7 assignment.

### S3: Separate proof from publication

- **Choice:** Run the service on both hosted Ubuntu 24.04 CPUs. Check Debian 12 and a RHEL 9 clone with SELinux enforcing by hand on x86-64 before release, outside this PR. Build, merge and each publication require separate permission.
- **Rejected:** A systemd container cannot prove host boot or enforcing policy. A green build does not authorize publication.
- **Reversal cost:** low
- **Important:** yes, release conditions.
- **Chosen by:** user, part 7 assignment.

### S4: Repeat only the signature check

- **Choice:** Include #178 in the same build decision. Publish once and require a successful verification within the limit.
- **Rejected:** Rerunning the publisher could reuse a spent version. Treating a missing signature as success would hide a failed check.
- **Reversal cost:** low
- **Important:** no, the coordinator requested the wait and it changes neither the approval nor the signature requirement.
- **Chosen by:** agent, following the coordinator's request, pending the owner's build approval.
