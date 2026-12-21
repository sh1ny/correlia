# A2. Install filesystem primitives

Linux x86-64, Ubuntu 24.04 on WSL2, kernel `6.18.33.2-microsoft-standard-WSL2`, glibc 2.39. Both local runs exited 0 with Dart 3.13.7 and the Ubuntu `acl` tools on `PATH`.

```sh
probe=correlia_server/tool/probes/install_fs_probe.dart
mise exec -- dart "$probe" .
mountpoint=$(mktemp -d)
mise exec -- unshare --user --map-root-user --map-auto --mount -- sh -ec '
  mount --make-rprivate /
  mount -t tmpfs -o mode=0755 tmpfs "$1"
  exec dart "$2" "$1"
' probe "$mountpoint" "$probe"
rmdir "$mountpoint"
```

| Check | Worktree ext4 | Private tmpfs |
|---|---|---|
| `STATX_MNT_ID`, distinct from `/proc` | 82 | 434 |
| `RENAME_NOREPLACE`, absent then existing | success, errno 17 | success, errno 17 |
| `O_TMPFILE` linked through `/proc/self/fd`, absent then existing | success, errno 17 | success, errno 17 |
| Mapped UID named in default ACL | 0 | 1 |
| Mode, ACL mask, named user's effective permissions | 0600, `---`, `---` | 0600, `---`, `---` |

Both mounts gave these results in a separate directory without a default ACL. Each child started
under its own mask. It checked the directory from the parent before restoring and opening it.

| Mask | File before and after `fchmod` | Directory before and after `fchmodat` |
|---|---|---|
| 0777 | 0000 → 0600 | 0000 → 0700 |
| 0077 | 0600 → 0600 | 0700 → 0700 |
| 0002 | 0600 → 0600 | 0700 → 0700 |

The CI workflow test failed on the missing step, then all 15 workflow tests passed. The plugin
job runs `bash tool/ci_install_fs.sh` before the tier on ext4, XFS, Btrfs, tmpfs and overlayfs.
The two local results make no claim about the other three filesystems. An unsupported operation
means install must fail naming it, not fall back to overwriting an existing file.
