# Tasks

## Test map

The coordinator runs the second and final independent Opus 5.6 review and owns `review.md`. No approval is implied. Wait for a pass, Q1 and Q2, the version decision and the owner's build approval covering systemd and #178. Merge and each publication require separate approval.

`T = tool/packaging/test`, `H = T/systemd_install.py`, `E = tool/evaluation`, `W = .github/workflows`, `G = tool/test/ci_workflow_test.dart`. Keep the original case numbers for comparison. Each numbered case counts once across CPUs. Existing tests and manual observations do not count as new automated cases. Red means planned, not run.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| systemd-install → Export a complete host folder | SD1 Move the build | H | 01 export_tree, 02 runtime_abi | red |
| Export a complete host folder | SD2 Reject a changed plugin | T/image_inputs.py | test_plugin_pin, same Go stage | existing |
| Prepare one private installation | SD3 First start | H | 05 private_files, 06 fresh_cluster_and_stream | red |
| Prepare one private installation | SD4 Existing credentials | H | 08 repeat_generation, same mkdir for complete and partial sets | red |
| Prepare one private installation | SD5 Incompatible stream during an update | E/test/lifecycle_test.dart | incompatible_stream_prevents_start_without_mutation, same stream check | existing |
| Run locally under systemd | SD6 Use the service | H | 13 console_and_claim, 14 mailed_sign_in, 15 matching_delivery | red |
| Run locally under systemd | SD7 Reject direct access and writes | H | 16 local_sockets_and_restrictions | red |
| Run locally under systemd | SD8 Enable the existing site | E/test/https_access_test.dart | remote_https_only | existing |
| Run locally under systemd | SD8 Enable the existing site | Release check 5 | Real host nginx, certificate and peer networks | n/a, external hosts |
| Stop and replace a release | SD9 Stop and switch | H | 20 stop_switch_and_retain | red |
| Stop and replace a release | SD11 Restore the stopped set | Release check 6 | 26 restore_stopped_set | n/a, one manual drill before 0.1.0 |
| Stop and replace a release | SD12 Boot and crash policy | H | 28 crash_outcome | red |
| Stop and replace a release | SD12 Boot and crash policy | Release check 6 | Reboot and observe the selected state | n/a, hosted jobs cannot survive reboot |
| workspace-tooling → Hosted systemd proof | SD13 Two host runs | G | native image jobs run the real check on their own CPU | existing loop, extend inputs |
| Hosted systemd proof | SD14 Missing host proof | G | native image jobs are required for Linux verification | existing loop, extend inputs |
| source-releases → Allow for delayed release signatures | SD15 Signature arrives late | G | 35 absent_then_signed | red |
| Allow for delayed release signatures | SD16 Signature never arrives | G | 36 still_absent | red |
| Allow for delayed release signatures | SD17 Other failures | G | 37 lookup_denied, 38 verification_failed | red |

### Count and size

One ordered host fixture, 11 cases per CPU, 22 executions. Four more inputs in the existing publisher test make **15 new automated cases, 26 executions**. Three manual observations: HTTPS and reboot on both machines, restore on one. Gate loops cover both receipts and all missing, skipped, cancelled and failed results without new test bodies. No test reads a guide.

| Changed work, additions and deletions | Cases | Lines |
|---|---:|---:|
| Host guard, dependencies, shared requests and cleanup | shared | 175 |
| 01, 02, tree and ABI | 2 | 65 |
| 05, 06, 08, credentials and first migration | 3 | 70 |
| 13 to 16, sign-in, delivery and local restrictions | 4 | 105 |
| 20 and 28, switch and crash | 2 | 60 |
| Existing receipt and command lists | existing | 15 |
| **Systemd tests** | **11** | **490** |
| Dockerfile, generator including moves, helper and unit files | | 140 |
| Hosted steps and receipts | | 70 |
| Systemd guide | | 220 |
| README, packaging and release guides including manual checks | | 125 |
| ADR and architecture index | | 65 |
| **Systemd before tests** | | **620** |
| **#178 only**: inline wait 24, release guide 1, publisher cases 55 | **4** | **80** |

**12 tasks, four groups, three spec files** (one new, two changed). Systemd alone: 11 tasks, two specs, 1,110 lines. With #178: **1,190 hand-written lines**, 645 non-test and 545 test, zero generated. Allow about 565 planning lines including roadmap and about 65 for #178 within that count, 730 including review and archive. Estimate 135 kB unified diff and 60,000 review tokens including nearby source. The outline's 9 tasks, three groups and 1,320 lines assumed native assets. Even twice the test estimate gives 1,735 lines. Recount at groups 2 and 4. Stop for the owner's split decision at 50% growth or above 20 tasks, eight groups, three new specs, about 2,700 hand-written lines, 1 MB or 250,000 review tokens.

