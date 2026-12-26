#!/usr/bin/env bash
# Packs one commit as the source archive of a release, with its checksum. Publishes nothing.
set -euo pipefail

cd -- "$(dirname -- "$0")/../.."
fail() {
  printf '%s\n' "$1" >&2
  exit 1
}
if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo 'Usage: mise run package:build -- <new output directory> [commit]' >&2
  exit 2
fi
out=$(realpath -m -- "$1")
commit=$(git rev-parse --verify --end-of-options "${2:-HEAD}^{commit}")

# Everything comes from the commit, so local edits and untracked files cannot enter the archive.
version=$(git show "$commit:VERSION")
number='(0|[1-9][0-9]*)'
[[ $version =~ ^$number\.$number\.$number(-rc\.[1-9][0-9]*)?$ ]] ||
  fail 'VERSION must hold one version such as 1.2.3 or 1.2.3-rc.4'
compose=$(git show "$commit:tool/evaluation/bundle/compose.yaml")
[[ $compose$'\n' == *$'\nx-app-image: &app-image\n  image: ${CORRELIA_IMAGE:-correlia:'"$version"$'}\n'* ]] ||
  fail "The default image in tool/evaluation/bundle/compose.yaml must be correlia:$version"
notes=$(git show "$commit:changes/$version.md")
[[ $notes == *[![:space:]]* ]] || fail "changes/$version.md is empty"

mkdir -p -- "$(dirname -- "$out")"
mkdir -- "$out"
name=correlia-$version-source.tar.gz
git -c tar.umask=0022 archive --format=tar.gz --prefix="correlia-$version/" -o "$out/$name" "$commit"
cd -- "$out"
sha256sum "$name" > SHA256SUMS
printf 'Version %s from commit %s\n' "$version" "$commit"
sha256sum "$name" SHA256SUMS
