# Tasks

Read `AGENTS.md`, "Testing" and "Dart and Flutter code", before writing Dart. Skills: `dart-use-pattern-matching`, `dart-write-documentation`, `dart-run-static-analysis` and `dart-add-unit-test`. Run the test file from `tool/` with `mise exec -- dart test test/dead_letters_test.dart -r expanded`. It needs no database and no Docker. `experiment.md` holds the test in full, today's results and the edits that break the fix.

## Test map

All tests are in `tool/test/dead_letters_test.dart`. "Green" rows pass on today's script. Task 1.3 shows that they fail when the behaviour is broken.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| evaluation-packaging → Say how a maintenance run ended | PK35 | `tool/test/dead_letters_test.dart` | `a dropped sign-out warns after a refused viewer`, `a dropped sign-out warns after an empty replay`, `a dropped sign-out warns after a completed replay` | red |
| evaluation-packaging → Say how a maintenance run ended | PK36 | `tool/test/dead_letters_test.dart` | `a refused sign-out warns after a completed replay` | green |
| evaluation-packaging → Say how a maintenance run ended | PK37 | `tool/test/dead_letters_test.dart` | `Ctrl-D at the code prompt ends with a short message` | red |
| evaluation-packaging → End an interrupted maintenance run | PK38 | `tool/test/dead_letters_test.dart` | `an interrupted sign-out warns after a refused viewer`, `an interrupted sign-out warns after a completed replay` | red |
| evaluation-packaging → End an interrupted maintenance run | PK39, sign-out confirmed | `tool/test/dead_letters_test.dart` | `an interrupted replay signs out` | green |
| evaluation-packaging → End an interrupted maintenance run | PK39, sign-out not confirmed | `tool/test/dead_letters_test.dart` | `an interrupted replay warns when the sign-out is dropped` | red |

## 1. The script and its tests

- [x] 1.1 Add `tool/test/dead_letters_test.dart` from `experiment.md`. Write C3 in the doc comment of `_redirect`: the script has no setting for its address, so the tests redirect its connections. Verify: on the unchanged script, seven tests fail as the first table of `experiment.md` says, and `a refused sign-out ...` and `an interrupted replay signs out` pass.
- [x] 1.2 In `tool/evaluation/bundle/dead-letters`, make the two edits of design D5 and nothing else. Verify: all nine tests pass, and `git diff` shows about ten changed lines in the script.
- [x] 1.3 [evidence] Repeat the broken variants in the second table of `experiment.md` and the run without the interrupt, undoing each edit before the next. Record for each which tests failed, plus the output of 1.1 and 1.2 → evidence/broken-variants.md
- [x] 1.4 Check C1 and C2 at their destinations. C1 is in "Say how a maintenance run ended" and C2 is in "End an interrupted maintenance run", both in this change's `specs/evaluation-packaging/spec.md`. Verify: both texts are there and match the script, and `mise exec -- openspec validate fix-dead-letters-sign-out --strict` passes.

## 2. The three outdated lines

- [x] 2.1 In `docs/ingest-pipeline.md:532-533`, change the sentence to "No message includes the ID of the person who acted, note text or request key." In `openspec/strategy.md:129`, add the sentence from design D3 to the end of the Reason cell of R23 and leave its Choice cell alone. Verify by reading the diff. Add no test that reads either page.
- [x] 2.2 In `openspec/specs/dead-letter-operations/spec.md:4`, change "Let an authorized machine inspect" to "Let a signed-in operator or admin inspect" (design D4). Verify: `mise exec -- openspec validate dead-letter-operations --type spec --strict` passes.
- [x] 2.3 Check the whole change. The full `mise run check` did not run on this computer, because the owner was using it. It runs in the CI job "Check gate" on the pull request (`.github/workflows/ci.yml`), which must pass on the final commit. These parts passed here on 2026-12-24: `openspec validate --all --strict`, the format check and `dart analyze --fatal-infos` on the new test file, `tool/test/dead_letters_test.dart`, and the five test files that read `docs/ingest-pipeline.md`. `git status` lists only the files that the proposal's Impact table names and this change folder.

## Workflow follow-up

- **Shared computer.** Before `mise run check` or another heavy run, run `powershell.exe -NoProfile -File 'F:\Dev\Orca\Workspace\Mastermind\tools\gaming-check.ps1'`. Exit code 1 means the owner is gaming: do light work and check again every 15 to 20 minutes. Check too that no other worker has a heavy suite running.
- **Scope.** If the script needs more than design D5, or a test needs an option in the script, stop and ask the coordinator. Leave other outdated mentions alone and name them in the report.
- **Pre-ship review.** Astra reviews with `--route omp` and model `openai-codex/gpt-6.3-astra`, at most three rounds before the pull request opens. The repository's cap is four, so stop earlier. `openspec/specwright.yaml` does not name the model: set `review.models.omp` in the working copy for the run, restore the file afterwards and never commit it. A Claude model is never the reviewer of record.
- **Review rules in the prompt.** Specwright 0.39.1 silently ignores `--prompt-file` for a pre-ship review (sh1ny/specwright#392). Write the parts that apply of the coordinator's `review-scope.md`, `simplest-first.md`, `test-inputs.md` and `windows-ci-tests.md` to a file, with this change's scope, its "defend against" list and its "not in this change" list (proposal S2 and S3). Pass it with `review.routes.omp.args: ["--append-system-prompt=<absolute path>"]`, also uncommitted. The planner checked on 2026-12-24 that Specwright passes this argument on and that `omp` puts the file's text in the system prompt.
- **Check what was sent.** Put a small wrapper named `omp` first on `PATH` that saves its arguments, the rules file and the prompt file, then starts the real `omp`. Before round 1 counts, confirm that the saved arguments name the rules file and that the file has every part listed above. If anything is missing, the round does not count.
- If a blocker is left after round 3, stop and ask the coordinator.
- **Pull request.** Push and open it only with the coordinator's agreement.
- **CI proof.** On the final commit, find the nine tests by name in the CI log of the job "Check gate" and confirm that each one ran and passed. Give the names and the run link in the report.
- **Merge.** `pr.merge` is `agent` in this repository, so a Specwright pull request watch would merge by itself. Start no watch before the coordinator passes on the owner's merge OK.
- Archive the change on its branch before the merge.
