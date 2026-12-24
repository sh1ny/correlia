# Tasks

## Test map

**Planning only. Do not apply.** The coordinator runs the Opus 5.6 design review, at most two rounds. There is no verdict yet. This checklist is for that review, not evidence that the gate passed. Require the actual review receipt and separate owner build approval before ticking anything.

IDs refer to the [counted inventory](test-map.md), which gives the exact test names, paths, fixture constraints and retained assertions. `E` = `tool/evaluation/test`, `P` = `tool/packaging/test`, `S` = `correlia_server/test/unit`, `T` = `tool/test`. Dart stems end in `_test.dart`. Green means unchanged coverage on main, not a run of the proposed stack. Start new or changed behavior red. Turn each red row green only after its named cases pass. Keep the existing passing controls throughout.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Standalone evaluation bundle | PK1 | E/lifecycle, P/native_image.py | 07 clean folder, 29 served assets | red |
| Standalone evaluation bundle | PK2 | E/bundle | 01 missing local image | green |
| Standalone evaluation bundle | PC1 | E/bundle | 06 supported daemon | red |
| Receive and process same-host alerts | PK6 | E/receive | 22 real Alertmanager, console and JetStream | red |
| Receive and process same-host alerts | PK7 | E/receive | 23 absent or bad bearer | green |
| Start, stop and retain state in dependency order | PK11 | E/lifecycle | 08 dependency barriers | red |
| Start, stop and retain state in dependency order | PK12 | E/lifecycle | 09–11 DB authentication, stream and migration failures | red |
| Start, stop and retain state in dependency order | PK13 | E/receive | 22 real sender and persistence | red |
| Start, stop and retain state in dependency order | PK19 | E/lifecycle | 12 manual restart | red |
| Start, stop and retain state in dependency order | PK24 | E/lifecycle | 13 storage pressure | green |
| Start, stop and retain state in dependency order | PK25 | E/lifecycle | 14 held delivery | red |
| Keep the install identity stable | PK28 | E/receive, E/lifecycle | 22 stop and recreate, 46 resolved volumes | red |
| Keep the install identity stable | PK29 | E/credentials | 58–59 existing production volumes | green |
| Keep the install identity stable | PC4 | E/lifecycle, E/credentials | 46–49 project separation and development file refusal | red |
| Prepare sign-in without opening the installation | B1 | E/credentials, helper/credentials_test.go | 54 fresh keys, 70 production peppers | red |
| Prepare sign-in without opening the installation | B2 | E/credentials | 57 runtime owner, modes and repeat | red |
| Prepare sign-in without opening the installation | B3 | E/credentials, helper/credentials_test.go | 52–53, 71 incomplete production set | red |
| Publish locally and connect out through the production bridge | PK3 | E/receive | 21 Chrome snapshot and stream | green |
| Publish locally and connect out through the production bridge | PK4 | E/network, P/native_image.py | 15 separate peer, 26 effective publications | red |
| Publish locally and connect out through the production bridge | PK5 | E/network, E/receive | 17 production guard, 21 real cookie | red |
| Publish locally and connect out through the production bridge | PK18 | E/network | 20 DNS and TLS submission | red |
| Publish locally and connect out through the production bridge | PK20 | E/network | 18–19 occupied API and web ports | red |
| Select one mail destination | PC5 | E/credentials | 63 base and demo environments | red |
| Select one mail destination | PC6 | E/network | 20 real submission using the file | red |
| Select one mail destination | PC7 | E/credentials | 64–65 blanks and stale password | red |
| Maintain production queues as a signed-in person | PK32 | E/upgrade | 62 signed-in maintenance | green |
| Maintain production queues as a signed-in person | PC8 | E/credentials, E/upgrade | 55 machine bearer, 62 wrong code and role | red |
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

16 tasks, 6 groups, 0 new and 3 changed capabilities, 39 delta scenarios. 71 automated cases (8 new, 26 changed, 37 retained), 12 removed and one separate browser walkthrough. Count a case once even if two jobs or several scenarios use it. No tracked generated output. Estimates count each added and deleted line, including scripts, configuration, fixtures, ADRs and operator instructions. Specwright files and spec sync count separately as planning.

| Group | Code/docs deleted | Code/docs added | Test lines deleted | Test lines added | Hand-written |
|---|---:|---:|---:|---:|---:|
| 1 Decisions and install guide | 152 | 152 | 0 | 0 | 304 |
| 2 Image and assembly | 70 | 40 | 110 | 20 | 240 |
| 3 Identity, private inputs and retiring evaluation upgrades | 217 | 95 | 1,100 | 120 | 1,532 |
| 4 Bridge and lifecycle | 264 | 86 | 294 | 203 | 847 |
| 5 Mail and demo | 15 | 32 | 15 | 163 | 225 |
| 6 Native proofs and CI | 32 | 20 | 206 | 135 | 393 |
| Total | 750 | 425 | 1,725 | 641 | 3,541 |

1,175 product and documentation lines plus 2,366 test lines. Deletions account for 2,475 lines. `E/upgrade_test.dart` alone loses about 890 of its 1,078 lines. Other large removals include the relay and its tests (202 + 133), `upgrade-check.sql` and `start-correlia` (80 + 18), and the duplicate native Compose and ingest files (105 + 27). No evaluation move is budgeted.

Allow about 1,100 planning lines including review and synchronized specs. At about 50 bytes per hand-written diff line, 100 per planning line and 20 kB of diff context, expect 307 kB and about 115,000 review tokens including related sources. Recount before build. Stop and take a split to the owner above 20 tasks, 8 groups, about 4,000 hand-written lines, 3 new specs, 1 MB or 250,000 review tokens, or if the build grows by half. No separate migration PR remains.

