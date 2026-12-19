# A4. Shell gate and child identity

Linux x86-64, Ubuntu 24.04 on WSL2, kernel `6.18.33.2-microsoft-standard-WSL2`, glibc 2.39. `/bin/sh` resolves to `/usr/bin/dash`.

A scratch parent opened a pidfd with `pidfd_open(pid, 0)` before writing to the shell's stdin.
Both that call and `pidfd_send_signal(fd, 0, NULL, 0)` succeeded via `libc.so.6`. The gate ran
`IFS= read -r g; [ "$g" = go ] && exec "$@"; exit 97` with `/bin/sh -c 'echo $$; cat'` as its
command. The parent wrote `go` and `preserved`, each with a newline, in a single pipe write.
The child started as PID 875690 and printed 875690 after `exec`, followed by `preserved`.
`pidfd_send_signal(fd, SIGKILL, NULL, 0)` returned 0 and the parent observed signal 9.

`strace -e trace=read,execve` on a separate run showed exactly three `read(0, …, 1)` calls
between the two `execve` calls. They returned `g`, `o` and newline, one byte apiece.

For the EOF case a separate process owned the only remaining write end of the pipe. Killing that
writer with SIGKILL produced no output from the gate and exit 97. The target did not run.
