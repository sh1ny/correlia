# Tasks

## Test map

**Planning only. Do not apply.** Round 1 returned REVISE. Resolve Q1–Q3 with the owner before the coordinator's final Opus 5.6 review of the fixes. Require the review receipt and separate owner build approval before ticking anything.

IDs refer to the [counted inventory](test-map.md), which gives the exact test names, paths, fixture constraints and retained assertions. `E` = `tool/evaluation/test`, `P` = `tool/packaging/test`, `S` = `correlia_server/test/unit`, `T` = `tool/test`. Dart stems end in `_test.dart`. Green means unchanged coverage on main, not a run of the proposed stack. Start new or changed behavior red. Turn each red row green only after its named cases pass. Keep the existing passing controls throughout.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Standalone evaluation bundle | PK1 | E/lifecycle, P/native_image.py | 07 clean folder, 29 served assets | red |
| Standalone evaluation bundle | PK2 | E/bundle | 01 missing local image | green |
| Standalone evaluation bundle | PC1 | E/bundle | 06 supported daemon | red |
| Receive and process same-host alerts | PK6 | E/receive | 22 real Alertmanager, console and JetStream | red |
| Receive and process same-host alerts | PK7 | E/receive | 23 absent or bad bearer | green |
| Accept only private runtime credentials | PK8 | E/credentials, E/receive | 47–48 matching inputs, 22 reuse | red |
| Accept only private runtime credentials | PK9 | E/lifecycle, P/native_image.py | 09 app authentication, 34 wrong key owner | red |
| Accept only private runtime credentials | PK10 | E/bundle, P/image_inputs.py, E/credentials | 02, 04, 51 build and runtime canaries | red |
| Accept only private runtime credentials | PK21 | E/credentials | 47 shell setup refuses partial layout | red |
| Start, stop and retain state in dependency order | PK11 | E/lifecycle | 08 dependency barriers | red |
| Start, stop and retain state in dependency order | PK12 | E/lifecycle | 09–11 DB authentication, stream and migration failures | red |
| Start, stop and retain state in dependency order | PK13 | E/receive | 22 real sender and persistence | red |
| Start, stop and retain state in dependency order | PK19 | E/lifecycle | 12 crash and daemon restart, Q1 pending | red |
| Start, stop and retain state in dependency order | PK24 | E/lifecycle | 13 storage pressure | green |
| Start, stop and retain state in dependency order | PK25 | E/lifecycle | 14 held delivery | red |
| Keep the install identity stable | PK28 | E/receive, E/lifecycle | 22 stop and recreate, 46 resolved volumes | red |
| Keep the install identity stable | PK29 | E/credentials | 52–53 existing production volumes | green |
| Keep the install identity stable | PC4 | E/lifecycle | 46 production project and volumes | red |
| Prepare sign-in without opening the installation | B1 | E/credentials | 47 fresh files, 49 real code | red |
| Prepare sign-in without opening the installation | B2 | E/credentials | 49, 51 bound server inputs, modes and sign-in | red |
| Prepare sign-in without opening the installation | B3 | P/native_image.py | 34 unusable key | green |
| Publish locally and connect out through the production bridge | PK3 | E/receive | 21 Chrome snapshot and stream | green |
| Publish locally and connect out through the production bridge | PK4 | E/network, P/native_image.py | 15 separate peer, 26 effective publications | red |
| Publish locally and connect out through the production bridge | PK5 | E/network, E/receive | 17 production guard, 21 real cookie | red |
| Publish locally and connect out through the production bridge | PK18 | E/network | 20 DNS and TLS submission | red |
| Publish locally and connect out through the production bridge | PK20 | E/network | 18–19 occupied API and web ports | red |
| Select one mail destination | PC5 | E/credentials | 57 base and demo environments | red |
| Select one mail destination | PC6 | E/network | 20 real submission using the file | red |
| Select one mail destination | PC7 | E/credentials | 58 substitutions, missing bind and invalid settings | red |
| Maintain production queues as a signed-in person | PK32 | E/upgrade | 56 signed-in maintenance | green |
| Maintain production queues as a signed-in person | PC8 | E/credentials, E/upgrade | 50 machine bearer, 56 wrong code and role | red |
| Local production listeners | LP1 | P/native_image.py | 24 local launch, 29 console, 33 signed-in delivery | red |
| Local production listeners | LP2 | S/production_bind | 35 explicit address | green |
| Local production listeners | LP3 | S/process_options | 36 usage error | green |
| Local production listeners | LP4 | S/production_config | 37 defaults | green |
| Local production listeners | PC2 | P/native_image.py | 25 compiled wildcard, 26 host bindings | red |
| Tests use only their own NATS server | Test-owned server | correlia_server/test/plugin/natsdev | 44 test_owned_server | green |
| Tests use only their own NATS server | Server fails to start | correlia_server/test/plugin/natsdev | 45 server_fails_to_start | green |
| Tests use only their own NATS server | PC3 | E/network | 16 untouched host decoys | red |
| Gate the evaluation image on Linux | PK16 | T/ci_workflow, E/receive | 38 pair wiring, 22 real shipped stack | red |
| Gate the evaluation image on Linux | PK17 | T/ci_workflow | 39 evaluation receipts | green |
| Native Linux image proof | LI9 | P/native_image.py | 24–26, 33 both native launches and delivery | red |
| Native Linux image proof | LI10 | T/ci_workflow | 40–41 native gate and actual execution | green |

