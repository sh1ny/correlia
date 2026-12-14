# Proposal

## Why

[Dependabot alert 12](https://github.com/sh1ny/correlia/security/dependabot/12) flags the Go plugin module's indirect `github.com/klauspost/compress` dependency. [GHSA-fpmh-frq8-7rj8](https://github.com/advisories/GHSA-fpmh-frq8-7rj8) lists `1.20.2` as the first release that fixes the zstd decoder panic. This maintenance change does not advance a roadmap milestone.

## What changes

- Raise the plugin module's pin to `v1.20.2` and update its checksums with `go mod tidy`.
- Check the tracked repository for other pins and check whether the plugin imports the affected package. Run the existing Go and plugin tests.

## Capabilities

### New capabilities

None.

### Modified capabilities

None. The NATS integration and plugin protocol requirements stay unchanged (`skip_specs: true`).

## Impact

Only `plugins/go.mod` and `plugins/go.sum` change outside the planning artifacts. Leave the other Go modules, product code, and toolchain alone.

## Decision Making

DECISION_MAKING: important
Source: setting

### S1: Patch only the affected plugin module

- **Choice:** Apply the first fixed release on the owner-approved `bugfix/bump-klauspost-compress` branch. Orca had already created the branch, so the normal gate reported it was not on `main`. The manual gate verified a clean tree, exact equality with refreshed `origin/main` at `2e32fe22f89ddec4ab5946910a6bbaa9429ddc90`, and no same-name archive on `main` or `origin/main`. The pinned `sw` 0.39.1, interface 3, was bootstrapped in this workspace only.
- **Rejected:** Bundle other dependency updates or change plugin behavior. Neither is needed to address alert 12.
- **Reversal cost:** Low, but rolling back restores the affected pin.
- **Important:** No. This changes no product contract or setting.
- **Chosen by:** user.
