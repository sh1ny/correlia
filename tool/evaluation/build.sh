#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")/../.."
if [[ $# -gt 1 || $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
  echo 'Usage on Linux x86-64: mise run package:build -- [new output directory]' >&2
  exit 2
fi
output=$(realpath -m -- "${1:-build/evaluation/bundle}")
if [[ -e $output || -L $output ]]; then
  echo "Bundle destination already exists: $output" >&2
  exit 1
fi
mkdir -p -- "$(dirname -- "$output")"
scratch=$(mktemp -d -- "$(dirname -- "$output")/.correlia-m3c6-build.XXXXXXXX")
revision=$(git rev-parse --short=12 HEAD)
image="correlia-eval:${revision}-${scratch##*.}"
built_image=
cleanup() {
  if [[ -n $built_image ]]; then docker image rm "$image" >/dev/null; fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT

context=$scratch/context
bundle=$scratch/bundle
runtime=$context/runtime
mkdir -p -- "$runtime"/{config,plugins,web} "$bundle"
cp -- tool/evaluation/Dockerfile "$context/Dockerfile"
install -m 0644 -- tool/evaluation/development.yaml "$runtime/config/development.yaml"
install -D -m 0644 -- tool/evaluation/bundle/ingest.example.yaml "$runtime/evaluation-inputs/ingest.yaml"
while IFS= read -r -d '' path; do
  install -D -m 0644 -- "$path" "$runtime/${path#correlia_server/}"
done < <(git ls-files -z -- 'correlia_server/migrations/*.sql' \
  'correlia_server/migrations/*.json' \
  'correlia_server/migrations/migration_registry.txt' 'correlia_server/schema/*.sql')
test -s "$runtime/migrations/migration_registry.txt"

flutter pub get --enforce-lockfile
(cd correlia_server && dart build cli --target bin/main.dart --output "$scratch/dart")
cp -a -- "$scratch/dart/bundle/bin" "$runtime/"
# The sign-in mail-send entry point runs beside the server, one process per mail (D8 of accounts-and-sign-in).
(cd correlia_server && dart build cli --target bin/mail_send.dart --output "$scratch/mail-send")
install -m 0755 -- "$scratch/mail-send/bundle/bin/mail_send" "$runtime/bin/mail_send"
if [[ -d $scratch/dart/bundle/lib ]]; then cp -a -- "$scratch/dart/bundle/lib" "$runtime/"; fi
(cd correlia_flutter && flutter build web --no-pub --release --base-href / \
  --dart-define=SERVER_URL=http://127.0.0.1:18080/ --no-web-resources-cdn --output "$runtime/web/app")
CGO_ENABLED=0 go -C plugins build -mod=readonly -trimpath -o "$runtime/plugins/output-nats" ./output-nats
CGO_ENABLED=0 go -C tool/evaluation/helper build -mod=readonly -trimpath -o "$runtime/evaluation" .
chmod 0700 -- "$runtime/plugins" "$runtime/plugins/output-nats"
sha256sum < "$runtime/plugins/output-nats" | cut -d ' ' -f 1 > "$runtime/evaluation-inputs/output-nats.sha256"

bundle_dir=tool/evaluation/bundle
install -m 0644 -- "$bundle_dir"/{README.md,alertmanager.yaml,compose.alertmanager.yaml,compose.queue-ops.yaml,compose.yaml,ingest.example.yaml,nats.conf,pg-hba.conf,upgrade-check.sql} "$bundle/"
install -m 0755 -- "$bundle_dir"/{pg-ready,reset-sessions,send-example,setup,start-correlia} "$bundle/"
sed -i -- "s|@CORRELIA_IMAGE@|$image|g" "$bundle/compose.yaml"
printf '%s\n' "$image" > "$bundle/image-reference"
docker build --platform linux/amd64 --tag "$image" "$context"
built_image=1
docker image save --output "$bundle/correlia-image.tar" "$image"
mv -T --no-clobber -- "$bundle" "$output"
if [[ -d $bundle ]]; then
  echo "Bundle destination already exists: $output" >&2
  exit 1
fi
built_image=
printf 'Bundle: %s\n' "$output"
