# Signed source releases

## Why

M10 foundations, change 2, part 6 of 7. Operators need a verified source download they can build without a development checkout, and public CI currently offers the compiled server. The owner checks both installs and backup and restore at milestone close because systemd and the restore drill come later.

## What Changes

- Publish one source archive and `SHA256SUMS` with GitHub attestations and reviewed release notes. Require a manual run on verified `main` and the owner's approval of the commit, version and hashes before each publication.
- **BREAKING** Replace the candidate tar and saved-image bundle with a native Compose build. Use the same Dockerfile for local builds and CI. Keep setup, the saved mail and HTTPS choices, manual starts and production data.
- Test the exact archive outside Git on Linux x86-64 and arm64. Stop uploading compiled test builds. Keep both supported Docker pairs and `Linux verification`.
- Update the install and recovery instructions, write the owner's release guide and correct the roadmap. This plan authorizes no build, settings change or publication.

## Capabilities

### New Capabilities

- `source-releases`: the source distribution, approval, publication and verification contract.

### Modified Capabilities

- `evaluation-packaging`: local source build, setup, updates and return to a matching installation.
- `workspace-tooling`: native archive checks and public CI downloads. The `linux-image` runtime and plugin guarantees stay in force.

## Impact

`tool/packaging`, `tool/evaluation`, `mise.toml`, `.gitattributes`, the packaging workflows and gate tests, release metadata and notices, READMEs, `docs/sign-in.md`, architecture and roadmap. No product API or database change. Keep the M4 demo local. Coordinate shared tests with `teams-and-team-scope` before implementation.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Distribute source only

- **Choice:** The owner chose source on 2026-12-25. Users build locally on both Linux CPUs. No compiled Correlia server leaves CI, including through temporary downloads.
- **Rejected:** An image, a registry index or a native archive would distribute the compiled server with the SSPL dependency. Shorter retention still allows downloads.
- **Reversal cost:** high
- **Important:** yes, binds the distribution contract.
- **Chosen by:** user

### S2: Approve each release separately

- **Choice:** GitHub signs without a project key. The owner approves every publication, including any public `0.1.0-rc.1`. The first stable version, `0.1.0`, waits for part 7. Leave Python's `v1.0` alone.
- **Rejected:** Release on merge would skip the owner's check of the actual bytes. Permission to rehearse cannot authorize a stable release.
- **Reversal cost:** high
- **Important:** yes, a public version cannot be reused.
- **Chosen by:** user

### S3: Preserve production installs

- **Choice:** Build each version under its own local name. Start production empty and keep its settings, data and prior images on update. Restore matching data before going back.
- **Rejected:** Replacing one floating image or adopting evaluation volumes would lose the recovery boundary in ADR 0051.
- **Reversal cost:** high
- **Important:** yes, changes the operator's procedure.
- **Chosen by:** user

### S4: Keep systemd separate

- **Choice:** Part 7 builds the native folder from the same source. Exclude installers, package repositories, automatic updates, individual plugin signatures, the full restore drill and issues #165 and #170.
- **Rejected:** Shipping native files now would contradict S1. Bundling unrelated fixes would change the approved split.
- **Reversal cost:** medium
- **Important:** yes, the owner set the scope and order.
- **Chosen by:** user
