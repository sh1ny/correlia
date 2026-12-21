# Review

## Metadata

- **Round:** 27
- **Prior round:** 26 (APPROVE_WITH_CHANGES, changes re-checked `yes`). This full review follows the owner's test-isolation amendment to D12 (item 537, 2026-12-19), the State & Ownership row for private test trees, and tasks 3.3, 3.9, 11.1, 11.3 and 16.1.
- **Reviewer:** cross-model CLI (Claude, claude-opus-5-5)
- **Reviewed:** `proposal.md`, the full `design.md` (Triage through ADRs, with Assumptions and Carried constraints), `specs/workspace-tooling/spec.md`, `tasks.md` (groups 1–17, with 3.3–3.12, 11.1–11.3, 15.x and 16.1 read closely) and the prior `review.md`. For the amendment I re-read these sources: `correlia_server/test/plugin/support/plugin_fixture_suite.dart:25-144`, `:200-251`; `correlia_server/test/plugin/plugin_supervision_secrets_test.dart` (`:33`, `:107`, `:146`); `correlia_server/test/plugin/fileless_worker_test.dart:53-77`; `correlia_server/test/plugin/plugin_supervision_test.dart:50`; `tool/test/plugin_build_test.dart`; `correlia_server/test/e2e/enrichment_demo_e2e_test.dart:1-100`; `correlia_server/test/e2e/demo_run_process_test.dart` and `enrichment_demo_server_test.dart` (checkout setup); `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` (checkout setup); and `correlia_server/lib/src/plugin/plugin_host.dart:290-298`, `:410-418`, `:656-673`. I also ran a repository-wide search for `CORRELIA_PLUGIN_DIR` and `build/plugins` under `correlia_server/`, and checked the import list of `tool/test/*`. All of these are tracked regular files.
- **Recheck of round 27 (required changes and suggestions only):** `design.md` D8 (`:576-591`), D12 (`:1110-1231`), C64 (`:1386-1390`), `## State & Ownership` (`:1741-1751`) and `## Resource Bounds` (`:1766-1778`); `tasks.md` 3.3 (`:247`), 3.9 (`:253`), 11.1 (`:311`), 11.2 (`:312`), 11.3 (`:313`), 15.4 (`:346`) and 16.1 (`:350`). I did no other review work.

## Findings

### Critical (blocking)

None.

### Moderate

**M1: The owner's test-isolation rule has no carried constraint.** **Fixed:** C64 is in `## Carried constraints` (`design.md:1386-1390`), with kind "invariant" and the destination "doc comment: `tool/lib/src/private_tree.dart` `createPrivateTree`". D12's "Test isolation" paragraph cites it (`design.md:1180`), and task 3.3 writes it as the helper's doc comment (`tasks.md:247`).

The amendment adds an invariant that a future test can easily break: no test checks or changes the real checkout's modes, and every test path that D17 covers comes from the private-tree helper. Two examples of how it could break:

- a new test sets `CORRELIA_PLUGIN_DIR` under `Directory.current` or `/tmp`;
- a new test relies on the runner's umask.

None of the existing constraints covers this:

- C57 covers only private plugin copies.
- C60 covers only the fixture suite's two roots.
- C14 covers only conformance layouts.

`## Carried constraints` lists none of this, and no doc comment destination carries it. Under the rubric this is a Moderate finding.

**M2: No task says where the shared helper lives, but packages that cannot import each other both need it.** **Fixed:** D12 names `createPrivateTree` in `tool/lib/src/private_tree.dart`, exported by `package:correlia_tool/correlia_tool.dart`, with `correlia_tool` as a workspace dev dependency of `correlia_server` (`design.md:1185-1187`). Task 3.3 adds the helper, the export and the dependency (`tasks.md:247`). Task 11.1 runs the fixture build and launch verification through a child `dart test` in the copy's `correlia_server` (`tasks.md:311`).

Task 3.3 adds "the D12 helper" without naming a file. Its callers sit in two packages:

- **`tool/test` callers:** 3.9 (`plugin_build_test.dart`), 11.1, 11.2 and 16.1 (`tool/test/demo_plugin_dir_test.dart`).
- **`correlia_server/test` callers:** 3.4, 3.7, 3.8 and 11.3.

The `tool/test` files import only `correlia_tool`, `args`, `test` and `yaml`. Neither package's tests can import the other package's `test/` tree. So the D17 parent walk would end up in two copies that can drift, or the build fails on a cross-package import.

Task 11.1 has the same problem. It is a `tool`-tier test, but it asserts on "the fixture suite's `bin`" and "a launch verification from that `bin`". Both need `PluginFixtureSuite` (`correlia_server/test/plugin/support/plugin_fixture_suite.dart`, which builds from `Directory.current/test/plugin/fixtures/go`, `:100-106`) and `verifyPluginExecutable`. A `tool` test can reach neither directly.

