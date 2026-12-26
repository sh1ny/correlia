# Tasks

Read `AGENTS.md`, "Dart and Flutter code", before editing Dart. Skills: `dart-use-pattern-matching`, `dart-write-documentation`, `dart-run-static-analysis` and `dart-add-unit-test`. Run the gaming check before each heavy local step. Never run `flutter` or `dart pub cache` experiments against the shared `~/.pub-cache` or the shared Flutter install.

Change only `.github/workflows/ci.yml`, `tool/test/ci_workflow_test.dart` and this change's own files. The temporary workflow of task 1.1 is the one exception. If anything else must change, stop and ask the coordinator.

## Test map

The change has no spec scenarios (`skip_specs: true`). This row is the contract test it updates.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Design D1 | The shared step runs both commands before the checks and tests | `tool/test/ci_workflow_test.dart` | `each test job uses the pinned setup and verifies its runner` | green |

## 1. Check the cause and the fix on GitHub

- [x] 1.1 [evidence] Verify A1 with a temporary workflow and record the result → evidence/preload-folder.md
  - Add `.github/workflows/temporary-preload-check.yml`. It runs on a push to `bugfix/flutter-packages-before-tests`, on `ubuntu-24.04`, with `contents: read`, a short job limit, and the same `env` value, checkout step and mise step as `ci.yml`. Print the mise step's `cache-hit` output.
  - In one Bash step, count and list the archives in `"$(mise where flutter)/.pub-preload-cache"`, or print that the folder is absent, at three points: before any Flutter command, after `mise exec -- flutter --version`, and after `mise exec -- flutter pub get --enforce-lockfile`. Put `time` on the last command.
  - Commit the workflow alone, with no `Specwright-Task` trailer. Ask the coordinator before the push. Read the run as `KintsugiBot`.
  - Verify: the log says that the mise cache was restored, the folder exists at the first two points, and it is absent at the third.
  - If the cache was not restored, the run does not settle A1. Run it again, so that it restores the copy the first run saved.
  - **If the cache was restored and the folder is already gone before Flutter runs, stop.** The cause of the CI failures is then in doubt. Tell the coordinator and do not start group 2. Stop in the same way if the folder is gone at the second point or still there at the third.
  - Record the run link, the commit, the three listings, the `cache-hit` value and the time of the added command. Delete the temporary workflow in this group's commit.

## 2. Prepare the packages in the shared step

- [x] 2.1 In `tool/test/ci_workflow_test.dart`, make the `flutter` lookup in the test of the test map expect both commands, one per line, in the order of D1. Leave the order checks as they are. Verify: `mise exec -- dart test test/ci_workflow_test.dart` in `tool/` fails in this test only, because no step runs exactly those two lines.
- [x] 2.2 In `.github/workflows/ci.yml`, add the second command to the `&flutter` step as D1 says. Extend the comment above the step with C1. Verify: the whole `ci_workflow_test.dart` passes. Turn the test map row green.
- [x] 2.3 Run `mise run check`. Verify: it passes, and `git diff --name-only origin/main...HEAD` plus the uncommitted files show only the two files and this change's folder.

## 3. Look at the cost

- [x] 3.1 [evidence] Record how much time the added command costs in each job → evidence/setup-time.md
  - Ask the coordinator before the push, then start `ci.yml` on the change branch with `workflow_dispatch`. When all eight test runners have passed "Prepare the Flutter SDK", cancel this run. The pull request runs the whole workflow later.
  - From the log timestamps, record the time of the added command for each runner. Put the step's whole time next to the same step in the `main` run at the branch's base commit.
  - Verify: the file has eight rows and both run links. Every runner completed the step. Report the largest added time to the coordinator.

## Workflow follow-up

- **Temporary files.** Before the code review, confirm that `.github/workflows/temporary-preload-check.yml` is gone and that `ci.yml` has no temporary logging.
- **Pre-ship review.** Astra reviews on medium effort, at most three rounds before the pull request. The repository's cap is four, so stop earlier. From round 2 it checks only the fixes. Use `--route omp`. Set `review.models.omp: openai-codex/gpt-6.3-astra` and `review.thinking.omp: medium` in the working copy of `openspec/specwright.yaml` for the run, and never commit them. A Claude model is never the reviewer of record.
- **Review rules in the prompt.** Specwright 0.39.1 ignores `--prompt-file` for a pre-ship review (sh1ny/specwright#392). Put the rules of the coordinator's `review-scope.md` and this change's scope in a file and pass it through `review.routes.omp.args` as `--append-system-prompt=<file>`, also uncommitted. Before accepting round 1, read the captured prompt or process arguments and confirm the rules are there. If they are missing, the round does not count.
- If a blocker is left after round 3, stop and ask the coordinator.
- **Pull request.** Open it only with the coordinator's agreement. Give the results of tasks 1.1 and 3.1 in its description. Do not present a green run as proof of the fix, because the failure is rare.
- **`feat/signed-source-releases`.** It edits both files in other places, and either change can merge first. If it merged first, merge `origin/main` into this branch and run `ci_workflow_test.dart` again.
- **Merge.** `pr.merge` is `agent` in this repository, so a Specwright pull request watch would merge by itself. Start no watch. The merge is the owner's.
- Archive the change on its branch before the merge.
