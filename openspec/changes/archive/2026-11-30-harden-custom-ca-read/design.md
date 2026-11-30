# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The sender reads the configured CA through the disk reader and passes the bytes to TLS (`correlia_icinga2_notify/lib/src/sender.dart:127-136`, `correlia_icinga2_notify/lib/src/sender.dart:263-272`; `correlia_icinga2_notify/lib/src/files.dart:31-44`). |
| T2 State | No | The CA is loaded into a TLS context created for one delivery (`correlia_icinga2_notify/lib/src/sender.dart:127-135`). |
| T3 Concurrency | Yes | The deadline can finish the run while delivery is waiting for file I/O (`correlia_icinga2_notify/lib/src/sender.dart:62-88`, `correlia_icinga2_notify/lib/src/sender.dart:127-136`). |
| T4 Boundaries | Yes | The proposed reader calls the Linux file-descriptor API behind the existing file I/O interface (`correlia_icinga2_notify/lib/src/files.dart:18-29`). |
| T5 Volume | No | The CA limit and the extra byte already bound the read (`correlia_icinga2_notify/lib/src/sender.dart:14-15`, `correlia_icinga2_notify/lib/src/sender.dart:242-248`). |
| T6 Risk | Yes | The loaded bytes determine the HTTPS trust roots (`correlia_icinga2_notify/lib/src/sender.dart:127-135`). |

TIER: FULL

## Context

See [proposal.md](proposal.md). The `--ca-file` branch loads the configured file before setting up the HTTPS client. It does not use the bundle list (`correlia_icinga2_notify/lib/src/sender.dart:127-144`, `correlia_icinga2_notify/lib/src/sender.dart:263-273`). Setup permits symbolic links under its file ownership and directory rules (`docs/ingest-pipeline.md:1152-1157`). The build targets Linux x64 and arm64 with one standalone executable per architecture (`mise.toml:95-101`; `tool/build_icinga2_notify.sh:30-38`).

## Decisions

### D1: Validate and read the same descriptor

- **Choice:** Keep one asynchronous custom CA read at the `SenderFiles` boundary. In `DiskFiles`, run a single native transaction in a worker isolate. Open the path read-only, nonblocking and close-on-exec, with no controlling terminal. Follow the configured symbolic link, if any. Check type, mode and size using Linux `fstat` on the descriptor, then read only from that descriptor and close it in `finally`.
- **Rejected:** Inspect or read the configured pathname again, because that would not make the descriptor the source of both metadata and bytes.
- **Reversal cost:** Low. Keep the native code private to this reader.
- **Important:** Yes. The descriptor identity is part of the trust contract.
- **Chosen by:** user.

### D2: Use the Linux kernel ABI for descriptor metadata

- **Choice:** Use Dart FFI and declare `ffi: 2.2.0`, the workspace's locked version, as a direct sender dependency (`pubspec.lock:292-299`). The build resolves the standalone package offline (`tool/build_icinga2_notify.sh:30-38`). Use libc for `open`, `read`, `close` and `syscall`, and Linux `fstat` for descriptor metadata. This requires neither a newer libc symbol nor a helper executable.
- **Rejected:** Use libc `statx`, which depends on a newer dynamically resolved symbol, or read from a procfs descriptor path, which adds a second pathname dependency.
- **Reversal cost:** Low. Only the descriptor metadata binding would change.
- **Important:** No. This is an internal binding to the existing Linux targets, without a new deployment requirement.
- **Chosen by:** agent.

### D3: Give the deadline precedence over the configured CA result

- **Choice:** The owner's direction was "Steady clock; refuse late results". Start a monotonic clock with the existing whole-run timer. For HTTPS with `--ca-file`, check expiry before consuming a read result, whether bytes or error. Check again before reporting a CA parse error or creating the client. Use the timer to finish the run when I/O has not returned.
- **Rejected:** Let the timer callback and read result race. Whether an expired CA load can affect delivery would depend on callback order.
- **Reversal cost:** Low.
- **Important:** Yes. This changes the result reported for late CA reads.
- **Chosen by:** user.

### D4: Report a failed open without a second lookup

- **Choice:** The owner's direction was "Just 'can't be read'; no second path check". Report all failed opens as `unreadable --ca-file`. Use `not_regular`, `ca_mode` and `too_large` when the file opens and its descriptor shows the corresponding condition.
- **Rejected:** Look up the pathname again after a failed open to choose the diagnostic. The second result would not describe an opened file.
- **Reversal cost:** Low.
- **Important:** Yes. This changes which diagnostic some invalid paths receive.
- **Chosen by:** user.

### D5: Refresh the qualified sender captures

