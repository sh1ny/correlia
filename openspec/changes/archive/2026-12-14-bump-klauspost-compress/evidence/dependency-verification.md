# Dependency verification

GitHub's Dependabot API returned [alert 12](https://github.com/sh1ny/correlia/security/dependabot/12) as open for `plugins/go.mod`. [GHSA-fpmh-frq8-7rj8](https://github.com/advisories/GHSA-fpmh-frq8-7rj8) (CVE-2026-116591) affects versions below `1.20.2` and lists `1.20.2` as the first patched release. The advisory describes a panic in zstd decoding.

## Tracked copies and resolved versions

The tracked inventory covered Go manifests, sums and workspace files, vendor and container build files, lockfiles, and CI definitions. It found two pins and no vendored copy, container build, or other lockfile entry for this module:

| Go module | Before | After |
|---|---|---|
| `plugins` | `v1.20.0` | `v1.20.2` |
| `tool/natsdev` | `v1.20.4` | `v1.20.4` (already fixed) |
| `correlia_server/test/plugin/fixtures/go` | No separate pin | No separate pin. Go selects `v1.20.2` through the local `plugins` replacement, but the fixture imports no packages from it. |

After `go mod tidy` in `plugins`, `mise exec -- go -C plugins list -mod=readonly -m all` showed exactly one change from the base:

```diff
-github.com/klauspost/compress v1.20.0
+github.com/klauspost/compress v1.20.2
```

All unrelated requirements and checksums stayed the same. No Go directive or toolchain pin changed.

## Reachability

`mise exec -- go -C plugins mod why github.com/klauspost/compress/zstd github.com/klauspost/compress/flate` returned the same output before and after the bump:

```text
# github.com/klauspost/compress/zstd
(main module does not need package github.com/klauspost/compress/zstd)

# github.com/klauspost/compress/flate
github.com/sh1ny/correlia/plugins/output-nats
github.com/nats-io/nats.go
github.com/klauspost/compress/flate
```

`go list -mod=readonly -deps -test ./...` in `plugins` listed `compress/flate` and its `internal/le` and `internal/regmask` dependencies. It did not list `compress/zstd`, `compress/huff0`, or `compress/fse`. The affected zstd decoder is not reachable through the checked Linux plugin package imports. This is not a function-level scan or a check of other platforms or third-party plugins. No malformed frame was tested.

## Tests

- `mise exec -- go -C plugins test -mod=readonly ./...` passed. The generated protocol package has no tests.
- `mise run test -- --tags plugin --reporter json` recorded 99 passes and one failure. The foreign socket owner case in `invalid startup fails bounded and reaps own child` reported no handshake evidence. The fixture's prerequisite, `unshare --user --map-root-user --map-auto -- true`, failed locally with `newuidmap: write to uid_map failed: Operation not permitted`. The Linux CI plugin job checks that namespace setup works before running the same tier. No test was altered or skipped.
