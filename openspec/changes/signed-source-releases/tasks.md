# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| source-releases: One reviewed source distribution | SR1 Prepare an identifiable archive | `tool/packaging/test/source.py` | `test_commit_archive_and_sum` | green |
| source-releases: One reviewed source distribution | SR2 Refuse inconsistent metadata | `tool/packaging/test/source.py` | `test_version_notes_and_image_agree` | green |
| source-releases: Approve the checked bytes | SR3 Approve one run | `tool/test/ci_workflow_test.dart` | `only the protected publisher can write` | green |
| source-releases: Approve the checked bytes | SR4 No approval or incomplete proof | `.github/workflows/release.yml` | `checks` result, `publish` skip and run approvals query | n/a: hosted approval and artifact state |
| source-releases: Publish a complete version once | SR6 Publish a release or rehearsal | `.github/workflows/release.yml` | `gh release verify` and release flags | n/a: requires approved public version |
| source-releases: Publish a complete version once | SR7 Fail before publication | `.github/workflows/release.yml` | `gh release view "$tag" --json isDraft,assets` and tag lookup after interrupted upload | n/a: live draft only |
| source-releases: Publish a complete version once | SR8 Refuse collisions and uncertain outcomes | `.github/workflows/release.yml` | exact tag and draft queries, `gh release verify` after lost reply | n/a: remote state, never induce a duplicate publication |
| source-releases: Verify before extraction | SR9 Verify both downloads | `.github/workflows/release.yml` | D5 `gh release verify-asset` and `sha256sum --strict -c` | n/a: requires signed assets |
| source-releases: Verify before extraction | SR10 Refuse a different download | `.github/workflows/release.yml` | D5 with altered sums, changed archive and automatic snapshot | n/a: needs a real signed control |
| evaluation-packaging: Standalone evaluation bundle | PK1 Start the shipped bundle in an empty folder | `tool/evaluation/test/lifecycle_test.dart` | `clean_folder_starts_built_image_and_reads_initialized_schema` | green |
| evaluation-packaging: Standalone evaluation bundle | PK2 Start without loading the local image | `tool/evaluation/test/bundle_test.dart` | `missing_image_requires_local_build` | green |
| evaluation-packaging: Standalone evaluation bundle | PC1 Old Docker daemon | `tool/evaluation/test/bundle_test.dart` | `setup_requires_supported_daemon` | green |
| evaluation-packaging: Standalone evaluation bundle | SR11 Enforce the tested inputs | `tool/packaging/test/image_inputs.py` | `test_locked_dependency`, `test_plugin_pin` | green |
| evaluation-packaging: Keep the install identity stable | PK28 Replacing bundle artifacts preserves an existing installation | `tool/evaluation/test/receive_test.dart` | `real_alertmanager_delivers_incident_and_nats_output_and_restart` | green |
| evaluation-packaging: Keep the install identity stable | PK29 Existing data cannot silently acquire new credentials | `tool/evaluation/test/credentials_test.dart` | `existing_project_volume_blocks_new_credentials (postgres-data)`, `existing_project_volume_blocks_new_credentials (nats-data)` | green |
| evaluation-packaging: Keep the install identity stable | PC4 Evaluation stays separate | `tool/evaluation/test/lifecycle_test.dart` | `fixed_project_selects_the_same_volumes_outside_the_checkout` | green |
| linux-image: Complete native runtime | LI1 Run the matching binaries | `tool/packaging/test/native_image.py` | `test_native_runtime_serves_built_console` | green |
| linux-image: Complete native runtime | LI2 Check the built CPU types | `tool/packaging/test/image_inputs.py` | `test_built_elf_machines_match_targets` | green |
| linux-image: Complete native runtime | LI3 Exclude local secrets | `tool/packaging/test/image_inputs.py` | `test_canaries_absent_from_context_and_layers` | green |
| workspace-tooling: Native Linux image proof | LI9 Prove sign-in and delivery on both CPUs | `tool/packaging/test/native_image.py` | `test_mailed_code_and_delivery_on_native_cpu`, `test_published_pins_match_installed_lock` | green |
| workspace-tooling: Native Linux image proof | LI10 An incomplete proof blocks the gate | `tool/test/ci_workflow_test.dart` | `native image jobs are required for Linux verification` | green |
| workspace-tooling: Native Linux image proof | SR13 Share source only | `tool/test/ci_workflow_test.dart` | `only the source pair crosses jobs` | green |

