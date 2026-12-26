# Tasks

T = `tool/evaluation/test`. "The bundle" is the `correlia-evaluation` artifact that [design.md](design.md#proof) names, passed as `CORRELIA_EVAL_TEST_BUNDLE`. Run one test from `tool/` with `mise exec -- dart test --concurrency=1 -n '<name>' evaluation/test/https_access_test.dart`.

Before a local run, run the owner's gaming check and see that no other workspace runs these tests. They all use the fixed ports 18080 and 18082, so two runs break each other.

## Test map

The change has no spec scenarios (`skip_specs: true`). The rows are the tests it changes. "Red" is their state on main under the forced condition in [experiments.md](experiments.md).

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Enable HTTPS separately | Another program holds 443, and Correlia starts slowly | `T/https_access_test.dart` | `missing origin site or key never opens a fallback` | green |
| Enable HTTPS separately | Another program holds 443. The shipped files publish 443. | same | `only nginx publishes 443 and follows app replacement` | green |
| Enable HTTPS separately | Another program holds 443 | same | `remote_https_only` | green |
| Enable HTTPS separately | Another program holds 443 | same | `site checks host and peer before pages config RPC stream and hooks`, `two_sender_burst`, `bearer and signed bytes reach intake once`, `refusals preserve retry advice and hide secrets` | green |
| Enable HTTPS separately | nginx in the host network | same | `built console claims signs in reloads receives a live alert and signs out` | green |
| Loopback bindings | No other port answers | `T/network_test.dart` | `separate_peer_cannot_dial_any_listener` | green |

## 1. Move the tests to 8443

- [x] 1.1 On main's test files, with a listener that conflicts with `0.0.0.0:443`, run `only nginx publishes 443 and follows app replacement`. Another program on the planning machine is such a listener. Verify that it fails with `address already in use`.
- [x] 1.2 Do D1 and C1: add the `!override` line to `_Site.place`, and write in its doc comment that the tests must not publish nginx on 443 and why. Change the expected binding in `only nginx publishes 443 and follows app replacement` to 8443. Verify that the test passes under the same condition.
- [x] 1.3 Do D3: add the check of the shipped files to the same test, with typed patterns and no `dynamic`. Verify that it passes, and that it fails when the installation's copy of `compose.https.yaml` says `8443:443` and when it says `443:443/udp`. Undo those edits.
- [x] 1.4 Do D2 and C2 in `T/network_probe.py`: the port argument, `SITE`, the phase that `inspect` leaves out, and in the comment of `peer` why 443 stays closed. Verify with `python3 -m py_compile` and by reading every caller of `dial`, `send`, `live` and `peer`. The hosted proof runs it.
- [x] 1.5 Do D4. Then delay Correlia's start by 15 seconds as [experiments.md](experiments.md#the-second-failure) shows, and run `missing origin site or key never opens a fallback`. Verify that it fails with `Connection closed before full header was received`.
- [x] 1.6 Do D5. Verify that the test from 1.5 passes with the delay. Remove the delay and verify that it passes again.
- [x] 1.7 Add the two sentences to the HTTPS section of `tool/evaluation/bundle/README.md`: if port 443 is in use, stop the other program, then run `docker compose up -d --force-recreate --no-deps nginx`, because a plain `up` can leave nginx running without a network. Add no test for it. Verify the command by reading it against the section's own commands.
- [x] 1.8 [evidence] Run every test in `T/https_access_test.dart` except `remote_https_only`, which needs `sudo`, and `built console claims signs in reloads receives a live alert and signs out`, which needs `google-chrome`. Run those two as well where the machine has both. Save the commands and results of 1.1 to 1.7 and of this run, without host names or addresses of this machine → evidence/local-runs.md

## 2. Add the hosted proof

- [x] 2.1 Add `.github/workflows/https-port-temp.yml` as design.md's Proof section describes. Fetch the old files by the full commit `a3e81e36c220efbb1f1ab9ec26c73ead338568cb`, because a fetch does not take the short form. Verify with `mise exec -- dart test test/ci_workflow_test.dart` in `tool/`, and by reading that it uploads nothing and runs only the two test files.

## 3. Prove it on GitHub's machines

- [x] 3.1 Ask the coordinator before the push. Push the branch and wait for the four jobs. Verify that each new job passes all ten tests, that each old job fails exactly the seven named tests, and that the listener was there before and after.
- [x] 3.2 Verify A1: read in both new jobs that `remote_https_only` and `separate_peer_cannot_dial_any_listener` ran and passed.
- [x] 3.3 Verify A2: read in the new job with Compose 5.8.1 that `only nginx publishes 443 and follows app replacement` ran and passed. It fails if Compose keeps both ports.
- [x] 3.4 [evidence] Save the run's address, the listener's `ss` line and the result of each test per job → evidence/hosted-proof.md
- [x] 3.5 Delete `.github/workflows/https-port-temp.yml`. Verify that `git diff main -- .github` is empty.

## 4. Check the whole change

- [ ] 4.1 Run `mise run check`. Verify that it passes, and that `git diff --stat main` lists only the three build files and this change's folder.

## Workflow follow-up

- Astra reviews the code before the pull request, at most three rounds: `review.models.omp: openai-codex/gpt-6.3-astra`, set for the run and not committed. From round 2 it checks only the fixes. Specwright ignores `--prompt-file` for this review ([specwright 392](https://github.com/sh1ny/specwright/issues/392)). Pass the owner's review rules through `review.routes.omp.args` as `--append-system-prompt=<file>`, and confirm them in the captured prompt.
- Push and open the pull request only with the coordinator's agreement. `pr.merge` is `agent`, so do not start Specwright's watch. The merge is the owner's.
- In the CI logs of the final commit, find each changed test by name. Confirm that it ran and passed on Engine 29.6.0 and 29.10.2.
- Archive the change on this branch before the merge.
- If `feat/signed-source-releases` reaches main first, finish the hosted proof before taking it in. It replaces the workflow and the bundle format that the proof uses.
