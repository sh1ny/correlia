# Proposed tasks for independent review

The coordinator runs the FULL design review with Opus 5.6, at most two rounds. No review has run. After an accepted verdict, reconcile these tasks with the findings and use the Specwright tasks step to write `tasks.md`. Remove this draft in that same change. The owner has not authorized a build.

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| linux-image: Complete native runtime | LI1 Run the matching binaries | `tool/packaging/test/native_image.py` | `native_runtime_serves_built_console` | red |
| linux-image: Complete native runtime | LI2 Reject a false platform | `tool/packaging/test/image_inputs.py` | `reject_child_missing_target_and_wrong_elf` | red |
| linux-image: Complete native runtime | LI3 Exclude local secrets | `tool/packaging/test/image_inputs.py` | `canaries_absent_from_context_and_layers` | red |
| linux-image: One installed plugin identity | LI4 Match both platform pins | `tool/packaging/test/native_image.py` | `published_pins_match_staged_lock` | red |
| linux-image: One installed plugin identity | LI5 Detect a changed executable | `tool/packaging/test/image_inputs.py` | `verify_rejects_changed_installed_file` | red |
| linux-image: Restricted server execution | LI6 Deliver under the restricted user | `tool/packaging/test/native_image.py` | `restricted_plugin_delivers_event_and_incident` | red |
| linux-image: Restricted server execution | LI7 Missing scratch cannot pass | `tool/packaging/test/native_image.py` | `unwritable_tmp_rejects_candidate` | red |
| linux-image: Restricted server execution | LI8 Wrong private owner | `tool/packaging/test/native_image.py` | `foreign_key_blocks_start_without_disclosure` | red |
| workspace-tooling: Native Linux image proof | LI9 Prove sign-in and delivery on both CPUs | `tool/packaging/test/native_image.py` | `mailed_code_and_delivery_on_native_cpu` | red |
| workspace-tooling: Native Linux image proof | LI10 An incomplete proof blocks the gate | `tool/packaging/test/native_results.py` | `require_both_matching_native_results` | red |

## 1. Stage the build inputs

- [ ] 1.1 Verify A1 on the pinned x64 toolchain. Build both Dart entry points for both targets in a disposable directory. Inspect machine types, library paths and overlapping files. Stop on a missing asset or conflicting bytes before depending on the layout.
- [ ] 1.2 Add failing LI2 and LI3 input cases. Supply a child manifest, missing target, mislabeled binary and ignored private canaries. Show that each bad fixture is distinguishable from the valid one. Use executable inputs and fixtures only.
- [ ] 1.3 Add the mise candidate task and allowlisted staging under `tool/packaging/`. Build one local-resource console, both CLI bundles and Go targets. Check the actual two-platform indexes and ELF headers. Run LI2 and the staging part of LI3. Record C1 in the complete runtime requirement. Document the local candidate command and its limits beside the build.

## 2. Install one version for both CPUs

- [ ] 2.1 Write LI4 tree checks and LI5 against a disposable install. Demonstrate rejection of a missing platform, unequal lock bytes and tampering that leaves the lock unchanged.
- [ ] 2.2 Install both static outputs using the x64 CLI, the plugin VERSION file and one install call under trusted parents. Preserve owner-only modes in the transfer. Recompute both hashes independently. Run the LI4 tree checks and LI5 and verify that the latter reports the mismatch without digest values.
- [ ] 2.3 Supply the format 3 workload fixture for C2. Check that the selected version matches the embedded plugin version, no flat file is present and both native contexts receive the identical tree. Document when changing plugin bytes requires a new version. The stored-map assertion runs in group 4.

## 3. Build the restricted runtime

- [ ] 3.1 Add the LI1 runtime inventory and LI3 layer checks. Prove the checks detect a missing library, an absent migration, a wrong base CPU and a canary deleted by a later layer. Add LI7 for a root with no writable temporary mount and verify the scratch failure identifies `/tmp`.
- [ ] 3.2 Build a native child from the staged archive with the image user, complete runtime and trusted plugin path. Inspect the built configuration, history, decompressed layers, modes and target. Run LI3 and the inventory part of LI1. Do not copy fixture credentials into an image layer.
- [ ] 3.3 Add the restricted launch settings and scratch probe for C3. Check effective IDs, capabilities, no-new-privileges, mount options and actual write failures. Run LI7 with and without the mount. Describe the required private mounts and why readiness alone does not qualify a build.

## 4. Exercise the packaged server

- [ ] 4.1 Add failing cases for LI6, LI8 and LI9 and the remaining LI1 and LI4 assertions. Use private fixtures and event barriers. Confirm a ready-only result, unrelated stream record or empty mailbox cannot satisfy the proof. Check the negative key case on a fresh isolated database.
- [ ] 4.2 Run the candidate in the evaluation check's private namespace with fresh PostgreSQL 16, JetStream and a private mailbox. Use the existing stream helper. Verify migration, built assets, the full stored checksum map and the wrong-owner error with no key disclosure. Run LI1, LI4 and LI8. Wait for actual exits before removing resources.
- [ ] 4.3 Complete the real admin claim, wrong and correct ordinary code attempts, Argon2id check and signed-in person read. Submit a credentialed alert. Confirm the plugin UID and matching retained event and incident. Run LI6 and LI9 on the available native host. Verify no published ports, external connections or private captures in the output. Document the proof and cleanup command.

## 5. Require both native jobs

- [ ] 5.1 Verify A2 against GitHub's public runner list, Buildx support and both platform descriptors for every dependency. Include a native capability check as the first step of each consumer job. Fail on the wrong host or an unusable image instead of emulating it. Record any target not yet run.
- [ ] 5.2 Write LI10 with one positive pair and failed, missing, skipped, cancelled, stale, duplicate CPU, wrong lock and partial results. Prove the result check rejects every incomplete pair even when the evaluation results succeed. Exercise the executable check, not workflow source text.
- [ ] 5.3 Add the staging and named consumer jobs with read-only permissions and extend `Linux verification` for C4. Run LI10 and a local end-to-end candidate check on the native CPU available. Confirm that existing evaluation builds and both Docker checks remain required. In CI require LI1 through LI9 on their applicable jobs and record the actual native results before merge. Never report a native pass based on an emulator. Update the CI instructions with the two required results.

## Workflow follow-up

- The coordinator supplies the independent verdict. No implementation starts on the strength of this draft. The owner install and backup check belongs at M10 foundations close.
