# Review

## Metadata

- **Round:** 2
- **Prior round:** APPROVE_WITH_CHANGES
- **Reviewer:** cross-model CLI (Claude)
- **Reviewed:** `openspec/changes/bump-grpc-ajv-alerts/review.md` (round 1), `design.md` (revised); `plugins/go.mod`, `correlia_server/test/plugin/fixtures/go/go.mod`, `mise.toml`, `docs/adr/0021-canonical-event-v1-contract.md`, `.github/workflows/ci.yml`, `correlia_server/test/plugin/plugin_host_test.dart`

## Findings

### Critical (blocking)

None. Round 1 checked the cited ranges, and they still hold. The paths newly cited in the revision also hold:
- `plugins/go.mod:3` has `go 1.27.3` and `:11` has protobuf `v1.36.12`.
- The fixture `go.mod:3` has `go 1.27.3` and `:10` has protobuf `v1.36.12`. `:27` has `protoc-gen-go-grpc v1.6.0` and `:30-33` is the `tool` block. Neither module has a `toolchain` line.
- `mise.toml:14` pins `go = "1.27.3"`.
- `docs/adr/0021-canonical-event-v1-contract.md:111-114` holds the Ajv/ajv-formats pin, the locked `npm ci` flags and "No runtime JSON Schema engine", and `:131` says "Accepted ADRs remain unchanged".

### Moderate

1. **D1 lets Go tidy raise any transitive dependency, but Impact promises no generated-code or toolchain change. Nothing in the plan guards the dependencies that would break that promise.**
   - The fixture module supplies the code generators through its `tool` block: `protoc-gen-go-grpc` and `google.golang.org/protobuf/cmd/protoc-gen-go` (`correlia_server/test/plugin/fixtures/go/go.mod:27,30-33`).
   - Both modules require `google.golang.org/protobuf v1.36.12` directly (`plugins/go.mod:11`, fixture `go.mod:10`). The protovalidate generated module is versioned against it (`plugins/go.mod:6`).
   - Both modules declare `go 1.27.3`, which mise pins (`mise.toml:14`).
   - If grpc-go `v1.83.2` forces protobuf, `protoc-gen-go-grpc` or the `go` directive higher, the generator versions or the toolchain change. `proto:check` compares generated output with what is committed (`tool/test/proto_command_test.dart:334-367`; `workspace-tooling` spec line 215). Such a change would fail CI or require regeneration, which is outside the stated scope.
   - The plan should say these must stay put and what to do if they can't.
   - **Status: Resolved.** The D1 **Choice:** bullet (`design.md:24`) now pins protobuf `v1.36.12`, `protoc-gen-go-grpc` `v1.6.0` and `go 1.27.3`, rules out a `toolchain` line, cites the right lines, and says to stop and return to design rather than regenerate or change the toolchain.

2. **The ADR bullet calls ADR 0021's version "the original Ajv pin" and says "the dependency manifests own the current pin". ADR 0021 says neither.**
   - ADR 0021 states "Pin Ajv 8.17.1 and ajv-formats 3.0.1 with an npm lock" (`docs/adr/0021-canonical-event-v1-contract.md:111`) and "Accepted ADRs remain unchanged" (`:131`).
   - The change is allowed under the owner's version rule (D1, chosen by the user). The design should state plainly that it departs from the ADR's literal version and list which ADR terms it keeps, instead of attributing ownership of the pin to the manifests.
   - **Status: Resolved.** The "original Ajv pin" and "manifests own the current pin" wording is gone (`design.md:85`). The bullet now names `8.17.1` with its citation, states the departure under D1, lists every retained term from `:111-114`, and cites `:131`.

### Suggestions

1. List the eleven alerts in the Risks section, or in the apply evidence, so the "all eleven" coverage claim can be checked against the resolved versions. For each alert, give the manifest (`plugins/go.mod`, the fixture `go.mod` or `package-lock.json`), the affected range and the first patched version. Right now the design only refers to "alerts 1–10" and "alert 11" without giving their ranges.
   - **Status: Adopted (apply evidence).** Risks (`design.md:80`) now requires recording the manifest, affected range, first patched version and selected version for each alert. The alerts are not listed in the design itself, so coverage is checked when the apply evidence is reviewed.
2. In the Risks bullet "Compile the Go fixture and use the existing Linux CI tests", cite the real boundary proofs:
   - `correlia_server/test/plugin/plugin_host_test.dart:23-26`: the plugin tier builds the fixture binaries.
   - `:272-299`: mutual P-521 authentication, which ADR 0020 criterion 2 requires.
   - `.github/workflows/ci.yml:56-57,73-74`: `mise run check`, then `mise run test:all`.
   - **Status: Adopted.** Risks (`design.md:81`) cites all three. I checked them: `setUpAll` builds the fixture suite at `:23-26`, the mutual P-521 test starts at `:272`, and the check gate and test tiers are at `ci.yml:56-57` and `:73-74`.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In `design.md`, under `### D1: Upgrade the affected manifests in place`, add this to the end of the **Choice:** bullet:
   " Keep `google.golang.org/protobuf` at `v1.36.12`, `google.golang.org/grpc/cmd/protoc-gen-go-grpc` at `v1.6.0` and each module's `go 1.27.3` directive, with no added `toolchain` line. These supply the generators and toolchain that `proto:check` and mise pin (`correlia_server/test/plugin/fixtures/go/go.mod:3,10,27,30-33`, `plugins/go.mod:3,11`, `mise.toml:14`). If the grpc-go `v1.83.2` requirements force any of them to change, stop and return to design rather than regenerating code or changing the toolchain."
   - **Status: Applied** (`design.md:24`). The final sentence is reworded slightly ("If grpc-go `v1.83.2` forces any of these to change…"). The meaning is the same, and the pins, citations and stop condition match exactly.

2. In `design.md`, under `## ADRs`, in the **In force, constraining this change:** bullet, replace:
   "ADR 0021 records `8.17.1` as the original Ajv pin. The dependency manifests own the current pin; the update retains the ADR's validator and locked-install mechanism."
   with:
   "ADR 0021 names Ajv `8.17.1` (`docs/adr/0021-canonical-event-v1-contract.md:111`). Under the owner's version rule (D1), this change departs from that literal version. It keeps the ADR's other terms: Ajv 8 draft-2020-12 validation, ajv-formats `3.0.1`, an npm lock, locked `npm ci` with prefer-offline, ignore-scripts, no-audit and no-fund, and no runtime JSON Schema engine (`:111-114`). Accepted ADR text stays unchanged (`:131`)."
   - **Status: Applied** (`design.md:85`). The old text is removed. The new text matches except for "It keeps the other terms" in place of "It keeps the ADR's other terms", and the `:111-114` and `:131` citations are written as full paths. Neither difference changes the meaning.

CHANGES_APPLIED: yes

## Rebuttals

None in round 2.