**M3: The `run`-task tests (D8, task 11.2) are not placed in a scratch checkout.** **Fixed:** In D8, the four cases now each run "in a private scratch checkout from 3.9's tracked-input copy (D12)" (`design.md:579`). The historical case's e2e root is "inside its scratch checkout" (`design.md:588`). Task 11.2 places each case "in 3.9's scratch checkout inside 3.3's private tree, never the real `.serverpod/` or `build/`" (`tasks.md:312`).

The amendment says "Tests of `run`, demo and build commands use scratch checkouts". D8 and task 11.2 do not apply that:

- The historical case runs on "its own e2e root (`.serverpod/test-e2e/<test-id>/`)".
- The populated and empty cases run "with `.serverpod/` absent".
- The task's private directory lives under `correlia_server/.serverpod/run-plugins/`. Startup walks D17 through that directory's parents, and the task refuses an unsafe existing `.serverpod`.

In the real checkout, `.serverpod/` exists, so the "absent" cases cannot run there. Run there anyway, these cases would also check the real checkout's modes. That is exactly what the owner ruled out.

**M4: Task 16.1 does not name the demo tests that use the real checkout or `/tmp`, or say what their scratch checkouts contain.** **Fixed:** Task 16.1 now does the following (`tasks.md:350`):

- It moves `demo_run_process_test.dart:30` and `enrichment_demo_server_test.dart:34` to 3.3's helper.
- It runs `enrichment_demo_e2e_test.dart` and `browser_enrichment_demo_test.dart` in 3.9's scratch copy plus `correlia_server/tool/demo/`, migrations, web assets and the `correlia_flutter/` build inputs.
- It asserts the run paths, locks and console asset inside that copy.
- Its Verify adds "no demo test reads or writes the real `.serverpod/`".

Four existing demo tests are affected:

- **`enrichment_demo_e2e_test.dart`** runs `mise run demo:enrichment --check` with `Directory.current` as the checkout (`:14`, `:36`). It then asserts the real `.serverpod/demo/<id>`, `.serverpod/demo-locks/<id>.lock` and the console asset (`:74-88`).
- **`browser_enrichment_demo_test.dart`** uses `Directory.current` and its sibling `correlia_flutter`.
- **`demo_run_process_test.dart:30` and `enrichment_demo_server_test.dart:34`** create their checkouts under `Directory.systemTemp`. That is the sticky, world-writable `/tmp`, which the new demo D17 check (D12; `demo_os.py` `directory()`) refuses.

Task 16.1 says only "use private temporary trees… including the browser and command tests". It does not name these tests. It does not say what the scratch checkout must contain: unlike 3.9, it gives no input list, and the demo also builds the Flutter console. It also does not say the real-checkout assertions must move into the copy. As written, 16.1's Verify can pass with tests that still touch the real `.serverpod/`.

**M5: Directories left by killed test runs now pile up in the home directory, with no bound and no record.** **Fixed:**

- D12 names the trees `.correlia-test-<16 characters>` so leftovers can be identified (`design.md:1182-1183`).
- The State & Ownership row now covers every kind of tree and every creator, and leaves a killed run's tree for removal by hand (`design.md:1751`).
- `## Resource Bounds` gains a "Private test trees in the home directory" row that points to the development runbook (`design.md:1770`).
- Task 3.3 tests the prefix (`tasks.md:247`).
- Task 15.4 documents how to identify and remove abandoned trees without disturbing live tests (`tasks.md:346`).

The amendment moves every D17-covered test tree from `/tmp` to "directly under the invoking user's trusted home". The State & Ownership row says "a killed run's directory stays until removed by hand". Before the amendment, those leftovers sat in `/tmp`, which the system clears. Now they stay in the home directory indefinitely.

Each killed plugin-tier run leaves:

- the fixture suite's binary root, which holds every `go build ./cmd/...` output (eight commands after 13.1);
- private flat copies;
- conformance layouts;
- 3.9's scratch clones with their built `output-nats` and `natsdev`.

The tables also do not match the amendment:

- The State row names only the conformance layout's owners. The helper also serves `PluginFixtureSuite`, `privateFlatPluginCopy`, `plugin_build_test` and the demo and `run` scratch checkouts.
- `## Resource Bounds` has no row for these trees.
- The helper's directories have no fixed name prefix, so a developer cannot even identify them.

**M6: D12 still contains text the amendment made false.** **Fixed:**

- D12 now says the change "never changes the checkout or its parents". It adds that only live commands with plugin directories inside the checkout (`run` and the demo) check those parents, and that "Tests use private trees for layouts, sources and fixtures (C64)" (`design.md:1149-1151`).
- Mixed-format directories are built "in a private tree from D12's helper" (`design.md:1145-1146`).

There are two stale passages.