## Size and review limits

16 tasks, 6 groups, 0 new and 3 changed capabilities, 43 delta scenarios. 58 automated cases (6 new, 24 changed, 28 retained), 23 removed and one separate browser walkthrough. Count a case once across scenarios, CPUs and jobs. No tracked generated output. Count scripts, config, fixtures, ADRs and instructions as hand-written. Count Specwright files and spec sync separately.

| Group | Code/docs added | Code/docs deleted | Test lines added | Test lines deleted | Hand-written |
|---|---:|---:|---:|---:|---:|
| 1 Decisions and install guide | 118 | 154 | 0 | 0 | 272 |
| 2 Image and assembly | 43 | 74 | 25 | 110 | 252 |
| 3 Identity, private inputs and retiring evaluation upgrades | 58 | 638 | 176 | 1,657 | 2,529 |
| 4 Bridge and lifecycle | 65 | 298 | 291 | 303 | 957 |
| 5 Mail and demo | 32 | 15 | 212 | 15 | 274 |
| 6 Native proofs and CI | 20 | 32 | 306 | 206 | 564 |
| Total | 336 | 1,211 | 1,010 | 2,291 | 4,848 |

Estimate: **1,346 additions and 3,502 deletions**, a net reduction of 2,156 lines. Test additions include 176 for shell setup, ownership and cleanup, 291 for the peer and lifecycle checks, 212 for TLS, overlays and the sender, 306 for the two native launches and CI and 25 for assembly. Major deletions include about 890 lines of `E/upgrade_test.dart`, Go credential code and tests (336 + 260), most of the 182-line dispatcher, the relay and tests (202 + 133), `upgrade-check.sql` and `start-correlia` (80 + 18) and the separate native fixture (105 + 27).

Allow about 1,150 planning lines including review and synchronized specs. At 50 bytes per hand-written line, 100 per planning line and 20 kB of context, expect about 377 kB and 135,000 review tokens including related sources. Recount before build. Stop for the owner above 20 tasks, 8 groups, about 4,000 hand-written lines, 3 new specs, 1 MB or 250,000 review tokens, or if the build grows by half.

**Q3 open.** The excess is 848 lines. Recommend one PR because deleting the obsolete tests alone accounts for more. If the owner splits, first ship production Compose with the local demo and keep the independent native proof. Run the shipped stack on both x86-64 pairs with the compiled socket and binding checks. Then add the SMTP overlay and TLS case and move both native jobs to the shipped stack. The first PR keeps the existing native gate and a working sign-in route. The second keeps the demo and drops the duplicate fixture. Move the native-specific harness changes, mail tests and related instructions together, about 950 lines, leaving about 3,900 in the first PR. No release between them.

## 1. Decisions and operator instructions

- [ ] 1.1 Write the next free ADR superseding 0044, update the architecture sections and index, and add C3 verbatim from the design to ADR 0049. Record C1, C2, C4, C5 and C6 at their named spec destinations in the deltas. Update the stale evaluation purpose at sync. Verify `mise exec -- openspec validate production-compose --strict` and the live decision links.
- [ ] 1.2 Update the bundle guide, root README, packaging README and sign-in instructions per D1–D7. Include no evaluation upgrade, distinct project, dedicated database and why, minimum Engine and NAT, one mail file, fixed URL, `sudo` for server secrets, demo mailbox recreation and the owner's Q1/Q2 answers. Keep D5's short stopped backup, restore and plugin-version step with one manual query, no script. Add one line to `docs/verification/m3-recorded-day/README.md`: "`full-day` requires the old `correlia-eval` bundle and does not start production Compose." Check the sequence in 5.3 and 6.2 without testing prose.

## 2. One local image and packaged console

