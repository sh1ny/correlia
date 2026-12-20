#!/usr/bin/env bash
set -euo pipefail

# Build the pre-0026 runtime from its reviewed revision, without changing
# either the source checkout or the new image's tag. That revision predates
# the packaging tools, so it is packaged with the tools of the last release
# before sign-in: newer tools build and configure a mail sender it lacks.
root=$(git rev-parse --show-toplevel)
previous=4bd6800423232893443e8c060116cbc0504aaccd
tooling=b73e80cd76e023a11eda10dbc52ccdddffda0d73
out=$(realpath -m -- "$1")
current=$(realpath -- "$2")
scratch=$(mktemp -d "${RUNNER_TEMP:-/tmp}/correlia-m3c6-previous.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
old=$scratch/checkout
git clone --quiet --shared --no-tags "$root" "$old"
git -C "$old" switch --quiet --detach "$previous"
git -C "$old" checkout --quiet "$tooling" -- tool/evaluation
mkdir -- "$out"
(cd "$old" && MISE_TRUSTED_CONFIG_PATHS="$old" mise exec -- bash tool/evaluation/build.sh "$out/different-plugin")

# Use exactly the candidate's plugin for the unchanged-pin case, not a rebuild.
context=$scratch/variant
mkdir -- "$context"
candidate=$(<"$current/image-reference")
docker image load -i "$current/correlia-image.tar"
docker run --rm --name "correlia-m3c6-extract-${scratch##*.}" --pull never --network none \
  --entrypoint /bin/cat "$candidate" /opt/correlia/plugins/output-nats > "$context/output-nats"
sha256sum < "$context/output-nats" | cut -d ' ' -f 1 > "$context/output-nats.sha256"
old_image=$(<"$out/different-plugin/image-reference")
variant="${old_image}-same-plugin"
printf '%s\n' 'ARG base' 'FROM ${base}' \
  'COPY --chmod=0700 output-nats /opt/correlia/plugins/output-nats' \
  'COPY output-nats.sha256 /opt/correlia/evaluation-inputs/output-nats.sha256' > "$context/Dockerfile"
docker build --build-arg "base=$old_image" --tag "$variant" "$context"
mkdir -- "$out/same-plugin"
for path in "$out/different-plugin/"*; do
  if [[ ${path##*/} != correlia-image.tar ]]; then cp -a -- "$path" "$out/same-plugin/"; fi
done
sed -i -- "s|$old_image|$variant|g" "$out/same-plugin/compose.yaml"
printf '%s\n' "$variant" > "$out/same-plugin/image-reference"
docker image save --output "$out/same-plugin/correlia-image.tar" "$variant"
docker image rm "$variant" "$old_image" "$candidate" >/dev/null