**Version, not counted until chosen.** Prefer a single task in group 4 for the three files in the design. Estimate 12 lines including eight lines of notes, no new tests or specs. Together: 13 tasks, four groups, 1,202 lines, about 570 planning lines, 136 kB and 61,000 review tokens. Separately: this PR as counted above, then one task, one group, zero spec changes, 12 hand-written lines, no generated or test lines, about 60 planning lines, 5 kB and 4,000 review tokens for the version PR. Both run the existing source checks.

## 1. Export one native folder

- [ ] 1.1 Record C1 to C3 and the owner's service policy in a short ADR 0055 or next free. Link it from the architecture index and correct the production paragraph. Refer to ADRs 0045, 0049, 0051, 0052 and 0054 rather than restating them.
- [ ] 1.2 Write 01 and 02 before D1. From the extracted archive prove a moved tree without private inputs. Check the ELF machines and maximum glibc symbol versions numerically with `readelf -h -V -d`, including both plugin architectures. Use `ldd` for host dynamic files. Add the target before the final image stage. Check the default image and existing pin refusal. Link the host guide from `tool/packaging/README.md` and correct the hosted x86-64 maxima to 161 s and 3.6 GiB.
- [ ] 1.3 Check A1 and A2 on both disposable hosted runners before service work. Guard host changes, check actual CPU, systemd as PID 1, sudo, namespace access, free names, paths and ports. Run 01 and 02 from the checked source in each native job. Stop on conflict or ABI drift. No host install on a workstation or systemd in Docker. Mark passing rows green.

## 2. Prepare and start the host service

- [ ] 2.1 Write 05 and 08 before extracting `make-private`. Check ownership, modes and matching files without logging bytes. A repeated call must leave existing files intact. Keep Compose guards and its final setup marker. Run `E/test/bundle_test.dart` and `E/test/credentials_test.dart` on their Compose jobs. Document D2 in `docs/systemd.md`, including RHEL label repair immediately after the copy.
- [ ] 2.2 Write 06 before the helper option, environment example and D4 unit. Use psql inside the fixture container. Check `systemd-analyze verify`. Run both D3 commands as the service user before first start, then prove stream settings and fresh migrations under the non-superuser owner. Keep Compose defaults and run `E/test/lifecycle_test.dart`. Document only D3's prerequisites, commands and D4's HTTP and journal diagnosis, including the wrong-password case.
- [ ] 2.3 Write 13 to 16 before finishing the environment and guide. Reuse the packaged console, committed OTP, mailed sign-in, authenticated identity and matching event and incident. Confirm loopback sockets by PID, including IPv6, and direct refusal. Read `/proc/<pid>/status` once each for server and plugin for identity, capabilities and privilege gain. Try one write as that user to its plugin directory in the service mount namespace. Require refusal. Link the shipped nginx file and sign-in guide, give D5's substitutions, environment and RHEL settings. Run the existing HTTPS suite. Mark passing rows green.

## 3. Stop, upgrade and recover

- [ ] 3.1 Write 20 and 28 before finalizing unit policy. Require successful TERM shutdown, no child or listener, two physical folders, D3 checks before switching, new cwd and executable, preserved admin, incident and retained message, then a fresh delivery. Kill only the main PID, check the selected Q2 result and no surviving old plugin. Mark passing rows green.
- [ ] 3.2 Finish D6 in the guide. Include the two counts before and after stop, 14-day delay, replay and expiry, revision and snapshot edit, stopped backup, RHEL label repair after update and restore, rollback and removal. Keep SQL in the guide. No upgrade controller or new database script.

## 4. Require the proofs and prepare for release

