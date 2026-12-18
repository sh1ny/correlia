# Review

## Metadata

- **Round:** 25
- **Prior round:** 24 (REVISE)
- **Reviewer:** cross-model CLI (omp, openai-codex/gpt-6.3-astra)
- **Reviewed:** Proposal, FULL design, all five spec deltas, existing output-delivery and plugin-supervision specs, ADRs 0014/0018/0020/0025/0026, architecture index, M10 foundations roadmap, D33/D36, project testing and Dart rules, and the cited Dart, Go, Python, SQL, shell, mise and CI sources. Tracking was checked against the worktree’s Git index directly because `git ls-files` was unavailable.

## Findings

### Critical (blocking)

None.

### Moderate

**M1 — The new development-server directory has no creation-mode rule for its parents.**

D8 specifies a unique 0700 directory under `correlia_server/.serverpod/run-plugins/`, but does not specify how the two intermediate directories are created. `mise.toml:76-80` depends only on setup, and `tool/lib/src/setup.dart` creates the passwords file, not those directories.

On a clean checkout with creation mask 0002, ordinary recursive directory creation leaves intermediate directories group-writable. D17 then rejects the private copy even when its own mode is 0700. The fourth regression test could also pass for the wrong reason: rejection of an unsafe parent rather than absence of the executable.

Specify owner-only creation of missing intermediate directories, refusal of unsafe existing parents without changing them, and a 0002 test covering both populated and empty private copies. Assert the missing-executable reason in the historical-work case.

**M2 — The historical-work regression needs an explicit test-mode launch path.**

D8's fourth `run` test requires holding the server before historical plugin launch. The current task runs `dart run bin/main.dart` (`mise.toml:76-80`). The existing barrier requires **both** test mode and the `correlia.testHooks` compile-time define (`ingest_test_gates.dart:13-45`). Setting the gate environment variable alone does nothing. The ordinary development configuration also uses fixed ports and `.serverpod/development/pgdata`.

Specify that the regression invokes the same directory-selection and copying code as `run`, but launches the test-mode entry point with the compile-time hooks enabled and an isolated embedded database. Await the gate’s entered marker before creating the build directory. This avoids testing against the developer’s server state or relying on scheduling.

**M3 — The namespace harness does not specify a trusted mode for its new root.**

D12 supplies `/bin` and `/tmp`, but a tmpfs root defaults to mode 1777 unless configured otherwise. Being owned by namespace root is insufficient under D17. After `pivot_root`, the control can therefore fail on `/` before reaching the mount check or handshake.

Mount the tmpfs with an explicit trusted root mode, create `/plugins` with mode 0700, and assert both modes in A7 before launching the control. Also cite `.github/workflows/ci.yml:120-122` for the runner image; the current A7 citation at `:129-138` establishes the namespace prerequisites, not the image.

**M4 — The slow-runner protection covers conformance but not the new supervisor integration cases.**

D10 gives conformance sessions generous guards. D8 and the supervision delta additionally require successful real launches, readiness, historical-version delivery and mixed-format delivery through the supervisor.

`plugin_supervisor.dart:349-377` uses `OutputPluginConnection.start` and its health check. That connection independently caps startup at ten seconds and health at two seconds (`output_plugin_connection.dart:235-237,453-455`). Increasing `SupervisionDurations` alone cannot remove those caps. A slow runner can consequently turn a correct launch into backoff in the new positive tests.

Specify a test-only deadline override through the supervisor’s actual production-connection path, retaining production defaults, or separate the deterministic supervisor assertions from the real-process verification using an injected connection boundary. Keep explicit triggers for timeout outcomes.

**M5 — The lockfile hand-edit analysis overstates what the activation fence protects.**

The FULL design’s *Flow & State Gaps* says a hand edit either fails activation or changes only the report and verify results, never what launch accepts.

`config_repository.dart:206-255` permits a new snapshot at a higher revision when its activation conditions hold. A canonical hand-edited checksum for an existing version can therefore enter a newly published definition at that revision. New intents can launch those new bytes under the same name and version; previously pinned intents cannot.

Correct the statement to distinguish immutable **published definitions** from the installer’s write-once policy. Carry that distinction into the operator guidance for recovery and unsupported lockfile edits. No change to the owner’s pinning decision is necessary.

### Suggestions

None.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

CHANGES_APPLIED: yes

## Rebuttals

- **Round 24 C1:** Accepted. Always selecting a private directory closes the absent-at-startup race. The admission query selects historical queued work independently of the active configuration (`plugin_admission_repository.dart:34-48`). M1 and M2 concern the new directory’s creation and the regression’s execution, not the correctness of that decision.
- **Round 24 M1:** Accepted for the reported omissions. `/bin/sh` and a writable temporary directory are real launch dependencies (`plugin_host.dart:299-315,599-610`). A7 now requires a health answer rather than treating probe startup as sufficient. M3 concerns the separate tmpfs root mode.
- **Round 24 M2:** Accepted. The supervision delta now prohibits both reserved files by name or device and inode, and includes the matching-pin install-lock scenario.
- **Round 24 M3:** Accepted. C62 has one destination, ADR 0045, and appears in its recording list.
- The canonical definition digest, full platform-map pinning, API publication requirement, NUL-safe admission projection, no-replace executable publication and separate controller-shutdown check are consistent with the cited code and applicable ADRs.