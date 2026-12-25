# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| source-releases: One reviewed source distribution | SR1 Prepare an identifiable archive | `tool/packaging/test/source.py` | `test_versioned_tree_and_sum`, `test_export_omits_skills` | red |
| source-releases: One reviewed source distribution | SR2 Refuse invalid inputs | `tool/packaging/test/source.py` | `test_bad_version`, `test_missing_changes`, `test_missing_input`, `test_private_or_compiled_input` | red |
| source-releases: Approve the checked bytes | SR3 Approve one run | `tool/test/release_workflow_test.dart` | `approval binds both subjects`, `only publisher can sign or write` | red |
| source-releases: Approve the checked bytes | SR4 Reject stale or ineligible work | `tool/test/release_workflow_test.dart` | `dispatch identity`, `latest main attempt`, `approval history`, `head moved while waiting` | red |
| source-releases: Approve the checked bytes | SR5 Reject an incomplete or substituted candidate | `tool/test/release_workflow_test.dart` | `missing native proof`, `substituted pair` | red |
| source-releases: Publish a complete version once | SR6 Publish a release or rehearsal | `tool/test/release_workflow_test.dart` | `complete RC publishes once`, `stable blocked before systemd` | red |
| source-releases: Publish a complete version once | SR7 Fail before publication | `tool/test/release_workflow_test.dart` | `interrupted upload and fresh draft`, `incomplete asset set` | red |
| source-releases: Publish a complete version once | SR8 Refuse collisions and uncertain outcomes | `tool/test/release_workflow_test.dart` | `tag draft or release collision`, `lost publish response` | red |
| source-releases: Verify before extraction | SR9 Verify both downloads | `tool/test/release_workflow_test.dart` | `verify exact release and signer` | red |
| source-releases: Verify before extraction | SR10 Refuse a different download | `tool/test/release_workflow_test.dart` | `reject wrong member signer or hash` | red |
| evaluation-packaging: Standalone evaluation bundle | PK1 Start the shipped bundle in an empty folder | `tool/evaluation/test/lifecycle_test.dart` | `clean_folder_starts_built_image_and_reads_initialized_schema` | red |
| evaluation-packaging: Standalone evaluation bundle | PK2 Start without loading the local image | `tool/evaluation/test/bundle_test.dart` | `missing_image_requires_local_build` | red |
| evaluation-packaging: Standalone evaluation bundle | PC1 Old Docker daemon | `tool/evaluation/test/bundle_test.dart` | `setup_requires_supported_daemon` | green |
| evaluation-packaging: Standalone evaluation bundle | SR11 Enforce the tested inputs | `tool/packaging/test/image_inputs.py` | `test_sdk_digest`, `test_locked_dependency`, `test_plugin_pin` | red |
| evaluation-packaging: Keep the install identity stable | PK28 Replacing bundle artifacts preserves an existing installation | `tool/evaluation/test/receive_test.dart` | `real_alertmanager_delivers_incident_and_nats_output_and_restart` | red |
| evaluation-packaging: Keep the install identity stable | PK29 Existing data cannot silently acquire new credentials | `tool/evaluation/test/credentials_test.dart` | `existing_project_volume_blocks_new_credentials (postgres-data)`, `existing_project_volume_blocks_new_credentials (nats-data)` | green |
| evaluation-packaging: Keep the install identity stable | PC4 Evaluation stays separate | `tool/evaluation/test/lifecycle_test.dart` | `fixed_project_selects_the_same_volumes_outside_the_checkout` | green |
| evaluation-packaging: Keep the install identity stable | SR12 Go back after a failed update | `tool/evaluation/test/receive_test.dart` | `restore_matching_version_and_stopped_data` | red |
| workspace-tooling: Native Linux image proof | LI9 Prove sign-in and delivery on both CPUs | `tool/packaging/test/native_image.py` | `test_mailed_code_and_delivery_on_native_cpu`, `test_published_pins_match_staged_lock` | red |
| workspace-tooling: Native Linux image proof | LI10 An incomplete proof blocks the gate | `tool/test/ci_workflow_test.dart` | `native image jobs are required for Linux verification` | green |
| workspace-tooling: Native Linux image proof | SR13 Share source only | `tool/test/ci_workflow_test.dart` | `only the source pair crosses jobs` | red |
| workspace-tooling: Native Linux image proof | SR14 Detect different inputs or outputs | `tool/test/ci_workflow_test.dart` | `wrong source or lock blocks verification` | red |

Proposed checklist for the coordinator's review. **Do not apply** until the FULL review gate and separate owner build approval. Red is a plan, not a claim that tests ran. Green denotes unchanged behavior with existing coverage. Recheck those cases. A job that fails before its assertion is not evidence of red.

### Count and test boundaries