- [ ] 4.1 Add `systemd` to the two native `proofs` lists and the command table in G. Expect `inputs.native` for the systemd step in the existing loop. Forward and require both receipts in D7. Run G and lint both workflows. Run the whole host proof on both Ubuntu CPUs, record extra minutes and check cleanup, the original jobs and source-only transfer.
- [ ] 4.2 For #178 extend G's `the publisher refuses before it writes` first. It executes the final YAML step in Bash with temporary `gh` and `git` programs on PATH and records calls. Add a recording `sleep` there. Return 404, then a list without this tag, then the matching record for 35. Expect two ten-second sleep requests and one successful verify. For 36 return 404 throughout, require 13 reads, 12 sleeps, no verify and failure. For 37 return 403 and for 38 fail verify after a match. Both fail immediately without sleep. Require exactly one create and edit in each case. Keep first-read success and all refusal cases. Implement D8, lint `W/release.yml` and run G without GitHub or real delays. Add one sentence to `docs/releases.md`: “After publication the job checks for GitHub's signature up to 13 times, ten seconds apart, and fails if the signature is missing or invalid.”
- [ ] 4.3 Link `docs/systemd.md` at extraction in the README, preserving `#install-with-docker-compose` and one download check. Correct the README and release guide to describe the published rehearsal, not an available stable version. Add the manual procedure below to `docs/releases.md`, linking the guide instead of repeating it. Walk commands and links, then run `mise exec -- openspec validate systemd-install --strict`.
- [ ] 4.4 Recount the diff, report the gate results and confirm only #178 changes the publisher, after its last write. No change to release assets, approval rules, #165 or #170. Leave merge to the owner. Do not tag, publish or run the manual checks in this PR.

## Before 0.1.0, outside this PR

Run on authorized disposable x86-64 hosts. Record commit, hashes, versions, results and gaps, never secrets, logs or binaries. A failure holds publication.

1. Start clean Debian 12 and a RHEL 9 clone such as AlmaLinux 9 with systemd as PID 1 and Docker CE for the build. Require `getenforce` to report `Enforcing` on the clone before and after reboot. Record `uname -mr`, `/etc/os-release`, `systemctl --version`, `getconf GNU_LIBC_VERSION`, `openssl version`, `psql --version` and `nats-server -v`. Arrange reachable peers inside and outside the operator CIDR.
2. Get the source pair for the proposed stable commit from the checked run before approval. Compare both SHA-256 values with its summary, run `sha256sum --strict -c SHA256SUMS`, extract fresh and build D1 on each OS. If the run expires, repeat with the new run's checked bytes and compare hashes. A changed candidate needs fresh proof.
3. Follow D2 to D4 on each machine with dedicated services and Mailpit on `127.0.0.1:1025`, inbox on `127.0.0.1:8025`. Set only SMTP port and sender. On the clone restore labels before execution. Check linked libraries, both preparation commands, `systemd-analyze verify /etc/systemd/system/correlia.service`, service start, HTTP checks and `systemctl show correlia -p MainPID -p Result`. Use `ss -lntp` to prove only loopback for 18080, 18082, PostgreSQL, mail and NATS. Check direct access from peers too. A firewall refusal alone proves nothing about binds.
4. Open the numeric loopback site locally or forward both application ports and inbox over SSH at the same ports. Read the latest token privately with `sudo journalctl -u correlia -b`. Claim the first admin, sign out and sign back in by mail. Submit a uniquely labelled firing alert using the guide's webhook and a private curl header file. Expect 202 and the incident in the console. Run `python3 tool/packaging/test/probe.py delivery <alertname>` from extracted source to match event and threshold change. Record the incident ID.
5. Enable D5 with host nginx, a trusted test certificate and one allowed CIDR. On RHEL check the proxy boolean and firewall. Check `nginx -t`, reload, sign-in, live updates and refused public health requests. Require 403 from the unlisted peer on 443 where the network permits it to reach nginx. Allow that test peer through the test firewall for this check only. Repeat direct probes. On the clone inspect `ls -Z`, `ps -eZ` and `ausearch -m AVC,USER_AVC -ts recent`. Stop on unexplained denials. Never use permissive mode.
6. Record `/proc/sys/kernel/random/boot_id`, reboot and reconnect. Require a changed ID and selected Q1 state before intervention. Start manually if disabled. Sign in, find the incident and rerun `python3 tool/packaging/test/probe.py delivery <alertname>`. Deliver and probe a second distinct alert. Recheck sockets and AVCs. Stop, require inactive, successful exit, no children or sockets, then start and verify readiness. **Once on one host only**, take D6's stopped backup, restart, deliver a third distinct alert and confirm it in both stores. Stop all three services, restore into empty paths including private files and labels, then start. Sign in again, require the saved incident and delivery and absence of the third in both stores. Stop and retire only test resources.
7. Report omissions: no hosted reboot, no Debian or clone version upgrade or downgrade, no restore on the other host. The same-version restore does not prove a migration rollback. No Debian or clone arm64, Red Hat's own build, every minor or later release, other clones, alternate page sizes, FIPS or custom SELinux policy. The owner still verifies both signed installs and the full restore at milestone close.
