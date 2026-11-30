# Dependency verification

## Dependabot alerts

GitHub's [open alerts](https://github.com/sh1ny/correlia/security/dependabot) report the ranges and first patched versions below. The resolved versions fall outside all eleven affected ranges. Dependabot closes the alerts after the fixes reach the default branch.

| Alert | Manifest | Advisory | Affected range | First patched | Resolved |
|---|---|---|---|---|---|
| 1 | `correlia_server/test/plugin/fixtures/go/go.mod` | `GHSA-p77j-4mvh-x3m3` | `< 1.79.3` | `1.79.3` | `1.83.2` |
| 2 | `correlia_server/test/plugin/fixtures/go/go.mod` | `GHSA-hrxh-6v49-42gf` | `< 1.82.1` | `1.82.1` | `1.83.2` |
| 3 | `correlia_server/test/plugin/fixtures/go/go.mod` | `GHSA-vp52-pcj8-j9qc` | `<= 1.83.0` | `1.83.1` | `1.83.2` |
| 4 | `correlia_server/test/plugin/fixtures/go/go.mod` | `GHSA-qc2q-p7wx-3px3` | `<= 1.83.0` | `1.83.1` | `1.83.2` |
| 5 | `correlia_server/test/plugin/fixtures/go/go.mod` | `GHSA-2v4p-qf9q-27wj` | `< 1.82.2` | `1.82.2` | `1.83.2` |
| 6 | `plugins/go.mod` | `GHSA-p77j-4mvh-x3m3` | `< 1.79.3` | `1.79.3` | `1.83.2` |
| 7 | `plugins/go.mod` | `GHSA-hrxh-6v49-42gf` | `< 1.82.1` | `1.82.1` | `1.83.2` |
| 8 | `plugins/go.mod` | `GHSA-vp52-pcj8-j9qc` | `<= 1.83.0` | `1.83.1` | `1.83.2` |
| 9 | `plugins/go.mod` | `GHSA-qc2q-p7wx-3px3` | `<= 1.83.0` | `1.83.1` | `1.83.2` |
| 10 | `plugins/go.mod` | `GHSA-2v4p-qf9q-27wj` | `< 1.82.2` | `1.82.2` | `1.83.2` |
| 11 | `tool/schema_validation/package-lock.json` | `GHSA-2g4f-4pwh-qvx6` | `>= 7.0.0-alpha.0, < 8.18.0` | `8.18.0` | `8.20.0` |

GitHub's global advisories API and OSV returned no matching advisories for grpc-go `1.83.2` or Ajv `8.20.0` before the update. `npm view ajv time` reported `2026-04-24T15:22:16.529Z` for `8.20.0`, the newest stable `8.x` release and more than seven days old.

## Dependency changes

Both Go modules keep `go 1.27.3` and the existing generator pins. `go mod tidy` moved the only other `go.mod` requirement, `google.golang.org/genproto/googleapis/rpc`, from `v0.0.0-20250707201910-8d1bb00bc6a7` to `v0.0.0-20260526163538-3dc84a4a5aaa`, the version required by grpc-go `v1.83.2`. Both `go.sum` files also record these changes:

- Added `github.com/cespare/xxhash/v2 v2.3.0`.
- Moved `go.opentelemetry.io/auto/sdk` from `v1.1.0` to `v1.2.1`.
- Moved `go.opentelemetry.io/otel`, `/metric`, `/sdk`, `/sdk/metric` and `/trace` from `v1.37.0` to `v1.44.0`.
- Moved `gonum.org/v1/gonum` from `v0.16.0` to `v0.17.0`.

OSV reported `GO-2026-6975`, `GO-2026-6974` and `GO-2026-6505` or their GitHub aliases for the OpenTelemetry modules. The affected ranges also include the prior versions. Neither module's `go list -mod=readonly -deps -test ./...` included an OpenTelemetry package. The npm lock retains the same `ajv-formats` and transitive versions.

## Checks

- `go mod edit -json` and `go list -mod=readonly -m` through mise confirmed the Go directives and resolved pins. The npm manifest and lock both pin Ajv `8.20.0` and ajv-formats `3.0.1`.
- `mise exec -- go -C plugins test -mod=readonly ./output-nats` passed. `mise exec -- go -C correlia_server/test/plugin/fixtures/go test -mod=readonly ./...` compiled all nine fixture packages; they have no Go test files.
- `mise run check` passed, including the locked npm install, payload fixture validation and protocol generation checks.