Count one registered test once, not once per runner, retry or assertion. Expand the two credential volumes and two busy ports. Table entries with several names count each name. The 22 scenarios map to 38 named cases: 28 new and ten existing (including both credential cases). The other 80 existing cases stay as regression coverage. Keep the 16 image tests, 13 native tests, 42 bundle tests and 19 CI tests. Rename or adapt stale assertions in place. Do not retain duplicate build tests.

| File under `tool/` | Existing | Added | Total | What changes |
|---|---:|---:|---:|---|
| `packaging/test/source.py` | 0 | 6 | 6 | Real archive with fixture metadata, missing, empty, unsafe and extra inputs, executable modes and notices |
| `packaging/test/image_inputs.py` | 16 | 3 | 19 | Native stage and saved image instead of candidate, three pin failures, canaries through context, history and layers |
| `packaging/test/native_image.py` | 13 | 0 | 13 | Same native runtime and bad evidence cases against extracted product |
| `evaluation/test/bundle_test.dart` | 3 | 0 | 3 | Replace load instructions, check missing image, old and unknown Engine, clean modes and canaries |
| `evaluation/test/credentials_test.dart` | 9 | 0 | 9 | Both volume refusals and private file behavior |
| `evaluation/test/https_access_test.dart` | 9 | 0 | 9 | Keep both nginx forms and browser behavior |
| `evaluation/test/lifecycle_test.dart` | 10 | 0 | 10 | Fresh built start, fixed project, schema and manual restart |
| `evaluation/test/network_test.dart` | 6 | 0 | 6 | Include collisions at 18080 and 18082 |
| `evaluation/test/receive_test.dart` | 4 | 1 | 5 | Replace same-image recopy with different version roots, add matching restore |
| `evaluation/test/upgrade_test.dart` | 1 | 0 | 1 | Signed-in maintenance still uses shipped command |
| `test/ci_workflow_test.dart` | 19 | 2 | 21 | Update existing receipt and runner tests, add transfer and digest refusal |
| `test/release_workflow_test.dart` | 0 | 16 | 16 | Eight eligibility, six promotion, two verification cases |
| **Total** | **90** | **28** | **118** | Repeated native and Engine executions do not increase the count. |

Use shipped commands, executable workflow steps, real tar and Docker inputs, and fixtures created by tests. Never read or match human prose. Supply temporary changelog and notice fixtures to the archive tests. Drive the workflow's actual shell with a recording `gh` fixture and local JSON responses as in `tool/test/ci_workflow_test.dart:109-121`. Verify arguments, state transitions and absence of writes on refusal, not shell text. Fixture calls do not prove GitHub signing. The live checks below need real approved assets. Use readiness, process exit, receipt and delivery events, never sleeps or performance gates. No privileged containers. Use isolated projects, ports, new local tags, disposable secrets and only their own volumes. Clean up after exit. Never use a developer's existing stack or delete unrelated Docker objects.

### Size before build approval

14 tasks, five groups, one new and two modified specs. Count hand-written additions and deletions, including removed candidate logic, fixtures, CI YAML and operator instructions. Estimates in changed lines:

| Group | Code and config | Tests including fixtures | Docs and notices | Total |
|---|---:|---:|---:|---:|
| 1. Source | 124 | 111 | 70 | 305 |
| 2. Docker | 325 | 170 | 70 | 565 |
| 3. CI | 202 | 163 | 21 | 386 |
| 4. Release | 195 | 372 | 78 | 645 |
| 5. Switch | 10 | 123 | 94 | 227 |
| Total | 856 | 939 | 333 | 2,128 |

Test allowance: six archive cases with shared fixture (111), three pin failures plus migrated image and bundle probes (170), two new gate cases and existing gate/native harness changes (163), 16 release cases with one recording CLI fixture (372), update and stopped restore with shared setup (123). No generated product lines. Allow about 630 planning lines including roadmap and review record, about 220 kB unified diff including context and about 85,000 review tokens including instructions, relevant specs and source context. Recount before approval and as tests land. Stop for the owner's split decision above 20 tasks, eight groups, three new specs, about 2,700 hand-written lines, 1 MB, 250,000 review tokens or 50% growth. Split the local build and CI cutover from publication first.

## 1. Prepare the source distribution

- [ ] 1.1 Record C3 in ADR 0053 or next free and its architecture index. Check the ADR points to ADRs 0045, 0051 and 0052 and changes only the distribution boundary. Keep the roadmap's two local installs.
- [ ] 1.2 Write the six SR1/SR2 cases. Demonstrate the old output is a saved image or accepts mismatched metadata. Check `git archive` on a fixture with skills in both locations, ignored canaries and a selected forbidden file. Include a dirty tree and existing destination.
- [ ] 1.3 Add VERSION, versioned changes, notices and export exclusions. Adapt `tool/evaluation/build.sh` to D1, update the maintainer command and its guide. Verify all six cases against the staged archive, not the checkout. List both outputs and confirm exactly one checksum entry and no bundled dependency implementation.

## 2. Build the image locally

