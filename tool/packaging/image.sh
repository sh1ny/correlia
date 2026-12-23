#!/usr/bin/env bash
# Builds, checks and loads the candidate image of this machine's CPU. Publishes nothing.
set -euo pipefail
umask 022

if [[ $# -ne 2 ]]; then
  echo 'Usage: bash tool/packaging/image.sh <candidate archive> <image name>' >&2
  exit 2
fi
candidate=$(realpath -- "$1")
image=$2
case $(uname -s)-$(uname -m) in
  Linux-x86_64) arch=amd64 ;;
  Linux-aarch64) arch=arm64 ;;
  *) echo 'Build candidate images on Linux x86-64 or arm64' >&2; exit 2 ;;
esac
packaging=$(realpath -- "$(dirname -- "$0")")
scratch=$(mktemp -d -- "$(dirname -- "$candidate")/.correlia-image.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
mkdir -- "$scratch/stage"
tar --extract --preserve-permissions --file "$candidate" --directory "$scratch/stage"
python3 -I "$packaging/check.py" stage "$scratch/stage"

# Provenance would add a second manifest, and a copy could then select the wrong CPU.
docker buildx build --quiet --provenance=false --platform "linux/$arch" --file "$packaging/Dockerfile" \
  --tag "$image" --output "type=oci,dest=$scratch/image.tar" "$scratch/stage"
python3 -I "$packaging/check.py" archive "$scratch/stage" "$scratch/image.tar" "$arch"
docker load --quiet --input "$scratch/image.tar"
