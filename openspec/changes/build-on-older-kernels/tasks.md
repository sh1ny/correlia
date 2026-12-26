# Tasks

## Test map

Draft for the coordinator's review. Wait for a passing review and separate owner approval before implementation. Red means a case must fail on the baseline, not that planning ran it.

`P = tool/packaging`, `T = P/test`, `F = correlia_flutter`, `G = tool/test/ci_workflow_test.dart`, `D = correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| linux-image → Build without anonymous files on overlayfs | BK1 Export the native folder | T/systemd_install.py | 1. Export.test_01_export_tree on Debian 12 | red |
| Same | BK2 Build the Compose image | P/check.py | 2. Compose build, check_image and read-only CLI verify on Debian 12 | red |
| operator-console → Identify the console without a development warning | BK3 Open a signed-in list | F/test/console_shell_test.dart | 3–10. identity and sign-out fit, 1280, 760, 390 at 1× and 320 at 2×, each light and dark | red |
| Same | BK3 Open a signed-in list | D | 11. Real Flutter app uses localhost after an API retry and clears a live alert | red |
| Same | BK4 Read the packaged descriptions | T/native_image.py | 12. NativeImage.test_native_runtime_serves_built_console, served HTML and manifest | red |
| Runner selection | Both Docker pairs | G | 13. evaluation checks run on both supported pairs after the same source | red |
| Existing checks | Export ABI, image restrictions, plugin verification and hosted receipts | T/systemd_install.py, T/native_image.py, G | 14. test_02_runtime_abi, 15. test_server_runs_with_every_restriction, 16. test_published_pins_match_installed_lock, 17. native image jobs run the real check on their own CPU, 18. native image jobs are required for Linux verification | existing |

### Count and size

18 targeted cases: two real build checks on an affected host, eleven changes to existing test cases and five unchanged checks. No new test framework or test bodies. Each before/after pair or repeated CPU run counts once. Four visual comparisons and four guide observations are separate. No test reads prose.

Seven tasks in three groups. Two existing capabilities, two delta files, no new capability. Estimate additions plus deletions: 35 lines of Dockerfile and CI setup, 30 console, 20 tests, 35 guides, zero generated, about 300 planning and evidence. About 420 lines, under 45 KB, roughly 15,000 review tokens including instructions. Stop and report at 50% growth, over 15 tasks or over 1,000 hand-written lines.

## 1. Prove and fix the shared build

- [ ] 1.1 [evidence] Before the fix, pack `065f0e7b` with `mise run package:build -- <new-dir> 065f0e7b`. Check the digest and extract outside Git. On a disposable Debian 12 x64 guest with Linux 6.1 and Docker overlayfs, run cases 1 and 2 independently. Require both to reach the installer and fail with `O_TMPFILE` errno 95. Record commit, hash, kernel, storage driver, Engine, Buildx, Compose, commands and first error for each → evidence/before.md
- [ ] 1.2 Implement D1 and C1. Run the same two builds on the same guest from the changed source. Require both to pass and the build log to show the changed install step ran. Check native modes, both pins, the empty lock and checksums, and verify in the read-only image as 10001. Mark BK1 and BK2 green only with these results.
- [ ] 1.3 Verify A1 against the current runner list and Jammy package index. Change case 13 first, then implement D2 in `ci.yml`, `packaging-verify.yml` and `tool/evaluation/install-ci-docker.sh`. Update the runner table in `P/README.md`. Run cases 13, 17 and 18. Before merge check the hosted kernel log, both exports on 24.04, Jammy export, both Docker pairs and all receipts. Do not count a skipped proof.

Case 1 uses `python3 tool/packaging/test/systemd_install.py <source> Export` from the checkout, never the service fixture locally. For case 2 set a unique `CORRELIA_IMAGE` and project, run `docker compose build correlia` in the extracted bundle, then `python3 tool/packaging/check.py <image>` and `docker run --rm --read-only --entrypoint /opt/correlia/bin/correlia-plugins <image> verify`. Use fresh names and destinations. Allow local build cache for unchanged inputs only. Never transfer layers between hosts. Run builds one at a time after the gaming check, no privileged containers or host changes. Clean only this run's resources.

## 2. Correct the console

- [ ] 2.1 Extend the existing fit cases to check for a visible caption and connection status without the label. Change the obsolete positive expectation in D:212 after Live appears. Check both served descriptions in case 12. Observe the failures on the old console, then implement D3 and run cases 3 to 12. Keep sign-out and live-update assertions. Mark BK3 and BK4 green when they pass.
- [ ] 2.2 Compare the built signed-in production header with `065f0e7b` at 1280 px and 320 px with enlarged phone text, each light and dark. Use the same data and viewport, reference left and built right. Give the owner and reviewer the four comparisons before a walk or PR. Apply the design's difference rule.

## 3. Correct the instructions and record the result

- [ ] 3.1 Apply the four guide corrections in `docs/systemd.md` and the named old-kernel check in `docs/releases.md`. Match the operator commands to the release report and the health indicators. On the next release check observe Docker access, fresh database login, nginx after reboot and all three addresses without assuming order. No local service installation.
- [ ] 3.2 [evidence] Pack the implementation commit, verify its digest and repeat cases 1 and 2 on the affected guest with the final source. Record the same fields as 1.1 plus both outcomes and plugin checks. Use hosted CI for cases 14 to 16 and actual systemd runs only. Recount the diff, validate the change strictly and report any gap. Leave merge and the fresh release run to their separate approvals → evidence/after.md
