# Proposal

## Why

[#180](https://github.com/sh1ny/correlia/issues/180) blocks 0.1.0. At `065f0e7b`, Debian 12 failed to build both packages and AlmaLinux 9 failed to build the native folder. The plugin installer could not create an anonymous file on the build's overlay filesystem. Both systems could run a folder built elsewhere.

This completes the build part of M10 foundations, change 2. The owner judges both signed-source installs and restore at milestone close. Those checks need a published archive and the later restore drill.

## What Changes

- Prepare the install lock in the shared build stage. Keep the installer, its exclusive lock and both output formats unchanged.
- Cite the two failed Debian 12 builds and prove both fixed builds on the same kernel version. Move one Compose job to Linux 6.8 until March 2027. Require both Debian 12 builds before every release.
- Correct Docker access, PostgreSQL and nginx startup, and the health checks in the systemd guide.
- Remove the fixed development label and replace both Flutter descriptions. Keep the rest of the console unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `linux-image`: build both outputs when overlayfs cannot create anonymous files.
- `operator-console`: identify Correlia without claiming the server runs in development.

## Impact

The Dockerfile, one CI runner and its setup, the packaging and install guides, the console header, web metadata and their checks change. No new dependency, service, data format or API. Protect against accidental permission changes, incomplete packages and misleading startup instructions. Trust the builder and its inputs as before. No new protection against a hostile builder or administrator.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Fix the two builds before publication

- **Choice:** Keep the supported systems and 0.1.0. Include the guide and console corrections approved on 2026-12-26. Planning, implementation, merge and publication have separate approvals. Only planning is approved.
- **Rejected:** Requiring a newer builder excludes supported machines. The release notes still describe the intended installs correctly. Leave them, `VERSION`, #165, #170, #177, unrelated wording and new features alone.
- **Reversal cost:** low before publication.
- **Important:** yes, affects operators and what users see.
- **Chosen by:** user

### S2: Keep the running installation read-only

- **Choice:** Fix the image build used for Compose updates. Leave runtime mounts and installer rules alone.
- **Rejected:** A writable plugin volume would introduce an update path the shipped service does not have.
- **Reversal cost:** low.
- **Important:** no, no runtime change.
- **Chosen by:** agent
