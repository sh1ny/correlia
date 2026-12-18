# Review

## Metadata

- **Round:** 6
- **Prior round:** 5 (REVISE)
- **Reviewer:** cross-model CLI (omp, openai-codex/gpt-6.3-astra)
- **Reviewed:** Proposal, FULL design, all four specification deltas, existing `output-delivery` and `plugin-supervision` specifications, ADRs 0014, 0018, 0020, 0025 and 0026, architecture index, M10 foundations roadmap, D33 and D36, and supplied repository rules. All cited ranges in `bootstrap.dart`, `source_config.dart`, `config_repository.dart`, `ingest_startup.dart`, `ingest_workers.dart`, `queue_intents.dart`, `row_decode.dart`, `plugin_supervisor.dart`, `plugin_executable.dart`, `output_plugin_connection.dart`, `plugin_host.dart`, `plugin_rpc_connection.dart`, `bounded_channel.dart`, `openssl_socket.dart`, `inputs.dart`, `staging.dart`, `icinga2_capture_staging_test.dart`, `natsdev.dart`, `output-production/main.go`, `output-nats/{main,config,publish,stdin}.go`, `tool/natsdev/main.go`, `mise.toml`, `test_command.dart`, `ci.yml` and `evaluation/build.sh`. Also inspected the status repository, protocol and NATS tests, and NATS connection helpers. Source tracking was checked against the worktree Git index directly because `git ls-files` was unavailable. The explicitly requested draft artifacts were not in that index.

## Findings

### Critical (blocking)

**C1 — D7 changes a hard-linked file before rejecting it.**

Step 1 runs `chmod 0600` before checking the lock file's link count. Suppose `.correlia-plugins.lock` is a hard link to an installed executable with mode 0700. The installer removes its execute bit, then discovers the second link and refuses. A subsequent launch fails even though the install was rejected. A hard link to a group-writable lockfile is worse: the installer makes that lockfile appear safe without revoking an existing writer's descriptor.

Check ownership, regular-file type and link count before changing an existing lock file's mode. Repeat the identity and link-count check under the lock. Add a refusal scenario proving that the other name's mode and bytes remain unchanged.

**C2 — D7 still permits publication before all executable state is durable.**

Step 6 syncs `_installed` and its descendants, but not the plugin directory containing the newly created `_installed` entry. Step 7 first renames the lockfile and only then syncs that directory. A crash between those operations lacks the ordering guarantee required by *Install safety and recovery*.

There is a second gap: step 5 changes the mode of an adopted or repaired executable but never syncs that file afterward. Syncing its directory does not guarantee persistence of the inode's changed mode. A successful repair can therefore revert to a non-executable file after a crash.

Sync adopted executables and changed executable metadata, then sync the entire directory chain through the plugin directory **before** publishing a new lockfile. Retain the final directory sync after publication. Cover first-install directory creation and mode-only repair separately.

**C3 — Staging can recreate the writable-descriptor race that round 5 closed for existing files.**

D7 step 5 says to copy into a temporary file and then set mode 0700. The layout permits existing directories with mode 0755, and the installation specification explicitly supports a permissive creation mask. A temporary file created with ordinary writable creation permissions can consequently be opened by another user before `chmod`. That descriptor survives the mode change, hash check and rename.

This contradicts D8's reliance on the installer never exposing executable bytes to another writer. The same issue applies to the temporary lockfile in step 7.

Require exclusive, owner-only creation of temporary files and owner-only creation of new directories from the outset. Do not rely on a subsequent chmod to establish the initial protection. Add a permissive-mask scenario that checks the staging phase, not just the final modes.

**C4 — The wrong-cookie handshake case depends on an expected hang-guard expiry.**

D9 keeps stdin open and says the check judges only after exit and both pipes end. Its `ignore-cookie` fixture deliberately enters stock `plugin.Serve`. The fixture's existing watcher exits on stdin EOF (`output-production/main.go:155-166`), which the check is withholding. Consequently the described fixture need not exit until the guard fires. D10 provides explicit triggers for the stay-alive modes, but not a handshake-driven termination path for this case.

Recognizing a complete handshake must initiate cleanup immediately, without waiting for spontaneous exit. Retain the handshake as the primary failure, drain and reap, then render the result. Reserve the real guard for unexpected hangs. The negative test must synchronize on receipt of the handshake, not on elapsed time.

### Moderate

**M1 — The hard-link acceptance scenario has an impossible ordering.**

*Install sources → Source hard-linked to the lock file* starts the second installer after the first has read its sources, but requires the first to refuse before opening any source. It also expects the second to acquire a lock whose persistent file still has two links.

Replace this with an explicit barrier after acquisition and before the under-lock link-count check. Exercise contention there, then verify refusal and unchanged aliases. Remove the extra link before demonstrating a successful subsequent install.

**M2 — D9 cannot attribute a frame failure reliably from the currently awaited application call.**

`bounded_channel.dart:96-107,157-176` selects a limit by RPC path but records only one connector-wide `FormatException`. `plugin_rpc_connection.dart:121,134-137` starts a concurrent forwarded-stdio call. An oversized forwarded-stdio frame while `Configure` is outstanding can therefore be misreported as a 64 KiB Configure violation. A later error can also overwrite the earlier failure.

