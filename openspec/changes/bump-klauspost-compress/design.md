# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | The existing plugin module keeps its dependencies and their roles. |
| T2 State | No | No runtime state, cache, or migration changes. |
| T3 Concurrency | No | No changes to work scheduling or ordering. |
| T4 Boundaries | No | No changes to the plugin protocol, configuration, or data format. |
| T5 Volume | No | No new per-event work. |
| T6 Risk | Yes | The plugin dependency pin falls in the advisory's affected range. |

TIER: FULL

## Context

`plugins/go.mod:16-20` pins `github.com/klauspost/compress` at `v1.20.0`. The NATS output imports `nats.go` (`plugins/output-nats/main.go:10-11`). On the branch base, `go mod why` finds the import path from the NATS output through `nats.go` to `compress/flate`, but no path to `compress/zstd`. This checks package imports for the local build environment, not function-level reachability on other targets or in third-party plugins. The embedded NATS module already pins `v1.20.4` (`tool/natsdev/go.mod:10-14`). The Go fixture resolves the plugin module through a local replacement (`correlia_server/test/plugin/fixtures/go/go.mod:13`); it has no separate compress pin.

## Decisions

### D1: Update the pin in place

- **Choice:** Set the indirect requirement with `go mod edit -require`, run `go mod tidy` in `plugins`, and compare the selected module graph before and after the edit. Use `v1.20.2`, the first fixed release the owner requested, rather than matching the embedded NATS tool's `v1.20.4`. Stop for owner input if any other module or toolchain pin must change.
- **Rejected:** Change the NATS client or add a runtime workaround. The advisory has a patched release, and the plugin's local import graph does not reach the affected package.
- **Reversal cost:** Low. Only the manifest and checksums change, but a rollback restores the affected pin.
- **Important:** No. This changes neither the Go toolchain nor a Correlia contract.
- **Chosen by:** agent. The owner delegated implementation choices within the version bump.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Maintenance scope | Patch only the affected plugin module | Bundle other upgrades or change behavior | Low | No | User |
| D1 | Dependency update | Change the requirement and tidy in place | Change the NATS client or add a workaround | Low | No | Agent |

## Assumptions

None.

## Carried constraints

None. The change adds no constraint beyond the existing plugin contract.

## Diagrams (FULL)

Not applicable. Only T6 triggered full review.

## State & Ownership (FULL)

The repository records plugin module requirements in `plugins/go.mod` and module checksums in `plugins/go.sum`. The developer sets the requested version and Go updates the checksums. The files are committed together.

## Failure & Visibility (FULL)

A failed download or tidy stops the update. The developer can rerun tidy after resolving the error. A successful read-only module query and existing tests verify the pair before it ships.

## Resource Bounds (FULL)

The change adds no queues, buffers, or plugin work at current, 10x, or 100x volume.

## Flow & State Gaps (FULL)

Compare resolved versions and update both files in one commit so the new pin cannot ship with old checksums. No runtime ordering or state transition changes.

## Mechanism Ledger (FULL)

No runtime workaround. A test failure attributable to the patch or a required unrelated upgrade would send the change back to the owner.

## Risks / Trade-offs

The NATS output imports `compress/flate` through `nats.go`, but does not import the affected zstd package. `Configure` accepts only `nats` and `tls` server URLs (`plugins/output-nats/config.go:67-70`), so operators cannot configure a WebSocket connection. Run the existing Go tests and Linux plugin tier to check the build, connection and publish paths. These tests do not target flate compression. CI runs `mise run check`, which includes the Go tests, and runs a separate plugin job (`mise.toml:130-131`, `.github/workflows/ci.yml:57-59,139-141`).

## ADRs

ADR 0018 defines the Go NATS output and ADR 0025 records its separate module from the embedded NATS tool (`docs/adr/0018-nats-output-as-go-plugin.md:19-20`, `docs/adr/0025-plugin-protocol-v1-output-contract-and-supervision.md:50`). No ADR changes.

## Open Questions

None.
