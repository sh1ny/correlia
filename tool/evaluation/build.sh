#!/usr/bin/env bash
# Assembles the Compose installation and the image of this machine's CPU. Publishes nothing.
set -euo pipefail

cd -- "$(dirname -- "$0")/../.."
if [[ $# -gt 2 || $(uname -s) != Linux ]]; then
  echo 'Usage on Linux: mise run package:build -- [new output directory] [checked candidate archive]' >&2
  exit 2
fi
output=$(realpath -m -- "${1:-build/evaluation/bundle}")
if [[ -e $output || -L $output ]]; then
  echo "Bundle destination already exists: $output" >&2
  exit 1
fi
mkdir -p -- "$(dirname -- "$output")"
scratch=$(mktemp -d -- "$(dirname -- "$output")/.correlia-bundle.XXXXXXXX")
image="correlia:$(git rev-parse --short=12 HEAD)-${scratch##*.}"
image=${image,,}
loaded=
cleanup() {
  if [[ -n $loaded ]]; then docker image rm "$image" >/dev/null; fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT

candidate=${2:-$scratch/candidate.tar}
if [[ $# -lt 2 ]]; then bash tool/packaging/stage.sh "$candidate"; fi
bash tool/packaging/image.sh "$candidate" "$image"
loaded=1

bundle=$scratch/bundle
mkdir -- "$bundle"
source=tool/evaluation/bundle
install -m 0644 -- "$source"/{README.md,alertmanager.yaml,compose.yaml,compose.alertmanager.yaml,compose.https.yaml,compose.mail.yaml,compose.smtp.yaml,ingest.example.yaml,nats.conf,nginx.conf.example} "$bundle/"
install -m 0755 -- "$source"/{dead-letters,send-example,setup} "$bundle/"
sed -i -- "s|@CORRELIA_IMAGE@|$image|g" "$bundle/compose.yaml"
printf '%s\n' "$image" > "$bundle/image-reference"
docker image save --output "$bundle/correlia-image.tar" "$image"
chmod 0755 -- "$bundle"
chmod 0644 -- "$bundle"/{correlia-image.tar,image-reference}
mv -T --no-clobber -- "$bundle" "$output"
if [[ -d $bundle ]]; then
  echo "Bundle destination already exists: $output" >&2
  exit 1
fi
loaded=
printf 'Bundle: %s\n' "$output"
