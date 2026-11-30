# Proposal

## Why

Dependabot reports ten alerts on grpc-go across the production plugin and Go fixture modules, and one alert on Ajv in the build-time schema validator. This is a standalone maintenance fix outside the milestones. It starts after M2 query enrichment, merged in [#89](https://github.com/sh1ny/correlia/pull/89).

## What Changes

- Move both Go modules to the newest grpc-go `1.83.x` patch and tidy their dependency files.
- Pin the newest stable Ajv `8.x` release that is at least seven days old and at or above `8.18.0`.
- Keep the existing plugin protocol and event schema. Check the resolved versions against Dependabot's affected ranges and run the existing compatibility checks.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. This dependency update changes no Correlia requirement (`skip_specs: true`).

## Impact

The two Go module manifests and sums, and the schema validator's npm manifest and lockfile. No application, generated code, schema, or toolchain updates are planned.

## Decision Making

DECISION_MAKING: important
Source: setting

### S1: Standalone security maintenance

- **Choice:** Fix the eleven reported alerts together on `bugfix/bump-grpc-ajv-alerts`, outside M2. The Orca worktree started at the preceding main commit, so the branch was fast-forwarded to `7c4249148ca77beb3814e10f4e2037e54c8c7b83`. The manual branch gate checked a clean tree, main-tip equality and no archived change with the same name.
- **Rejected:** Split the Go and npm fixes or put them under the M2 milestone. Neither adds a milestone capability, and one PR lets Dependabot evaluate both dependency ecosystems on the same head.
- **Reversal cost:** low.
- **Important:** no. The update adds no product contract or settings and the alert scope is known.
- **Chosen by:** user.
