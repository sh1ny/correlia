# A5. Reaping precedes exit notification

Linux x86-64, Ubuntu 24.04 on WSL2, kernel `6.18.33.2-microsoft-standard-WSL2`, glibc 2.39. Dart 3.13.7, SDK revision
`416e33b0ffaef062a60ec966bb8c82ed2b83f128`.

- [runtime/bin/process_linux.cc:183–213](https://github.com/dart-lang/sdk/blob/416e33b0ffaef062a60ec966bb8c82ed2b83f128/runtime/bin/process_linux.cc#L183-L213):
  the exit handler calls `wait(&status)` at line 199, equivalent to `waitpid(-1, &status, 0)`.
  Only after that returns a PID does it look up the pipe and write the two integers at lines 209–213.
- `lib/_internal/vm/bin/process_patch.dart:448–480` in the installed SDK: the listener waits for
  all eight bytes, then `handleExit` completes `_exitCode` at line 464. Lines 572–573 return that
  future from `Process.exitCode`.

A local `strace -f` of `Process.start` showed `wait4(-1, …, 0, NULL)` return PID 874667 with status
42 before the notification pipe carried eight bytes. After `await child.exitCode`, `/proc/874667`
was absent. A descendant still held both output pipes open until the caller released it through a FIFO.
Neither pipe had delivered EOF when the future completed. Reaping can free a PID even before the
caller observes completion. Signal through the pidfd, never the saved number.