1. `design.md:1148-1150` says the checkout's parents "must already meet D17 … and the private-layout install fails naming the first unsafe parent otherwise". After the amendment, the private layout, its source copy (`privateFlatPluginCopy`) and the fixture binaries all live in the helper's tree under the home directory. That install never walks the checkout, so the claim is contradicted. The only things that still require the checkout to meet D17 are the live `run` task and the demo.
2. `design.md:1145-1146` says "Tests that need a mixed format 2 and format 3 directory build their own in a test temporary directory". Read literally, that means `Directory.systemTemp`, which D17 refuses at startup and launch. That contradicts the amendment's "for paths subject to D17, the helper…".

### Suggestions

**S1:** Add a case to 3.3 that makes the helper's setup fail after the directory was created, and asserts the directory is gone. The amendment says it is "remove[d] … including failed setup", but no task tests that path. **Fixed:** 3.3 now says "Fail setup after creation and assert cleanup" (`tasks.md:247`).

**S2:** Have 11.3 give the conformance helper a test-owned source directory, as 3.7 does for `privateFlatPluginCopy`, and name the test's tier. As written, it reads the checkout's `build/plugins/output-nats`, which exists only after `plugins:build` has run (tiers `plugin` and `e2e`, `tool/lib/src/test_command.dart:129-141`). **Fixed:** 11.3 now writes "failing plugin-tier tests … using a test-owned source directory" (`tasks.md:313`).

**S3:** If the owner wants leftovers reclaimed automatically rather than by hand (M5), here is one way that cannot race a live run:

1. Create each tree as `.correlia-test-new-<16>`.
2. `flock` an `owner.lock` file inside it and keep that descriptor open for the tree's life.
3. Rename the tree to `.correlia-test-<16>`.
4. Before creating a tree, sweep only `.correlia-test-<16>` siblings whose lock can be taken with `LOCK_EX | LOCK_NB`, deleting without following links.

**Declined by the author (optional):** Leftovers are removed by hand per M5, as recorded in `design.md:1751`, `:1770` and `tasks.md:346`.

## Verdict

The amendment's own citations hold:

- `PluginFixtureSuite` derives its scratch paths and `bin` from one root (`:54-75`, `:100-109`).
- It registers the built files without setting modes (`:100-141`).
- `dispose()` removes only that root (`:209-218`).
- The three `dispose()` callers are where D12 says (`plugin_supervision_test.dart:50`, `fileless_worker_test.dart:54`, `plugin_supervision_secrets_test.dart:146`).
- The secrets test passes the binary's parent as `CORRELIA_PLUGIN_DIR` (`:107`).

The search found no other test that sets `CORRELIA_PLUGIN_DIR` inside the checkout beyond the callers 3.7 and 3.8 already move. `nats_output_test.dart:168` and `nats_relay_deadline_test.dart:52` start `build/plugins/output-nats` directly through `OutputPluginConnection`, and the launch core stats only its socket directory and socket (`plugin_host.dart:293-297`, `:410-418`), so those tests do not depend on checkout modes.

Nothing since round 26 contradicts the specs or the in-force ADRs. The findings are gaps in how far the amendment reaches: one carried constraint is missing, the helper has no named location, three groups of tests are not yet isolated, and leftover trees are neither bounded nor recorded.