- [ ] 2.1 Write 02, 05 and the served config check in 29 first. Show the old standalone build or staging inputs fail on the deployed API asset, installed layout or wrong sample. Keep the missing-image, canary and CPU proofs 01, 03–04.
- [ ] 2.2 Implement D3–D4 assembly. Keep `mise run package:build` for a local build and reuse the checked candidate archive in CI. Retire the duplicate development Dockerfile, YAML, embedded URL define and duplicate image scanner. Install `curl` instead of `postgresql-client` in the candidate and remove the native `psql --version` assertion. Keep standalone file modes and privacy checks. Run 01–05 on the built archive and verify 27 and 29 in 6.2.

## 3. Empty production installation and private files

- [ ] 3.1 Write 46–48 and 50–51 first. Show the old project, layout or mounted inputs fail the new expectations. Keep 49 and 52–55. Give each harness an isolated project through the environment instead of rewriting anchors. Read and edit private test files under their actual UID and restore ownership for teardown. Assert log predicates as booleans. Never print logs containing a setup token, even on failure.
- [ ] 3.2 Implement D5–D6. Set the project name, create the format 3 sample and production credentials in shell with both existing-volume refusals and one `chown`. Bind inputs read-only. Delete project validation, Go credential code and tests, stale dependencies, the startup copy, preflight, digest receipts, SQL gate and wrapper. Keep only the stream command in the helper. Remove the obsolete helper-test workflow step. Run 46–55 on the finished stack in 5.3.
- [ ] 3.3 Remove seven historical upgrade cases and private helpers, the previous bundle builder and all previous-bundle CI inputs. Keep 56, `dead-letters` and the recipe's separate exit tests. Show the maintenance case proves actor, delivery and session cleanup with only the current bundle. No server parser, marker or migration edits.

## 4. Bridge, dependency order and failure cases

- [ ] 4.1 Write 06–12, 14–19 and 25–26 before changing the stack. Use one old and one supported daemon response in 06. For 15 retain the separate peer, working controls, route and binding checks, without firewall counter matching. Establish failures against the old namespace, startup, publications or compiled bind as appropriate.
- [ ] 4.2 Implement D1–D2. Delete both relay services, commands, socket volume, health transport, cleanup and three relay tests. Use Docker publications, `curl`, service DNS, stock PostgreSQL and TCP `pg_isready`. Remove `pg-ready`, custom HBA, init arguments and health tmpfs. Keep `stream-init` solely for the stream and implement the chosen Q2 policy. Adapt broker probes, startup barriers, collision and real migration failure fixtures. Check 06–14, 16, 18–19 and 55. Reserve daemon and decoy cases for CI. Verify 15, 17 and 25–26 with the demo and native runs.
- [ ] 4.3 Re-run 35–37 and 44–45 for direct production and non-packaging loopback behavior. Confirm 12 reflects Q1, 13 and 14 prove pressure and held-delivery outcomes without using timeouts as evidence, and log limits and stop grace periods remain in force.

## 5. Mail, demo and signed-in callers

- [ ] 5.1 Write 20, 22 and 57–58 first. Confirm the old host sender, missing SMTP overlay or ambient demo settings cannot satisfy the new checks. Exercise A1 with the pinned sender's JSON POST and GET in 22.
- [ ] 5.2 Implement D7 and the demo part of D3. Move the catcher to `service:correlia`, the real sender to the bridge, and `send-example` submission and acknowledgement off the host. Exercise 20 and 57–58 with the compiled package. Confirm exactly one TLS submission by DNS name, no accidental empty keys, no password in metadata and no password mount outside SMTP mode.
- [ ] 5.3 Run 07–23 and 46–58 against the shipped stack on the two hosted pairs, including one combined stop/start and recreation proof (22). Check current roles before protected browser and native calls. Keep the separate M4 signed-in Chrome cases 42–43 and run the existing three-engine forms walkthrough headlessly. Verify the setup, demo, monitoring, stop and recreation steps from 1.2 without touching any installed project.

## 6. Native proof and required CI results

- [ ] 6.1 Adapt the native harness to consume the shipped bundle. Exercise 24–34 first, showing a missing wildcard override fails 25 and a wrong host publication fails 26. Keep LP1 in a test-only unexposed launch. Keep the wrong-owner test at the actual runtime boundary. Delete the separate native Compose and ingest fixture once the shipped stack proves the same behavior.
- [ ] 6.2 Run the checked assembly on native amd64 and arm64. Verify 24–34 including real PID sockets and actual host publications. Keep both supported Docker pairs, the single build prerequisite and all result and verification outputs. Run 38–41 and the isolated bundle checks. Confirm failures or missing results still block Linux verification and each runner cleans up only its own resources.
- [ ] 6.3 Reconcile the test map with the final names and receipts. Check all 43 scenarios, the size limits, `mise exec -- openspec validate production-compose --strict` and the installation instructions against the verified commands. No push, publication, HTTPS or systemd work belongs to this task.
