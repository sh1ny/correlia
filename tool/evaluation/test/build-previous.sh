#!/usr/bin/env bash
set -euo pipefail

# Build the pre-0026 runtime from its reviewed revision, without changing
# either the source checkout or the new image's tag.
root=$(git rev-parse --show-toplevel)
previous=4bd6800423232893443e8c060116cbc0504aaccd
out=$(realpath -m -- "$1")
scratch=$(mktemp -d "${RUNNER_TEMP:-/tmp}/correlia-m3c6-previous.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
old=$scratch/checkout
git clone --quiet --shared --no-tags "$root" "$old"
git -C "$old" switch --quiet --detach "$previous"
cp -a -- "$root/tool/evaluation" "$old/tool/evaluation"
mkdir -- "$out"
(cd "$old" && MISE_TRUSTED_CONFIG_PATHS="$old" mise exec -- bash tool/evaluation/build.sh "$out/same-plugin")

# A distinct executable that speaks the old version's normal plugin protocol.
context=$scratch/variant
mkdir -- "$context"
CGO_ENABLED=0 go -C "$old/plugins" build -mod=readonly -trimpath \
  -ldflags '-buildid=correlia-evaluation-previous-fixture' -o "$context/output-nats" ./output-nats
sha256sum < "$context/output-nats" | cut -d ' ' -f 1 > "$context/output-nats.sha256"
old_image=$(<"$out/same-plugin/image-reference")
variant="${old_image}-different"
printf '%s\n' 'ARG base' 'FROM ${base}' \
  'COPY --chmod=0700 output-nats /opt/correlia/plugins/output-nats' \
  'COPY output-nats.sha256 /opt/correlia/evaluation-inputs/output-nats.sha256' > "$context/Dockerfile"
docker build --build-arg "base=$old_image" --tag "$variant" "$context"
mkdir -- "$out/different-plugin"
for path in "$out/same-plugin/"*; do
  if [[ ${path##*/} != correlia-image.tar ]]; then cp -a -- "$path" "$out/different-plugin/"; fi
done
sed -i -- "s|$old_image|$variant|g" "$out/different-plugin/compose.yaml"
printf '%s\n' "$variant" > "$out/different-plugin/image-reference"
docker image save --output "$out/different-plugin/correlia-image.tar" "$variant"
docker image rm "$variant" "$old_image" >/dev/null
