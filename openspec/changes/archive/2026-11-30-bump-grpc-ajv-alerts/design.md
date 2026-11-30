# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | The manifests change package versions within existing modules. No process or relationship changes. |
| T2 State | No | No application state, cache or migration changes. |
| T3 Concurrency | No | No new background work or change to operation ordering. |
| T4 Boundaries | No | The plugin wire contract and canonical payload schema stay unchanged. |
| T5 Volume | No | No new work per event or growing collection. |
| T6 Risk | Yes | The update replaces dependencies in Dependabot's affected ranges, including the Go gRPC transport used by the production plugin. |

TIER: FULL

## Context

The production and fixture modules pin grpc-go `v1.75.1` (`plugins/go.mod:5-11`, `correlia_server/test/plugin/fixtures/go/go.mod:5-11`). The fixture uses the checked-out production module through a local replacement (`correlia_server/test/plugin/fixtures/go/go.mod:13`). The npm manifest pins Ajv `8.17.1` (`tool/schema_validation/package.json:7-9`), and mise installs the locked graph without lifecycle scripts (`mise.toml:39-51`). The validator compiles the draft-2020-12 schema with strict checks and compares fixture results with their expected validity (`tool/schema_validation/validate.mjs:5-6,14-21,38-55`).

## Decisions

### D1: Upgrade the affected manifests in place

- **Choice:** Set grpc-go to `v1.83.2` in both Go modules and Ajv to `8.20.0` in the npm manifest. Let Go tidy update required transitives and sums, and refresh npm's lockfile without upgrading unrelated dependencies. Confirm the versions selected by Go and npm, not only the versions written in the manifests. Keep `google.golang.org/protobuf` at `v1.36.12`, `google.golang.org/grpc/cmd/protoc-gen-go-grpc` at `v1.6.0` and each module's `go 1.27.3` directive, with no added `toolchain` line. These supply the generators and toolchain that `proto:check` and mise pin (`correlia_server/test/plugin/fixtures/go/go.mod:3,10,27,30-33`, `plugins/go.mod:3,11`, `mise.toml:14`). If grpc-go `v1.83.2` forces any of these to change, stop and return to design rather than regenerating code or changing the toolchain.
- **Rejected:** Replace the gRPC transport or schema validator to remove their dependency chains. The advisory databases do not list an advisory affecting either selected version, so replacement would change more code without helping close these alerts.
- **Reversal cost:** low. The patch is confined to dependency files. A rollback to the old versions would reopen the security exposure.
- **Important:** no. The owner supplied the version selection rules; the resulting pins add no contract or setting.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | One maintenance PR outside M2 | Split the fixes or put them in M2 | Low | No | User |
| D1 | Dependency update | grpc-go `v1.83.2` in both modules and Ajv `8.20.0` | Replace the transport or validator | Low | No | User |

## Assumptions

None.

## Carried constraints

None. The existing specifications already define the plugin protocol and pinned build-time validation.

## Diagrams (FULL)

Not applicable. Only T6 triggered a full review.

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Go module requirements and checksums | Go module tooling after each explicit pin change | Until the next dependency edit | Tidy in both modules | Each module's committed `go.mod` and `go.sum` |
| Build-time validator dependency graph | npm after the explicit pin change | Until the next dependency edit | Refresh the lockfile, then install with `npm ci` | Committed `package.json` and `package-lock.json` |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Go resolution | A module graph or checksum update is incomplete | Finish tidying both modules and check the resolved versions before committing | Yes, for an interrupted download or tidy | Developer and CI |
| npm resolution | The lockfile update or locked install fails | Finish the lock update, then install from the lock and run the existing fixtures | Yes, from the committed inputs | Developer and CI |

## Resource Bounds (FULL)

The change adds no queue, transfer, cache or in-flight application work. Existing plugin and payload limits stay in force at 10x and 100x volume.

## Flow & State Gaps (FULL)

Tidy the production module before the fixture uses it through the local replacement. Verify both module graphs and the npm lock before committing the group so a partial update cannot leave an affected manifest on the PR.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Correlia transport or validator workaround | No | Patched dependency releases are available, and the existing compatibility checks exercise the affected components | A compatibility failure or an advisory affecting the selected release |

## Risks / Trade-offs

- Go proxy lists `v1.83.2` as the newest stable `1.83.x` patch. npm lists `8.20.0` as the newest stable `8.x` release, published `2026-04-24T15:22:16.529Z`, more than seven days before selection. OSV and GitHub's advisory API returned no advisories for either exact version at selection time.
- Check alerts 1–10 against the grpc-go version selected by each module and alert 11 against the Ajv version in the lockfile. Record the manifest, affected range, first patched version and selected version for each alert. GitHub [lists the repository alerts](https://github.com/sh1ny/correlia/security/dependabot); they may stay open until the PR reaches the default branch.
- The gRPC update could break interoperability. Compile the Go fixture and use the existing Linux CI tests on the real plugin boundary. The host test builds Go fixtures and exercises mutual P-521 authentication (`correlia_server/test/plugin/plugin_host_test.dart:23-26,272-299`); Linux CI runs the check gate and the plugin test tier (`.github/workflows/ci.yml:56-57,73-74`). Run the existing positive and negative payload fixtures with the locked npm install to detect validator drift.

## ADRs

- **In force, constraining this change:** ADR 0020 keeps the go-plugin transport; ADR 0025 keeps the production plugin module and wire contract. ADR 0021 names Ajv `8.17.1` (`docs/adr/0021-canonical-event-v1-contract.md:111`). Under the owner's version rule (D1), this change departs from that literal version. It keeps the other terms: Ajv 8 draft-2020-12 validation, ajv-formats `3.0.1`, an npm lock, locked `npm ci` with prefer-offline, ignore-scripts, no-audit and no-fund, and no runtime JSON Schema engine (`docs/adr/0021-canonical-event-v1-contract.md:111-114`). Accepted ADR text stays unchanged (`docs/adr/0021-canonical-event-v1-contract.md:131`).
- **To record during apply:** none.