Recheck: all six required changes are applied in substance, with some rewording, at the locations cited under each finding. S1 and S2 are applied too. S3 was optional and the author declined it.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **(M1)** In `design.md` `## Carried constraints`, add: "**C64:** Tests never check or change the modes of the real checkout or its parents; only live commands and evidence runs may. Every test path subject to D17 comes from the D12 private-tree helper (a unique 0700 directory directly under the invoking user's home, created after a D17 check from `/`) or from an explicit base the test created inside such a tree; a group-write refusal sets the bit inside the test's own tree, and a creation-mask case runs in a child process. Kind: invariant. Destination: doc comment: `tool/lib/src/private_tree.dart` `createPrivateTree`". In D12's "Test isolation" paragraph, append " (C64)" after "No test checks or changes a real checkout's modes.". In `tasks.md` 3.3, add "Write C64 as the helper's doc comment." before "Verify:". **Applied:** `design.md:1386-1390`, `:1180`; `tasks.md:247`.
2. **(M2)** In D12's "Test isolation" paragraph, after "It sets the directory to 0700 and removes it after the test, including failed setup.", insert: "The helper is `createPrivateTree` in `tool/lib/src/private_tree.dart`, exported by `package:correlia_tool`; `correlia_server` takes `correlia_tool` as a workspace dev dependency, so the `tool/test` callers (3.9, 11.1, 11.2, 16.1) and the `correlia_server/test` callers (3.4, 3.7, 3.8, 11.3) share one implementation." In `tasks.md` 3.3, replace "Then add the helper." with "Then add the helper as `createPrivateTree` in `tool/lib/src/private_tree.dart`, exported by `package:correlia_tool`, and add `correlia_tool` as a dev dependency of `correlia_server`." In `tasks.md` 11.1, after "in a child under mask 0002,", insert "running the fixture-suite build and the launch verification as a child `dart test` in the copy's `correlia_server` (a `tool` test cannot import `PluginFixtureSuite` or `verifyPluginExecutable`),". **Applied:** `design.md:1185-1187`; `tasks.md:247`, `:311`.
3. **(M3)** In `design.md` D8, change "on its own e2e root (`.serverpod/test-e2e/<test-id>/`)" to "on its own e2e root (`.serverpod/test-e2e/<test-id>/` inside its scratch checkout)". After "The task's tests cover four cases:", insert "each in a scratch checkout made by 3.9's tracked-input copy inside a private tree (D12 test isolation), never the real checkout:". In `tasks.md` 11.2, after "the `run` task's four cases of D8", insert "(each in a scratch checkout made by 3.9's tracked-input copy inside 3.3's private tree, never the real checkout's `.serverpod/` or `build/`)". **Applied:** `design.md:579`, `:588`; `tasks.md:312`.
4. **(M4)** In `tasks.md` 16.1, replace "Use private temporary trees for every demo checkout subject to D17, including the browser and command tests." with "Move every demo test off the real checkout and off `/tmp`: `demo_run_process_test.dart:30` and `enrichment_demo_server_test.dart:34` make their checkouts with 3.3's helper; `enrichment_demo_e2e_test.dart` (today `Directory.current` at `:14`, `:36`, and real `.serverpod/demo`, `demo-locks` and console-asset assertions at `:74-88`) and `browser_enrichment_demo_test.dart` (today `Directory.current` and the sibling `correlia_flutter`) run in a scratch checkout made by 3.9's tracked-input copy plus the demo's own build inputs, `correlia_flutter/` included, inside a private tree, and assert the run directory, its lock and the console asset inside that copy." Append to 16.1's Verify: ", and no demo test reads or writes the real checkout's `.serverpod/`". **Applied:** `tasks.md:350`.
5. **(M5)** In D12's "Test isolation" paragraph, after "outside the checkout and `/tmp`.", insert "Its directories are named `.correlia-test-<16 characters>`, so leftovers are identifiable." In `## State & Ownership`, replace the "Private test layout" row with: "| Private test trees `~/.correlia-test-<16 characters>` (conformance layouts, fixture-suite binary roots, private flat copies, scratch checkouts) | The test or task that created it (`setUpAll`, `PluginFixtureSuite.dispose`, `privateFlatPluginCopy` callers, `plugin_build_test`, the `run` and demo tests, `plugin:conformance`) | One test or run | Removed by its creator, also after failed setup; a killed run's tree stays until removed by hand | n/a, disposable |". In `## Resource Bounds`, add: "| Private test trees in the home directory | One set per live test process; none for killed runs | A killed run leaves its trees, which can hold every fixture binary and a scratch clone's build output | none | Grows with killed runs until a developer deletes `~/.correlia-test-*`; the runbook's development section says so |". In `tasks.md` 3.3, add "and asserts the `.correlia-test-` prefix" after "outside the checkout". **Applied:** `design.md:1182-1183`, `:1751`, `:1770`; `tasks.md:247` (prefix), `:346` (runbook).
6. **(M6)** In `design.md` D12, replace "It never changes the checkout or its parents: they must already meet D17 (a checkout under a home directory the developer owns does), and the private-layout install fails naming the first unsafe parent otherwise." with "It never changes the checkout or its parents. Only live commands whose plugin directory lies inside the checkout (the `run` task's `.serverpod/run-plugins/` and the demo) require the checkout's parents to meet D17 and fail naming the first unsafe one; no test depends on them, since private layouts, their sources and fixture binaries live in private trees (C64)." In the same decision, replace "build their own in a test temporary directory" with "build their own in a private tree from the D12 helper". **Applied:** `design.md:1149-1151`, `:1145-1146`.

CHANGES_APPLIED: yes

## Rebuttals

- M1: fixed (`design.md:1386-1390`, `:1180`; `tasks.md:247`).
- M2: fixed (`design.md:1185-1187`; `tasks.md:247`, `:311`).
- M3: fixed (`design.md:579`, `:588`; `tasks.md:312`).
- M4: fixed (`tasks.md:350`).
- M5: fixed (`design.md:1182-1183`, `:1751`, `:1770`; `tasks.md:247`, `:346`).
- M6: fixed (`design.md:1145-1146`, `:1149-1151`).
- S1: fixed (`tasks.md:247`).
- S2: fixed (`tasks.md:313`).
- S3 was optional. Keep manual removal by the owner after a killed run per M5, rather than making tests delete directories they did not create.