- **Choice:** Run the existing webhook capture tool with the hardened Linux x64 binary on Icinga 2 2.13.14, 2.14.10, 2.15.7 and 2.16.6. Keep the release gate and CI unchanged. Do not publish an artifact.
- **Rejected:** Keep the previous captures. Their manifests describe a different sender build, which `correlia_icinga2_notify/test/binary_test.dart:117-131` rejects.
- **Reversal cost:** Low. Reverting the sender requires captures for the reverted binary.
- **Important:** Yes. The evidence determines which sender bundle the release task can publish.
- **Chosen by:** user. The owner approved the real recapture: "I am done, proceed."

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Configured `--ca-file` | Change other file readers | low | yes | user |
| D1 | File identity | Validate and read one descriptor | Inspect or read the configured path again | low | yes | user |
| D2 | Linux binding | `fstat` kernel ABI behind Dart FFI | libc `statx` or procfs descriptor paths | low | no | agent |
| D3 | CA deadline | Refuse late success and late error using a monotonic clock | Let callback order decide | low | yes | user |
| D4 | Failed open | `unreadable --ca-file`, no second lookup | Look up the path to choose a diagnostic | low | yes | user |
| D5 | Capture evidence | Recapture every supported Icinga 2 release with the hardened sender | Keep captures of the previous binary | low | yes | user |

## Assumptions

- **A1:** The binding must match the target headers and the native caller ABI. The table below gives the expected values from the Linux UAPI, not values inferred from a successful Dart cross-compile. Before implementation, check syscall numbers, `sizeof` and field offsets against the x64 and arm64 UAPI headers and check the libc types and variadic signatures. After the build, exercise both AOT binaries with real files. Depends on D2 and the reader implementation.

| Linux target | `fstat` number | Kernel `stat` bytes | `st_mode` offset, unsigned 32 bit | `st_size` offset, signed 64 bit | UAPI source |
|---|---|---|---|---|---|
| x64 | 5 | 144 | 24 | 48 | x86-64 `asm/unistd_64.h` and `asm/stat.h` |
| arm64 | 80 | 128 | 16 | 48 | arm64 `asm/unistd.h` and `asm/stat.h`, via `asm-generic` |

On both targets, bind `open` as `int open(const char *, int, ...)` with an explicit variadic `mode_t` argument of zero. Bind `syscall` as `long syscall(long, ...)` with the descriptor and metadata address in the variadic part, and `read` with `size_t` and `ssize_t`. Bind `close` with `int` argument and return. Use non-leaf FFI calls for these file operations, which can block. Use the Linux definitions of `O_RDONLY`, `O_NONBLOCK`, `O_CLOEXEC`, `O_NOCTTY`, `S_IFMT` and `S_IFREG`. Do not use libc's `struct stat` to model a Linux syscall buffer.

## Carried constraints

- **C1:** Type, mode and size come from the descriptor that supplies the custom CA bytes. Kind: invariant. Destination: spec: specs/integration-icinga2/spec.md → Requirement: Sender transport and diagnostics.
- **C2:** Custom CA file I/O leaves the sender isolate free to report a deadline. Kind: invariant. Destination: doc comment: correlia_icinga2_notify/lib/src/files.dart SenderFiles.readCustomCa.
- **C3:** After reporting a result, the CLI exits without waiting for file I/O it abandoned. Kind: invariant. Destination: doc comment: correlia_icinga2_notify/bin/main.dart main.
- **C4:** The configured CA deadline takes precedence over late read results and late parse failures, regardless of when the timer callback runs. The sender checks it before opening a client. Kind: invariant. Destination: doc comment: correlia_icinga2_notify/lib/src/sender.dart runSender.

## Diagrams (FULL)

### T1: Trust setup

```mermaid
flowchart LR
  Sender -->|configured path| DiskFiles
  DiskFiles -->|validated bytes| Sender
  Sender -->|CA bytes| TLS[HTTPS trust context]
```

### T3: Deadline and file read

```mermaid
sequenceDiagram
  participant S as Sender isolate
  participant W as CA reader isolate
  S->>W: Read configured CA
  alt Timer fires while read is pending
    Note over S: Return status 3 without waiting for the reader
  else Read resolves before the timer callback
    W-->>S: Bytes or configuration error
    Note over S: Check the monotonic deadline before using either result
    Note over S: Recheck before reporting a parse failure or creating the client
  end
```

### T4: Descriptor ownership

