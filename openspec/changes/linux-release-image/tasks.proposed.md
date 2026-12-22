# Proposed tasks for independent review

The coordinator runs the FULL design review with Opus 5.6, at most two rounds. Round 1 returned REVISE. After a passing verdict, reconcile these tasks with the findings and use the Specwright tasks step to write `tasks.md`. Remove this draft in that same change. The owner has not authorized a build.

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| linux-image: Complete native runtime | LI1 Run the matching binaries | `tool/packaging/test/native_image.py` | `native_runtime_serves_built_console` | red |
| linux-image: Complete native runtime | LI2 Check the built CPU types | `tool/packaging/test/image_inputs.py` | `built_elf_machines_match_targets` | red |
| linux-image: Complete native runtime | LI3 Exclude local secrets | `tool/packaging/test/image_inputs.py` | `canaries_absent_from_context_and_layers` | red |
| linux-image: One installed plugin identity | LI4 Match both platform pins | `tool/packaging/test/native_image.py` | `published_pins_match_staged_lock` | red |
| linux-image: One installed plugin identity | LI5 Detect a changed executable | `tool/packaging/test/image_inputs.py` | `verify_rejects_changed_installed_file` | red |
| linux-image: Restricted server execution | LI6 Deliver under the restricted user | `tool/packaging/test/native_image.py` | `restricted_plugin_delivers_event_and_incident` | red |
| linux-image: Restricted server execution | LI8 Wrong private owner | `tool/packaging/test/native_image.py` | `foreign_key_blocks_start_without_disclosure` | red |
| workspace-tooling: Native Linux image proof | LI9 Prove sign-in and delivery on both CPUs | `tool/packaging/test/native_image.py` | `mailed_code_and_delivery_on_native_cpu` | red |
| workspace-tooling: Native Linux image proof | LI10 An incomplete proof blocks the gate | `tool/test/ci_workflow_test.dart` | `native image jobs are required for Linux verification` | red |

## 1. Stage the build inputs

- [ ] 1.1 Verify A1 and A2 first. Cross-build both CLI bundles on pinned x64 tools. Inspect the library layout and collisions. In a disposable run on `ubuntu-24.04-arm`, confirm the native host, Buildx and service images. Start the packaged server there without emulation against an isolated database and create an actual Argon2id sign-in challenge. Record only the CPU and outcome. Stop if unavailable or unsuccessful. Do not start the remaining work based on an emulator.
- [ ] 1.2 Add the LI2 file CPU check and LI3 private canaries. Run against incomplete staging and confirm the missing outputs fail the checks. Use only shipped inputs and self-contained fixtures.
- [ ] 1.3 Add the mise candidate task and allowlisted staging under `tool/packaging/`. Build one local-resource console, both CLI bundles and Go targets. Use pinned index digests. Run LI2 and the staging part of LI3. Record C1 in the complete runtime requirement. Document the local candidate command and its limits beside the build.

## 2. Install one version for both CPUs

- [ ] 2.1 Write LI4 tree checks and LI5 against a disposable install. Demonstrate rejection of a missing platform, unequal lock bytes and tampering that leaves the lock unchanged.
- [ ] 2.2 Install both static outputs using the x64 CLI, the plugin VERSION file and one install call under trusted parents. Preserve owner-only modes in the transfer. Recompute both hashes independently. Run the LI4 tree checks and LI5 and verify that the latter reports the mismatch without digest values.
- [ ] 2.3 Supply the format 3 workload fixture for C2. Check that the selected version matches the embedded plugin version, no flat file is present and both native contexts receive the identical tree. Document when changing plugin bytes requires a new version. The stored-map assertion runs in group 4.

## 3. Build the restricted runtime

- [ ] 3.1 Add the LI1 runtime inventory and LI3 layer checks. Prove the checks detect a missing library, an absent migration and a canary deleted by a later layer. Include the C3 restrictions in the launch fixture.
- [ ] 3.2 Build a native child from staging with the image user, complete runtime and trusted plugin path. Check layers, history, effective IDs, capabilities, no-new-privileges, read-only mounts and the private `/tmp` tmpfs. Run LI3 and the inventory part of LI1. Describe the private mounts. LI6 proves the plugin can use scratch.

## 4. Exercise the packaged server

- [ ] 4.1 Add failing cases for LI6, LI8 and LI9 and the remaining LI1 and LI4 assertions. Use private fixtures and event barriers. Confirm a ready-only result, unrelated stream record or empty mailbox cannot satisfy the proof. Check the negative key case on a fresh isolated database.
- [ ] 4.2 Run the candidate in the evaluation check's private namespace with fresh PostgreSQL 16, JetStream and a private mailbox. Use the existing stream helper. Verify migration, built assets, the full stored checksum map and the wrong-owner error with no key disclosure. Run LI1, LI4 and LI8. Wait for actual exits before removing resources.
- [ ] 4.3 Complete the real admin claim, wrong and correct ordinary code attempts, Argon2id check and signed-in person read. Submit a credentialed alert. Confirm the plugin UID and matching retained event and incident. Run LI6 and LI9 on the available native host. Verify no published ports, external connections or private captures in the output. Document the proof and cleanup command.

## 5. Require both native jobs

- [ ] 5.1 Extend `tool/test/ci_workflow_test.dart` for LI10. Add the two jobs to the exact required list and success fixture. Run the existing gate with each native result failed, skipped or cancelled and with its verification output missing. Show that the old gate accepts incomplete native proof.
- [ ] 5.2 Stage the common inputs in `evaluation-build.yml`. Add two read-only native jobs and two `require_job` calls to `ci.yml` for C4. Run `tool/test/ci_workflow_test.dart` and the local native check. In CI require all applicable image scenarios on both native runners and keep both existing Docker checks. Update the CI instructions with both required results. Record actual native results before merge.

## Workflow follow-up

- The coordinator supplies the independent verdict. No implementation starts on the strength of this draft. The owner install and backup check belongs at M10 foundations close.
