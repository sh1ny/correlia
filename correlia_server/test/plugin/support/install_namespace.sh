#!/bin/bash
# Run only under unshare --user --mount --pid --fork. Do not mount anything
# until the child is PID 1 and mount events cannot propagate to the host.
set -euo pipefail
[[ $$ == 1 && $EUID == 0 ]]
mount --make-rprivate /
root=$1
mount -t tmpfs -o mode=0755 tmpfs "$root"
mkdir "$root"/{usr,lib,lib64,tmp,dev,plugins,proc,old}
chmod 0700 "$root/plugins"
chmod 1777 "$root/tmp"
for path in usr lib lib64; do
  mount --rbind "/$path" "$root/$path"
  # A single read-only remount can leave nested mounts writable.
  mounts=$(findmnt -rn -o TARGET -R "$root/$path")
  while IFS= read -r dir; do
    mount -o remount,bind,ro "$dir"
  done <<< "$mounts"
done
ln -s usr/bin "$root/bin"
for device in null zero urandom; do
  touch "$root/dev/$device"
  mount --bind "/dev/$device" "$root/dev/$device"
done
mount -t proc proc "$root/proc"
install -m 700 "$2" "$root/probe"
install -m 700 "$3" "$root/plugins/fixture"
shift 3
cd "$root"
pivot_root . old
cd /
umount -l /old
rmdir /old
export TMPDIR=/tmp
umask 0077
exec /probe "$@"