```mermaid
flowchart LR
  P[Configured path] -->|open once| F[Owned descriptor]
  F --> M[Check descriptor metadata]
  M -->|allowed| R[Read descriptor]
  M -->|refused| C[Close descriptor]
  R --> C
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| File descriptor and native buffers | CA reader isolate | One custom CA read | Free buffers and close each acquired descriptor once when the worker unwinds. If the CLI exits first, the OS reclaims them. | Open descriptor and its buffers |
| Accepted CA bytes | Sender isolate after the read returns | HTTPS trust setup | Copy into a Dart-owned `Uint8List` before freeing the native buffer. Discard on failure or abandonment. | Dart-owned bounded read result |
| Completion of delivery | Sender isolate | One run | The timer finishes pending I/O. The monotonic deadline decides whether a configured CA result is still usable. | Completion flag and monotonic clock |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Custom CA reader | Open, metadata or read fails | Exit 2 with `unreadable --ca-file`. Close any descriptor acquired. Do not look up the path again or fall back to the bundle. | The sender does not retry. | Icinga 2 log |
| Custom CA reader | Open descriptor is not a regular file, has forbidden mode bits, or reports a size above the limit | Exit 2 with `not_regular --ca-file`, `ca_mode --ca-file` or `too_large --ca-file`, respectively. Check in that order. Close the descriptor without reading. | The sender does not retry. | Icinga 2 log |
| Custom CA reader | Bytes read after passing the metadata checks exceed the limit | Exit 2 with `too_large --ca-file`. Read no more than the limit plus one byte and close the descriptor. | The sender does not retry. | Icinga 2 log |
| Sender / HTTPS trust | Certificate parsing fails | Before expiry, exit 2 with `invalid_ca --ca-file`. At or after expiry, exit 3 with `deadline`. | The sender does not retry. | Icinga 2 log |
| Sender / HTTPS trust | Pending or late CA load reaches the deadline | Exit 3 with `deadline`. Do not create a client. The CLI flushes stderr and exits without waiting for the read (`correlia_icinga2_notify/bin/main.dart:5-8`). | The sender does not retry. | Icinga 2 log |

## Resource Bounds (FULL)

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| CA bytes | 1 MiB plus one byte read at most | Reject above 1 MiB. Check the reported size before reading, and the amount read independently. | Existing whole-run deadline | Larger files still do not increase the read bound. |
| Native work | One worker and one descriptor per custom CA delivery. No shared queue or cache. | Return or close on error; a pending read cannot hold the sender isolate. | The CLI exits on the delivery result. | Concurrent invocations have independent budgets. |

## Flow & State Gaps (FULL)

A short read is not EOF. Read until EOF, an error, or the amount exceeds the cap. A failed or partial read never reaches the trust context. A later notification opens and checks its own file. The file's deployment ownership rules still apply; this change does not promise an immutable copy of a file being edited in place.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Descriptor-bound metadata and read | Yes | The metadata must describe the file used for HTTPS trust. | A Dart API that exposes this same descriptor contract can replace the native binding. |
| Nonblocking open and worker isolate | Yes | A FIFO can be refused without waiting for a writer. Other file I/O must leave the deadline live. | A Dart file API that provides both properties can replace the worker. |
| Path-component checks or a shared file cache | No | Setup already requires trusted ownership of resolved paths (`docs/ingest-pipeline.md:1152-1157`); neither is needed for this read. | A separate change to the deployment trust contract. |

## Risks / Trade-offs

- A cross-compile cannot prove the libc binding works. Use the offline standalone build and test each AOT target with a valid CA, a mode-rejected CA and an oversized CA. The arm64 smoke test may run under local user-mode emulation. Do not count compilation alone as runtime evidence.
- A successful open does not make the size stable. Limit the bytes passed to the reader independently of the reported size.
- The capture and release gates require all listed releases of an architecture to have run the same sender and definitions (`docs/ingest-pipeline.md:1239-1247`). D5 replaces the earlier plan to leave those captures unchanged.

## Verification

- Test with a recording fake at the native call boundary, without changing any real path during the read. Assert that the reader opens once, checks and reads the same descriptor, stops before reading on metadata rejection and closes exactly once after success or failure. Drive short reads to the cap plus one and check that each requested read fits within the remaining allowance.
- Use a pending custom CA operation and a controlled monotonic clock. Test late success, late read error and a parse failure at expiry separately, with the timer callback held. Each must report `deadline` and open no TCP connection.
- In a local subprocess, use the same worker dispatch as `DiskFiles` and the same result, stderr flush and exit path as `bin/main.dart`. Inject the pending operation inside the dispatched worker, not in place of the dispatch. Trigger the deadline after the worker signals that it is pending. Keep the operation pending until the subprocess exits. Assert status 3 and exactly `deadline` and a newline on stderr. Use a generous outer hang guard to stop and reap the subprocess if it does not exit.
- Use real files for the valid TLS delivery, symbolic link, non-regular file, permissions, size and unreadable diagnostics. For the AOT smoke test, run the built sender against a loopback TLS receiver with disposable test inputs.
- Run `tool/icinga2_capture.sh` without `--stream` against all four listed releases. Run the Icinga 2 version matrix and the binary reproducibility test against the generated captures and manifests.

## ADRs

- **In force, constraining this change:** ADR 0014, Linux-first platform (`docs/adr/0014-linux-first-platform.md:21-28`).
- **To record during apply:** None.
