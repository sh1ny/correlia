# A3. Installer lock lifetime

Linux x86-64, Ubuntu 24.04 on WSL2, kernel `6.18.33.2-microsoft-standard-WSL2`, glibc 2.39. Dart 3.13.7. Two Dart processes opened the same private file independently through
`dart:ffi`. The child called `flock(fd, LOCK_EX | LOCK_NB)`, opened and closed another descriptor
of the same file, wrote a readiness line and blocked on stdin. The parent waited for that line
before trying the same flags on its descriptor.

```text
locked; other descriptor closed
flock=-1 errno=11
exit=-9 flock=0
```

Errno 11 is `EWOULDBLOCK`. Closing the unrelated descriptor left the lock intact. After sending
SIGKILL and awaiting `exitCode`, the parent acquired the lock on the same descriptor without a retry
loop. The lock belongs to the open file description, not every descriptor for that inode.