Retain the rejecting stream's RPC path and reason at the point of rejection. Attribute failures by that evidence, not by which application call happens to be awaiting an answer. Add a concurrent-stdio failure scenario.

**M3 — The production frame-classification claim overstates the cited code.**

The context says frame failures are classified first, and D9 repeats that claim. In `output_plugin_connection.dart:416-422`, an existing `OutputPluginException` wins before the `frameFailure` guard. The latter also classifies any recorded frame failure as `plugin_metadata_invalid`, without distinguishing oversized from compressed or truncated frames.

Correct the claim and distinguish the suite's more precise diagnostic from the production classification that the extraction promises to preserve. Otherwise the implementation can inadvertently change production error precedence.

**M4 — The early-exit negative test lacks an ordering barrier.**

D9 proposes `exit-after-health` and checks whether the exit future has completed when the suite reaches stdin closure. Receiving the health response does not order the host's exit notification before that closure. `plugin_host.dart:213` exposes an independent process-exit future.

On a slow runner the same fixture can pass or fail depending on scheduling. Hold the negative test immediately before stdin closure until the exit future has completed, then release it and assert `exit before stdin close`. Keep that barrier out of normal sessions.

**M5 — The partial-stdout stay-alive test can classify the wrong failure.**

D9 fires the injected guard after a fixture marker appears. A marker written after the fixture's stdout write does not establish that the Dart stdout listener has consumed the bytes. The guard can therefore classify `partial-stdout-stay` as `no exit on wrong cookie` instead of reporting the byte count.

Synchronize on observed bytes for this mode, or defer final classification until the killed process has been reaped and both pipes drained. The explicit guard must not make the result depend on pipe scheduling.

**M6 — D10 does not connect the setup deadline to the process doing setup.**

`NatsTestServer.start` in `test/plugin/support/natsdev.dart:80-128` starts `natsdev serve` and reads its readiness line. Stream provisioning is a different command, `natsdev stream`, with its own parser and deadlines (`tool/natsdev/main.go:215-251`). Passing three flags through the existing startup helper does not establish that the stream command receives its setup limit.

Identify the owner of the stream subprocess, pass the setup limit to that invocation, and specify its completion acknowledgement, stdin lease and awaited exit. Otherwise the suite can retain the existing short setup timeout despite D10.

**M7 — The forwarded-stdio exception disagrees with the specification.**

D9 treats `UNIMPLEMENTED` as absence of forwarded output. *Complete output observation* says a forwarded-stream error before stdin close fails the check, without that exception. A plugin that does not implement forwarding therefore has two incompatible outcomes.

Make the exception explicit in the requirement and add a scenario distinguishing an unsupported forwarding service from a forwarding transport failure.

**M8 — The design does not define whether output violations in other checks count.**

D9 gives every check a separate session. The specification requires rejection of extra stdout after handshake and non-JSON stderr, but the design only says that checks which read output wait for complete observation. A plugin can behave correctly during identification and lifecycle checks, then write an extra stdout line or a plain stderr diagnostic only during `Deliver`.

Require the common session finalizer to apply the output rules to every successful launch, including configuration rejection and delivery sessions. Identify the originating check and transport in the failure.

**M9 — The single-link argument is stronger than the evidence supports.**

D7 and C26 say one link means no other name for the file exists. Linux bind mounts can expose the same inode through another pathname without increasing its hard-link count. The existing staging test proves cross-process exclusion, not the absence of such aliases. Opening and closing that source can still release the installer's record lock.

Compare source device/inode identity with the held lock before opening a source, or explicitly constrain and document the supported filesystem topology. Preserve the refusal-before-open rule.

**M10 — Several carried constraints are missing.**

The following decisions establish rules that a later change could remove without encountering the current carried entries:

- D7's rejection of a blocking installer lock: preserve immediate refusal rather than waiting indefinitely. Destination: `PluginInstaller.install` doc comment.
- D9's classification of forwarded-stream termination by stdin-close phase rather than exit-notification order. C19 states completion conditions, not this ordering rule. Destination: `ConformanceSession.finish` doc comment.
- D10's explicit triggering of negative-test deadlines only after the corresponding event is observed. C6 covers elapsed-time assertions but does not preserve this synchronization requirement. Destination: `ConformanceProfile` doc comment.
- D2's rejection of a bare checksum string to preserve an extensible platform-entry shape. Destination: ADR 0045.

Give each its own single destination.

### Suggestions

**S1 — Make the install sequence diagram's terminal branches explicit.**

The diagram uses `opt` for `unchanged` and `repaired`, then continues into the subsequent commit steps. Use mutually exclusive branches or explicit termination so the diagram cannot be read as authorizing a lockfile rewrite after either outcome.

## Verdict

VERDICT: REVISE

## Required Changes

Resolve C1–C4 before approval. Reconcile the remaining specification, attribution, synchronization and carried-constraint findings in the revised design.

CHANGES_APPLIED: n/a

## Rebuttals

The revised design correctly preserves the pinned checksum map across platforms, refuses replacement of existing executable bytes, and keeps the duplicate-result fixture's count unchanged so it reaches the intended validation branch. The revised forwarded-error ordering also addresses the previous exit-notification race.

Those fixes stand. The remaining blockers concern operations before the new safety checks, durability outside the directories already covered, and a negative-test shutdown dependency. No files were modified.