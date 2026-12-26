# Tasks

## Test map

Draft for the coordinator's independent Opus 5.6 review, at most two rounds. The coordinator owns `review.md`. No review or approval is implied by this task list. Do not apply until review passes, the owner answers Q1 and Q2 and separately authorizes the build. Merge and release each need separate approval.

Paths: `T = tool/packaging/test`, `H = T/systemd_install.py`, `E = tool/evaluation`, `W = .github/workflows`, `G = tool/test/ci_workflow_test.dart`. IDs match the scenario headings. Each numbered case counts once across CPUs. Parameter rows below count distinct inputs, not assertions.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| systemd-install → Export a complete host folder | SD1 Move the build | H | 01 export_tree, 02 runtime_abi, 03 installed_access | red |
| Export a complete host folder | SD2 Reject a changed plugin | T/image_inputs.py | 04 native_bad_pin | red |
| Prepare one private installation | SD3 First start | H | 05 private_files, 06 fresh_cluster_and_stream, 07 existing_stream | red |
| Prepare one private installation | SD4 Existing credentials | H | 08 repeat_generation, 09 partial_generation | red |
| Prepare one private installation | SD5 Failed preflight | H | 10 foreign_plugin_owner, 11 database_login_refused, 12 incompatible_stream | red |
| Run locally under systemd | SD6 Use the service | H | 13 console_and_claim, 14 mailed_sign_in, 15 matching_delivery | red |
| Run locally under systemd | SD7 Reject direct access and writes | H | 16 local_sockets, 17 process_identity, 18 private_scratch | red |
| Run locally under systemd | SD8 Enable the existing site | H | 19 host_https_origin | red |
| Run locally under systemd | SD8 Enable the existing site | Release check 5 below | Host certificate, nginx, admitted and denied peers on the real networks | n/a, external hosts outside hosted CI |
| Stop and replace a release | SD9 Stop and switch | H | 20 stop_group, 21 switch_release, 22 retained_state | red |
| Stop and replace a release | SD10 Work still needs the old plugin | H | 23 pending_input, 24 unfinished_output, 25 drained | red |
| Stop and replace a release | SD11 Failed update after migration | H | 26 restore_stopped_set | red |
| Stop and replace a release | SD12 Boot and crash policy | H | 27 enabled_state, 28 crash_outcome | red |
| Stop and replace a release | SD12 Boot and crash policy | Release check 6 below | Compare boot IDs and actual post-boot state | n/a, a hosted job cannot survive reboot |
| workspace-tooling → Hosted systemd proof | SD13 Two host runs | G | 29 native image jobs run the real check on their own CPU, 30 all successful jobs pass Linux verification | red |
| Hosted systemd proof | SD14 Missing host proof | G | 31 missing, 32 failed, 33 skipped, 34 cancelled systemd result on either CPU | red |

### Count and size

Estimates include additions and deletions. The fixture shares one isolated host install per job with explicit lifecycle phases. Test names describe cases, not order-dependent unittest methods. Use separate self-contained fixtures for negative inputs, or subtests inside a single ordered lifecycle test. No test reads a prose page.

| Test work | Cases | Changed lines |
|---|---:|---:|
| Guard, disposable dependencies, host operations, cleanup and shared request helpers | shared | 250 |
| 01 to 04, tree, ABI, permission and pin checks | 4 | 105 |
| 05 to 12, setup, broker and refusals | 8 | 160 |
| 13 to 19, sign-in, delivery, HTTPS environment and restrictions | 7 | 195 |
| 20 to 26, stop, upgrade, drain and physical restore | 7 | 195 |
| 27 and 28, boot setting and crash | 2 | 50 |
| 29 to 34, workflow and gate, both CPU receipts | 6 | 85 |
| **Total** | **34** | **1,040** |

28 host/export inputs on each CPU and six gate cases, 62 executions before parameter expansion by receipt. The two external checks extend 19 and 27. Unchanged Compose suites and the two manual machines do not multiply changed lines.

| Implementation work | Changed lines |
|---|---:|
| Dockerfile, extracted generator including moves, helper and unit files | 165 |
| Hosted workflow steps, receipts and gate | 70 |
| Systemd guide including dependency examples and recovery | 360 |
| README, packaging and release guides, manual checks | 165 |
| ADR and architecture | 85 |
| **Total before tests** | **845** |