The reviewer confirmed the edits, and on 2026-12-26 the owner settled both decisions and approved the build. Red means a planned failing case, not a result. Green means unchanged existing behavior to rerun. Six hosted checks are separate from registered tests. No fake `gh` suite and no publication as an implementation test.

### Case and size estimate

Count each registration once, including both volume names and both busy ports. Each repeated CPU, Engine, assertion or retry adds zero. Names below are relative to `tool/`.

| Test file | Before | Remove | Add | After |
|---|---:|---:|---:|---:|
| `packaging/test/source.py` | 0 | 0 | 2 | 2 |
| `packaging/test/image_inputs.py` | 16 | 11 | 2 | 7 |
| `packaging/test/native_image.py` | 13 | 0 | 0 | 13 |
| `evaluation/test/bundle_test.dart` | 3 | 1 | 0 | 2 |
| `evaluation/test/credentials_test.dart` | 9 | 0 | 0 | 9 |
| `evaluation/test/https_access_test.dart` | 9 | 0 | 0 | 9 |
| `evaluation/test/lifecycle_test.dart` | 10 | 0 | 0 | 10 |
| `evaluation/test/network_test.dart` | 6 | 0 | 0 | 6 |
| `evaluation/test/receive_test.dart` | 4 | 0 | 0 | 4 |
| `evaluation/test/upgrade_test.dart` | 1 | 0 | 0 | 1 |
| `test/ci_workflow_test.dart` | 19 | 0 | 2 | 21 |
| **Total** | **90** | **12** | **6** | **84** |

Retire the five `BrokenStage` cases, six `BrokenArchive` cases and the duplicate saved-bundle canary test with the obsolete paths. Keep the two plugin cases, example config, ELF and one real canary case. Test bad lock resolution and bad plugin pins separately for SR11. Use small corrupted inputs and the real build steps. Do not fetch three cold toolchains just to exercise refusals.

13 tasks, five groups, one new and three modified specs. Estimated changed lines, counting removed lines separately:

| Group | Code and config written | Tests written | Docs and notices written | Written | Removed |
|---|---:|---:|---:|---:|---:|
| 1. Archive | 55 | 72 | 100 | 227 | 48 |
| 2. Build | 223 | 216 | 55 | 494 | 635 |
| 3. CI | 145 | 115 | 24 | 284 | 152 |
| 4. Publish | 60 | 46 | 72 | 178 | 0 |
| 5. Update | 12 | 85 | 100 | 197 | 43 |
| Total | 495 | 534 | 351 | 1,380 | 878 |

About 260 of the 878 deletions retire the comparison and its tests. The rest remove old stage, image, workflow, bundle and fixture paths. Total implementation diff about 2,258 lines with no generated product lines. PR 5's tests came out at twice their estimate. If that happens here, tests reach about 1,070 lines and the total about 2,790, which passes the 2,700 stop. The owner raised that stop to 3,000 on 2026-12-26, planning files not counted. Report the count after group 2. The revised plan has 696 changed lines including roadmap and review. Allow 225 kB unified diff against main and 85,000 review tokens including context. Recount before approval. Stop for a split decision above 20 tasks, eight groups, three new specs, 3,000 changed hand-written lines, 1 MB, 250,000 review tokens or 50% growth. Split local build and CI from publication first.

Use executable inputs and self-contained fixtures, never prose. Await events and process exits, not sleeps or timing limits. Use unique projects, local tags, free ports and disposable secrets. No privileged containers. Clean only the resources each test creates.

## 1. Export source

- [x] 1.1 Write ADR 0054 (0053 is taken on main) for C3 and C4. Preserve ADR 0051's stopped restore, update the architecture index and verify both install paths use one source.
- [x] 1.2 Write the two SR1/SR2 archive cases. Show the old build lacks a versioned tree. Check tracked files and modes, dirty inputs, exclusions, notice paths, one checksum and bad version, tag and changelog fixtures. Never read project prose in tests.
- [x] 1.3 Add `VERSION`, reviewed changes, matching Compose default, D1 export exclusions and `THIRD_PARTY_NOTICES` with the full BSD auth and Kyle Hubert MIT notices. Reduce `E/build.sh` to metadata checks and Git export. Update mise, the packaging guide and `docs/event-contract-tooling.md`. Say in that guide that `proto:check`, its compatibility tests and `mise run check` need a Git checkout. Verify both archive cases and inspect the release tree for reader links and notices.

