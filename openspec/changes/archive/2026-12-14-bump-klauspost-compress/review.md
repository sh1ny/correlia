# Review

## Metadata

- **Round:** 1 (re-check of the Required Changes; not a new full round)
- **Prior round:** The round 1 full review approved the design with two Required Changes outstanding: the NATS path and test-coverage wording in Risks, and the ADR 0018 citation.
- **Reviewer:** cross-model CLI (Claude)
- **Reviewed:**
  - **Re-check, change artifacts:** the revised `design.md`, `proposal.md`, the round 1 `review.md`, and the design-review instructions in `schema.yaml` and `templates/review.md`.
  - **Re-check, Go modules:** `go.mod` in `plugins/`, `tool/natsdev/` and `correlia_server/test/plugin/fixtures/go/`, plus a repository search for `klauspost/compress`.
  - **Re-check, source and CI:** `plugins/output-nats/main.go` and `config.go`, `mise.toml`, `.github/workflows/ci.yml`, and `correlia_server/test/plugin/support/plugin_fixture_suite.dart:80-159`. I also searched the plugin sources, their Go tests and the plugin tier.
  - **Re-check, ADRs:** 0018 in full and 0025 lines 44-55.
  - **Carried from the full review, not re-read:** `.openspec.yaml`, the full `go.sum` files in `plugins/` and the Go fixture, the status lines of the other ADRs, and the archived `2026-11-30-bump-grpc-ajv-alerts` precedent.
- **Not checked:** Both runs had only file-reading and search tools. I did not run `go mod why`, `go mod tidy` or any tests, query GitHub for the advisory, or read the `nats.go` and `klauspost/compress` sources. I did not verify the proposal's branch, clean-tree and `sw` version statements. The import paths in `design.md:18` and `design.md:71` are therefore the author's reported `go mod why` result.
- **Project skills:** none apply to this Go manifest-only change, per the request.

## Findings

### Critical (blocking)

None. The round 1 evidence still supports the scope and the update mechanism:

- **Pins:** `klauspost/compress` appears in two tracked `go.mod` files. `plugins/go.mod:18` has `v1.20.0`, and `tool/natsdev/go.mod:13` has `v1.20.4`, which is above the stated first fixed release.
- **Module graph:** The `/go.mod` checksum is identical for `v1.20.0` (`plugins/go.sum:31`) and `v1.20.4` (`tool/natsdev/go.sum:6`), so those releases declare the same requirements and Go directive. This makes a forced transitive or toolchain change at `v1.20.2` unlikely, and D1's stop condition covers it if it happens.
- **Partial update:** Production and demo builds of the plugin use `-mod=readonly` (`mise.toml:57`, `correlia_server/tool/demo/enrichment_demo.dart:215-220`), so missing checksums fail the build.
- **Gates:** The required "Linux verification" job depends on both the check and plugin jobs (`.github/workflows/ci.yml:175-214`), and the plan bypasses neither.

### Moderate

1. **Fixed: the Risks section misstated the affected NATS path and overstated what the tests prove.**
   - **Round 1 finding:** The text said a patch "can affect the real NATS path" and offered the existing tests as mitigation, although no test targets flate compression.
   - **Imports:** `design.md:71` now says only that the NATS output imports `compress/flate` through `nats.go` and does not import the zstd package. It does not claim that flate functions are linked. That is more accurate than my suggested "code linked into the plugin", which package imports alone do not establish.
   - **Schemes:** `plugins/output-nats/config.go:67-70` rejects every server scheme except `nats` and `tls`. This supports the statement that operators cannot configure a WebSocket connection.
   - **Coverage:** The claim is now limited to the build, connection and publish paths, and the text says the tests do not target flate compression. The plugin tier runs the built `output-nats` binary and publishes through it (`correlia_server/test/plugin/nats_output_test.dart:168,255-277`).
   - **CI citations:** The sentence is unchanged and still correct (`mise.toml:130-131`, `.github/workflows/ci.yml:57-59,139-141`).

2. **Fixed: the ADR 0018 citation did not show its claim.**
   - **Round 1 finding:** The cited range, lines 17-18, held only the `## Decision` heading and a blank line.
   - **Now:** `design.md:75` cites `docs/adr/0018-nats-output-as-go-plugin.md:19-20`, which states that the NATS/JetStream output is an external Go plugin built on stock go-plugin and `nats.go`. The ADR 0025 citation at line 50 also supports the separate-module claim.

### Suggestions

1. **Adopted: name the third Go module in Context.** `design.md:18` now records the Go fixture's local replacement and that it has no separate compress pin. `correlia_server/test/plugin/fixtures/go/go.mod:13` and the repository search confirm both.

2. **Open, nonblocking: save the reachability and version evidence during apply.** The import-path claims rest on a command run with no saved output. `design.md:18` now limits them properly to package imports in the local build environment.
   - Re-run `go mod why` for both packages after the bump.
   - Save the output with the before-and-after module list, the selected version, and the alert's affected range and first patched version.
   - The archived `bump-grpc-ajv-alerts` change has an `evidence/dependency-verification.md` file that can serve as a model.

3. **Adopted: record why `v1.20.2` was chosen over `v1.20.4`.** D1 (`design.md:24`) now says `v1.20.2` is the first fixed release the owner requested, and that the plan deliberately does not match the embedded NATS tool. This agrees with S1 in the proposal.

The edits for suggestions 1 and 3 go beyond the Required Changes, so I checked them in this run. They are explanatory, match the tracked source, and change no decision, scope or tier. This verdict covers the revised design, including those edits.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **Fixed.** In `design.md`, under `## Risks / Trade-offs`, describe the flate dependency accurately, state the supported URL schemes, and limit the test-coverage claim. The author's wording differs from my proposed text but meets its intent, and I accept it.
2. **Fixed.** In `design.md`, under `## ADRs`, change the ADR 0018 citation from lines 17-18 to lines 19-20.

CHANGES_APPLIED: yes

## Rebuttals

None. The author fixed both Moderate findings. The one wording difference, not claiming that flate code is linked, is accepted by reviewer.