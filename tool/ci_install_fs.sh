#!/usr/bin/env bash
# Run only on the disposable Linux CI runner. Never format a host device.
set -euo pipefail
sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends acl xfsprogs btrfs-progs
root=$(mktemp -d "${RUNNER_TEMP:?}/install-fs.XXXXXXXX")
mountpoint=$root/mount
cleanup() {
  if mountpoint -q "$mountpoint"; then sudo umount "$mountpoint" || exit 1; fi
  # The overlay work directory includes kernel-created root-only entries.
  sudo rm -rf -- "$root/work"
  rm -rf -- "$root"
}
trap cleanup EXIT
mkdir "$mountpoint" "$root"/{lower,upper,work}
for fs in ext4 xfs btrfs tmpfs overlay; do
  echo "Probing $fs"
  case "$fs" in
    tmpfs) sudo mount -t tmpfs -o size=32m tmpfs "$mountpoint" ;;
    overlay)
      sudo mount -t overlay overlay \
        -o "lowerdir=$root/lower,upperdir=$root/upper,workdir=$root/work" "$mountpoint" ;;
    *)
      image=$root/$fs.img
      truncate -s 512M "$image"
      "mkfs.$fs" "$image"
      sudo mount -t "$fs" -o loop "$image" "$mountpoint" ;;
  esac
  sudo chown "$(id -u):$(id -g)" "$mountpoint"
  mise exec -- dart correlia_server/tool/probes/install_fs_probe.dart "$mountpoint"
  sudo umount "$mountpoint"
done
