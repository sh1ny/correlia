# Tasks

Read `AGENTS.md`, "Testing" and "Dart and Flutter code", before writing Dart. Skills: `dart-use-pattern-matching`, `dart-write-documentation`, `dart-run-static-analysis`, `dart-add-unit-test` and `serverpod-testing`. `changes.patch` holds the complete change, and `experiment.md` holds the test command, the edits that break each check and the planner's results.

## Test map

The change has no spec scenarios of its own. These tests prove scenarios that `openspec/specs/call-access/spec.md` already has. All three pass on today's code, because the code is right. Task 1.3 shows that each fails when its check is broken.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| call-access → Exact access list | AC3, wrong kind | `correlia_server/test/db/sign_in_registry_test.dart` | `a call nobody listed does not run, even for an admin` | green |
| call-access → Changes take effect without another sign-in | AC6, prompt end on sign-out | `correlia_server/test/db/feed_watermark_test.dart` | `signing out ends a live list without a timed check` | green |
| call-access → Changes take effect without another sign-in | AC6, prompt end on removal | `correlia_server/test/db/feed_watermark_test.dart` | `removal ends a live list without a timed check` | green |

## 1. The two tests

- [x] 1.1 Apply the part of `changes.patch` for `correlia_server/test/db/sign_in_registry_test.dart` (design D2). Verify: the file's tests pass.
- [x] 1.2 Apply the part for `correlia_server/test/db/feed_watermark_test.dart` (design D1). For C1, check that the comment at the frozen `elapsed` says that a client cannot tell the timed check from the prompt end. Check that each new test clears `activity` before its first entry. Verify: the file's tests pass, `dart analyze --fatal-infos` and the format check are clean, and nothing under `lib/` changed.
- [x] 1.3 [evidence] Repeat both broken variants from `experiment.md`, one at a time, and undo each before the next. Record which tests failed and with what message, and the output of 1.1 and 1.2 → evidence/broken-variants.md

## 2. The text

- [x] 2.1 Apply these parts of `changes.patch`: `tool/evaluation/bundle/README.md` (design D3), `docs/console-feed.md` and `docs/verification/m2-real-feeds/drive.py`. Verify: read every `docker compose` command in the README again. Each one that stops, removes or starts the whole stack names both files or says when to. Add no test that reads the README or a docs page.
- [x] 2.2 Apply the part for `tool/evaluation/bundle/setup` (proposal S3, design D4). Verify: only that line changes, it prints the start command of the README, `bash -n` accepts the script, and no test expects the old line.
- [x] 2.3 Run the e2e test `the lab reads status and alerts as a signed-in person` alone. Verify: it passes.
- [x] 2.4 Check the whole change. Verify: `mise run check` passes, and `git diff --stat main` lists only the six files in the proposal's Impact table and this change folder.

## Workflow follow-up

- **Shared computer.** Before `mise run check` or another heavy run, run `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. Exit code 1 means the owner is gaming: do light work and check again every 15 to 20 minutes. Only one heavy suite runs on this computer at a time. A script that waits for that ignores `mcp-server` processes and prints what it waits for. Open no visible windows and use no privileged containers.
- **Other lanes.** Never touch the branches, workspaces, containers or databases of `local-production-mode` or of the change that shows an email address for who acted.
- **Scope.** If this needs a change in shipped code, a new setting or a test-only option in shipped code, stop and ask the coordinator, with the options and their cost. Leave other outdated text and weak tests alone and name them in the report.
- **Pre-ship review.** Astra reviews with `--route omp` and model `openai-codex/gpt-6.3-astra`, at most three rounds before the pull request. The repository's cap is four, so stop earlier. `openspec/specwright.yaml` does not name the model: set `review.models.omp` in the working copy for the run, restore the file afterwards and never commit it. A Claude model is never the reviewer of record.
- **Review rules in the prompt.** Specwright 0.39.1 silently ignores `--prompt-file` for a pre-ship review (sh1ny/specwright#392). Write a rules file with the parts that apply of `review-scope.md`, `plan-size.md`, `simplest-first.md`, `libraries-first.md`, `test-inputs.md` and `windows-ci-tests.md`, all in `/mnt/f/Dev/Orca/Workspace/Mastermind/rules/`. Add the "defends against" and "not in this change" lists from proposal S2. Pass it with `review.routes.omp.args: ["--append-system-prompt=<absolute path>"]`, also uncommitted.
- **Check what was sent.** Put a small wrapper named `omp` first on `PATH` that saves its arguments, the rules file and the prompt, then starts the real `omp`. Before round 1 counts, confirm that the saved arguments name the rules file and that the file has every part listed above. If anything is missing, the round does not count.
- If a blocker is left after round 3, stop and ask the coordinator.
- **Merge.** `pr.merge` is `agent` in this repository, so a Specwright pull request watch would merge by itself. Start no watch. The merge is the owner's.
- **Second to merge.** The pull request that merges second takes main in first.
- **CI proof.** On the final commit, find the three tests by name in the log of the CI job "Database tests" (`.github/workflows/ci.yml:92-103`) and confirm that each one ran and passed. Fix a red test, never rerun it. Give the names and the run link in the report.
- Archive the change on its branch before the merge.