**14 tasks, four groups, one new spec and one changed spec.** Estimate 1,885 hand-written lines including tests, zero generated, about 540 planning lines before review, allow 700 with review and archive, about 190 kB unified diff and 80,000 review tokens including nearby source. The outline had 9 tasks, three groups and 1,320 lines including 710 test lines. Drop signed-native cases, count the host fixtures, refusals, recovery and CI results instead. At 1.5 times the test estimate the change reaches 2,405 lines. At twice it reaches 2,925, over the stop. Recount before approval and after groups 2 and 3. Stop for the owner's split decision above 20 tasks, eight groups, three new specs, about 2,700 hand-written lines, 1 MB, 250,000 review tokens or 50% growth. No independent expansion for review suggestions.

## 1. Export one native folder

- [ ] 1.1 Record C1, C2 and C3 in ADR 0055 or next free, including the owner's boot and crash answers. Update `openspec/architecture.md` and the index. Check against ADRs 0045, 0049, 0051, 0052 and 0054 and confirm that the image and release contracts stay intact.
- [ ] 1.2 Write 01 to 04 first. Guard all host mutations with the disposable hosted-runner check. Show the missing native target, then require a moved tree from the real archive, no private inputs, both pins and rejection for the actual checksum error. Implement D1 before the final image stage. Check the default image still builds. Add the build and transfer instructions to `tool/packaging/README.md` and correct only the hosted x86-64 maxima to 161 s and 3.6 GiB.
- [ ] 1.3 Verify A2 before service work on each CPU. Use `readelf -h -V -d` on all exported ELF files, including both plugin architectures, and `ldd` on host dynamic files. Check the maximum symbol versions numerically, the runtime packages and real plugin verification. Add the export-only invocation to the two native jobs for 01 to 04. Check installed access in a disposable root-owned path outside `/tmp`, without installing the service. Run through authorized branch CI without transferring binaries. Record results and mark passing rows green. Stop on ABI drift.

## 2. Prepare and start the host service

- [ ] 2.1 Verify A1 first in the two disposable hosted jobs. Check actual CPU, systemd as PID 1, sudo, namespace access, psql 16, free names, directories and loopback ports. Extend the hosted-only guard and invocation from 1.3 before adding service tests. Never install on a workstation or run systemd in Docker. Stop on conflict.
- [ ] 2.2 Write 05, 08 and 09 before extracting `make-private`. Check ownership, modes and matching files without logging bytes. Fail on complete and partial pre-existing directories with no mutation. Run `E/test/bundle_test.dart` and `E/test/credentials_test.dart` on their existing Compose jobs. Keep the final setup marker and guards. Document D2 and verify without a Docker executable on the generation path.
- [ ] 2.3 Write 06, 07 and 10 to 12 before adding the helper option, environment example and D4 unit. Use a fresh database for each failed preflight. Assert no schema marker, no changed retained messages and a diagnostic by category. On failure observe the first failed command and explicitly stop the unit before repair, even with automatic restart. Check `systemd-analyze verify`, a real first migration, stream fields and an unchanged compatible restart. Keep the Compose command and run `E/test/lifecycle_test.dart`. Document D3, including actual package names and a loopback NATS service example.
- [ ] 2.4 Add 13 to 19 first, then finish the host environment and guide. Reuse the packaged console, OTP commit barrier, wrong-code refusal, Argon2id check, authorized `me/get` and matched event and incident. Verify all TCP listeners by PID including IPv6, direct refusal, capabilities, no privilege gain, protected mounts and a private writable scratch file. For 19 restart with D5's settings and use the real API to check the selected Origin, refused old Origin and Secure cookie. Keep the shipped nginx file and existing HTTPS suite. Check private test values never reach output. Mark passing rows green.

## 3. Stop, upgrade and recover

- [ ] 3.1 Write 20 to 22 and 27 to 28 before finalizing unit policy. Check successful TERM shutdown and no surviving child or listener, boot enablement and the owner's selected crash result by invocation ID and restart count. Use two physical release directories from the export, compare `/proc/<pid>/cwd` and executable, and require the old admin, incident and retained delivery plus a fresh delivery after the switch. Document the two selected settings and mark passing rows green.
- [ ] 3.2 Add 23 to 25 for the existing drain SQL with isolated pending, unfinished and empty states, including late work after the first read. Use the actual query as a shipped `.sql` input for `psql -f` and the tests, not text extracted from a guide. Verify nonzero counts preserve rows and hold the switch. Explain admin replay, normal expiry and the revision and snapshot edit. Do not implement an upgrade controller.
- [ ] 3.3 Add 26 for the simple D6 rollback on job-owned volumes only. Stop all three, save a physical copy, alter the new state with a test-only schema marker and a newer message, then restore into empty paths. Verify the old marker state, matching private files, incident and retained message, absence of newer data and a new successful login. Document backup, failed update, removal and the limit to dedicated stores. This is not the later UPG-2 drill. Mark passing rows green.

## 4. Require both proofs and prepare the release check

