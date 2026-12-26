# Tasks

## Test map

The second design review approved the plan, and the owner approved the build on 2026-12-26. Red marks baseline failures to demonstrate or cite. The reviewer's successful trial is not the implementation proof.

`P = tool/packaging`, `T = P/test`, `F = correlia_flutter`, `G = tool/test/ci_workflow_test.dart`, `D = correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| linux-image → Build without anonymous files on overlayfs | BK1 Export the native folder | T/systemd_install.py | 1. Export.test_01_export_tree on Debian 12 | green |
| Same | BK2 Build the Compose image | P/check.py | 2. Compose build, check_image and read-only CLI verify on Debian 12 | green |
| operator-console → Identify the console without a development warning | BK3 Open a signed-in list | F/test/console_shell_test.dart | 3–10. identity and sign-out fit, 1280, 760, 390 at 1× and 320 at 2×, each light and dark | green |
| Same | BK3 Open a signed-in list | D | 11. Real Flutter app uses localhost after an API retry and clears a live alert | green |
| Same | BK4 Read the packaged descriptions | T/native_image.py | 12. NativeImage.test_native_runtime_serves_built_console, served HTML and manifest | green |
| Runner selection | Both Docker pairs | G | 13. evaluation checks run on both supported pairs after the same source | green |
| Jammy compatibility | WebSocket frame lengths on Python 3.10 | tool/evaluation/test/https_access_test.dart | 14. remote_https_only with the corrected network probe | green |

### Count and size

14 targeted cases: two real builds, eleven existing cases with changed expectations and one HTTPS case with a changed probe. No new test bodies. Count a before/after pair or repeated CPU run once. Exclude unchanged CI checks. Four visual comparisons and four guide observations are separate. No test reads prose.

Seven tasks in three groups. Two existing capabilities, two delta files, no new capability. Estimate additions plus deletions: 35 lines of Dockerfile and CI setup, 30 console, 25 tests, 40 guides, zero generated, 300 planning, 40 evidence and 30 merged specs. About 500 lines, under 50 KB, roughly 16,000 review tokens including instructions. Stop and report at 50% growth, over 15 tasks or over 1,000 hand-written lines.

## 1. Prove and fix the shared build

- [x] 1.1 [evidence] Cite the 2026-12-26 release check `correlia-0.1.0-release-check.md`, section "The build failure", and the build table under "Does the fix work?" in `correlia-older-kernels-plan-review-1.md`. Both are in Mastermind's `projects` folder. Record the baseline commit, archive hash and both Debian 12 failures on Linux 6.1.0-59 overlayfs at `O_TMPFILE`, errno 95. Do not rebuild the baseline → evidence/before.md
- [x] 1.2 [evidence] Implement D1 and C1. On a disposable Debian 12 x64 guest with a Linux 6.1 kernel and Docker overlayfs, install `binutils` for `readelf` before Export. Run cases 1 and 2 from the same fresh extraction with D1 applied. Record source revision, exact patch or archive hash, kernel, driver, Engine, Buildx, Compose, commands and both results. Show the changed step ran, check native modes, both pins, empty lock and checksums, and verify read-only as 10001. Mark BK1 and BK2 green only on success. Repeat 1.2 only if the Dockerfile, the installer or the plugin inputs change afterward → evidence/after.md
- [x] 1.3 Verify A1 against the runner list and Jammy package index. Change case 13 first. Implement D2 in `ci.yml`, `packaging-verify.yml` and `tool/evaluation/install-ci-docker.sh`. Pass `'big'` to both frame length conversions in `tool/evaluation/test/network_probe.py:160,166`. Add the four failure days, retirement date and return deadline from D2 to the runner table in `P/README.md`. Name the new runner and the native folder in its row. Run case 13 and confirm case 14 on hosted Jammy with Python 3.10, in the pull request's run or a `ci.yml` run started by hand on the pushed branch. Tick only after reading the moved job's log: a kernel older than 6.10, `overlayfs` or `overlay2`, both builds run and nothing skipped. Before merge check the kernel and Docker driver log, Jammy export, both 24.04 systemd runs, both Docker pairs and all receipts.

Case 1 uses `python3 tool/packaging/test/systemd_install.py <source> Export` from the checkout, never the service fixture locally. For case 2 set a unique `CORRELIA_IMAGE` and project, run `docker compose build correlia` in the extracted bundle, then `python3 tool/packaging/check.py <image>` and `docker run --rm --read-only --entrypoint /opt/correlia/bin/correlia-plugins <image> verify`. Use fresh names and destinations. Allow local build cache for unchanged inputs only. Never transfer layers between hosts. Run builds one at a time after the gaming check, no privileged containers or host changes. Clean only this run's resources.

## 2. Correct the console

- [x] 2.1 Extend the existing fit cases to check for a visible caption and connection status without the label. Change the obsolete positive expectation in D:212 after Live appears. Check both served descriptions in case 12. Observe the failures on the old console, then implement D3 and run cases 3 to 12. Keep sign-out and live-update assertions. Mark BK3 and BK4 green when they pass.
- [x] 2.2 Compare the built signed-in production header with `065f0e7b` in light mode at 1280 and 390 px with normal text and 320 px with 2× text. Repeat 320 px at 2× in dark mode. Fewer lines at 320 px are expected if removing the label frees enough space. Use the same data and viewport, reference left and built right. Give the owner and reviewer all four comparisons before a walk or PR. Apply the design's difference rule.

## 3. Correct the instructions and record the result

- [ ] 3.1 Apply the four guide corrections in `docs/systemd.md`. Require both Debian 12 builds before every release in the general publication steps of `docs/releases.md` per D2. Say how to download the packed files from the waiting run and that both builds must finish within their one day. Match the operator commands to the release report and the health indicators. On the next release check observe Docker access, fresh database login, nginx after reboot and all three addresses without assuming order. No local service installation.
- [ ] 3.2 Recount the diff, validate the change strictly and report any gap. Leave merge and the fresh release run to their separate approvals.
