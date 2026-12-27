# Tasks

T = `tool/evaluation/test`. "The test" is `built console claims signs in reloads receives a live alert and signs out`.

The design review is recorded in `review.md`. Its flag `CHANGES_APPLIED` must be `yes` before the build starts, and only the reviewer sets it.

**Setup for the runs.** First run the owner's gaming check: `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. Exit 1 means wait. Ports 18080 and 18082, and 443 on `127.0.0.1`, must be free, and no other workspace may run these tests. This PC has no Chrome, so unpack [Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/) in `/tmp/claude-fix-stuck-browser/`. Build the image once under its own tag, then run the test from `tool/`:

```sh
export CORRELIA_IMAGE=correlia:stuck-browser-test
docker compose -f tool/evaluation/bundle/compose.yaml build correlia
cd tool
CHROME_EXECUTABLE=/tmp/claude-fix-stuck-browser/chrome-linux64/chrome \
CORRELIA_EVAL_TEST_BUNDLE=$PWD/evaluation/bundle \
  mise exec -- dart test --concurrency=1 -n 'built console claims' evaluation/test/https_access_test.dart
```

Afterwards remove only that image and that folder. Touch no other container, volume or image, and never prune.

## Test map

The change has no spec scenarios (`skip_specs: true`). The row is the test it changes. "Red" is its state with the forced delay.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Enable HTTPS separately | The status changes while the test clicks "Sign out" | `T/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |

## 1. Fix the test

- [x] 1.1 Do D2, D3 and D4 in `T/https_access_test.dart` and `T/https_browser.mjs`, and write C1 in the doc comment of `click`. In the teardown, the 10-second limit leads to the kill and never throws. Do not add the wait for "Live" yet. Verify with `mise exec -- dart analyze` and by reading that no message can hold the text of a `type` step.
- [x] 1.2 [evidence] Force the hangs, each with a temporary edit that you undo → evidence/forced-hangs.md
  - Wait 150 ms between measuring and clicking in `click`. Verify that the test fails after about two minutes, that the error names `press`, "Sign out" and its path, and that it comes before any teardown error.
  - Type the setup token into a field label that does not exist. Verify that the error names only that label, and that the output holds no 43-character token and no six-digit code.
  - Do the same with a `close` listener that never exits. Verify that the teardown kills the session after 10 seconds.
  - After each run, verify within a few seconds that no helper or Chrome is left: `pgrep -af 'https_browser[.]mjs|claude-fix-stuck-browser/chrom[e]'` prints nothing.
- [x] 1.3 [evidence] Do D1. Verify that the test passes three times with the 150 ms delay. Undo the delay and verify that it passes 15 times in a row. Record each result and duration, and cite the 7 hangs in 19 runs before the fix from issue 183. One hang stops the work: report the step it names → evidence/runs-after.md

## 2. Explain the warning

- [ ] 2.1 Add D5's text to `docs/systemd.md`, `tool/evaluation/bundle/README.md` and `changes/0.1.0.md`. Keep the condition and the capital letters in `Missing Column` and `Missing Index`. The owner's answer about the condition is open. If it changes the text, change D5 and all three files. Leave `VERSION` alone and add no test for the text. Verify that `mise run check` passes and that `git diff --stat main` lists only the five files of the proposal and this folder.

## Workflow follow-up

- Push and open the pull request only with the coordinator's agreement. The owner approves the merge separately, and `pr.merge` is `agent`, so do not start Specwright's watch.
- In the CI logs of both x86-64 packaging jobs, find the test by name and confirm that it passed. If it fails at a step other than "Sign out", GitHub had a second cause. Report it before the release.
- Do not merge before the owner has answered about the condition in D5. Record the answer there.
- Archive the change on this branch before the merge. Pull request 181 merges after it.