- [ ] 4.1 Extend G with 29 to 34 first. Show that a missing host result currently passes, then forward and require each systemd receipt in D7. Exercise the gate on every listed outcome for each CPU. Keep the existing source-only, permissions, image, Compose and unrelated checks. Lint both changed workflows and run G.
- [ ] 4.2 Run the complete host proof from the same extracted run artifact on `ubuntu-24.04` and `ubuntu-24.04-arm`. Check teardown on success and a controlled failed preflight. Confirm only the source pair crosses jobs, both native image runs and both Compose pairs still pass, and the gate gets both host receipts. Record incremental runner-minutes without a timing gate. Mark passing rows green.
- [ ] 4.3 Finish `docs/systemd.md`, the README install section and `docs/releases.md`. Keep the existing `#install-with-docker-compose` anchor for callers, one shared signature and checksum procedure and no claim that a release exists. Link the host guide from the extraction step. Include the manual procedure below and the tested matrix in release preparation. Walk the commands against the shipped files, check links by hand and validate the change with `mise exec -- openspec validate systemd-install --strict`.
- [ ] 4.4 Recount the actual implementation, test and planning diff and report it with the gate results. Confirm no release workflow, tag, artifact list, issue #165 or #170 change. Hand the merge decision to the owner. Do not run the release checks or publish in this PR.

## Before 0.1.0, outside this PR

Put these steps in `docs/releases.md` during 4.3. Run only on authorized disposable x86-64 test hosts, not on a developer machine. Record the exact SHA, SHA-256, OS, kernel, CPU, service versions, results and gaps with the release decision. Never attach credentials, raw journal output or binaries. A failure holds publication.

1. Start clean Debian 12 and a RHEL 9 clone such as AlmaLinux 9, with systemd as PID 1. On the clone require `getenforce` to print `Enforcing` before and after reboot. Record `uname -mr`, `/etc/os-release`, `systemctl --version`, `getconf GNU_LIBC_VERSION`, `openssl version`, `psql --version` and `nats-server -v`. Use a reachable peer, an allowed network and a peer outside it. Check a permitted control port such as SSH from each before treating a refusal as evidence.
2. Use the exact source pair for the proposed stable commit from the checked run before approval. Compare both SHA-256 values with its summary, run `sha256sum --strict -c SHA256SUMS`, extract into a fresh directory and build D1 on each OS. Do not require a published tag to test an unpublished version. If the run expires, repeat with the new run's checked bytes and compare hashes. A changed candidate needs fresh proof.
3. Follow D2 to D4 on each host with a fresh dedicated cluster and broker, working test mail and no wildcard override. Check linked libraries and plugin verification. Restore labels on the clone. Run `systemd-analyze verify /etc/systemd/system/correlia.service`, start dependencies and the unit, check both HTTP endpoints, `systemctl show correlia -p MainPID -p Result` and `ss -lntp`. Confirm only loopback for 18080, 18082, PostgreSQL and NATS. From the peer try each host address on those ports. None may answer. No separate dual-stack lab.
4. Open the numeric loopback site locally or forward both loopback ports over SSH at the same local ports. Read the latest setup token privately with `sudo journalctl -u correlia -b`. Claim the first admin, sign out and sign back in by mail. Submit a uniquely labelled firing alert with the guide's authenticated Alertmanager webhook example. Use a private curl header file, not a token argument. Expect 202, the matching incident in the console and matching event and threshold change in `CORRELIA_EVENTS` using `nats stream view CORRELIA_EVENTS` with the NATS CLI or the existing retained-message probe. Record the incident ID.
5. Enable D5 with the host's nginx, a trusted test certificate and one allowed CIDR. Verify `nginx -t`, reload, check sign-in and live updates through the HTTPS name and refusal of public health requests. Require 403 from the unlisted peer on 443. Repeat direct probes. On the clone inspect fresh AVCs for each service. Record any operator-approved web proxy boolean, never use permissive mode or proxy-forwarder settings.
6. Record `/proc/sys/kernel/random/boot_id`, reboot and reconnect. Require a changed ID and the selected Q1 state before manual intervention. Start manually if disabled. Sign in, find the same incident and retained message, deliver a second distinct alert and recheck sockets and AVCs. Stop with `systemctl stop correlia`, require inactive, successful exit, no children or sockets, then start again and verify readiness. Leave the service stopped and retire only test resources.
7. Report what did not run. Ubuntu hosted CI does not reboot. Debian and the clone do not cover arm64, Red Hat's own build, every minor or later Debian/Ubuntu release, every clone, alternate kernel page sizes, FIPS or custom SELinux policy. Do not claim those tests. The owner still verifies both signed installs and the full restore at milestone close.