## 1. Decisions and operator instructions

- [ ] 1.1 Write the next free ADR superseding 0044, update the architecture sections and index, and add C3 verbatim from the design to ADR 0049. Record C1, C2, C4, C5 and C6 at their named spec destinations in the deltas. Update the stale evaluation purpose at sync. Verify `mise exec -- openspec validate production-compose --strict` and the live decision links.
- [ ] 1.2 Update the bundle guide, root README, packaging README and sign-in instructions per D1–D7. Include the explicit no-upgrade warning, separate project, dedicated database and why, minimum Engine and NAT constraints, exactly one mail file for setup, fixed URL, manual restart and offline backup and restore for later production upgrades. Check the operator sequence against the shipped files in 5.3 and 6.2. Do not use prose as a test input.

## 2. One local image and packaged console

- [ ] 2.1 Write 02, 05 and the served config check in 29 first. Show the old standalone build or staging inputs fail on the deployed API asset, installed layout or wrong sample. Keep the missing-image, canary and CPU proofs 01, 03–04.
- [ ] 2.2 Implement D3–D4 assembly. Keep `mise run package:build` for a local build and reuse the checked candidate archive in CI. Retire the duplicate development Dockerfile, YAML, embedded URL define and duplicate image scanner. Keep standalone file modes and privacy checks. Run 01–05 on the built archive and verify 29 on the native stack in 6.2.

## 3. Empty production installation and private files

- [ ] 3.1 Write 46, 48–49, 53, 55, 57, 68 and 70–71 first. Show the evaluation name, repair behavior or runtime ownership fails each changed expectation. Keep 47, 50–52, 56, 58–59, 66–67 and 69. Never target a real evaluation project or volume.
- [ ] 3.2 Implement D5–D6: separate project, complete production-only setup, format 3 sample, existing-data refusal, restricted runtime copies and separate database password mount. Remove obsolete helper commands, pre-auth repair, digest receipts, flat template logic, SQL gate and wrapper. Run `mise exec -- go -C tool/evaluation/helper test -count=1 .` for 66–71. Check 46–59 on the finished stack in 5.3.
- [ ] 3.3 Remove the seven historical upgrade cases and private helpers, two obsolete Go repair cases, historical fixture builder and all previous-bundle CI inputs. Keep 62, its helpers, `dead-letters` and the recipe's separate exit tests. Check that the isolated production case needs only the current bundle and proves actor, delivery and session cleanup in 5.3. No server parser, marker or migration edits.

## 4. Bridge, dependency order and failure cases

- [ ] 4.1 Verify A2 first on the disposable Engine runners. Check a routed attempt against a test-owned unpublished bridge listener with a reachable host control and observable refusal or Docker drop. Missing proof stops this task. Write 06–12, 14–19 and the PC2 checks in 25–26 before changing the stack. Establish failures against the old daemon guard, namespace, publications or compiled bind as appropriate.
- [ ] 4.2 Implement D1–D2. Delete both relay services, commands, socket volume, health transport, cleanup and three relay tests. Use Docker publications, stock HTTP probes, service DNS, dedicated SCRAM database, existing stream validation and the production image entrypoint. Adapt broker probes, startup barriers, collision and real migration failure fixtures. Check 06–14, 16, 18–19 and 61. Reserve hosted-only daemon and decoy cases for CI. Verify 15, 17 and 25–26 against the complete demo and native runs.
- [ ] 4.3 Re-run 35–37 and 44–45 to preserve direct production and non-packaging loopback behavior. Confirm 13 and 14 prove pressure and held-delivery outcomes without using timeouts as evidence. Keep `restart: 'no'`, log limits and grace periods in the shipped stack.

## 5. Mail, demo and signed-in callers

- [ ] 5.1 Verify A1 before changing the demo: run the pinned sender's `wget` against its own test API with a JSON POST and verify GET returns the alert. Write 20, 22 and 63–65 first. Confirm the old host sender, missing SMTP overlay or ambient demo settings cannot satisfy the new checks.
- [ ] 5.2 Implement D7 and the demo part of D3. Move the catcher to `service:correlia`, the real sender to the bridge, and the sample submission and acknowledgement off the host. Exercise 20 and 63–65 with the real compiled package. Confirm exactly one TLS submission by DNS name, no accidental empty keys, no password in metadata and no stale runtime copy.
- [ ] 5.3 Run 07–23 and 46–65 against the shipped stack on the two hosted pairs, including one combined stop/start and recreation proof (22). Check current roles before protected browser and native calls. Keep the separate M4 signed-in Chrome cases 42–43 and run the existing three-engine forms walkthrough headlessly. Verify the setup, demo, monitoring, stop and recreation steps from 1.2, without touching any installed project.

## 6. Native proof and required CI results

- [ ] 6.1 Adapt the native harness to consume the shipped bundle. Exercise 24–34 first, showing a missing wildcard override fails 25 and a wrong host publication fails 26. Keep LP1 in a test-only unexposed launch. Keep the wrong-owner test at the actual runtime boundary. Delete the separate native Compose and ingest fixture once the shipped stack proves the same behavior.
- [ ] 6.2 Run the checked assembly on native amd64 and arm64. Verify 24–34 including real PID sockets and actual host publications. Keep both supported Docker pairs, the single build prerequisite and all result and verification outputs. Run 38–41 and the isolated bundle checks. Confirm failures or missing results still block Linux verification and each runner cleans up only its own resources.
- [ ] 6.3 Reconcile the test map with the final names and receipts. Check all 39 scenarios, the size limits, `mise exec -- openspec validate production-compose --strict` and the installation instructions against the verified commands. No push, publication, HTTPS or systemd work belongs to this task.