- [ ] 2.1 Verify A1 before committing to the toolchain: on isolated native builders check the pinned Flutter checkout, engine downloads, `flutter precache --web`, Dart hooks, Go sums and cross-target plugin digests. Record cold resources and compare lock bytes. Stop on unsupported arm64, mismatched pins or insufficient runner space. Add failing SR11 and PK1/PK2 cases and adapt the two real build tests in `image_inputs.py` plus the bundle canary case. Prove a wrong input cannot retag the previous image.
- [ ] 2.2 Implement D2's single Dockerfile, locks, reduced stage assembly, Compose context, setup hint and fixture paths. Remove the obsolete plugin Dockerfile and candidate tasks. Update `tool/packaging/README.md`, the bundle install steps and `docs/sign-in.md`. From a clean extraction run the one build command, setup, demo mail and start. Check PK1, PK2, PC1, SR11 and the native runtime tests. Test digest failures with small corrupted inputs, not three cold builds.
- [ ] 2.3 Verify A2 first with a tiny local saved image and staged export on each pair. Adapt `image.sh` and `check.py` to inspect the Compose result. Keep the single CPU manifest, ELF, version, private ownership, changed library and deleted-layer checks. Run all 19 input tests and three bundle tests, including private checkout and runtime canaries. Document the inspection command and measured cold cost on both CPUs.

## 3. Remove compiled CI downloads

- [ ] 3.1 Write SR13/SR14 and update the five existing evaluation/native gate and dependency cases for independent results on the shared runner. Execute the real gate with each receipt missing, cancelled, skipped and failed, a different archive and unequal locks. Show current transfer fails source-only expectations. Preserve LI10.
- [ ] 3.2 Implement D3 in all four existing workflows and the native harness. Carry C1. Require one source ID and both file digests, native and pair receipts, equal plugin locks and all unrelated gates. Run the 21 CI cases and both sets of 13 native tests for LI9/LI10. Check the approved workflow YAML has no compiled artifact or cache export. Update the maintainer CI instructions.
- [ ] 3.3 Exercise the two Engine pairs with the shipped archive outside Git, including all 42 existing bundle cases. Confirm both checks record actual versions and no prior installation is touched. Use separate native runners for the two CPUs. Record a local cost estimate for comparison with CI after shipping. No wall-clock assertion.

## 4. Gate and publish one release

- [ ] 4.1 Add all 16 release cases before the workflow. For SR3-SR5 exercise wrong repo, event, ref, SHA, attempt, latest main job, reviewer and environment, stale approval, either failed CPU, different lock and a coherent replacement pair. For SR6-SR8 drive RC flags, rejected stable, draft visibility, tag races, overlapping runs, lost responses, interrupted upload, missing or extra assets, bad digest and retry after confirmed deletion. For SR9/SR10 check exact verification arguments and stop on rejection or tampering. Confirm missing enforcement, not a fixture error, causes red.
- [ ] 4.2 Add the read-only manual workflow and summary. Reuse the producer and two native proofs. Bind SHA, VERSION, reviewed changes, run ID and file digests. Verify the eight eligibility cases and check only the environment-gated job can request signing or write access. Document the settings for the owner without applying them.
- [ ] 4.3 Implement C2 and D4 with pinned actions and `gh`, one draft ID and no tag push. Verify the six promotion and two verification cases, then run all 16 with no GitHub mutations. Write `docs/releases.md` with the owner checklist, A3 automatic snapshot check before publication, post-publication CLI checks, failed-draft recovery and part 7 restriction. Check the failure transcript contains neither credentials nor a second publish request.

## 5. Install, switch and restore

- [ ] 5.1 Extend PK28 and add SR12. Use two versioned source fixtures with a real change in built identity, keep both local tags, and force a failed switch after a durable data change. Demonstrate that copying the old bundle over itself cannot prove either case. Check stopped-volume and hidden-file restoration in an isolated project, not the milestone disaster drill.
- [ ] 5.2 Carry C4. Update the main README and bundle guide for D5, including verification before extraction, space, persisted choices, plugin drain, physical backup of the whole version root, failed-update recovery and limits. Run the five receive cases, PK29 on each volume and PC4, plus mail and HTTPS replacement coverage. Verify sign-in, retained output, the incident and a new delivery after switching, the old state after restore, and both tags and settings after each. Check the shipped recovery commands on disposable data only.

## Workflow follow-up

- Coordinator runs the design review. The owner decides whether to build, including D1, D2 and D4. Before merge compare the new Actions downloads and minutes with the estimate. No release or GitHub setting change is part of these tasks.
- Before any publication verify A3 by listing both GitHub automatic archive formats for the exact SHA. Stop if either includes the skill trees. The owner enables and confirms the release settings, reviews the candidate SHA, version and both hashes and approves a single run. Part 7 must land before stable. No retrofits.
- On a separately approved public run, check the tag and both assets with GitHub CLI, reject changed bytes, another ref and an automatic snapshot, then install from the public download on each native CPU. Record actual results in the release record. Never use a publication to make an implementation test pass.
