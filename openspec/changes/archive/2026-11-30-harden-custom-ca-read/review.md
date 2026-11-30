# Review

## Metadata

- **Round:** 7
- **Prior round:** Round 6 approved with no open findings.
- **Reviewer:** Codex, local read-only design review
- **Reviewed:** Working-tree `proposal.md`, `design.md`, and `tasks.md` against `6bb2d2d025501c69bf4ef233875746174c82f1c6`, plus the review template, round 6 review, cited build and qualification references, capture tool and drivers, version matrix, binary reproducibility test, and release publisher.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

- Make task 2.1 explicit about building the hardened sender with `mise run build:icinga2-notify` and leaving `CAPTURE_ONLY` unset. The capture tool consumes an existing executable and supports partial runs. Its driver already refuses to carry forward scenarios captured with different bundle inputs. [Task 2.1](openspec/changes/harden-custom-ca-read/tasks.md#L37) · [Capture tool](tool/icinga2_capture.sh) · [Webhook driver](correlia_server/tool/icinga2_capture/main.dart)

D5 and task 2.1 cover all four supported Linux x64 releases. The existing tool runs the inspected official `linux/amd64` Icinga 2 image for each release. The design specifies webhook mode, which writes to each release’s `linux-x64` directory and leaves the separate `stream` directory untouched. The amendment preserves CI and the release checks. [Design](openspec/changes/harden-custom-ca-read/design.md) · [Supported releases](docs/ingest-pipeline.md#L1227) · [Capture tool](tool/icinga2_capture.sh) · [Event Streams driver](correlia_server/tool/icinga2_capture/streams.dart#L53)

The two required tests jointly gate the bundle. The version matrix checks every listed pair, requires complete scenario evidence tied to its manifest, and checks that all four pairs qualify with one bundle whose definition hashes match the current files. The binary test rebuilds the sender from two checkout paths and checks its SHA-256 against the capture manifests. These checks can establish qualification without publishing an artifact. [Version matrix](correlia_server/test/unit/ingest/icinga2_versions_test.dart) · [Qualification logic](correlia_server/test/support/icinga2_matrix.dart#L1526) · [Binary test](correlia_icinga2_notify/test/binary_test.dart#L88)

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None recorded.