## 2. Build on the operator's CPU

- [x] 2.1 Verify A1 first. After build approval, write the Flutter stage and its `Dockerfile.dockerignore` entries here and extend them in 2.2. Use a temporary push workflow limited to `feat/signed-source-releases` on `ubuntu-24.04-arm`. Build only the pinned Flutter web stage from the extraction, with no uploads or cache export. Check native architecture, SDK versions and local web assets. If it fails, stop and ask the coordinator. Remove the workflow before the PR is ready and verify it is absent.
- [x] 2.2 Adapt PK1, PK2, LI2 and LI3 and add both SR11 refusals first. Show the missing build path, wrong CPU, leaked canary or mismatched pin causes the intended failure. Extend the Dockerfile and allowlist from 2.1 with D2's native build and two Go pins. Implement the setup hint and image lookup. Make the fake `docker` in `tool/evaluation/test/bundle_test.dart:35-37` answer `compose` too. Check the duplicate Correlia tag and the explicit `CORRELIA_IMAGE` error when no tag matches. Remove candidate tasks and all `image-reference` users including Playwright. Check PC1, both bundle cases, native startup, locks and the extracted operator commands. Update the maintainer and sign-in instructions.
- [x] 2.3 With owner permission remove the comparison, stage export, old image and containerd scripts and redundant tests. Adapt `P/check.py`, `image_inputs.py` and `native_image.py` to final files and HTTP responses. Verify all seven input cases and 13 native cases, including LI1-LI3, plugin tampering, wrong owner and real delivery. Use one LI3 test for the transferred context, build log, saved config, history and decompressed layers. Keep runtime secret checks. Record cold time, peak RAM, space, downloads and image size on each native runner in the build guide.

## 3. Stop offering compiled test builds

- [x] 3.1 Add SR13 and adapt existing trigger, dependency, receipt and runner tests before the workflow change. Show the old uploads fail and execute the gate with missing, failed, skipped and cancelled proofs, including each proof on the shared runner. Keep LI10 and every nonpackaging assertion.
- [x] 3.2 Implement C1 and D3. Add `workflow_call` without replacing CI triggers. Replace compiled transfers with one named run artifact, three native builds and distinct receipts. Update CI instructions. Run the 20 CI cases so far and the native suite on each CPU for LI9. Confirm the same pins, real login and delivery.
- [x] 3.3 Run all 41 remaining bundle cases on both specified Engine pairs from clean extractions. Verify actual versions, isolated cleanup and no compiled downloads. Compare measured minutes to the resource estimate when the PR runs. Do not change #172 or weaken its checks.

## 4. Publish only after approval

- [x] 4.1 Add the single SR3 workflow case. Demonstrate that an unprotected writer fails. Check effective permissions across the release workflow and called jobs, including absent OIDC and signing grants, the required `release` environment and dependence on successful CI.
- [x] 4.2 Implement D4 and C2. Check the 21 CI cases and lint the workflow. Write `docs/releases.md` with owner settings, A2 snapshot inspection, the two approved hashes, no stable before part 7, separate rehearsal approval, SR4 and SR6-SR10 commands and private-draft recovery. Check lookup failures abort before writes. Do not change settings or publish.

## 5. Install and switch versions

- [x] 5.1 Extend PK28 before changing fixtures. Replace the same-image recopy with two folders and local tags. Use a labelled child image as the second identity. Require that the running identity changes and both tags, `.env`, private files, mail, HTTPS choices, incident and retained delivery survive. Show the old fixture cannot meet the identity assertion.
- [x] 5.2 Update the main README and bundle guide for D5, including CLI version, login, verification on another computer, private same-CPU image transfer, plugin drain, stopped backup, transfer of `.env` and matching restore. Run the four receive cases, both PK29 refusals, PC4 and mail and HTTPS replacement coverage. Check sign-in and delivery after switching. The full restore drill stays in change 4.

## Workflow follow-up

- Round 2 is complete, the reviewer confirmed the text edits, and the owner approved the build on 2026-12-26. Settings, the merge and every publication each need their own approval.
- Before any publication list both automatic archive formats for the exact SHA. Stop if A2 fails. Verify the owner settings and the run summary. Use fresh dispatches, never rerun an older publisher.
- On a separately approved public release verify membership and sums, reject altered copies and an automatic snapshot, then install from the public download on both CPUs. Record the actual result. For interruption or lost reply inspect the release and tag, never induce a public collision.
